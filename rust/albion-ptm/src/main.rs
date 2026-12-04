use evdev::{EventSummary, KeyCode};
use std::io::Write;
use std::process::{Command, Stdio};
use std::sync::{
    atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering},
    Arc,
};
use std::thread;
use std::time::{Duration, Instant};

fn parse_ptm_key(raw: &str) -> Option<(KeyCode, &'static str)> {
    match raw.trim().to_lowercase().as_str() {
        // 字母鍵
        "a" => Some((KeyCode::KEY_A, "a")),
        "b" => Some((KeyCode::KEY_B, "b")),
        "c" => Some((KeyCode::KEY_C, "c")),
        "d" => Some((KeyCode::KEY_D, "d")),
        "e" => Some((KeyCode::KEY_E, "e")),
        "f" => Some((KeyCode::KEY_F, "f")),
        "g" => Some((KeyCode::KEY_G, "g")),
        "h" => Some((KeyCode::KEY_H, "h")),
        "i" => Some((KeyCode::KEY_I, "i")),
        "j" => Some((KeyCode::KEY_J, "j")),
        "k" => Some((KeyCode::KEY_K, "k")),
        "l" => Some((KeyCode::KEY_L, "l")),
        "m" => Some((KeyCode::KEY_M, "m")),
        "n" => Some((KeyCode::KEY_N, "n")),
        "o" => Some((KeyCode::KEY_O, "o")),
        "p" => Some((KeyCode::KEY_P, "p")),
        "q" => Some((KeyCode::KEY_Q, "q")),
        "r" => Some((KeyCode::KEY_R, "r")),
        "s" => Some((KeyCode::KEY_S, "s")),
        "t" => Some((KeyCode::KEY_T, "t")),
        "u" => Some((KeyCode::KEY_U, "u")),
        "v" => Some((KeyCode::KEY_V, "v")),
        "w" => Some((KeyCode::KEY_W, "w")),
        "x" => Some((KeyCode::KEY_X, "x")),
        "y" => Some((KeyCode::KEY_Y, "y")),
        "z" => Some((KeyCode::KEY_Z, "z")),
        // 數字鍵
        "0" => Some((KeyCode::KEY_0, "0")),
        "1" => Some((KeyCode::KEY_1, "1")),
        "2" => Some((KeyCode::KEY_2, "2")),
        "3" => Some((KeyCode::KEY_3, "3")),
        "4" => Some((KeyCode::KEY_4, "4")),
        "5" => Some((KeyCode::KEY_5, "5")),
        "6" => Some((KeyCode::KEY_6, "6")),
        "7" => Some((KeyCode::KEY_7, "7")),
        "8" => Some((KeyCode::KEY_8, "8")),
        "9" => Some((KeyCode::KEY_9, "9")),
        // 功能鍵
        "f1" => Some((KeyCode::KEY_F1, "f1")),
        "f2" => Some((KeyCode::KEY_F2, "f2")),
        "f3" => Some((KeyCode::KEY_F3, "f3")),
        "f4" => Some((KeyCode::KEY_F4, "f4")),
        "f5" => Some((KeyCode::KEY_F5, "f5")),
        "f6" => Some((KeyCode::KEY_F6, "f6")),
        "f7" => Some((KeyCode::KEY_F7, "f7")),
        "f8" => Some((KeyCode::KEY_F8, "f8")),
        "f9" => Some((KeyCode::KEY_F9, "f9")),
        "f10" => Some((KeyCode::KEY_F10, "f10")),
        "f11" => Some((KeyCode::KEY_F11, "f11")),
        "f12" => Some((KeyCode::KEY_F12, "f12")),
        // 常用控制與標點鍵
        "capslock" | "caps" | "caps_lock" => Some((KeyCode::KEY_CAPSLOCK, "capslock")),
        "grave" | "`" => Some((KeyCode::KEY_GRAVE, "grave")),
        "tab" => Some((KeyCode::KEY_TAB, "tab")),
        "space" | "spc" => Some((KeyCode::KEY_SPACE, "space")),
        "enter" | "return" => Some((KeyCode::KEY_ENTER, "enter")),
        "esc" | "escape" => Some((KeyCode::KEY_ESC, "esc")),
        "minus" | "-" => Some((KeyCode::KEY_MINUS, "minus")),
        "equal" | "=" => Some((KeyCode::KEY_EQUAL, "equal")),
        "lshift" => Some((KeyCode::KEY_LEFTSHIFT, "lshift")),
        "rshift" => Some((KeyCode::KEY_RIGHTSHIFT, "rshift")),
        "lctrl" => Some((KeyCode::KEY_LEFTCTRL, "lctrl")),
        "rctrl" => Some((KeyCode::KEY_RIGHTCTRL, "rctrl")),
        "lalt" => Some((KeyCode::KEY_LEFTALT, "lalt")),
        "ralt" => Some((KeyCode::KEY_RIGHTALT, "ralt")),
        "lsuper" | "super" | "super_l" | "lmeta" | "meta" | "meta_l" | "win" | "lwin" | "mod4" => {
            Some((KeyCode::KEY_LEFTMETA, "lsuper"))
        }
        "rsuper" | "super_r" | "rmeta" | "meta_r" | "rwin" => {
            Some((KeyCode::KEY_RIGHTMETA, "rsuper"))
        }
        "pause" => Some((KeyCode::KEY_PAUSE, "pause")),
        "scrolllock" => Some((KeyCode::KEY_SCROLLLOCK, "scrolllock")),
        "insert" => Some((KeyCode::KEY_INSERT, "insert")),
        "up" => Some((KeyCode::KEY_UP, "up")),
        "down" => Some((KeyCode::KEY_DOWN, "down")),
        "left" => Some((KeyCode::KEY_LEFT, "left")),
        "right" => Some((KeyCode::KEY_RIGHT, "right")),
        // 鼠標側鍵 / 中鍵
        "mousemiddle" | "mmiddle" => Some((KeyCode::BTN_MIDDLE, "mousemiddle")),
        "mouse4" | "mside" | "side" => Some((KeyCode::BTN_SIDE, "mouse4")),
        "mouse5" | "mextra" | "extra" => Some((KeyCode::BTN_EXTRA, "mouse5")),
        _ => None,
    }
}

struct SharedState {
    desired_muted: AtomicBool,
    seq: AtomicU64,
}

struct AudioCache {
    has_wpctl: bool,
    has_pactl: bool,
    has_pamixer: bool,
    wpctl_sources: Vec<String>,
    pactl_sources: Vec<String>,
    last_refresh: Instant,
}

fn cmd_exists(bin: &str) -> bool {
    Command::new("which")
        .arg(bin)
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map_or(false, |s| s.success())
}

fn query_wpctl_sources() -> Vec<String> {
    let Ok(out) = Command::new("wpctl").arg("status").stderr(Stdio::null()).output() else {
        return Vec::new();
    };
    let text = String::from_utf8_lossy(&out.stdout);
    let mut in_audio = false;
    let mut in_sources = false;
    let mut ids = Vec::new();
    for line in text.lines() {
        let trimmed = line.trim();
        if trimmed.starts_with("Audio") {
            in_audio = true;
            in_sources = false;
            continue;
        }
        if trimmed.starts_with("Video") || trimmed.starts_with("Settings") {
            in_audio = false;
            in_sources = false;
            continue;
        }
        if !in_audio {
            continue;
        }
        if trimmed.contains("Sources:") {
            in_sources = true;
            continue;
        }
        if in_sources
            && (trimmed.contains("Filters:")
                || trimmed.contains("Streams:")
                || trimmed.contains("Sinks:")
                || trimmed.contains("Endpoints:"))
        {
            in_sources = false;
            continue;
        }
        if in_sources {
            for tok in trimmed.split_whitespace() {
                if let Some(num) = tok.strip_suffix('.') {
                    if !num.is_empty() && num.chars().all(|c| c.is_ascii_digit()) {
                        ids.push(num.to_string());
                        break;
                    }
                }
            }
        }
    }
    ids
}

fn query_pactl_sources() -> Vec<String> {
    let Ok(out) = Command::new("pactl")
        .args(["list", "short", "sources"])
        .stderr(Stdio::null())
        .output()
    else {
        return Vec::new();
    };
    let text = String::from_utf8_lossy(&out.stdout);
    let mut ids = Vec::new();
    for line in text.lines() {
        let mut cols = line.split_whitespace();
        let Some(id) = cols.next() else { continue };
        let Some(name) = cols.next() else { continue };
        if !name.ends_with(".monitor") {
            ids.push(id.to_string());
        }
    }
    ids
}

impl AudioCache {
    fn new() -> Self {
        let has_wpctl = cmd_exists("wpctl");
        let has_pactl = cmd_exists("pactl");
        let has_pamixer = !has_wpctl && !has_pactl && cmd_exists("pamixer");
        let wpctl_sources = if has_wpctl { query_wpctl_sources() } else { Vec::new() };
        let pactl_sources = if has_pactl { query_pactl_sources() } else { Vec::new() };
        Self {
            has_wpctl,
            has_pactl,
            has_pamixer,
            wpctl_sources,
            pactl_sources,
            last_refresh: Instant::now(),
        }
    }

    fn refresh_if_stale(&mut self) {
        if self.last_refresh.elapsed() < Duration::from_secs(5) {
            return;
        }
        if self.has_wpctl {
            self.wpctl_sources = query_wpctl_sources();
        }
        if self.has_pactl {
            self.pactl_sources = query_pactl_sources();
        }
        self.last_refresh = Instant::now();
    }

    fn apply_mute(&mut self, muted: bool, shared: &SharedState, expected_seq: u64, debug: bool) {
        let val = if muted { "1" } else { "0" };
        // 1. 最優先直呼預設音訊源（無 sh -c 開銷，約 2-4ms 完成）
        if self.has_wpctl {
            let _ = Command::new("wpctl")
                .args(["set-mute", "@DEFAULT_AUDIO_SOURCE@", val])
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status();
        }
        if shared.seq.load(Ordering::SeqCst) != expected_seq {
            return;
        }
        if self.has_pactl {
            let _ = Command::new("pactl")
                .args(["set-source-mute", "@DEFAULT_SOURCE@", val])
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status();
        } else if self.has_pamixer {
            let pval = if muted { "-m" } else { "-u" };
            let _ = Command::new("pamixer")
                .args(["--default-source", pval])
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status();
        }

        // 2. 補充靜音其他緩存輸入源（如藍牙耳麥或額外麥克風），若期間有新按鍵事件立刻中斷切換
        for id in &self.wpctl_sources {
            if shared.seq.load(Ordering::SeqCst) != expected_seq {
                return;
            }
            let _ = Command::new("wpctl")
                .args(["set-mute", id, val])
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status();
        }
        for id in &self.pactl_sources {
            if shared.seq.load(Ordering::SeqCst) != expected_seq {
                return;
            }
            let _ = Command::new("pactl")
                .args(["set-source-mute", id, val])
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status();
        }

        if debug {
            eprintln!(
                "[PTM-DEBUG] applied mic -> {} (wpctl={:?} pactl={:?})",
                if muted { "MUTED" } else { "LIVE" },
                self.wpctl_sources,
                self.pactl_sources
            );
        }
    }
}

fn notify_state(muted: bool, locked: bool, shared: &SharedState, worker: &thread::Thread) {
    shared.desired_muted.store(muted, Ordering::SeqCst);
    shared.seq.fetch_add(1, Ordering::SeqCst);
    let tag = match (muted, locked) {
        (true, true) => "LOCKED",
        (true, false) => "MUTED",
        (false, true) => "TEMP_LIVE",
        (false, false) => "LIVE",
    };
    println!("STATE|{}", tag);
    let _ = std::io::stdout().flush();
    worker.unpark();
}

fn sync_state(t_muted: &AtomicBool, h_count: &AtomicUsize, shared: &SharedState, worker: &thread::Thread) {
    let locked = t_muted.load(Ordering::SeqCst);
    let held = h_count.load(Ordering::SeqCst) > 0;
    let muted = locked ^ held;
    notify_state(muted, locked, shared, worker);
}

fn update_mod_flag(held: &mut bool, val: i32, counter: &AtomicUsize) {
    if val == 1 && !*held {
        *held = true;
        counter.fetch_add(1, Ordering::SeqCst);
    } else if val == 0 && *held {
        *held = false;
        counter.fetch_sub(1, Ordering::SeqCst);
    }
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let mut key_arg = String::from("v");
    let mut debug = false;
    let mut toggle_mode = false;
    let mut combo_shift = false;
    let mut combo_ctrl = false;
    let mut combo_alt = false;

    let mut i = 1;
    while i < args.len() {
        match args[i].as_str() {
            "-d" | "--debug" => debug = true,
            "--toggle" | "-t" => toggle_mode = true,
            "--hold" => toggle_mode = false,
            "--combo-shift" => combo_shift = true,
            "--combo-ctrl" => combo_ctrl = true,
            "--combo-alt" => combo_alt = true,
            "--key" => {
                i += 1;
                if i < args.len() {
                    key_arg = args[i].clone();
                } else {
                    eprintln!("ERR|missing_key_arg");
                    std::process::exit(1);
                }
            }
            arg if !arg.starts_with('-') => {
                key_arg = arg.to_string();
            }
            _ => {}
        }
        i += 1;
    }

    let (target_code, target_name) = match parse_ptm_key(&key_arg) {
        Some(pair) => pair,
        None => {
            eprintln!("ERR|unsupported_key:{}", key_arg);
            std::process::exit(1);
        }
    };

    let has_combo = combo_shift || combo_ctrl || combo_alt;
    let mut combo_parts: Vec<&'static str> = Vec::new();
    if combo_shift {
        combo_parts.push("shift");
    }
    if combo_ctrl {
        combo_parts.push("ctrl");
    }
    if combo_alt {
        combo_parts.push("alt");
    }
    let combo_label = if combo_parts.is_empty() {
        String::from("none")
    } else {
        combo_parts.join("+")
    };

    let shared = Arc::new(SharedState {
        desired_muted: AtomicBool::new(false),
        seq: AtomicU64::new(1),
    });

    // 專用背景音訊執行緒：合併快速連按事件，絕不阻塞 evdev 讀取
    let mut cache = AudioCache::new();
    cache.apply_mute(false, &shared, 1, debug);
    println!("STATE|LIVE");
    let _ = std::io::stdout().flush();

    let worker_shared = Arc::clone(&shared);
    let worker_handle = thread::spawn(move || {
        let mut last_seq = worker_shared.seq.load(Ordering::SeqCst);
        let mut cache = cache;
        loop {
            let cur_seq = worker_shared.seq.load(Ordering::SeqCst);
            if cur_seq != last_seq {
                let target_muted = worker_shared.desired_muted.load(Ordering::SeqCst);
                last_seq = cur_seq;
                cache.apply_mute(target_muted, &worker_shared, cur_seq, debug);
                continue;
            }
            cache.refresh_if_stale();
            thread::park_timeout(Duration::from_secs(5));
        }
    });
    let worker_thread = worker_handle.thread().clone();

    let hold_held_count = Arc::new(AtomicUsize::new(0));
    let toggled_muted = Arc::new(AtomicBool::new(false));
    let shift_count = Arc::new(AtomicUsize::new(0));
    let ctrl_count = Arc::new(AtomicUsize::new(0));
    let alt_count = Arc::new(AtomicUsize::new(0));
    let mut target_dev_count: usize = 0;

    for (path, mut dev) in evdev::enumerate() {
        let name = dev.name().unwrap_or("unknown").to_string();
        if name.contains("ydotool")
            || name.contains("hl-virtual-keyboard")
            || name.contains("albion-qspam")
            || name.contains("albion-clicker")
        {
            continue;
        }
        let supports_target = dev
            .supported_keys()
            .map_or(false, |s| s.contains(target_code));
        let supports_shift = combo_shift
            && dev.supported_keys().map_or(false, |s| {
                s.contains(KeyCode::KEY_LEFTSHIFT) || s.contains(KeyCode::KEY_RIGHTSHIFT)
            });
        let supports_ctrl = combo_ctrl
            && dev.supported_keys().map_or(false, |s| {
                s.contains(KeyCode::KEY_LEFTCTRL) || s.contains(KeyCode::KEY_RIGHTCTRL)
            });
        let supports_alt = combo_alt
            && dev.supported_keys().map_or(false, |s| {
                s.contains(KeyCode::KEY_LEFTALT) || s.contains(KeyCode::KEY_RIGHTALT)
            });

        if !supports_target && !supports_shift && !supports_ctrl && !supports_alt {
            continue;
        }
        if supports_target {
            target_dev_count += 1;
        }

        if debug {
            eprintln!(
                "[PTM-DEBUG] 監聽設備 [{}] (mode={}, combo={}): {} ({})",
                target_name,
                if toggle_mode { "toggle" } else { "hold" },
                combo_label,
                name,
                path.display()
            );
        }

        let h_count = Arc::clone(&hold_held_count);
        let t_muted = Arc::clone(&toggled_muted);
        let s_count = Arc::clone(&shift_count);
        let c_count = Arc::clone(&ctrl_count);
        let a_count = Arc::clone(&alt_count);
        let st = Arc::clone(&shared);
        let wt = worker_thread.clone();

        thread::spawn(move || {
            let mut dev_held = false;
            let mut dev_held_is_hold = false;
            let mut dev_lshift = false;
            let mut dev_rshift = false;
            let mut dev_lctrl = false;
            let mut dev_rctrl = false;
            let mut dev_lalt = false;
            let mut dev_ralt = false;

            loop {
                match dev.fetch_events() {
                    Ok(events) => {
                        for ev in events {
                            if let EventSummary::Key(_, code, val) = ev.destructure() {
                                if combo_shift {
                                    if code == KeyCode::KEY_LEFTSHIFT {
                                        update_mod_flag(&mut dev_lshift, val, &s_count);
                                    } else if code == KeyCode::KEY_RIGHTSHIFT {
                                        update_mod_flag(&mut dev_rshift, val, &s_count);
                                    }
                                }
                                if combo_ctrl {
                                    if code == KeyCode::KEY_LEFTCTRL {
                                        update_mod_flag(&mut dev_lctrl, val, &c_count);
                                    } else if code == KeyCode::KEY_RIGHTCTRL {
                                        update_mod_flag(&mut dev_rctrl, val, &c_count);
                                    }
                                }
                                if combo_alt {
                                    if code == KeyCode::KEY_LEFTALT {
                                        update_mod_flag(&mut dev_lalt, val, &a_count);
                                    } else if code == KeyCode::KEY_RIGHTALT {
                                        update_mod_flag(&mut dev_ralt, val, &a_count);
                                    }
                                }

                                if supports_target && code == target_code {
                                    if val == 1 && !dev_held {
                                        dev_held = true;
                                        let combo_matched = has_combo
                                            && (!combo_shift || s_count.load(Ordering::SeqCst) > 0)
                                            && (!combo_ctrl || c_count.load(Ordering::SeqCst) > 0)
                                            && (!combo_alt || a_count.load(Ordering::SeqCst) > 0);

                                        let is_toggle = combo_matched ^ toggle_mode;

                                        if is_toggle {
                                            dev_held_is_hold = false;
                                            t_muted.fetch_xor(true, Ordering::SeqCst);
                                            sync_state(&t_muted, &h_count, &st, &wt);
                                        } else {
                                            dev_held_is_hold = true;
                                            if h_count.fetch_add(1, Ordering::SeqCst) == 0 {
                                                sync_state(&t_muted, &h_count, &st, &wt);
                                            }
                                        }
                                    } else if val == 0 && dev_held {
                                        dev_held = false;
                                        if dev_held_is_hold {
                                            dev_held_is_hold = false;
                                            if h_count.fetch_sub(1, Ordering::SeqCst) == 1 {
                                                sync_state(&t_muted, &h_count, &st, &wt);
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    Err(_) => {
                        if dev_lshift {
                            s_count.fetch_sub(1, Ordering::SeqCst);
                        }
                        if dev_rshift {
                            s_count.fetch_sub(1, Ordering::SeqCst);
                        }
                        if dev_lctrl {
                            c_count.fetch_sub(1, Ordering::SeqCst);
                        }
                        if dev_rctrl {
                            c_count.fetch_sub(1, Ordering::SeqCst);
                        }
                        if dev_lalt {
                            a_count.fetch_sub(1, Ordering::SeqCst);
                        }
                        if dev_ralt {
                            a_count.fetch_sub(1, Ordering::SeqCst);
                        }
                        if dev_held && dev_held_is_hold && h_count.fetch_sub(1, Ordering::SeqCst) == 1 {
                            sync_state(&t_muted, &h_count, &st, &wt);
                        }
                        break;
                    }
                }
            }
        });
    }

    if target_dev_count == 0 {
        eprintln!("ERR|no_evdev_device_for:{}", target_name);
        std::process::exit(1);
    }

    println!(
        "READY|{}|rust_evdev|mode={}|combo={}|devs={}",
        target_name,
        if toggle_mode { "toggle" } else { "hold" },
        combo_label,
        target_dev_count
    );
    let _ = std::io::stdout().flush();
    loop {
        thread::park();
    }
}
