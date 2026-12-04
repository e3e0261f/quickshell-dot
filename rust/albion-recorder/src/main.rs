use evdev::{EventSummary, KeyCode};
use std::io::Write;
use std::process::Command;
use std::sync::{Arc, Mutex};
use std::thread;

fn button_code_hex(code: KeyCode) -> Option<&'static str> {
    match code {
        KeyCode::BTN_LEFT => Some("0xC0"),
        KeyCode::BTN_RIGHT => Some("0xC1"),
        KeyCode::BTN_MIDDLE => Some("0xC2"),
        _ => None,
    }
}

fn query_cursor_pos() -> (i32, i32) {
    let out = match Command::new("hyprctl").arg("cursorpos").output() {
        Ok(o) if o.status.success() => o.stdout,
        _ => return (0, 0),
    };
    let text = String::from_utf8_lossy(&out);
    let mut parts = text.trim().split(',');
    let px = parts
        .next()
        .and_then(|s| s.trim().parse::<i32>().ok())
        .unwrap_or(0);
    let py = parts
        .next()
        .and_then(|s| s.trim().parse::<i32>().ok())
        .unwrap_or(0);
    (px, py)
}

/// 零依賴解析 Hyprland `activewindow -j` 頂層字串欄位，正確處理轉義引號與嵌套物件
fn extract_top_level_json_string(json: &str, target_key: &str) -> Option<String> {
    let bytes = json.as_bytes();
    let len = bytes.len();
    let mut i = 0;
    let mut depth: i32 = 0;
    let mut bracket_depth: i32 = 0;
    let mut expect_key = false;

    while i < len {
        match bytes[i] {
            b'{' => {
                depth += 1;
                expect_key = depth == 1 && bracket_depth == 0;
                i += 1;
            }
            b'}' => {
                depth -= 1;
                expect_key = false;
                i += 1;
            }
            b'[' => {
                bracket_depth += 1;
                expect_key = false;
                i += 1;
            }
            b']' => {
                bracket_depth -= 1;
                expect_key = false;
                i += 1;
            }
            b',' if depth == 1 && bracket_depth == 0 => {
                expect_key = true;
                i += 1;
            }
            b'"' => {
                let (parsed, next_idx) = parse_json_string(bytes, i)?;
                i = next_idx;
                if depth == 1 && bracket_depth == 0 && expect_key {
                    expect_key = false;
                    // 跳過空白尋找 ':'
                    while i < len && bytes[i].is_ascii_whitespace() {
                        i += 1;
                    }
                    if i < len && bytes[i] == b':' {
                        i += 1;
                        while i < len && bytes[i].is_ascii_whitespace() {
                            i += 1;
                        }
                        if parsed == target_key && i < len && bytes[i] == b'"' {
                            let (val, _) = parse_json_string(bytes, i)?;
                            return Some(val);
                        }
                    }
                }
            }
            _ => {
                i += 1;
            }
        }
    }
    None
}

fn parse_json_string(bytes: &[u8], start_quote: usize) -> Option<(String, usize)> {
    if start_quote >= bytes.len() || bytes[start_quote] != b'"' {
        return None;
    }
    let mut out = Vec::new();
    let mut i = start_quote + 1;
    while i < bytes.len() {
        let b = bytes[i];
        if b == b'"' {
            let s = String::from_utf8_lossy(&out).into_owned();
            return Some((s, i + 1));
        }
        if b == b'\\' {
            i += 1;
            if i >= bytes.len() {
                break;
            }
            match bytes[i] {
                b'"' => out.push(b'"'),
                b'\\' => out.push(b'\\'),
                b'/' => out.push(b'/'),
                b'n' | b'r' | b't' => out.push(b' '),
                b'b' | b'f' => {}
                b'u' => {
                    // 簡潔跳過 \uXXXX 避免破壞格式
                    if i + 4 < bytes.len() {
                        if let Ok(hex) = std::str::from_utf8(&bytes[i + 1..i + 5]) {
                            if let Ok(cp) = u32::from_str_radix(hex, 16) {
                                if let Some(ch) = char::from_u32(cp) {
                                    let mut buf = [0u8; 4];
                                    out.extend_from_slice(ch.encode_utf8(&mut buf).as_bytes());
                                }
                            }
                        }
                        i += 4;
                    }
                }
                other => out.push(other),
            }
            i += 1;
            continue;
        }
        out.push(b);
        i += 1;
    }
    None
}

fn sanitize_field(s: &str, max_chars: usize) -> String {
    s.replace(['|', '\n', '\r'], " ")
        .chars()
        .take(max_chars)
        .collect()
}

fn query_active_window() -> (String, String, String) {
    let out = match Command::new("hyprctl").args(["activewindow", "-j"]).output() {
        Ok(o) if o.status.success() => o.stdout,
        _ => return ("Desktop".to_string(), String::new(), "0x0".to_string()),
    };
    let text = String::from_utf8_lossy(&out);
    let cls = extract_top_level_json_string(&text, "class")
        .map(|s| sanitize_field(&s, 64))
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "Desktop".to_string());
    let title = extract_top_level_json_string(&text, "title")
        .map(|s| sanitize_field(&s, 48))
        .unwrap_or_default();
    let addr = extract_top_level_json_string(&text, "address")
        .map(|s| sanitize_field(&s, 32))
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "0x0".to_string());
    (cls, title, addr)
}

fn main() {
    let out_lock = Arc::new(Mutex::new(()));
    let mut handles = Vec::new();

    for (_path, mut dev) in evdev::enumerate() {
        let nm = dev.name().unwrap_or("").to_lowercase();
        if nm.contains("ydotool")
            || nm.contains("albion")
            || nm.contains("uinput")
            || nm.contains("hl-virtual")
        {
            continue;
        }
        let supports_mouse_btn = dev
            .supported_keys()
            .map_or(false, |s| s.contains(KeyCode::BTN_LEFT));
        if !supports_mouse_btn {
            continue;
        }

        let lock = Arc::clone(&out_lock);
        let h = thread::spawn(move || loop {
            match dev.fetch_events() {
                Ok(events) => {
                    for ev in events {
                        if let EventSummary::Key(_, code, val) = ev.destructure() {
                            if val == 1 {
                                if let Some(btn_hex) = button_code_hex(code) {
                                    let (px, py) = query_cursor_pos();
                                    let (cls, title, addr) = query_active_window();
                                    if let Ok(_guard) = lock.lock() {
                                        println!(
                                            "{}|{}|{}|{}|{}|{}",
                                            px, py, btn_hex, cls, title, addr
                                        );
                                        let _ = std::io::stdout().flush();
                                    }
                                }
                            }
                        }
                    }
                }
                Err(_) => break,
            }
        });
        handles.push(h);
    }

    if handles.is_empty() {
        println!("ERR|no_evdev_permission");
        let _ = std::io::stdout().flush();
        std::process::exit(1);
    }

    for h in handles {
        let _ = h.join();
    }
}
