//! Unified desktop lifecycle. Theme scheduling reuses the installed Auto Dark Mode core.
use sayall_windows::desktop_tools::{self, BrightnessRange, MonitorBrightness};
use serde::{Deserialize, Serialize};
#[cfg(windows)]
use std::os::windows::process::CommandExt;
use std::{
    collections::HashMap,
    path::{Path, PathBuf},
    process::{Child, Command},
    sync::{mpsc, Arc, Mutex, OnceLock},
    thread,
    time::{Duration, Instant},
};

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct DesktopSettings {
    pub linked: bool,
    pub follow_windows: bool,
    pub theme_core_enabled: bool,
    pub ranges: HashMap<String, BrightnessRange>,
}
impl Default for DesktopSettings {
    fn default() -> Self {
        Self {
            linked: true,
            follow_windows: true,
            theme_core_enabled: false,
            ranges: HashMap::new(),
        }
    }
}
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ThemeSnapshot {
    dark: bool,
    wallpaper: String,
    light_wallpaper: String,
    dark_wallpaper: String,
    light_time: String,
    dark_time: String,
    light_hotkey: String,
    dark_hotkey: String,
    scheduled: bool,
    core_running: bool,
}
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DesktopSnapshot {
    settings: DesktopSettings,
    monitors: Vec<MonitorBrightness>,
    theme: ThemeSnapshot,
    hotkeys_ready: bool,
    last_error: Option<String>,
}
type BrightnessReply = mpsc::Sender<Result<Vec<MonitorBrightness>, String>>;
enum BrightnessCommand {
    Read(BrightnessReply),
    Set(u32, Option<String>, BrightnessReply),
    Stop,
}
struct Runtime {
    config_path: PathBuf,
    config: Arc<Mutex<DesktopSettings>>,
    tx: mpsc::Sender<BrightnessCommand>,
    worker: Mutex<Option<thread::JoinHandle<()>>>,
    core: Mutex<Option<(Child, desktop_tools::OwnedProcessJob)>>,
    error: Arc<Mutex<Option<String>>>,
    hotkeys: Arc<std::sync::atomic::AtomicBool>,
}
static RUNTIME: OnceLock<Runtime> = OnceLock::new();
fn runtime() -> Result<&'static Runtime, String> {
    RUNTIME
        .get()
        .ok_or_else(|| "桌面功能正在启动，请稍后重试".into())
}
fn adm_dir() -> PathBuf {
    PathBuf::from(std::env::var_os("LOCALAPPDATA").unwrap_or_default())
        .join("Programs/AutoDarkMode/adm-app")
}
fn adm_config() -> PathBuf {
    PathBuf::from(std::env::var_os("APPDATA").unwrap_or_default()).join("AutoDarkMode/config.yaml")
}
fn yaml_value(text: &str, path: &[&str]) -> String {
    let mut stack: Vec<(usize, String)> = vec![];
    for line in text.lines() {
        let indent = line.len() - line.trim_start().len();
        let Some((name, value)) = line.trim().split_once(':') else {
            continue;
        };
        while stack.last().is_some_and(|(i, _)| *i >= indent) {
            stack.pop();
        }
        let keys: Vec<&str> = stack
            .iter()
            .map(|(_, s)| s.as_str())
            .chain(std::iter::once(name))
            .collect();
        if keys == path {
            return value.trim().trim_matches('\'').trim_matches('"').to_owned();
        }
        if value.trim().is_empty() {
            stack.push((indent, name.to_owned()));
        }
    }
    String::new()
}
fn yaml_replace(text: &str, path: &[&str], value: &str) -> Result<String, String> {
    let mut stack: Vec<(usize, String)> = vec![];
    let mut found = false;
    let mut lines = vec![];
    for line in text.lines() {
        let indent = line.len() - line.trim_start().len();
        if let Some((name, old)) = line.trim().split_once(':') {
            while stack.last().is_some_and(|(i, _)| *i >= indent) {
                stack.pop();
            }
            let keys: Vec<&str> = stack
                .iter()
                .map(|(_, s)| s.as_str())
                .chain(std::iter::once(name))
                .collect();
            if keys == path {
                lines.push(format!("{}{}: {}", " ".repeat(indent), name, value));
                found = true;
                continue;
            }
            if old.trim().is_empty() {
                stack.push((indent, name.to_owned()));
            }
        }
        lines.push(line.to_owned());
    }
    if !found {
        return Err(format!("原主题设置缺少 {}", path.join("/")));
    }
    Ok(lines.join("\n") + "\n")
}
fn save_file(path: &Path, bytes: &[u8]) -> Result<(), String> {
    let parent = path.parent().ok_or("设置目录无效")?;
    std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    let temp = path.with_extension("pending");
    std::fs::write(&temp, bytes).map_err(|e| e.to_string())?;
    std::fs::rename(&temp, path).map_err(|e| e.to_string())
}
fn shell(command: &str) -> Result<(), String> {
    if ![
        "--force-light",
        "--force-dark",
        "--no-force",
        "--exit",
        "--alive",
    ]
    .contains(&command)
    {
        return Err("不支持的主题操作".into());
    }
    let mut cmd = Command::new(adm_dir().join("AutoDarkModeShell.exe"));
    cmd.arg(command).arg("3");
    #[cfg(windows)]
    cmd.creation_flags(0x08000000);
    cmd.stdout(std::process::Stdio::piped())
        .stderr(std::process::Stdio::piped());
    let mut child = cmd.spawn().map_err(|e| e.to_string())?;
    let until = Instant::now() + Duration::from_secs(6);
    while matches!(child.try_wait(), Ok(None)) {
        if Instant::now() >= until {
            let _ = child.kill();
            let _ = child.wait();
            return Err("主题操作响应超时".into());
        }
        thread::sleep(Duration::from_millis(40));
    }
    let output = child.wait_with_output().map_err(|e| e.to_string())?;
    let text = String::from_utf8_lossy(&output.stdout);
    if !output.status.success() || text.contains("Timeout") || text.contains("StatusCode: Err") {
        return Err("主题组件未响应，请重新打开应用".into());
    }
    Ok(())
}
fn start_core() -> Result<(Child, desktop_tools::OwnedProcessJob), String> {
    let path = adm_config();
    let mut text =
        std::fs::read_to_string(&path).map_err(|_| "找不到原主题设置，请先恢复备份".to_owned())?;
    text = yaml_replace(&text, &["Tunable", "ShowTrayIcon"], "false")?;
    text = yaml_replace(&text, &["Autostart", "Validate"], "false")?;
    save_file(&path, text.as_bytes())?;
    let mut cmd = Command::new(adm_dir().join("AutoDarkModeSvc.exe"));
    cmd.current_dir(adm_dir());
    #[cfg(windows)]
    cmd.creation_flags(0x08000000);
    let child = cmd.spawn().map_err(|e| e.to_string())?;
    sayall_windows::gatt_note(format!(
        "desktop_tools feature=theme_core action=start result=passed pid={}",
        child.id()
    ));
    use std::os::windows::io::AsRawHandle;
    let job = match desktop_tools::OwnedProcessJob::attach(child.as_raw_handle() as isize) {
        Ok(j) => j,
        Err(e) => {
            let mut child = child;
            let _ = child.kill();
            let _ = child.wait();
            return Err(e);
        }
    };
    Ok((child, job))
}
fn theme_snapshot() -> ThemeSnapshot {
    let text = std::fs::read_to_string(adm_config()).unwrap_or_default();
    let (dark, wallpaper) = desktop_tools::theme_snapshot();
    let time = |key: &str| {
        let v = yaml_value(&text, &[key]);
        v.split('T').nth(1).unwrap_or("").chars().take(5).collect()
    };
    let core_running = RUNTIME.get().is_some_and(|r| {
        r.core.lock().ok().is_some_and(|mut child| {
            child
                .as_mut()
                .is_some_and(|p| matches!(p.0.try_wait(), Ok(None)))
        })
    });
    ThemeSnapshot {
        dark,
        wallpaper,
        light_wallpaper: yaml_value(
            &text,
            &["WallpaperSwitch", "Component", "GlobalWallpaper", "Light"],
        ),
        dark_wallpaper: yaml_value(
            &text,
            &["WallpaperSwitch", "Component", "GlobalWallpaper", "Dark"],
        ),
        light_time: time("Sunrise"),
        dark_time: time("Sunset"),
        light_hotkey: yaml_value(&text, &["Hotkeys", "ForceLight"]),
        dark_hotkey: yaml_value(&text, &["Hotkeys", "ForceDark"]),
        scheduled: yaml_value(&text, &["AutoThemeSwitchingEnabled"]) == "true",
        core_running,
    }
}
fn range(config: &DesktopSettings, id: &str) -> BrightnessRange {
    config.ranges.get(id).copied().unwrap_or_default()
}
fn apply_brightness(
    native: &desktop_tools::NativeBrightness,
    config: &DesktopSettings,
    level: u32,
    target: Option<&str>,
    external_only: bool,
) -> Result<Vec<MonitorBrightness>, String> {
    let monitors = native.list()?;
    let mut matched = 0;
    for m in &monitors {
        if external_only && m.internal {
            continue;
        }
        if let Some(id) = target {
            if m.id != id {
                continue;
            }
        }
        let value = range(config, &m.id).raw(level);
        if m.internal {
            native.set_internal(value)?
        } else {
            desktop_tools::external(Some((m.id.clone(), value)))?;
        }
        matched += 1;
    }
    if matched == 0 {
        return Err("未找到可调节的屏幕，请刷新显示器".into());
    }
    sayall_windows::gatt_note(format!("desktop_tools feature=brightness action=set result=passed logical={level} count={matched} external_only={external_only}"));
    native.list()
}
pub fn initialize(config_dir: &Path) -> Result<(), String> {
    if RUNTIME.get().is_some() {
        return Ok(());
    }
    let path = config_dir.join("desktop-tools.json");
    let config = if path.is_file() {
        serde_json::from_slice(&std::fs::read(&path).map_err(|e| e.to_string())?)
            .map_err(|e| format!("桌面设置无法读取：{e}"))?
    } else {
        DesktopSettings::default()
    };
    validate_settings(&config)?;
    let config = Arc::new(Mutex::new(config));
    let error = Arc::new(Mutex::new(None));
    let hotkeys = Arc::new(std::sync::atomic::AtomicBool::new(false));
    let (tx, rx) = mpsc::channel();
    let (conf, err, keys) = (config.clone(), error.clone(), hotkeys.clone());
    let worker = thread::Builder::new()
        .name("sayall-brightness".into())
        .spawn(move || {
            let native = match desktop_tools::NativeBrightness::new() {
                Ok(v) => v,
                Err(e) => {
                    *err.lock().unwrap() = Some(e);
                    return;
                }
            };
            let (mut last_internal, internal_id) = native
                .internal()
                .ok()
                .flatten()
                .map(|m| (m.brightness, m.id))
                .unwrap_or((0, String::new()));
            let (event_tx, event_rx) = mpsc::channel();
            let _notifications = match desktop_tools::BrightnessNotifications::register(event_tx) {
                Ok(n) => Some(n),
                Err(e) => {
                    *err.lock().unwrap() = Some(e);
                    None
                }
            };
            match desktop_tools::register_brightness_hotkeys() {
                Ok(()) => keys.store(true, std::sync::atomic::Ordering::Relaxed),
                Err(e) => *err.lock().unwrap() = Some(format!("亮度快捷键未能启用：{e}")),
            };
            loop {
                match rx.recv_timeout(Duration::from_millis(80)) {
                    Ok(BrightnessCommand::Stop) | Err(mpsc::RecvTimeoutError::Disconnected) => {
                        break
                    }
                    Ok(BrightnessCommand::Read(reply)) => {
                        let _ = reply.send(native.list());
                    }
                    Ok(BrightnessCommand::Set(value, target, reply)) => {
                        let c = conf.lock().unwrap().clone();
                        let result = apply_brightness(&native, &c, value, target.as_deref(), false);
                        if let Ok(Some(m)) = native.internal() {
                            last_internal = m.brightness;
                        }
                        if let Err(e) = &result {
                            *err.lock().unwrap() = Some(e.clone())
                        }
                        let _ = reply.send(result);
                    }
                    Err(mpsc::RecvTimeoutError::Timeout) => {}
                }
                if let Some(value) = event_rx.try_iter().last() {
                    if value != last_internal {
                        last_internal = value;
                        let c = conf.lock().unwrap().clone();
                        if c.follow_windows && c.linked {
                            let limits = range(&c, &internal_id);
                            let capped = value.clamp(limits.min, limits.max);
                            if capped != value {
                                if let Err(e) = native.set_internal(capped) {
                                    *err.lock().unwrap() = Some(e);
                                    continue;
                                }
                                last_internal = capped;
                            }
                            let level = limits.logical(capped);
                            if let Err(e) = apply_brightness(&native, &c, level, None, true) {
                                *err.lock().unwrap() = Some(e)
                            }
                        }
                    }
                }
                if let Some(delta) = desktop_tools::take_hotkey() {
                    let c = conf.lock().unwrap().clone();
                    if let Ok(Some(m)) = native.internal() {
                        let value = (range(&c, &m.id).logical(m.brightness) as i32 + delta)
                            .clamp(0, 100) as u32;
                        if let Err(e) = apply_brightness(&native, &c, value, None, false) {
                            *err.lock().unwrap() = Some(e)
                        }
                        if let Ok(Some(m)) = native.internal() {
                            last_internal = m.brightness;
                        }
                    }
                }
            }
            desktop_tools::unregister_hotkeys();
            sayall_windows::gatt_note(
                "desktop_tools feature=brightness action=shutdown result=passed".into(),
            );
        })
        .map_err(|e| e.to_string())?;
    let core = if config.lock().unwrap().theme_core_enabled {
        match start_core() {
            Ok(p) => Some(p),
            Err(e) => {
                *error.lock().unwrap() = Some(e);
                None
            }
        }
    } else {
        None
    };
    RUNTIME
        .set(Runtime {
            config_path: path,
            config,
            tx,
            worker: Mutex::new(Some(worker)),
            core: Mutex::new(core),
            error,
            hotkeys,
        })
        .map_err(|_| "桌面模块已启动".to_owned())?;
    Ok(())
}
fn validate_settings(c: &DesktopSettings) -> Result<(), String> {
    if c.ranges.values().any(|r| !r.valid()) {
        Err("亮度范围须满足 0 ≤ 最低值 < 最高值 ≤ 100".into())
    } else {
        Ok(())
    }
}
fn brightness_request(
    value: Option<u32>,
    target: Option<String>,
) -> Result<Vec<MonitorBrightness>, String> {
    let r = runtime()?;
    let (tx, rx) = mpsc::channel();
    r.tx.send(match value {
        Some(v) => BrightnessCommand::Set(v.min(100), target, tx),
        None => BrightnessCommand::Read(tx),
    })
    .map_err(|_| "亮度模块没有启动".to_owned())?;
    rx.recv_timeout(Duration::from_secs(8))
        .map_err(|_| "屏幕响应超时，请稍后重试".to_owned())?
}
pub fn shutdown() {
    if let Some(r) = RUNTIME.get() {
        let _ = r.tx.send(BrightnessCommand::Stop);
        if let Some(worker) = r.worker.lock().unwrap().take() {
            let _ = worker.join();
        }
        if let Some((mut child, _job)) = r.core.lock().unwrap().take() {
            let _ = shell("--exit");
            let until = Instant::now() + Duration::from_secs(3);
            while matches!(child.try_wait(), Ok(None)) && Instant::now() < until {
                thread::sleep(Duration::from_millis(100));
            }
            if matches!(child.try_wait(), Ok(None)) {
                let _ = child.kill();
            }
            let _ = child.wait();
            sayall_windows::gatt_note(
                "desktop_tools feature=theme_core action=shutdown result=passed".into(),
            );
        }
    }
}
#[tauri::command]
pub async fn get_desktop_snapshot() -> Result<DesktopSnapshot, String> {
    tauri::async_runtime::spawn_blocking(|| {
        let r = runtime()?;
        // Release the settings lock before waiting for the brightness worker:
        // native brightness callbacks also acquire it.
        let settings = r.config.lock().unwrap().clone();
        let monitors = brightness_request(None, None)?;
        let theme = theme_snapshot();
        let last_error = r.error.lock().unwrap().clone();
        Ok(DesktopSnapshot {
            settings,
            monitors,
            theme,
            hotkeys_ready: r.hotkeys.load(std::sync::atomic::Ordering::Relaxed),
            last_error,
        })
    })
    .await
    .map_err(|e| e.to_string())?
}

#[tauri::command]
pub async fn get_brightness() -> Result<Vec<MonitorBrightness>, String> {
    tauri::async_runtime::spawn_blocking(|| brightness_request(None, None))
        .await
        .map_err(|e| e.to_string())?
}
#[tauri::command]
pub async fn set_linked_brightness(
    value: u32,
    target: Option<String>,
) -> Result<Vec<MonitorBrightness>, String> {
    tauri::async_runtime::spawn_blocking(move || brightness_request(Some(value), target))
        .await
        .map_err(|e| e.to_string())?
}
#[tauri::command]
pub fn save_desktop_settings(settings: DesktopSettings) -> Result<(), String> {
    validate_settings(&settings)?;
    let r = runtime()?;
    let mut current = r.config.lock().map_err(|e| e.to_string())?;
    if settings.theme_core_enabled != current.theme_core_enabled {
        return Err("主题模块启用状态需要在重新启动应用后配置".into());
    }
    save_file(
        &r.config_path,
        &serde_json::to_vec_pretty(&settings).map_err(|e| e.to_string())?,
    )?;
    *current = settings;
    Ok(())
}
#[tauri::command]
pub async fn set_dark_mode(dark: bool) -> Result<ThemeSnapshot, String> {
    tauri::async_runtime::spawn_blocking(move || {
        shell(if dark {
            "--force-dark"
        } else {
            "--force-light"
        })?;
        let deadline = Instant::now() + Duration::from_secs(4);
        loop {
            let s = theme_snapshot();
            if s.dark == dark {
                return Ok(s);
            }
            if Instant::now() > deadline {
                return Err("主题切换未能确认，请稍后重试".into());
            }
            thread::sleep(Duration::from_millis(100));
        }
    })
    .await
    .map_err(|e| e.to_string())?
}
#[tauri::command]
pub async fn resume_theme_schedule() -> Result<(), String> {
    tauri::async_runtime::spawn_blocking(|| shell("--no-force"))
        .await
        .map_err(|e| e.to_string())?
}
#[tauri::command]
pub fn save_theme_schedule(light: String, dark: String, enabled: bool) -> Result<(), String> {
    fn valid(s: &str) -> bool {
        let p: Vec<_> = s.split(':').collect();
        p.len() == 2
            && p[0].parse::<u32>().is_ok_and(|n| n < 24)
            && p[1].parse::<u32>().is_ok_and(|n| n < 60)
    }
    if !valid(&light) || !valid(&dark) || light == dark {
        return Err("请填写两个不同的有效切换时间".into());
    }
    let path = adm_config();
    let text = std::fs::read_to_string(&path).map_err(|e| e.to_string())?;
    let text = yaml_replace(
        &text,
        &["Sunrise"],
        &format!("2026-01-01T{light}:00.0000000"),
    )?;
    let text = yaml_replace(&text, &["Sunset"], &format!("2026-01-01T{dark}:00.0000000"))?;
    let text = yaml_replace(
        &text,
        &["AutoThemeSwitchingEnabled"],
        if enabled { "true" } else { "false" },
    )?;
    save_file(&path, text.as_bytes())
}
#[tauri::command]
pub fn set_wallpaper_paths(light: String, dark: String) -> Result<(), String> {
    if !Path::new(&light).is_file() || !Path::new(&dark).is_file() {
        return Err("请选择已存在的两张壁纸".into());
    }
    let path = adm_config();
    let text = std::fs::read_to_string(&path).map_err(|e| e.to_string())?;
    let text = yaml_replace(
        &text,
        &["WallpaperSwitch", "Component", "GlobalWallpaper", "Light"],
        &light,
    )?;
    let text = yaml_replace(
        &text,
        &["WallpaperSwitch", "Component", "GlobalWallpaper", "Dark"],
        &dark,
    )?;
    save_file(&path, text.as_bytes())
}
#[tauri::command]
pub fn media_control(action: String) -> Result<(), String> {
    sayall_windows::desktop_tools::media(&action)
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn preserves_unrelated_yaml_and_hotkeys() {
        let yaml="Autostart:\n  Validate: true\nTunable:\n  ShowTrayIcon: true\nHotkeys:\n  ForceLight: Alt + Q\n";
        let result = yaml_replace(yaml, &["Tunable", "ShowTrayIcon"], "false").unwrap();
        assert_eq!(yaml_value(&result, &["Autostart", "Validate"]), "true");
        assert_eq!(yaml_value(&result, &["Hotkeys", "ForceLight"]), "Alt + Q");
        assert_eq!(yaml_value(&result, &["Tunable", "ShowTrayIcon"]), "false");
    }
    #[test]
    fn rejects_invalid_calibration() {
        let mut c = DesktopSettings::default();
        c.ranges
            .insert("screen".into(), BrightnessRange { min: 80, max: 20 });
        assert!(validate_settings(&c).is_err());
    }
    #[test]
    fn missing_yaml_key_is_error() {
        assert!(yaml_replace("a: b\n", &["x"], "false").is_err());
    }
}
