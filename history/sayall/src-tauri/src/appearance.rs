//! Native theme transactions on one worker. A durable restore point precedes
//! every write, including a scheduled one. The UI cannot overwrite it.
use crate::integration::save_file;
use sayall_windows::appearance::{self as native, Desktop, Shortcut, ThemeKeys};
use serde::{Deserialize, Serialize};
use std::{
    path::{Path, PathBuf},
    sync::{mpsc, Mutex, OnceLock},
    thread,
    time::{Duration, Instant},
};

#[derive(Clone, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
struct Preferences {
    light_time: String,
    dark_time: String,
    light_wallpaper: String,
    dark_wallpaper: String,
    scheduled: bool,
    paused: bool,
    shortcuts: bool,
}
impl Default for Preferences {
    fn default() -> Self {
        Self {
            light_time: "07:00".into(),
            dark_time: "19:00".into(),
            light_wallpaper: String::new(),
            dark_wallpaper: String::new(),
            scheduled: false,
            paused: false,
            shortcuts: false,
        }
    }
}
#[derive(Clone, Serialize, Deserialize)]
struct Restore {
    desktop: Desktop,
    paused: bool,
}
#[derive(Clone, Default, Serialize, Deserialize)]
struct State {
    preferences: Preferences,
    restore: Option<Restore>,
}
#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Snapshot {
    #[serde(flatten)]
    preferences: Preferences,
    dark: Option<bool>,
    mixed: bool,
    can_restore: bool,
    available: [bool; 2],
    last_error: Option<String>,
}
fn parse_time(t: &str) -> Result<u16, String> {
    let err = "请使用 24 小时制的时和分";
    if t.len() != 5
        || !t.is_ascii()
        || &t[2..3] != ":"
        || !t
            .bytes()
            .enumerate()
            .all(|(i, b)| i == 2 || b.is_ascii_digit())
    {
        return Err(err.into());
    }
    let hour: u16 = t[..2].parse().map_err(|_| err)?;
    let minute: u16 = t[3..].parse().map_err(|_| err)?;
    if hour >= 24 || minute >= 60 {
        return Err(err.into());
    }
    Ok(hour * 60 + minute)
}
fn night(pref: &Preferences, now: u16) -> Result<bool, String> {
    let day = parse_time(&pref.light_time)?;
    let dark = parse_time(&pref.dark_time)?;
    if day == dark {
        return Err("深浅切换时间不能相同".into());
    }
    Ok(if day < dark {
        now < day || now >= dark
    } else {
        now >= dark && now < day
    })
}
fn check_image(value: &str, custom: bool) -> Result<(), String> {
    if value.is_empty() {
        return Ok(());
    }
    let path = Path::new(value);
    if !path.is_absolute()
        || value.starts_with('\\')
        || value.starts_with('/')
        || value.contains('\0')
        || !path.is_file()
    {
        return Err("找不到本地壁纸文件，已保留现有桌面和恢复点".into());
    }
    if custom {
        let ext = path
            .extension()
            .and_then(|s| s.to_str())
            .unwrap_or_default()
            .to_ascii_lowercase();
        if !matches!(ext.as_str(), "bmp" | "png" | "jpg" | "jpeg") {
            return Err("请选择 BMP、PNG 或 JPEG 静态壁纸".into());
        }
    }
    Ok(())
}
fn check_desktop(d: &Desktop) -> Result<(), String> {
    if d.images.is_empty() {
        return Err("没有可用的屏幕".into());
    }
    let blanks = d.images.values().filter(|s| s.is_empty()).count();
    if blanks > 0 && blanks != d.images.len() {
        return Err("不同屏幕混用纯色与图片，无法完整还原".into());
    }
    for path in d.images.values() {
        check_image(path, false)?
    }
    Ok(())
}
fn themed(base: &Desktop, dark: bool, image: &str) -> Desktop {
    let mut d = base.clone();
    d.apps_light = Some(!dark);
    d.system_light = Some(!dark);
    if !image.is_empty() {
        for path in d.images.values_mut() {
            *path = image.to_owned()
        }
    }
    d
}
trait Host {
    fn read(&self) -> Result<Desktop, String>;
    fn apply(&self, target: &Desktop) -> Result<(), String>;
}
struct WindowsHost;
impl Host for WindowsHost {
    fn read(&self) -> Result<Desktop, String> {
        native::read()
    }
    fn apply(&self, target: &Desktop) -> Result<(), String> {
        native::apply(target)
    }
}
struct Engine<H> {
    host: H,
    path: PathBuf,
    state: State,
}
impl<H: Host> Engine<H> {
    fn open(host: H, dir: &Path) -> Result<Self, String> {
        let path = dir.join("appearance-v1.json");
        let state: State = match std::fs::read(&path) {
            Ok(data) => {
                serde_json::from_slice(&data).map_err(|_| "外观配置损坏，已保留文件并暂停切换")?
            }
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => State::default(),
            Err(_) => return Err("无法读取外观配置".into()),
        };
        night(&state.preferences, 0)?;
        Ok(Self { host, path, state })
    }
    fn save(&mut self, state: State) -> Result<(), String> {
        let data = serde_json::to_vec_pretty(&state).map_err(|_| "无法编码外观设置")?;
        save_file(&self.path, &data).map_err(|_| "无法保存外观配置，请检查可用空间")?;
        self.state = state;
        Ok(())
    }
    fn check(&self, target: &Desktop) -> Result<(), String> {
        self.host.apply(target)?;
        for attempt in 0..5 {
            if attempt > 0 {
                thread::sleep(Duration::from_millis(80))
            }
            if self.host.read().is_ok_and(|actual| actual == *target) {
                return Ok(());
            }
        }
        Err("Windows 回读的主题或壁纸与目标不符".into())
    }
    fn restore(&mut self) -> Result<(), String> {
        let Some(restore) = self.state.restore.clone() else {
            return Err("暂无可用的恢复点".into());
        };
        check_desktop(&restore.desktop)?;
        self.check(&restore.desktop)?;
        let mut state = self.state.clone();
        state.preferences.paused = restore.paused;
        state.restore = None;
        self.save(state)
    }
    // The hotkeys, buttons, tray and schedule all use the same two images.
    fn change(&mut self, dark: bool, manual: bool) -> Result<(), String> {
        if self.state.restore.is_some() {
            return Err("请先恢复原桌面，避免覆盖已有恢复点".into());
        }
        let original = self.host.read()?;
        check_desktop(&original)?;
        let p = &self.state.preferences;
        let image = if dark {
            &p.dark_wallpaper
        } else {
            &p.light_wallpaper
        };
        check_image(image, true)?;
        let target = themed(&original, dark, image);
        let paused = manual && p.scheduled;
        if target == original {
            if p.paused != paused {
                self.prefs(|p| p.paused = paused)?;
            }
            return Ok(());
        }
        let mut pending = self.state.clone();
        pending.restore = Some(Restore {
            desktop: original,
            paused: p.paused,
        });
        pending.preferences.paused = paused;
        self.save(pending)?;
        if let Err(e) = self.check(&target) {
            return Err(if self.restore().is_ok() {
                format!("{e}，原桌面已恢复")
            } else {
                format!("{e}，自动恢复未完成，请点击恢复原桌面")
            });
        }
        let mut state = self.state.clone();
        state.restore = None;
        self.save(state)
    }
    fn due(&self, now: u16) -> Option<bool> {
        let pref = &self.state.preferences;
        if !pref.scheduled || pref.paused || self.state.restore.is_some() {
            return None;
        }
        night(pref, now).ok()
    }
    fn prefs(&mut self, edit: impl FnOnce(&mut Preferences)) -> Result<(), String> {
        let mut state = self.state.clone();
        edit(&mut state.preferences);
        night(&state.preferences, 0)?;
        self.save(state)
    }
    fn execute(&mut self, action: Action, now: u16) -> Result<(), String> {
        match action {
            Action::Quick(dark) | Action::Manual(dark) => self.change(dark, true),
            Action::Restore => self.restore(),
            Action::Wallpaper(light, dark) => {
                check_image(&light, true)?;
                check_image(&dark, true)?;
                self.prefs(|p| {
                    p.light_wallpaper = light;
                    p.dark_wallpaper = dark
                })
            }
            Action::Schedule(light, dark, enabled) => {
                if self.state.restore.is_some() {
                    return Err("请先恢复原桌面".into());
                }
                self.prefs(|p| {
                    p.light_time = light;
                    p.dark_time = dark;
                    p.scheduled = enabled;
                    p.paused = false
                })?;
                if let Some(dark) = self.due(now) {
                    self.change(dark, false)?
                }
                Ok(())
            }
            Action::Resume => {
                if self.state.restore.is_some() {
                    return Err("请先恢复原桌面".into());
                }
                if !self.state.preferences.scheduled {
                    return Err("请先启用自动切换".into());
                }
                self.prefs(|p| p.paused = false)?;
                self.change(night(&self.state.preferences, now)?, false)
            }
            Action::Keys(on) => self.prefs(|p| p.shortcuts = on),
            Action::Read => Ok(()),
        }
    }
    fn snapshot(&self, keys: Option<&ThemeKeys>, error: Option<String>) -> Snapshot {
        let result = self.host.read();
        let last_error = error.or_else(|| result.as_ref().err().cloned());
        let d = result.ok();
        let dark = d.as_ref().map(|d| !d.apps_light.unwrap_or(true));
        let mixed = d
            .as_ref()
            .is_some_and(|d| d.apps_light.unwrap_or(true) != d.system_light.unwrap_or(true));
        Snapshot {
            preferences: self.state.preferences.clone(),
            dark,
            mixed,
            can_restore: self.state.restore.is_some(),
            available: keys.map(|k| k.available).unwrap_or_default(),
            last_error,
        }
    }
}

enum Action {
    Read,
    Quick(bool),
    Restore,
    Manual(bool),
    Wallpaper(String, String),
    Schedule(String, String, bool),
    Resume,
    Keys(bool),
}
enum Request {
    Run(Action, mpsc::Sender<Result<Snapshot, String>>),
    Stop,
}
struct Runtime {
    tx: mpsc::Sender<Request>,
    worker: Mutex<Option<thread::JoinHandle<()>>>,
}
static RUNTIME: OnceLock<Runtime> = OnceLock::new();
fn worker(mut engine: Engine<WindowsHost>, rx: mpsc::Receiver<Request>, app: tauri::AppHandle) {
    use tauri::Emitter;
    let mut keys = engine.state.preferences.shortcuts.then(ThemeKeys::register);
    if let Some(keys) = &keys {
        sayall_windows::gatt_note(format!(
            "desktop_tools feature=theme action=register day={} dark={}",
            keys.available[0], keys.available[1]
        ));
    }
    let mut last_event: Option<bool> = None;
    let mut last_error = None;
    let mut next_tick = Instant::now();
    loop {
        let (action, reply) = match rx.recv_timeout(if keys.is_some() {
            Duration::from_millis(80)
        } else {
            Duration::from_secs(3)
        }) {
            Ok(Request::Stop) | Err(mpsc::RecvTimeoutError::Disconnected) => break,
            Ok(Request::Run(Action::Read, reply)) => {
                let _ = reply.send(Ok(engine.snapshot(keys.as_ref(), last_error.clone())));
                continue;
            }
            Ok(Request::Run(a, reply)) => (a, Some(reply)),
            Err(mpsc::RecvTimeoutError::Timeout) => {
                let shortcut = keys.as_ref().and_then(ThemeKeys::take);
                let a = match shortcut {
                    Some(Shortcut::Light) => Action::Quick(false),
                    Some(Shortcut::Dark) => Action::Quick(true),
                    None => {
                        if Instant::now() < next_tick {
                            continue;
                        }
                        next_tick = Instant::now() + Duration::from_secs(10);
                        let now = engine.due(native::minute());
                        if now != last_event {
                            last_event = now;
                            if let Some(dark) = now {
                                last_error = engine.change(dark, false).err();
                                let _ = app.emit("desktop-theme-changed", ());
                            }
                        }
                        continue;
                    }
                };
                (a, None)
            }
        };
        let operation = match &action {
            Action::Quick(false) => "day_shortcut",
            Action::Quick(true) => "dark_shortcut",
            _ => "operation",
        };
        let res = engine.execute(action, native::minute());
        if engine.state.preferences.shortcuts != keys.is_some() {
            keys = engine.state.preferences.shortcuts.then(ThemeKeys::register);
        }
        last_event = engine.due(native::minute());
        last_error = res.as_ref().err().cloned();
        sayall_windows::gatt_note(format!(
            "desktop_tools feature=theme action={operation} result={} restore_available={}",
            if res.is_ok() { "passed" } else { "failed" },
            engine.state.restore.is_some()
        ));
        // Do not send wallpaper paths, only invalidate the visible page.
        let _ = app.emit("desktop-theme-changed", ());
        if let Some(reply) = reply {
            let _ = reply.send(res.map(|_| engine.snapshot(keys.as_ref(), None)));
        }
    }
}
pub fn initialize(dir: &Path, app: tauri::AppHandle) -> Result<(), String> {
    let engine = Engine::open(WindowsHost, dir)?;
    let (tx, rx) = mpsc::channel();
    let handle = thread::Builder::new()
        .name("sayall-appearance".into())
        .spawn(move || worker(engine, rx, app))
        .map_err(|_| "外观线程未能启动")?;
    RUNTIME
        .set(Runtime {
            tx,
            worker: Mutex::new(Some(handle)),
        })
        .map_err(|_| "外观服务已在运行".into())
}
pub fn shutdown() {
    if let Some(r) = RUNTIME.get() {
        let _ = r.tx.send(Request::Stop);
        if let Some(worker) = r.worker.lock().unwrap().take() {
            let _ = worker.join();
        }
    }
}
async fn request(action: Action) -> Result<Snapshot, String> {
    tauri::async_runtime::spawn_blocking(move || {
        let (tx, rx) = mpsc::channel();
        let r = RUNTIME.get().ok_or("外观服务不可用，请检查设置目录")?;
        r.tx.send(Request::Run(action, tx))
            .map_err(|_| "外观服务已停止")?;
        rx.recv().map_err(|_| "外观操作未完成")?
    })
    .await
    .map_err(|_| "外观任务失败")?
}
#[tauri::command]
pub async fn get_theme_snapshot() -> Result<Snapshot, String> {
    request(Action::Read).await
}
#[tauri::command]
pub async fn restore_desktop() -> Result<Snapshot, String> {
    request(Action::Restore).await
}
#[tauri::command]
pub async fn set_dark_mode(dark: bool) -> Result<Snapshot, String> {
    request(Action::Manual(dark)).await
}
#[tauri::command]
pub async fn set_wallpaper_paths(light: String, dark: String) -> Result<Snapshot, String> {
    request(Action::Wallpaper(light, dark)).await
}
#[tauri::command]
pub async fn save_theme_schedule(
    light: String,
    dark: String,
    enabled: bool,
) -> Result<Snapshot, String> {
    request(Action::Schedule(light, dark, enabled)).await
}
#[tauri::command]
pub async fn resume_theme_schedule() -> Result<Snapshot, String> {
    request(Action::Resume).await
}
#[tauri::command]
pub async fn set_theme_shortcuts(enabled: bool) -> Result<Snapshot, String> {
    request(Action::Keys(enabled)).await
}

pub fn verify_config(dir: &Path) -> Result<(), String> {
    Engine::open(WindowsHost, dir).map(|_| ())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::cell::{Cell, RefCell};
    use std::sync::atomic::{AtomicUsize, Ordering};
    static COUNTER: AtomicUsize = AtomicUsize::new(0);
    struct Fake {
        desktop: RefCell<Desktop>,
        fail: Cell<usize>,
        writes: Cell<u32>,
        ignore: Cell<bool>,
    }
    impl Host for Fake {
        fn read(&self) -> Result<Desktop, String> {
            Ok(self.desktop.borrow().clone())
        }
        fn apply(&self, d: &Desktop) -> Result<(), String> {
            self.writes.set(self.writes.get() + 1);
            if self.ignore.get() {
                return Ok(());
            }
            if self.fail.get() > 0 {
                self.fail.set(self.fail.get() - 1);
                self.desktop.borrow_mut().apps_light = d.apps_light;
                return Err("simulated failure".into());
            }
            self.desktop.replace(d.clone());
            Ok(())
        }
    }
    struct Dir(PathBuf);
    impl Drop for Dir {
        fn drop(&mut self) {
            for name in ["appearance-v1.json", "day.bmp", "night.bmp"] {
                let _ = std::fs::remove_file(self.0.join(name));
            }
            let _ = std::fs::remove_dir(&self.0);
        }
    }
    fn fake() -> (Dir, Engine<Fake>, Desktop) {
        let dir = Dir(std::env::temp_dir().join(format!(
            "appearance-unit-{}-{}",
            std::process::id(),
            COUNTER.fetch_add(1, Ordering::Relaxed)
        )));
        std::fs::create_dir(&dir.0).unwrap();
        let path = |name: &str| {
            let p = dir.0.join(name);
            std::fs::write(&p, name.as_bytes()).unwrap();
            p.to_str().unwrap().to_owned()
        };
        let initial = Desktop {
            apps_light: None,
            system_light: Some(false),
            color: 0x00abcdef,
            images: [
                ("a".to_owned(), path("day.bmp")),
                ("b".to_owned(), path("night.bmp")),
            ]
            .into(),
        };
        let host = Fake {
            desktop: RefCell::new(initial.clone()),
            fail: Cell::new(0),
            writes: Cell::new(0),
            ignore: Cell::new(false),
        };
        let engine = Engine::open(host, &dir.0).unwrap();
        (dir, engine, initial)
    }
    fn set_images(dir: &Dir, e: &mut Engine<Fake>) -> (String, String) {
        let day = dir.0.join("day.bmp").to_str().unwrap().to_owned();
        let night = dir.0.join("night.bmp").to_str().unwrap().to_owned();
        e.execute(Action::Wallpaper(day.clone(), night.clone()), 0)
            .unwrap();
        (day, night)
    }
    #[test]
    fn alt_w_applies_configured_wallpaper_to_both_displays_and_preserves_color() {
        let (dir, mut e, initial) = fake();
        let (light, dark) = set_images(&dir, &mut e);
        for _ in 0..2 {
            e.execute(Action::Quick(true), 0).unwrap();
            assert_eq!(e.host.read().unwrap(), themed(&initial, true, &dark));
            assert!(e.state.restore.is_none());
        }
        assert!(!dir.0.join("pure-black-v1.bmp").exists());
        assert_eq!(e.host.writes.get(), 1);
        e.execute(Action::Quick(false), 0).unwrap();
        assert_eq!(e.host.read().unwrap(), themed(&initial, false, &light));
        e.execute(Action::Quick(true), 0).unwrap();
        assert_eq!(e.host.read().unwrap(), themed(&initial, true, &dark));
        assert_eq!(e.host.writes.get(), 3);
    }
    #[test]
    fn manual_schedule_and_shortcuts_agree_across_restart() {
        let (dir, mut e, initial) = fake();
        let (light, dark) = set_images(&dir, &mut e);
        e.execute(Action::Manual(true), 0).unwrap();
        assert_eq!(e.host.read().unwrap(), themed(&initial, true, &dark));
        let mut e = Engine::open(e.host, &dir.0).unwrap();
        e.execute(Action::Schedule("07:00".into(), "19:00".into(), true), 480)
            .unwrap();
        assert_eq!(e.host.read().unwrap(), themed(&initial, false, &light));
        e.execute(Action::Quick(true), 500).unwrap();
        assert!(e.state.preferences.paused);
        e.execute(Action::Resume, 1200).unwrap();
        assert_eq!(e.host.read().unwrap(), themed(&initial, true, &dark));
        assert!(!e.state.preferences.paused);
        assert!(e.state.restore.is_none());
    }
    #[test]
    fn missing_configured_dark_wallpaper_never_writes_a_fallback() {
        let (dir, mut e, initial) = fake();
        let (_, dark) = set_images(&dir, &mut e);
        e.host.desktop.replace(themed(
            &initial,
            false,
            &e.state.preferences.light_wallpaper,
        ));
        let before = e.host.read().unwrap();
        std::fs::remove_file(dark).unwrap();
        assert!(e.execute(Action::Quick(true), 0).is_err());
        assert_eq!(e.host.writes.get(), 0);
        assert_eq!(e.host.read().unwrap(), before);
        assert!(e.state.restore.is_none());
    }
    #[test]
    fn previous_version_recovery_restores_mixed_theme_and_two_distinct_monitors() {
        let (dir, mut e, initial) = fake();
        let mut prior = e.state.clone();
        prior.restore = Some(Restore {
            desktop: initial.clone(),
            paused: false,
        });
        prior.preferences.paused = true;
        e.save(prior).unwrap();
        let mut legacy = themed(&initial, true, &dir.0.join("night.bmp").to_string_lossy());
        legacy.color = 0;
        e.host.desktop.replace(legacy);
        let mut e = Engine::open(e.host, &dir.0).unwrap();
        assert!(e.execute(Action::Quick(true), 0).is_err());
        assert!(e.execute(Action::Manual(false), 0).is_err());
        e.execute(Action::Restore, 0).unwrap();
        assert_eq!(e.host.read().unwrap(), initial);
        assert!(e.state.restore.is_none());
    }
    #[test]
    fn failed_alt_q_keeps_old_recovery_available() {
        let (_dir, mut e, initial) = fake();
        e.execute(Action::Quick(true), 0).unwrap();
        let initial = themed(&initial, true, "");
        e.host.fail.set(2);
        assert!(e.execute(Action::Quick(false), 0).is_err());
        assert_eq!(e.state.restore.as_ref().unwrap().desktop, initial);
        e.execute(Action::Restore, 0).unwrap();
        assert_eq!(e.host.read().unwrap(), initial);
    }
    #[test]
    fn pending_failure_blocks_both_shortcuts_until_explicit_restore() {
        let (_dir, mut e, initial) = fake();
        e.host.fail.set(2);
        assert!(e.execute(Action::Quick(true), 0).is_err());
        let count = e.host.writes.get();
        for key in [false, true] {
            assert!(e.execute(Action::Quick(key), 0).is_err());
            assert_eq!(e.host.writes.get(), count);
            assert_eq!(e.state.restore.as_ref().unwrap().desktop, initial);
        }
        e.execute(Action::Restore, 0).unwrap();
        assert_eq!(e.host.read().unwrap(), initial);
    }
    #[test]
    fn rollback_partial_application() {
        let (_dir, mut e, original) = fake();
        e.host.fail.set(1);
        assert!(e.execute(Action::Quick(true), 0).is_err());
        assert_eq!(e.host.read().unwrap(), original);
        assert!(!e.snapshot(None, None).can_restore);
        assert_eq!(e.host.writes.get(), 2);
    }
    #[test]
    fn failed_rollback_preserves_recovery() {
        let (dir, mut e, original) = fake();
        e.host.fail.set(2);
        assert!(e.execute(Action::Manual(true), 0).is_err());
        let mut e = Engine::open(e.host, &dir.0).unwrap();
        assert!(e.snapshot(None, None).can_restore);
        e.execute(Action::Restore, 1).unwrap();
        assert_eq!(e.host.read().unwrap(), original);
    }
    #[test]
    fn readback_catches_noop_success() {
        let (_dir, mut e, initial) = fake();
        e.host.ignore.set(true);
        assert!(e.execute(Action::Quick(true), 0).is_err());
        assert_eq!(e.host.read().unwrap(), initial);
    }
    #[test]
    fn schedule_is_off_by_default_and_pauses_on_manual_selection() {
        let (_dir, mut e, _) = fake();
        assert_eq!(e.due(0), None);
        e.execute(Action::Schedule("07:00".into(), "19:00".into(), true), 450)
            .unwrap();
        assert_eq!(e.due(420), Some(false));
        assert_eq!(e.due(1140), Some(true));
        e.execute(Action::Quick(false), 450).unwrap();
        assert_eq!(e.due(420), None);
        e.execute(Action::Resume, 500).unwrap();
        assert_eq!(e.due(420), Some(false));
        e.execute(Action::Manual(true), 500).unwrap();
        assert!(e.state.preferences.paused);
        assert!(e.state.restore.is_none());
    }
    #[test]
    fn rejects_invalid_times_and_handles_inverted_schedule() {
        for t in ["7:00", "12:60", "24:00", "12:3x", "+3:14", "零:0"] {
            assert!(parse_time(t).is_err())
        }
        let mut p = Preferences::default();
        p.dark_time = p.light_time.clone();
        assert!(night(&p, 20).is_err());
        p.light_time = "18:00".into();
        assert!(night(&p, 720).unwrap());
        assert!(!night(&p, 60).unwrap());
    }
    #[test]
    fn missing_original_image_never_modifies_the_desktop() {
        let (dir, mut e, initial) = fake();
        std::fs::remove_file(dir.0.join("day.bmp")).unwrap();
        assert!(e.execute(Action::Quick(true), 0).is_err());
        assert_eq!(e.host.writes.get(), 0);
        assert_eq!(e.host.read().unwrap(), initial);
    }
    #[test]
    fn journal_cannot_be_written_means_no_windows_write() {
        let (dir, mut e, original) = fake();
        e.path = dir.0.join("blocked.json");
        std::fs::create_dir(&e.path).unwrap();
        assert!(e.execute(Action::Quick(true), 0).is_err());
        assert_eq!(e.host.writes.get(), 0);
        assert_eq!(e.host.read().unwrap(), original);
        std::fs::remove_dir(&e.path).unwrap();
        let _ = std::fs::remove_file(dir.0.join("blocked.pending"));
    }
    #[test]
    fn restore_solid_background_and_reject_network_paths() {
        let (_dir, mut e, mut d) = fake();
        for path in d.images.values_mut() {
            path.clear()
        }
        e.host.desktop.replace(d.clone());
        e.host.fail.set(1);
        assert!(e.execute(Action::Manual(true), 0).is_err());
        assert_eq!(e.host.read().unwrap(), d);
        assert!(check_image(r"\\server\file.jpg", true).is_err());
    }
}
