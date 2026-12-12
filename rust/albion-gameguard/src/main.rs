use evdev::{AbsoluteAxisCode, EventSummary, KeyCode, PropType};
use std::collections::{HashMap, HashSet};
use std::fs;
use std::io::{Read, Write};
use std::os::unix::net::UnixStream;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

const PAD_ACTIVE_COOLDOWN_SECS: u64 = 15;
const PAD_RESCAN_INTERVAL_MS: u64 = 3000;
const PROBE_INTERVAL_MS: u64 = 1500;
const MAPS_CACHE_TTL_SECS: u64 = 12;

#[derive(Clone, Debug)]
struct AxisTrack {
    baseline: i32,
    deadzone: i32,
}

#[derive(Default)]
struct PadShared {
    open_paths: HashSet<PathBuf>,
    last_pad_at: Option<Instant>,
    last_pad_name: String,
    dirty: bool,
}

#[derive(Clone, Debug)]
struct HyprClient {
    pid: u32,
    class: String,
    title: String,
    fullscreen: bool,
    focused: bool,
}

#[derive(Clone, Debug)]
struct CachedProcStatic {
    starttime: u64,
    checked_at: Instant,
    has_vulkan: bool,
    has_opengl: bool,
    is_game_cmdline: bool,
    is_wine_daemon: bool,
}

#[derive(Clone, Debug)]
struct PrevSample {
    at: Instant,
    cpu_ticks: u64,
    drm_ns: u64,
}

struct ProbeState {
    has_nvidia_smi: Option<PathBuf>,
    has_gamemoded: Option<PathBuf>,
    clk_tck: f64,
    maps_cache: HashMap<u32, CachedProcStatic>,
    prev_samples: HashMap<u32, PrevSample>,
    last_nv_check: Option<Instant>,
    cached_nv_gpu_pct: u32,
    cached_nv_gfx_proc: Option<(String, u32)>,
    consecutive_high_sys_gpu: u8,
}

fn sanitize_pipe(s: &str, max_chars: usize) -> String {
    s.replace(['|', '\n', '\r'], " ")
        .trim()
        .chars()
        .take(max_chars)
        .collect()
}

fn which_bin(name: &str) -> Option<PathBuf> {
    if let Ok(path_var) = std::env::var("PATH") {
        for dir in path_var.split(':') {
            let cand = Path::new(dir).join(name);
            if cand.is_file() {
                return Some(cand);
            }
        }
    }
    for extra in ["/run/current-system/sw/bin", "/usr/bin", "/usr/local/bin"] {
        let cand = Path::new(extra).join(name);
        if cand.is_file() {
            return Some(cand);
        }
    }
    None
}

fn is_gamepad_device(dev: &evdev::Device) -> bool {
    let nm = dev.name().unwrap_or("").to_lowercase();
    if nm.contains("ydotool")
        || nm.contains("albion")
        || nm.contains("uinput")
        || nm.contains("hl-virtual")
        || nm.contains("motion sensors")
        || nm.contains("gyro")
        || nm.contains("accelerometer")
        || nm.contains("touchpad")
    {
        return false;
    }
    if dev.properties().contains(PropType::ACCELEROMETER) {
        return false;
    }
    let Some(keys) = dev.supported_keys() else {
        return false;
    };
    if keys.contains(KeyCode::BTN_LEFT) {
        return false;
    }
    keys.contains(KeyCode::BTN_SOUTH)
        || keys.contains(KeyCode::BTN_EAST)
        || keys.contains(KeyCode::BTN_NORTH)
        || keys.contains(KeyCode::BTN_WEST)
        || keys.contains(KeyCode::BTN_TRIGGER)
        || keys.contains(KeyCode::BTN_THUMB)
        || keys.contains(KeyCode::BTN_SELECT)
        || keys.contains(KeyCode::BTN_START)
        || keys.contains(KeyCode::BTN_MODE)
        || keys.contains(KeyCode::BTN_DPAD_UP)
        || keys.contains(KeyCode::BTN_THUMBL)
        || keys.contains(KeyCode::BTN_THUMBR)
}

fn spawn_gamepad_scanner(pad_shared: Arc<Mutex<PadShared>>, main_thread: thread::Thread) {
    thread::spawn(move || loop {
        for (path, mut dev) in evdev::enumerate() {
            let already_open = {
                if let Ok(guard) = pad_shared.lock() {
                    guard.open_paths.contains(&path)
                } else {
                    true
                }
            };
            if already_open || !is_gamepad_device(&dev) {
                continue;
            }

            let dev_name = sanitize_pipe(dev.name().unwrap_or("Gamepad"), 42);
            let mut axes: HashMap<AbsoluteAxisCode, AxisTrack> = HashMap::new();
            if let Ok(iter) = dev.get_absinfo() {
                for (code, info) in iter {
                    let span = info.maximum().saturating_sub(info.minimum()).saturating_abs();
                    let dz = if span <= 4 {
                        1
                    } else {
                        (span / 6).max(info.flat().saturating_mul(2)).max(24)
                    };
                    axes.insert(
                        code,
                        AxisTrack {
                            baseline: info.value(),
                            deadzone: dz,
                        },
                    );
                }
            }

            if let Ok(mut guard) = pad_shared.lock() {
                if !guard.open_paths.insert(path.clone()) {
                    continue;
                }
                guard.dirty = true;
            }
            main_thread.unpark();

            let shared_ref = Arc::clone(&pad_shared);
            let notify = main_thread.clone();
            let path_clone = path.clone();

            thread::spawn(move || {
                let mut axis_state = axes;
                loop {
                    match dev.fetch_events() {
                        Ok(events) => {
                            let mut triggered = false;
                            for ev in events {
                                match ev.destructure() {
                                    EventSummary::Key(_, _code, val) => {
                                        if val == 1 || val == 2 {
                                            triggered = true;
                                        }
                                    }
                                    EventSummary::AbsoluteAxis(_, axis, val) => {
                                        if let Some(tr) = axis_state.get_mut(&axis) {
                                            if val.saturating_sub(tr.baseline).saturating_abs() >= tr.deadzone {
                                                tr.baseline = val;
                                                triggered = true;
                                            }
                                        }
                                    }
                                    _ => {}
                                }
                            }
                            if triggered {
                                if let Ok(mut guard) = shared_ref.lock() {
                                    let was_inactive = guard
                                        .last_pad_at
                                        .map_or(true, |t| t.elapsed().as_secs() >= PAD_ACTIVE_COOLDOWN_SECS);
                                    guard.last_pad_at = Some(Instant::now());
                                    guard.last_pad_name = dev_name.clone();
                                    if was_inactive {
                                        guard.dirty = true;
                                        notify.unpark();
                                    }
                                }
                            }
                        }
                        Err(_) => {
                            if let Ok(mut guard) = shared_ref.lock() {
                                guard.open_paths.remove(&path_clone);
                                guard.dirty = true;
                            }
                            notify.unpark();
                            break;
                        }
                    }
                }
            });
        }

        thread::sleep(Duration::from_millis(PAD_RESCAN_INTERVAL_MS));
    });
}

fn hypr_socket_path() -> Option<PathBuf> {
    let sig = std::env::var("HYPRLAND_INSTANCE_SIGNATURE").ok()?;
    if let Ok(xdg) = std::env::var("XDG_RUNTIME_DIR") {
        let p = PathBuf::from(xdg).join("hypr").join(&sig).join(".socket.sock");
        if p.exists() {
            return Some(p);
        }
    }
    let fallback = PathBuf::from("/tmp/hypr").join(&sig).join(".socket.sock");
    if fallback.exists() {
        return Some(fallback);
    }
    None
}

fn query_hypr_text(sock: &Path, cmd: &str) -> Option<String> {
    let mut stream = UnixStream::connect(sock).ok()?;
    let _ = stream.set_read_timeout(Some(Duration::from_millis(120)));
    stream.write_all(cmd.as_bytes()).ok()?;
    let mut buf = Vec::new();
    let mut chunk = [0u8; 4096];
    loop {
        match stream.read(&mut chunk) {
            Ok(0) => break,
            Ok(n) => {
                buf.extend_from_slice(&chunk[..n]);
                if n < chunk.len() || buf.len() > 262_144 {
                    break;
                }
            }
            Err(_) => break,
        }
    }
    Some(String::from_utf8_lossy(&buf).into_owned())
}

fn parse_hypr_active_pid(sock: &Path) -> Option<u32> {
    let text = query_hypr_text(sock, "activewindow")?;
    for line in text.lines() {
        let trimmed = line.trim();
        if let Some(rest) = trimmed.strip_prefix("pid:") {
            if let Ok(pid) = rest.trim().parse::<u32>() {
                if pid > 0 {
                    return Some(pid);
                }
            }
        }
    }
    None
}

fn parse_hypr_clients(sock: &Path, active_pid: Option<u32>) -> Vec<HyprClient> {
    let Some(text) = query_hypr_text(sock, "clients") else {
        return Vec::new();
    };
    let mut out = Vec::new();
    let mut cur_pid: u32 = 0;
    let mut cur_class = String::new();
    let mut cur_title = String::new();
    let mut cur_fs = false;
    let mut in_block = false;

    let flush = |out: &mut Vec<HyprClient>, pid: u32, cls: &str, title: &str, fs: bool| {
        if pid > 0 {
            out.push(HyprClient {
                pid,
                class: cls.to_string(),
                title: title.to_string(),
                fullscreen: fs,
                focused: active_pid == Some(pid),
            });
        }
    };

    for line in text.lines() {
        if line.starts_with("Window ") {
            if in_block {
                flush(&mut out, cur_pid, &cur_class, &cur_title, cur_fs);
            }
            in_block = true;
            cur_pid = 0;
            cur_class.clear();
            cur_title.clear();
            cur_fs = false;
            continue;
        }
        if !in_block {
            continue;
        }
        let t = line.trim();
        if let Some(v) = t.strip_prefix("pid:") {
            cur_pid = v.trim().parse::<u32>().unwrap_or(0);
        } else if let Some(v) = t.strip_prefix("class:") {
            cur_class = v.trim().to_string();
        } else if let Some(v) = t.strip_prefix("title:") {
            cur_title = v.trim().to_string();
        } else if let Some(v) = t.strip_prefix("fullscreen:") {
            let n = v.trim().parse::<i32>().unwrap_or(0);
            if n > 0 {
                cur_fs = true;
            }
        } else if let Some(v) = t.strip_prefix("fullscreenClient:") {
            let n = v.trim().parse::<i32>().unwrap_or(0);
            if n > 0 {
                cur_fs = true;
            }
        }
    }
    if in_block {
        flush(&mut out, cur_pid, &cur_class, &cur_title, cur_fs);
    }
    out
}

fn is_desktop_or_browser(name: &str) -> bool {
    let low = name.trim().to_lowercase();
    if low.is_empty() {
        return false;
    }
    if low.starts_with("steam_app_") || low == "gamescope" {
        return false;
    }
    const EXACT_OR_DOT: &[&str] = &[
        "hyprland",
        "quickshell",
        "waybar",
        "swaybg",
        "swww",
        "xwayland",
        "kitty",
        "alacritty",
        "foot",
        "wezterm",
        "ghostty",
        "konsole",
        "gnome-terminal",
        "firefox",
        "chromium",
        "google-chrome",
        "chrome",
        "brave-browser",
        "brave",
        "vivaldi",
        "opera",
        "zen",
        "zen-browser",
        "app.zen_browser.zen",
        "librewolf",
        "electron",
        "code",
        "code-oss",
        "codium",
        "obsidian",
        "discord",
        "vesktop",
        "spotify",
        "telegram",
        "telegram-desktop",
        "org.telegram.desktop",
        "wechat",
        "qq",
        "linuxqq",
        "mpv",
        "vlc",
        "obs",
        "com.obsproject.studio",
        "fcitx",
        "fcitx5",
        "xdg-desktop-portal",
        "pipewire",
        "wireplumber",
        "easyeffects",
        "pavucontrol",
        "steamwebhelper",
        "steam",
    ];
    if EXACT_OR_DOT.iter().any(|tok| low == *tok || low.starts_with(&format!("{}.", tok))) {
        return true;
    }
    const SUBSTR_SAFE: &[&str] = &[
        "firefox",
        "chromium",
        "google-chrome",
        "quickshell",
        "xdg-desktop-portal",
        "steamwebhelper",
        "albion-ptm",
        "albion-qspam",
        "albion-recorder",
        "albion-clicker",
        "albion-gameguard",
    ];
    SUBSTR_SAFE.iter().any(|tok| low.contains(tok))
}

fn read_proc_stat(pid: u32) -> Option<(u64, u64)> {
    let raw = fs::read_to_string(format!("/proc/{}/stat", pid)).ok()?;
    let rparen = raw.rfind(')')?;
    let after = raw.get(rparen + 2..)?;
    let fields: Vec<&str> = after.split_whitespace().collect();
    // fields[0] is state (field 3 in proc(5)):
    // utime = field 14 -> idx 11; stime = field 15 -> idx 12; starttime = field 22 -> idx 19
    let utime = fields.get(11)?.parse::<u64>().ok()?;
    let stime = fields.get(12)?.parse::<u64>().ok()?;
    let starttime = fields.get(19)?.parse::<u64>().ok()?;
    Some((utime.saturating_add(stime), starttime))
}

fn read_proc_drm_ns(pid: u32) -> u64 {
    let dir = format!("/proc/{}/fdinfo", pid);
    let Ok(entries) = fs::read_dir(dir) else {
        return 0;
    };
    let mut seen_clients: HashSet<String> = HashSet::new();
    let mut total_ns: u64 = 0;

    for ent in entries.flatten() {
        let Ok(content) = fs::read_to_string(ent.path()) else {
            continue;
        };
        if !content.contains("drm-engine-") {
            continue;
        }
        let mut client_id: Option<String> = None;
        let mut fd_ns: u64 = 0;
        for line in content.lines() {
            if let Some(rest) = line.strip_prefix("drm-client-id:") {
                client_id = Some(rest.trim().to_string());
            } else if let Some((k, v)) = line.split_once(':') {
                if k.starts_with("drm-engine-gfx")
                    || k.starts_with("drm-engine-render")
                    || k.starts_with("drm-engine-3d")
                    || k.starts_with("drm-engine-compute")
                {
                    let num_str = v.trim().split_whitespace().next().unwrap_or("");
                    if let Ok(ns) = num_str.parse::<u64>() {
                        fd_ns = fd_ns.saturating_add(ns);
                    }
                }
            }
        }
        if fd_ns > 0 {
            if let Some(cid) = client_id {
                if !seen_clients.insert(cid) {
                    continue;
                }
            }
            total_ns = total_ns.saturating_add(fd_ns);
        }
    }
    total_ns
}

fn inspect_proc_static(pid: u32, starttime: u64, cache: &mut HashMap<u32, CachedProcStatic>) -> CachedProcStatic {
    if let Some(existing) = cache.get(&pid) {
        if existing.starttime == starttime && existing.checked_at.elapsed().as_secs() < MAPS_CACHE_TTL_SECS {
            return existing.clone();
        }
    }

    let cmdline = fs::read(format!("/proc/{}/cmdline", pid))
        .map(|b| {
            String::from_utf8_lossy(&b)
                .replace('\0', " ")
                .to_lowercase()
        })
        .unwrap_or_default();

    const WINE_DAEMONS: &[&str] = &[
        "wineserver",
        "services.exe",
        "winedevice.exe",
        "plugplay.exe",
        "svchost.exe",
        "explorer.exe",
        "conhost.exe",
        "tabtip.exe",
        "rpcss.exe",
        "start.exe",
        "steamerrorreporter",
    ];
    let is_wine_daemon = WINE_DAEMONS.iter().any(|d| cmdline.contains(d));
    let is_game_cmdline = !is_wine_daemon
        && (cmdline.contains(".exe")
            || cmdline.contains("wine64-preloader")
            || cmdline.contains("wine-preloader")
            || cmdline.contains("proton")
            || cmdline.contains("steamapps/common/")
            || cmdline.contains("steamlaunch appid=")
            || cmdline.contains("pressure-vessel")
            || cmdline.contains("gamescope")
            || cmdline.contains("retroarch")
            || cmdline.contains("rpcs3")
            || cmdline.contains("pcsx2")
            || cmdline.contains("dolphin-emu")
            || cmdline.contains("ryujinx")
            || cmdline.contains("yuzu")
            || cmdline.contains("suyu")
            || cmdline.contains("cemu")
            || cmdline.contains("ppsspp")
            || cmdline.contains("duckstation")
            || cmdline.contains("flycast")
            || cmdline.contains("xemu")
            || cmdline.contains("azahar")
            || cmdline.contains("prismlauncher"));

    let mut has_vulkan = false;
    let mut has_opengl = false;
    if let Ok(maps) = fs::read_to_string(format!("/proc/{}/maps", pid)) {
        for line in maps.lines() {
            if !has_vulkan
                && (line.contains("libvulkan")
                    || line.contains("dxvk")
                    || line.contains("vkd3d")
                    || line.contains("d3d11.dll")
                    || line.contains("d3d12.dll"))
            {
                has_vulkan = true;
            }
            if !has_opengl
                && (line.contains("libGL.so")
                    || line.contains("libGLX.so")
                    || line.contains("libOpenGL.so")
                    || line.contains("libEGL.so"))
            {
                has_opengl = true;
            }
            if has_vulkan && has_opengl {
                break;
            }
        }
    }

    let entry = CachedProcStatic {
        starttime,
        checked_at: Instant::now(),
        has_vulkan,
        has_opengl,
        is_game_cmdline,
        is_wine_daemon,
    };
    cache.insert(pid, entry.clone());
    entry
}

fn read_sysfs_gpu_pct() -> u32 {
    let mut max_pct: u32 = 0;
    let Ok(cards) = fs::read_dir("/sys/class/drm") else {
        return 0;
    };
    for ent in cards.flatten() {
        let busy_path = ent.path().join("device/gpu_busy_percent");
        if let Ok(raw) = fs::read_to_string(busy_path) {
            if let Ok(v) = raw.trim().parse::<u32>() {
                max_pct = max_pct.max(v.min(100));
            }
        }
    }
    max_pct
}

fn poll_nvidia(state: &mut ProbeState) {
    let Some(smi) = state.has_nvidia_smi.as_ref() else {
        return;
    };
    if let Some(prev) = state.last_nv_check {
        if prev.elapsed().as_millis() < 2800 {
            return;
        }
    }
    state.last_nv_check = Some(Instant::now());

    if let Ok(out) = Command::new(smi)
        .args(["--query-gpu=utilization.gpu", "--format=csv,noheader,nounits"])
        .output()
    {
        if out.status.success() {
            let txt = String::from_utf8_lossy(&out.stdout);
            let mut max_v = 0u32;
            for ln in txt.lines() {
                if let Ok(v) = ln.trim().parse::<u32>() {
                    max_v = max_v.max(v.min(100));
                }
            }
            state.cached_nv_gpu_pct = max_v;
        }
    }

    state.cached_nv_gfx_proc = None;
    if let Ok(out) = Command::new(smi).args(["pmon", "-c", "1", "-s", "u"]).output() {
        if out.status.success() {
            let txt = String::from_utf8_lossy(&out.stdout);
            let mut best_sm = 0u32;
            let mut best_name = String::new();
            for ln in txt.lines() {
                let t = ln.trim();
                if t.is_empty() || t.starts_with('#') {
                    continue;
                }
                let cols: Vec<&str> = t.split_whitespace().collect();
                // gpu pid type sm mem enc dec jpg ofa command
                if cols.len() >= 10 && cols[2].contains('G') {
                    let cmd = cols[9..].join(" ");
                    if is_desktop_or_browser(&cmd) {
                        continue;
                    }
                    let sm = cols[3].parse::<u32>().unwrap_or(0);
                    if sm >= best_sm {
                        best_sm = sm;
                        best_name = sanitize_pipe(&cmd, 36);
                    }
                }
            }
            if !best_name.is_empty() && best_sm >= 5 {
                state.cached_nv_gfx_proc = Some((best_name, best_sm));
            }
        }
    }
}

fn check_gamemode(state: &ProbeState) -> bool {
    let Some(gm) = state.has_gamemoded.as_ref() else {
        return false;
    };
    Command::new(gm)
        .arg("-s")
        .output()
        .map_or(false, |o| {
            o.status.success() && String::from_utf8_lossy(&o.stdout).contains("is active")
        })
}

fn run_probe_cycle(state: &mut ProbeState, sock_opt: &Option<PathBuf>) -> (u32, bool, bool, String, String, bool) {
    poll_nvidia(state);
    let sys_gpu_pct = read_sysfs_gpu_pct().max(state.cached_nv_gpu_pct);
    let gamemode = check_gamemode(state);

    let mut clients: Vec<HyprClient> = Vec::new();
    if let Some(sock) = sock_opt {
        let active_pid = parse_hypr_active_pid(sock);
        clients = parse_hypr_clients(sock, active_pid);
    }

    // 也補充掃描不在 Hyprland clients 中但正在跑的獨立遊戲進程（如 gamescope / Proton）
    let mut tracked_pids: HashSet<u32> = clients.iter().map(|c| c.pid).collect();
    if let Ok(proc_entries) = fs::read_dir("/proc") {
        for ent in proc_entries.flatten() {
            let Ok(pid) = ent.file_name().to_string_lossy().parse::<u32>() else {
                continue;
            };
            if tracked_pids.contains(&pid) {
                continue;
            }
            let Ok(comm_raw) = fs::read_to_string(ent.path().join("comm")) else {
                continue;
            };
            let comm = comm_raw.trim();
            let low = comm.to_lowercase();
            let maybe_game = low.ends_with(".exe")
                || low.contains("gamescope")
                || low.contains("wine")
                || low.contains("retroarch")
                || low.contains("rpcs3")
                || low.contains("pcsx2")
                || low.contains("ryujinx");
            if maybe_game && !is_desktop_or_browser(comm) {
                tracked_pids.insert(pid);
                clients.push(HyprClient {
                    pid,
                    class: comm.to_string(),
                    title: comm.to_string(),
                    fullscreen: false,
                    focused: false,
                });
            }
        }
    }

    state.maps_cache.retain(|pid, _| tracked_pids.contains(pid));
    state.prev_samples.retain(|pid, _| tracked_pids.contains(pid));

    let mut max_drm_pct: u32 = 0;
    let mut best_game: Option<(u32, String, String)> = None;

    for cl in &clients {
        if is_desktop_or_browser(&cl.class) {
            continue;
        }
        let comm_name = fs::read_to_string(format!("/proc/{}/comm", cl.pid))
            .unwrap_or_default();
        if is_desktop_or_browser(&comm_name) {
            continue;
        }
        let Some((cpu_ticks, starttime)) = read_proc_stat(cl.pid) else {
            continue;
        };
        let drm_ns = read_proc_drm_ns(cl.pid);
        let now = Instant::now();

        let (cpu_pct, drm_pct) = if let Some(prev) = state.prev_samples.get(&cl.pid) {
            let dt = now.duration_since(prev.at).as_secs_f64().max(0.2);
            let d_cpu = cpu_ticks.saturating_sub(prev.cpu_ticks) as f64;
            let cpu_p = ((d_cpu / state.clk_tck) / dt * 100.0).round().max(0.0) as u32;
            let d_drm = drm_ns.saturating_sub(prev.drm_ns) as f64;
            let drm_p = (d_drm / (dt * 1_000_000_000.0) * 100.0).round().max(0.0) as u32;
            (cpu_p, drm_p.min(100))
        } else {
            (0, 0)
        };

        state.prev_samples.insert(
            cl.pid,
            PrevSample {
                at: now,
                cpu_ticks,
                drm_ns,
            },
        );

        max_drm_pct = max_drm_pct.max(drm_pct);
        let pinfo = inspect_proc_static(cl.pid, starttime, &mut state.maps_cache);
        if pinfo.is_wine_daemon {
            continue;
        }

        let is_steam_or_scope = cl.class.to_lowercase().starts_with("steam_app_")
            || cl.class.eq_ignore_ascii_case("gamescope");
        let definite_game = is_steam_or_scope || pinfo.is_game_cmdline;
        let has_3d_api = pinfo.has_vulkan || pinfo.has_opengl;

        let active_enough = if definite_game {
            cl.focused || cl.fullscreen || drm_pct >= 2 || cpu_pct >= 3 || sys_gpu_pct >= 15
        } else if has_3d_api {
            ((cl.focused || cl.fullscreen) && (drm_pct >= 2 || cpu_pct >= 2 || sys_gpu_pct >= 10))
                || drm_pct >= 8
        } else {
            false
        };

        if active_enough {
            let mut api_parts: Vec<&str> = Vec::new();
            if pinfo.has_vulkan {
                api_parts.push("Vulkan");
            } else if pinfo.has_opengl {
                api_parts.push("OpenGL");
            }
            if is_steam_or_scope || pinfo.is_game_cmdline {
                api_parts.push("Game");
            }
            if api_parts.is_empty() {
                api_parts.push("3D");
            }
            let api_str = api_parts.join("/");
            let display_name = if !cl.title.is_empty() && cl.title != cl.class {
                sanitize_pipe(&cl.title, 36)
            } else {
                sanitize_pipe(&cl.class, 36)
            };
            let score = (if cl.focused { 1000 } else { 0 })
                + (if cl.fullscreen { 500 } else { 0 })
                + drm_pct * 10
                + cpu_pct;
            if best_game.as_ref().map_or(true, |(s, _, _)| score > *s) {
                best_game = Some((score, display_name, api_str));
            }
        }
    }

    if sys_gpu_pct >= 20 {
        state.consecutive_high_sys_gpu = state.consecutive_high_sys_gpu.saturating_add(1);
    } else {
        state.consecutive_high_sys_gpu = 0;
    }

    let nv_proc_active = state.cached_nv_gfx_proc.as_ref().map_or(false, |(_, sm)| *sm >= 8);
    let gpu_active = state.consecutive_high_sys_gpu >= 2 || max_drm_pct >= 8 || nv_proc_active;
    let effective_gpu_pct = sys_gpu_pct
        .max(max_drm_pct)
        .max(state.cached_nv_gfx_proc.as_ref().map_or(0, |(_, sm)| *sm));

    let (game_active, game_name, game_api) = if let Some((_, gname, gapi)) = best_game {
        (true, gname, gapi)
    } else if let Some((nv_name, _)) = state.cached_nv_gfx_proc.as_ref() {
        (true, nv_name.clone(), "GPU/3D".to_string())
    } else {
        (false, String::new(), String::new())
    };

    (
        effective_gpu_pct,
        gpu_active,
        game_active,
        game_name,
        game_api,
        gamemode,
    )
}

fn main() {
    let pad_shared = Arc::new(Mutex::new(PadShared::default()));
    let main_thread = thread::current();
    spawn_gamepad_scanner(Arc::clone(&pad_shared), main_thread);

    let sock_opt = hypr_socket_path();
    let mut probe_state = ProbeState {
        has_nvidia_smi: which_bin("nvidia-smi"),
        has_gamemoded: which_bin("gamemoded"),
        clk_tck: 100.0,
        maps_cache: HashMap::new(),
        prev_samples: HashMap::new(),
        last_nv_check: None,
        cached_nv_gpu_pct: 0,
        cached_nv_gfx_proc: None,
        consecutive_high_sys_gpu: 0,
    };

    println!("READY|albion-gameguard|v0.1.0");
    let _ = std::io::stdout().flush();

    let mut last_probe_at = Instant::now() - Duration::from_secs(10);
    let mut last_gpu_pct = 0u32;
    let mut last_gpu_active = false;
    let mut last_game_active = false;
    let mut last_game_name = String::new();
    let mut last_game_api = String::new();
    let mut last_gamemode = false;
    let mut last_emitted = String::new();
    let mut last_emit_at = Instant::now() - Duration::from_secs(10);

    loop {
        if last_probe_at.elapsed().as_millis() >= PROBE_INTERVAL_MS as u128 {
            last_probe_at = Instant::now();
            let (gp, ga, gma, gname, gapi, gm) = run_probe_cycle(&mut probe_state, &sock_opt);
            last_gpu_pct = gp;
            last_gpu_active = ga;
            last_game_active = gma;
            last_game_name = gname;
            last_game_api = gapi;
            last_gamemode = gm;
        }

        let (pad_active, pad_name, pad_age_s, pad_count, was_dirty) = {
            if let Ok(mut guard) = pad_shared.lock() {
                let was_d = guard.dirty;
                guard.dirty = false;
                let cnt = guard.open_paths.len();
                let (pa, age) = match guard.last_pad_at {
                    Some(t) => {
                        let secs = t.elapsed().as_secs();
                        if secs < PAD_ACTIVE_COOLDOWN_SECS {
                            (true, secs)
                        } else {
                            (false, secs)
                        }
                    }
                    None => (false, 0),
                };
                let pn = if pa { guard.last_pad_name.clone() } else { String::new() };
                (pa, pn, age, cnt, was_d)
            } else {
                (false, String::new(), 0, 0, false)
            }
        };

        let any_active = pad_active || last_gpu_active || last_game_active || last_gamemode;
        let line = format!(
            "STATE|{}|{}|{}|{}|{}|{}|{}|{}|{}|{}|{}",
            if any_active { 1 } else { 0 },
            if pad_active { 1 } else { 0 },
            pad_name,
            pad_age_s,
            last_gpu_pct,
            if last_gpu_active { 1 } else { 0 },
            if last_game_active { 1 } else { 0 },
            last_game_name,
            last_game_api,
            if last_gamemode { 1 } else { 0 },
            pad_count
        );

        let heartbeat_due = if any_active {
            last_emit_at.elapsed().as_secs() >= 2
        } else {
            last_emit_at.elapsed().as_secs() >= 5
        };

        if line != last_emitted || was_dirty || heartbeat_due {
            println!("{}", line);
            let _ = std::io::stdout().flush();
            last_emitted = line;
            last_emit_at = Instant::now();
        }

        thread::park_timeout(Duration::from_millis(500));
    }
}
