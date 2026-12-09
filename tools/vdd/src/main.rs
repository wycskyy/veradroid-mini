// SPDX-License-Identifier: GPL-3.0-or-later
// vdd — VeraDroid Unified Host Daemon (Phase 2: zero-fork cmd + watchdog + idle)
//
// Zero-fork Rust daemon replacing hot-path shell subshells:
//   1. cmd FIFO fast-path: panel (0ms vdminipanel), statusbar, full/flash/clear,
//      fl_up/fl_down/fl_set/fl_off (direct sysfs backlight), mode_fast/mode_clear,
//      invert 0|1, rotate 0|180 (direct epd.fifo), savertrans 0|1, nativepanel 0|1,
//      quit_full, plus transparent forwarding to fallback cmd FIFO.
//   2. Direct /proc watchdog thread (0 shell forks):
//      - tracks container init ($W/pid), system_server, SINGLE_APP & SINGLE_APP:seg PIDs
//      - pins SINGLE_APP & SINGLE_APP:seg /proc/<pid>/oom_score_adj=-500 + vdkeep cgroup
//      - enforces kernel LMK minfree/adj on <700MB devices (saves stock to $W/lmk.state)
//      - monitors /proc/net/dev RX+TX bytes and $X/lasttouch mtime for idle telemetry
//      - writes atomic $W/vdd.status & $W/vdd.heartbeat + reaps all spawned children cleanly.

use std::env;
use std::fs::{self, File, OpenOptions};
use std::io::{BufRead, BufReader, Write};
use std::os::unix::fs::OpenOptionsExt;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

const O_NONBLOCK: i32 = 0o4000;
const LMK_MINFREE_TARGET: &str = "2048,3072,4096,8192,14336,16384";
const LMK_ADJ_TARGET: &str = "0,100,200,300,900,906";

struct Config {
    work_dir: PathBuf,
    kfb_dir: PathBuf,
    vd_dir: PathBuf,
    sys_dir: PathBuf,
    single_app: String,
    cmd_fifo: PathBuf,
    epd_fifo: PathBuf,
    fallback_fifo: Option<PathBuf>,
    watchdog_sec: u64,
    panel_timeout_sec: u64,
    idle_freeze_sec: u64,
}

impl Config {
    fn from_args() -> Result<Self, String> {
        let mut work_dir = PathBuf::from("/dev/shm/veradroid-mini");
        let mut kfb_dir: Option<PathBuf> = None;
        let mut vd_dir = PathBuf::from("/mnt/base-us/veradroid-mini");
        let mut sys_dir = PathBuf::from("/mnt/base-us/system/veradroid-mini");
        let mut single_app = String::from("com.tencent.weread.eink");
        let mut cmd_fifo: Option<PathBuf> = None;
        let mut epd_fifo: Option<PathBuf> = None;
        let mut fallback_fifo: Option<PathBuf> = None;
        let mut watchdog_sec: u64 = 10;
        let mut panel_timeout_sec: u64 = 15;
        let mut idle_freeze_sec: u64 = 0;

        let args: Vec<String> = env::args().skip(1).collect();
        let mut i = 0;
        while i < args.len() {
            match args[i].as_str() {
                "--work-dir" if i + 1 < args.len() => {
                    i += 1;
                    work_dir = PathBuf::from(&args[i]);
                }
                "--kfb-dir" if i + 1 < args.len() => {
                    i += 1;
                    kfb_dir = Some(PathBuf::from(&args[i]));
                }
                "--vd-dir" if i + 1 < args.len() => {
                    i += 1;
                    vd_dir = PathBuf::from(&args[i]);
                }
                "--sys-dir" if i + 1 < args.len() => {
                    i += 1;
                    sys_dir = PathBuf::from(&args[i]);
                }
                "--single-app" if i + 1 < args.len() => {
                    i += 1;
                    single_app = args[i].clone();
                }
                "--cmd-fifo" if i + 1 < args.len() => {
                    i += 1;
                    cmd_fifo = Some(PathBuf::from(&args[i]));
                }
                "--epd-fifo" if i + 1 < args.len() => {
                    i += 1;
                    epd_fifo = Some(PathBuf::from(&args[i]));
                }
                "--fallback-fifo" if i + 1 < args.len() => {
                    i += 1;
                    fallback_fifo = Some(PathBuf::from(&args[i]));
                }
                "--watchdog-sec" if i + 1 < args.len() => {
                    i += 1;
                    if let Ok(v) = args[i].parse::<u64>() {
                        watchdog_sec = v.clamp(2, 120);
                    }
                }
                "--panel-timeout" if i + 1 < args.len() => {
                    i += 1;
                    if let Ok(v) = args[i].parse::<u64>() {
                        panel_timeout_sec = v.clamp(3, 120);
                    }
                }
                "--idle-freeze-sec" if i + 1 < args.len() => {
                    i += 1;
                    if let Ok(v) = args[i].parse::<u64>() {
                        idle_freeze_sec = v;
                    }
                }
                "-h" | "--help" => {
                    return Err(String::from(
                        "Usage: vdd [--work-dir DIR] [--kfb-dir DIR] [--vd-dir DIR] \
                         [--sys-dir DIR] [--single-app PKG] [--cmd-fifo FIFO] \
                         [--epd-fifo FIFO] [--fallback-fifo FIFO] [--watchdog-sec N] \
                         [--panel-timeout N] [--idle-freeze-sec N]",
                    ));
                }
                other => return Err(format!("vdd: unknown argument '{}'", other)),
            }
            i += 1;
        }

        let kfb = kfb_dir.unwrap_or_else(|| work_dir.join("kfb"));
        let cmd = cmd_fifo.unwrap_or_else(|| kfb.join("ctl/vdd.cmd"));
        let epd = epd_fifo.unwrap_or_else(|| kfb.join("epd.fifo"));

        Ok(Self {
            work_dir,
            kfb_dir: kfb,
            vd_dir,
            sys_dir,
            single_app,
            cmd_fifo: cmd,
            epd_fifo: epd,
            fallback_fifo,
            watchdog_sec,
            panel_timeout_sec,
            idle_freeze_sec,
        })
    }
}

struct WatchdogState {
    is_lowmem: bool,
    prev_net_bytes: u64,
}

fn unix_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

fn file_mtime_secs(path: &Path) -> u64 {
    fs::metadata(path)
        .and_then(|m| m.modified())
        .ok()
        .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

fn read_trimmed(path: &Path) -> Option<String> {
    fs::read_to_string(path)
        .ok()
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
}

fn read_memtotal_kb() -> u64 {
    let Ok(content) = fs::read_to_string("/proc/meminfo") else {
        return 0;
    };
    for line in content.lines() {
        if let Some(rest) = line.strip_prefix("MemTotal:") {
            if let Some(tok) = rest.split_whitespace().next() {
                if let Ok(v) = tok.parse::<u64>() {
                    return v;
                }
            }
        }
    }
    0
}

/// Sum RX + TX bytes across all non-loopback interfaces from /proc/net/dev (0 shell forks).
fn read_net_bytes() -> u64 {
    let Ok(content) = fs::read_to_string("/proc/net/dev") else {
        return 0;
    };
    let mut total: u64 = 0;
    for line in content.lines().skip(2) {
        let Some((iface, rest)) = line.split_once(':') else {
            continue;
        };
        if iface.trim() == "lo" {
            continue;
        }
        let mut cols = rest.split_whitespace();
        let rx = cols.next().and_then(|s| s.parse::<u64>().ok()).unwrap_or(0);
        // tx_bytes is the 9th column after iface: (index 8 -> skip 7 after rx)
        let tx = cols.nth(7).and_then(|s| s.parse::<u64>().ok()).unwrap_or(0);
        total = total.saturating_add(rx).saturating_add(tx);
    }
    total
}

fn write_atomic(path: &Path, content: &str) {
    let tmp = path.with_extension("vdd.tmp");
    if let Ok(mut f) = File::create(&tmp) {
        if f.write_all(content.as_bytes()).is_ok() {
            let _ = fs::rename(&tmp, path);
        } else {
            let _ = fs::remove_file(&tmp);
        }
    }
}

fn write_fifo_nonblock(fifo: &Path, line: &str) -> bool {
    let mut opts = OpenOptions::new();
    opts.write(true).custom_flags(O_NONBLOCK);
    if let Ok(mut f) = opts.open(fifo) {
        let mut msg = String::with_capacity(line.len() + 1);
        msg.push_str(line);
        if !msg.ends_with('\n') {
            msg.push('\n');
        }
        return f.write_all(msg.as_bytes()).is_ok();
    }
    false
}

fn forward_to_fallback(cfg: &Config, cmd: &str, with_token: bool) {
    let Some(ref fb) = cfg.fallback_fifo else {
        return;
    };
    if with_token {
        if let Some(tok) = read_trimmed(&cfg.work_dir.join("cmd.tok")) {
            let line = format!("{} {}", tok, cmd);
            let _ = write_fifo_nonblock(fb, &line);
            return;
        }
    }
    let _ = write_fifo_nonblock(fb, cmd);
}

/// Detect the virtual `veradroid-touch` evdev node by parsing /proc/bus/input/devices directly (0 forks).
fn detect_touch_dev() -> Option<String> {
    if let Ok(env_dev) = env::var("KFB_TOUCH") {
        if !env_dev.is_empty() && Path::new(&env_dev).exists() {
            return Some(env_dev);
        }
    }
    let content = fs::read_to_string("/proc/bus/input/devices").ok()?;
    let mut in_vd_touch = false;
    for line in content.lines() {
        if line.is_empty() {
            in_vd_touch = false;
            continue;
        }
        if line.starts_with("N: Name=\"veradroid-touch\"") {
            in_vd_touch = true;
        } else if in_vd_touch && line.starts_with("H: Handlers=") {
            for tok in line["H: Handlers=".len()..].split_whitespace() {
                if tok.starts_with("event") && tok[5..].bytes().all(|b| b.is_ascii_digit()) {
                    let dev = format!("/dev/input/{}", tok);
                    if Path::new(&dev).exists() {
                        return Some(dev);
                    }
                }
            }
        }
    }
    None
}

/// Step or set primary frontlight directly via /sys/class/backlight/*/brightness (0 shell forks).
fn update_frontlight_sysfs(delta_sign: Option<i32>, absolute: Option<i32>) -> bool {
    let Ok(entries) = fs::read_dir("/sys/class/backlight") else {
        return false;
    };
    let mut dirs: Vec<PathBuf> = entries.flatten().map(|e| e.path()).collect();
    dirs.sort();
    for dir in dirs {
        let name = dir.file_name().and_then(|n| n.to_str()).unwrap_or("");
        if name.contains("warm") || name.contains("amber") {
            continue;
        }
        let max_p = dir.join("max_brightness");
        let cur_p = dir.join("brightness");
        let (Some(max_s), Some(cur_s)) = (read_trimmed(&max_p), read_trimmed(&cur_p)) else {
            continue;
        };
        let (Ok(max_v), Ok(cur_v)) = (max_s.parse::<i32>(), cur_s.parse::<i32>()) else {
            continue;
        };
        if max_v <= 0 {
            continue;
        }
        let next = if let Some(abs) = absolute {
            abs.clamp(0, max_v)
        } else if let Some(sign) = delta_sign {
            let step = (max_v / 12).max(1);
            (cur_v + sign * step).clamp(0, max_v)
        } else {
            cur_v
        };
        if fs::write(&cur_p, format!("{}\n", next)).is_ok() {
            return true;
        }
    }
    false
}

fn handle_mode_apply(cfg: &Config, fast: bool) {
    let body = if fast {
        "KFB_SMOOTH=4\nKFB_MODE=2\nKFB_HOLD=0\nKFB_SETTLE=0\n"
    } else {
        "KFB_SMOOTH=3\nKFB_MODE=0\nKFB_HOLD=70\nKFB_SETTLE=120\n"
    };
    let settings_new = cfg.kfb_dir.join("ctl/settings.new");
    if fs::write(&settings_new, body).is_ok() {
        forward_to_fallback(cfg, "apply", false);
    }
}

fn reap_child(slot: &Mutex<Option<Child>>) -> bool {
    let mut guard = match slot.lock() {
        Ok(g) => g,
        Err(_) => return false,
    };
    if let Some(ref mut ch) = *guard {
        match ch.try_wait() {
            Ok(None) => return true, // still running
            _ => {
                *guard = None; // exited & reaped
                return false;
            }
        }
    }
    false
}

fn spawn_vdminipanel(
    cfg: &Config,
    panel_child: &Mutex<Option<Child>>,
    statusbar_child: &Mutex<Option<Child>>,
    statusbar_only: bool,
) {
    let bin = cfg.vd_dir.join("bin/vdminipanel");
    if !bin.is_file() {
        return;
    }
    if statusbar_only {
        if reap_child(statusbar_child) {
            return;
        }
        let mut guard = match statusbar_child.lock() {
            Ok(g) => g,
            Err(_) => return,
        };
        if let Ok(child) = Command::new(&bin)
            .arg("statusbar")
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
        {
            *guard = Some(child);
        }
        return;
    }

    if reap_child(panel_child) {
        return;
    }
    let mut guard = match panel_child.lock() {
        Ok(g) => g,
        Err(_) => return,
    };

    let mut cmd = Command::new(&bin);
    cmd.arg("panel")
        .arg("--cmd-fifo")
        .arg(&cfg.cmd_fifo)
        .arg("--timeout")
        .arg(cfg.panel_timeout_sec.to_string())
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null());
    if let Some(touch) = detect_touch_dev() {
        cmd.arg("--touch").arg(touch).arg("--require-grab");
    }
    if let Ok(child) = cmd.spawn() {
        *guard = Some(child);
    }
}

fn handle_cmd(
    cfg: &Config,
    panel_child: &Mutex<Option<Child>>,
    statusbar_child: &Mutex<Option<Child>>,
    raw_line: &str,
) {
    let trimmed = raw_line.trim();
    if trimmed.is_empty() {
        return;
    }
    let line = if let Some(tok) = read_trimmed(&cfg.work_dir.join("cmd.tok")) {
        trimmed
            .strip_prefix(&tok)
            .map(|r| r.trim_start())
            .unwrap_or(trimmed)
    } else {
        trimmed
    };

    let mut parts = line.splitn(2, char::is_whitespace);
    let verb = parts.next().unwrap_or("");
    let arg = parts.next().map(|s| s.trim()).unwrap_or("");

    match verb {
        "panel" => spawn_vdminipanel(cfg, panel_child, statusbar_child, false),
        "statusbar" => spawn_vdminipanel(cfg, panel_child, statusbar_child, true),
        "full" | "flash" | "clear" => {
            let _ = write_fifo_nonblock(&cfg.epd_fifo, "FULL");
        }
        "fl_up" => {
            if !update_frontlight_sysfs(Some(1), None) {
                forward_to_fallback(cfg, "fl_up", false);
            }
        }
        "fl_down" => {
            if !update_frontlight_sysfs(Some(-1), None) {
                forward_to_fallback(cfg, "fl_down", false);
            }
        }
        "fl_off" => {
            if !update_frontlight_sysfs(None, Some(0)) {
                forward_to_fallback(cfg, "fl_off", false);
            }
        }
        "fl_set" => {
            if let Ok(v) = arg.parse::<i32>() {
                if !update_frontlight_sysfs(None, Some(v)) {
                    forward_to_fallback(cfg, line, false);
                }
            } else {
                forward_to_fallback(cfg, line, false);
            }
        }
        "mode_fast" => handle_mode_apply(cfg, true),
        "mode_clear" => handle_mode_apply(cfg, false),
        "invert" if arg == "0" || arg == "1" => {
            let _ = write_fifo_nonblock(&cfg.epd_fifo, &format!("INVERT {}", arg));
            forward_to_fallback(cfg, line, false);
        }
        "rotate" if arg == "0" || arg == "180" => {
            let _ = write_fifo_nonblock(&cfg.epd_fifo, &format!("ROT {}", arg));
            forward_to_fallback(cfg, line, false);
        }
        "savertrans" if arg == "0" || arg == "1" => {
            let val = format!("{}\n", arg);
            let _ = fs::write(cfg.sys_dir.join("saver-trans"), &val);
            let _ = fs::write(cfg.kfb_dir.join("saver-trans"), &val);
            forward_to_fallback(cfg, line, false);
        }
        "nativepanel" if arg == "0" || arg == "1" => {
            let val = format!("{}\n", arg);
            let _ = fs::write(cfg.sys_dir.join("native-panel"), &val);
            let _ = fs::write(cfg.kfb_dir.join("native-panel"), &val);
            forward_to_fallback(cfg, line, false);
        }
        "quit_full" => {
            forward_to_fallback(cfg, "stop", true);
        }
        "exit" | "panel_android" => {
            forward_to_fallback(cfg, line, false);
        }
        _ => {
            forward_to_fallback(cfg, line, false);
        }
    }
}

/// Enforce kernel LMK minfree/adj on <700MB devices without shelling out (saves stock to $W/lmk.state).
fn lmk_kernel_tune(cfg: &Config, is_lowmem: bool) -> u8 {
    if !is_lowmem {
        return 0;
    }
    let mf = Path::new("/sys/module/lowmemorykiller/parameters/minfree");
    let ad = Path::new("/sys/module/lowmemorykiller/parameters/adj");
    if !mf.exists() {
        return 0;
    }
    let state_path = cfg.work_dir.join("lmk.state");
    if !state_path.exists() {
        if let Some(cur_mf) = read_trimmed(mf) {
            let cur_ad = read_trimmed(ad).unwrap_or_default();
            let body = if cur_ad.is_empty() {
                format!("{}\n", cur_mf)
            } else {
                format!("{}\n{}\n", cur_mf, cur_ad)
            };
            write_atomic(&state_path, &body);
        }
    }
    if read_trimmed(mf).as_deref() == Some(LMK_MINFREE_TARGET) {
        return 1;
    }
    if fs::write(mf, format!("{}\n", LMK_MINFREE_TARGET)).is_ok() {
        if ad.exists() {
            let _ = fs::write(ad, format!("{}\n", LMK_ADJ_TARGET));
        }
        return 1;
    }
    0
}

/// Pin a PID to oom_score_adj=-500 and add to memory/vdkeep cgroup (swappiness=0) with 0 shell forks.
fn protect_pid(pid: u32) -> bool {
    let oom_path = PathBuf::from(format!("/proc/{}/oom_score_adj", pid));
    let mut ok = false;
    if read_trimmed(&oom_path).as_deref() == Some("-500") {
        ok = true;
    } else if fs::write(&oom_path, "-500\n").is_ok() {
        ok = true;
    }
    let cg_dir = Path::new("/sys/fs/cgroup/memory/vdkeep");
    let cg_parent_swap = Path::new("/sys/fs/cgroup/memory/memory.swappiness");
    if cg_parent_swap.exists() && !cg_dir.exists() && fs::create_dir(cg_dir).is_ok() {
        let _ = fs::write(cg_dir.join("memory.swappiness"), "0\n");
        let _ = fs::write(cg_dir.join("memory.move_charge_at_immigrate"), "1\n");
    }
    let cg_procs = cg_dir.join("cgroup.procs");
    if cg_procs.exists() {
        let pid_s = pid.to_string();
        let already = fs::read_to_string(&cg_procs)
            .map(|c| c.lines().any(|l| l.trim() == pid_s))
            .unwrap_or(false);
        if !already {
            let _ = fs::write(&cg_procs, format!("{}\n", pid));
        }
    }
    ok
}

/// Pure-Rust /proc watchdog + LMK + vdkeep + idle monitor tick (0 shell forks).
fn watchdog_tick(cfg: &Config, st: &mut WatchdogState) {
    let now = unix_secs();
    let container_alive = read_trimmed(&cfg.work_dir.join("pid"))
        .and_then(|s| s.parse::<u32>().ok())
        .map(|p| PathBuf::from(format!("/proc/{}", p)).exists())
        .unwrap_or(false);

    if cfg.work_dir.join("frozen").exists() || cfg.work_dir.join("idlefz").exists() {
        write_atomic(
            &cfg.work_dir.join("vdd.heartbeat"),
            &format!("ts={}\nalive={}\nfrozen=1\n", now, u8::from(container_alive)),
        );
        return;
    }

    let lmk_tuned = lmk_kernel_tune(cfg, st.is_lowmem);
    let seg_name = format!("{}:seg", cfg.single_app);

    let mut sys_srv_pid: Option<u32> = None;
    let mut app_pid: Option<u32> = None;
    let mut seg_pid: Option<u32> = None;

    if let Ok(entries) = fs::read_dir("/proc") {
        for entry in entries.flatten() {
            let fname = entry.file_name();
            let Some(name_str) = fname.to_str() else {
                continue;
            };
            let Ok(pid) = name_str.parse::<u32>() else {
                continue;
            };
            let Ok(bytes) = fs::read(entry.path().join("cmdline")) else {
                continue;
            };
            if bytes.is_empty() {
                continue;
            }
            let end = bytes.iter().position(|&b| b == 0).unwrap_or(bytes.len());
            let Ok(proc_name) = std::str::from_utf8(&bytes[..end]) else {
                continue;
            };
            if proc_name == "system_server" {
                sys_srv_pid = Some(pid);
            } else if proc_name == cfg.single_app {
                app_pid = Some(pid);
            } else if proc_name == seg_name {
                seg_pid = Some(pid);
            }
            if sys_srv_pid.is_some() && app_pid.is_some() && seg_pid.is_some() {
                break;
            }
        }
    }

    let mut oom_pinned = 0u8;
    if let Some(pid) = app_pid {
        if protect_pid(pid) {
            oom_pinned = 1;
        }
    }
    if let Some(pid) = seg_pid {
        let _ = protect_pid(pid);
    }

    let net_bytes = read_net_bytes();
    let net_delta = net_bytes.saturating_sub(st.prev_net_bytes);
    st.prev_net_bytes = net_bytes;

    let lasttouch = file_mtime_secs(&cfg.kfb_dir.join("lasttouch"));
    let touch_age_s = if lasttouch > 0 && now >= lasttouch {
        now - lasttouch
    } else {
        0
    };
    let idle_ready = if cfg.idle_freeze_sec > 0
        && touch_age_s >= cfg.idle_freeze_sec
        && net_delta < 4096
    {
        1u8
    } else {
        0u8
    };

    let status = format!(
        "ts={}\ncontainer_alive={}\nsystem_server={}\nsingle_app={}\nseg_app={}\noom_pinned={}\nlmk_tuned={}\nidle_net_bytes={}\nidle_net_delta={}\nidle_touch_age_s={}\nidle_ready={}\n",
        now,
        u8::from(container_alive),
        sys_srv_pid.map(|p| p.to_string()).unwrap_or_else(|| "0".into()),
        app_pid.map(|p| p.to_string()).unwrap_or_else(|| "0".into()),
        seg_pid.map(|p| p.to_string()).unwrap_or_else(|| "0".into()),
        oom_pinned,
        lmk_tuned,
        net_bytes,
        net_delta,
        touch_age_s,
        idle_ready,
    );
    write_atomic(&cfg.work_dir.join("vdd.status"), &status);
    write_atomic(
        &cfg.work_dir.join("vdd.heartbeat"),
        &format!("ts={}\nalive={}\nfrozen=0\n", now, u8::from(container_alive)),
    );
}

fn main() {
    let cfg = match Config::from_args() {
        Ok(c) => Arc::new(c),
        Err(msg) => {
            eprintln!("{}", msg);
            std::process::exit(if msg.starts_with("Usage:") { 0 } else { 2 });
        }
    };

    let running = Arc::new(AtomicBool::new(true));
    let panel_child = Arc::new(Mutex::new(None::<Child>));
    let statusbar_child = Arc::new(Mutex::new(None::<Child>));

    let wd_cfg = Arc::clone(&cfg);
    let wd_run = Arc::clone(&running);
    let wd_panel = Arc::clone(&panel_child);
    let wd_sb = Arc::clone(&statusbar_child);
    let _wd_handle = thread::spawn(move || {
        let mut st = WatchdogState {
            is_lowmem: {
                let mt = read_memtotal_kb();
                mt > 0 && mt < 700_000
            },
            prev_net_bytes: read_net_bytes(),
        };
        while wd_run.load(Ordering::Relaxed) {
            reap_child(&wd_panel);
            reap_child(&wd_sb);
            watchdog_tick(&wd_cfg, &mut st);
            thread::sleep(Duration::from_secs(wd_cfg.watchdog_sec));
        }
    });

    loop {
        if !running.load(Ordering::Relaxed) {
            break;
        }
        let file = match OpenOptions::new().read(true).write(true).open(&cfg.cmd_fifo) {
            Ok(f) => f,
            Err(_) => {
                thread::sleep(Duration::from_millis(500));
                continue;
            }
        };
        let mut reader = BufReader::new(file);
        let mut line = String::new();
        loop {
            line.clear();
            match reader.read_line(&mut line) {
                Ok(0) => break,
                Ok(_) => handle_cmd(&cfg, &panel_child, &statusbar_child, &line),
                Err(_) => break,
            }
        }
    }
}
