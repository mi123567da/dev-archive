//! Current-user personalization. Call only on the appearance worker.
//! Shell strings are copied and released here. No device name or path is logged.
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use windows::core::{w, PCWSTR, PWSTR};
use windows::Win32::{
    Foundation::*,
    System::{Com::*, Registry::*, SystemInformation::GetLocalTime},
    UI::{Input::KeyboardAndMouse::*, Shell::*, WindowsAndMessaging::*},
};

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Desktop {
    // Missing DWORDs are valid. Recreate absence on rollback.
    pub apps_light: Option<bool>,
    pub system_light: Option<bool>,
    pub images: BTreeMap<String, String>,
    pub color: u32,
}

const PERSONALIZE: PCWSTR = w!("Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize");
const APPS: PCWSTR = w!("AppsUseLightTheme");
const SYSTEM: PCWSTR = w!("SystemUsesLightTheme");

fn number(sub: PCWSTR, name: PCWSTR) -> Result<Option<u32>, String> {
    let mut value = 0u32;
    let mut len = 4;
    let status = unsafe {
        RegGetValueW(
            HKEY_CURRENT_USER,
            sub,
            name,
            RRF_RT_REG_DWORD,
            None,
            Some((&mut value as *mut u32).cast()),
            Some(&mut len),
        )
    };
    match status {
        ERROR_FILE_NOT_FOUND | ERROR_PATH_NOT_FOUND => Ok(None),
        ERROR_SUCCESS if len == 4 => Ok(Some(value)),
        _ => Err("无法读取当前用户的桌面设置".into()),
    }
}
fn read_light(name: PCWSTR) -> Result<Option<bool>, String> {
    match number(PERSONALIZE, name)? {
        None => Ok(None),
        Some(0) => Ok(Some(false)),
        Some(1) => Ok(Some(true)),
        _ => Err("当前主题设置无法安全保存".into()),
    }
}
fn write_light(name: PCWSTR, light: Option<bool>) -> Result<(), String> {
    let status = unsafe {
        match light {
            Some(flag) => {
                let n = u32::from(flag);
                RegSetKeyValueW(
                    HKEY_CURRENT_USER,
                    PERSONALIZE,
                    name,
                    REG_DWORD.0,
                    Some((&n as *const u32).cast()),
                    4,
                )
            }
            None => RegDeleteKeyValueW(HKEY_CURRENT_USER, PERSONALIZE, name),
        }
    };
    if status == ERROR_SUCCESS
        || light.is_none() && matches!(status, ERROR_FILE_NOT_FOUND | ERROR_PATH_NOT_FOUND)
    {
        Ok(())
    } else {
        Err("Windows 未允许修改当前用户的主题".into())
    }
}
fn notify() {
    unsafe {
        let _ = SendMessageTimeoutW(
            HWND_BROADCAST,
            WM_SETTINGCHANGE,
            WPARAM(0),
            LPARAM(w!("ImmersiveColorSet").as_ptr() as isize),
            SMTO_ABORTIFHUNG,
            150,
            None,
        );
    }
}
struct Apartment;
impl Drop for Apartment {
    fn drop(&mut self) {
        unsafe { CoUninitialize() }
    }
}
fn with_shell<T>(run: impl FnOnce(&IDesktopWallpaper) -> Result<T, String>) -> Result<T, String> {
    unsafe { CoInitializeEx(None, COINIT_APARTMENTTHREADED).ok() }
        .map_err(|_| "无法初始化桌面接口")?;
    let _guard = Apartment;
    let shell: IDesktopWallpaper = unsafe { CoCreateInstance(&DesktopWallpaper, None, CLSCTX_ALL) }
        .map_err(|_| "Windows 壁纸接口不可用")?;
    run(&shell)
}
fn owned(ptr: PWSTR) -> Result<String, String> {
    if ptr.is_null() {
        return Ok(String::new());
    }
    let result = unsafe { ptr.to_string() };
    unsafe { CoTaskMemFree(Some(ptr.0.cast())) }
    result.map_err(|_| "壁纸路径无法可靠读取".into())
}
fn wide(value: &str) -> Result<Vec<u16>, String> {
    if value.contains('\0') {
        return Err("壁纸路径包含无效字符".into());
    }
    Ok(value.encode_utf16().chain([0]).collect())
}
fn snapshot(shell: &IDesktopWallpaper) -> Result<Desktop, String> {
    let status = unsafe { shell.GetStatus() }.map_err(|_| "无法检查桌面背景模式")?;
    let mode = number(
        w!("Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\Wallpapers"),
        w!("BackgroundType"),
    )?;
    if status.0 & (DSS_SLIDESHOW.0 | DSS_DISABLED_BY_REMOTE_SESSION.0) != 0
        || matches!(mode, Some(2 | 3))
    {
        return Err("幻灯片、Windows 聚焦或远程桌面无法完整还原，请先使用静态背景".into());
    }
    let count = unsafe { shell.GetMonitorDevicePathCount() }.map_err(|_| "无法读取屏幕列表")?;
    if count == 0 {
        return Err("没有可用屏幕".into());
    }
    let mut images = BTreeMap::new();
    for index in 0..count {
        let id =
            owned(unsafe { shell.GetMonitorDevicePathAt(index) }.map_err(|_| "无法识别屏幕")?)?;
        if id.is_empty() || images.contains_key(&id) {
            return Err("屏幕标识不明确，已取消切换".into());
        }
        let id_w = wide(&id)?;
        let path = owned(
            unsafe { shell.GetWallpaper(PCWSTR(id_w.as_ptr())) }.map_err(|_| "无法读取屏幕壁纸")?,
        )?;
        images.insert(id, path);
    }
    let color = unsafe { shell.GetBackgroundColor() }
        .map_err(|_| "无法读取背景颜色")?
        .0;
    Ok(Desktop {
        images,
        color,
        apps_light: read_light(APPS)?,
        system_light: read_light(SYSTEM)?,
    })
}
pub fn read() -> Result<Desktop, String> {
    with_shell(snapshot)
}

pub fn apply(target: &Desktop) -> Result<(), String> {
    with_shell(|shell| {
        let before = snapshot(shell)?;
        if !before.images.keys().eq(target.images.keys()) {
            return Err("屏幕布局已变化，请重新连接原来的屏幕后恢复".into());
        }
        if before.images != target.images {
            if target.images.values().all(String::is_empty) {
                let mut blank = [0u16];
                unsafe {
                    SystemParametersInfoW(
                        SPI_SETDESKWALLPAPER,
                        0,
                        Some(blank.as_mut_ptr().cast()),
                        SPIF_UPDATEINIFILE | SPIF_SENDCHANGE,
                    )
                }
                .map_err(|_| "无法还原纯色背景")?;
            } else {
                for (id, path) in &target.images {
                    if before.images.get(id) == Some(path) {
                        continue;
                    }
                    let id = wide(id)?;
                    let path = wide(path)?;
                    unsafe { shell.SetWallpaper(PCWSTR(id.as_ptr()), PCWSTR(path.as_ptr())) }
                        .map_err(|_| "Windows 未能应用壁纸")?;
                }
            }
        }
        if before.color != target.color {
            unsafe { shell.SetBackgroundColor(COLORREF(target.color)) }
                .map_err(|_| "背景颜色未能恢复")?;
        }
        let changed =
            before.apps_light != target.apps_light || before.system_light != target.system_light;
        if before.apps_light != target.apps_light {
            write_light(APPS, target.apps_light)?
        }
        if before.system_light != target.system_light {
            write_light(SYSTEM, target.system_light)?
        }
        if changed {
            notify()
        }
        Ok(())
    })
}
pub fn minute() -> u16 {
    let time = unsafe { GetLocalTime() };
    time.wHour * 60 + time.wMinute
}

pub enum Shortcut {
    Light,
    Dark,
}
pub struct ThemeKeys {
    pub available: [bool; 2],
}
impl ThemeKeys {
    pub fn register() -> Self {
        let keys = [(5201, MOD_ALT, 0x51), (5202, MOD_ALT, 0x57)];
        Self {
            available: keys.map(|(id, flags, vk)| {
                unsafe { RegisterHotKey(None, id, flags | MOD_NOREPEAT, vk) }.is_ok()
            }),
        }
    }
    pub fn take(&self) -> Option<Shortcut> {
        let mut message = MSG::default();
        if !unsafe { PeekMessageW(&mut message, None, WM_HOTKEY, WM_HOTKEY, PM_REMOVE) }.as_bool() {
            return None;
        }
        match message.wParam.0 {
            5201 if self.available[0] => Some(Shortcut::Light),
            5202 if self.available[1] => Some(Shortcut::Dark),
            _ => None,
        }
    }
}
impl Drop for ThemeKeys {
    fn drop(&mut self) {
        for (n, active) in self.available.iter().enumerate() {
            if *active {
                let _ = unsafe { UnregisterHotKey(None, 5201 + n as i32) };
            }
        }
    }
}
