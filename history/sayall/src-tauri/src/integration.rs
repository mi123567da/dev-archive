//! Native WMI and DDC/CI brightness worker. Independent of the theme worker.
use sayall_windows::desktop_tools::{self, BrightnessRange, MonitorBrightness};
use serde::{Deserialize, Serialize};
use std::{
    collections::HashMap,
    path::{Path, PathBuf},
    sync::{mpsc, Arc, Mutex, OnceLock},
    thread,
    time::Duration,
};

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct DesktopSettings {
    pub linked: bool,
    pub follow_windows: bool,
    pub ranges: HashMap<String, BrightnessRange>,
}
impl Default for DesktopSettings {
    fn default() -> Self {
        Self {
            linked: true,
            follow_windows: true,
            ranges: HashMap::new(),
        }
    }
}
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DesktopSnapshot {
    settings: DesktopSettings,
    monitors: Vec<MonitorBrightness>,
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
    error: Arc<Mutex<Option<String>>>,
    hotkeys: Arc<std::sync::atomic::AtomicBool>,
}
static RUNTIME: OnceLock<Runtime> = OnceLock::new();
fn runtime() -> Result<&'static Runtime, String> {
    RUNTIME
        .get()
        .ok_or_else(|| "桌面功能正在启动，请稍后重试".into())
}
pub(crate) fn save_file(path: &Path, bytes: &[u8]) -> Result<(), String> {
    let parent = path.parent().ok_or("设置目录无效")?;
    std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    let temp = path.with_extension("pending");
    use std::io::Write;
    let mut file = std::fs::File::create(&temp).map_err(|e| e.to_string())?;
    file.write_all(bytes)
        .and_then(|_| file.sync_all())
        .map_err(|e| e.to_string())?;
    drop(file);
    std::fs::rename(&temp, path).map_err(|e| e.to_string())
}
fn range(config: &DesktopSettings, id: &str) -> BrightnessRange {
    config.ranges.get(id).copied().unwrap_or_default()
}
fn hotkey_target(
    screens: &[MonitorBrightness],
    config: &DesktopSettings,
    delta: i32,
) -> Option<(u32, Option<String>)> {
    let m = screens
        .iter()
        .find(|m| m.internal)
        .or_else(|| screens.iter().find(|m| m.primary))
        .or_else(|| screens.first())?;
    let level = (range(config, &m.id).logical(m.brightness) as i32 + delta).clamp(0, 100) as u32;
    Some((level, (!config.linked).then(|| m.id.clone())))
}
fn confirmed(expected: &[(String, u32)], screens: &[MonitorBrightness]) -> bool {
    expected.iter().all(|(id, value)| {
        screens
            .iter()
            .any(|m| m.id == *id && m.brightness.abs_diff(*value) <= 2)
    })
}
fn apply_brightness(
    native: &desktop_tools::NativeBrightness,
    config: &DesktopSettings,
    level: u32,
    target: Option<&str>,
    external_only: bool,
) -> Result<Vec<MonitorBrightness>, String> {
    let monitors = native.list()?;
    if !config.linked && target.is_none() && !external_only {
        return Err("双屏联动已关闭，请单独选择屏幕".into());
    }
    let mut expected = Vec::new();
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
        expected.push((m.id.clone(), value));
    }
    let matched = expected.len();
    if matched == 0 {
        if external_only {
            return Ok(monitors);
        }
        return Err("未找到可调节的屏幕，请刷新显示器".into());
    }
    for attempt in 0..3 {
        if attempt != 0 {
            thread::sleep(Duration::from_millis(100))
        }
        let actual = native.list()?;
        if confirmed(&expected, &actual) {
            sayall_windows::gatt_note(format!("desktop_tools feature=brightness action=set result=passed logical={level} count={matched} external_only={external_only}"));
            return Ok(actual);
        }
    }
    Err("显示器回读与目标亮度不一致，请检查实际亮度和 DDC/CI 支持".into())
}
pub fn verify_config(dir: &Path) -> Result<(), String> {
    let path = dir.join("desktop-tools.json");
    if !path.exists() {
        return Ok(());
    }
    let data = std::fs::read(path).map_err(|_| "读取失败")?;
    let settings: DesktopSettings = serde_json::from_slice(&data).map_err(|_| "设置无效")?;
    validate_settings(&settings)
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
                        if !internal_id.is_empty() && c.follow_windows && c.linked {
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
                    match native.list() {
                        Ok(screens) => {
                            if let Some((level, target)) = hotkey_target(&screens, &c, delta) {
                                match apply_brightness(&native, &c, level, target.as_deref(), false)
                                {
                                    Ok(actual) => {
                                        if let Some(m) = actual.iter().find(|m| m.internal) {
                                            last_internal = m.brightness;
                                        }
                                    }
                                    Err(e) => *err.lock().unwrap() = Some(e),
                                }
                            }
                        }
                        Err(e) => *err.lock().unwrap() = Some(e),
                    }
                }
            }
            desktop_tools::unregister_hotkeys();
            sayall_windows::gatt_note(
                "desktop_tools feature=brightness action=shutdown result=passed".into(),
            );
        })
        .map_err(|e| e.to_string())?;
    RUNTIME
        .set(Runtime {
            config_path: path,
            config,
            tx,
            worker: Mutex::new(Some(worker)),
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
        let last_error = r.error.lock().unwrap().take();
        Ok(DesktopSnapshot {
            settings,
            monitors,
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
    save_file(
        &r.config_path,
        &serde_json::to_vec_pretty(&settings).map_err(|e| e.to_string())?,
    )?;
    *current = settings;
    Ok(())
}
#[tauri::command]
pub fn media_control(action: String) -> Result<(), String> {
    sayall_windows::desktop_tools::media(&action)
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn rejects_invalid_calibration() {
        let mut c = DesktopSettings::default();
        c.ranges
            .insert("screen".into(), BrightnessRange { min: 80, max: 20 });
        assert!(validate_settings(&c).is_err());
    }
    #[test]
    fn independent_hotkey_changes_only_the_selected_display() {
        let screens = vec![
            screen("internal", true, false, 50),
            screen("primary", false, true, 75),
        ];
        let mut cfg = DesktopSettings::default();
        assert_eq!(hotkey_target(&screens, &cfg, 5), Some((55, None)));
        cfg.linked = false;
        assert_eq!(
            hotkey_target(&screens, &cfg, -5),
            Some((45, Some("internal".into())))
        );
        assert_eq!(
            hotkey_target(&screens[1..], &cfg, 5),
            Some((80, Some("primary".into())))
        );
        assert_eq!(hotkey_target(&[], &cfg, 5), None);
    }
    fn screen(id: &str, internal: bool, primary: bool, brightness: u32) -> MonitorBrightness {
        MonitorBrightness {
            id: id.to_owned(),
            name: "test".into(),
            internal,
            primary,
            brightness,
        }
    }
    #[test]
    fn readback_checks_only_affected_displays() {
        let expected = vec![("a".to_owned(), 60)];
        assert!(confirmed(&expected, &[screen("a", true, true, 61)]));
        assert!(!confirmed(&expected, &[screen("a", true, true, 30)]));
        assert!(!confirmed(&expected, &[screen("b", true, true, 60)]));
    }
}
