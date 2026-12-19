//! Native brightness control for the integrated desktop tools.
//! DDC/CI uses the same documented Windows APIs used by Twinkle Tray.
use serde::{Deserialize, Serialize};
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MonitorBrightness {
    pub id: String,
    pub name: String,
    pub brightness: u32,
    pub internal: bool,
    pub primary: bool,
}
#[derive(Debug, Clone, Copy, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BrightnessRange {
    pub min: u32,
    pub max: u32,
}
impl Default for BrightnessRange {
    fn default() -> Self {
        Self { min: 0, max: 100 }
    }
}
impl BrightnessRange {
    pub fn valid(self) -> bool {
        self.min < self.max && self.max <= 100
    }
    pub fn raw(self, level: u32) -> u32 {
        self.min + ((self.max - self.min) * level.min(100) + 50) / 100
    }
    pub fn logical(self, raw: u32) -> u32 {
        ((raw.clamp(self.min, self.max) - self.min) * 100 + (self.max - self.min) / 2)
            / (self.max - self.min)
    }
}
#[cfg(windows)]
mod native {
    use super::*;
    use std::{ffi::c_void, sync::mpsc::Sender};
    use windows::core::{w, BSTR, PCWSTR};
    use windows::Win32::{
        Devices::Display::*,
        Foundation::*,
        Graphics::Gdi::*,
        System::{Com::*, Power::*, Registry::*, Rpc::*, Variant::*, Wmi::*},
        UI::{Input::KeyboardAndMouse::*, WindowsAndMessaging::*},
    };
    struct ComApartment;
    impl Drop for ComApartment {
        fn drop(&mut self) {
            unsafe { CoUninitialize() }
        }
    }
    pub struct NativeBrightness {
        services: IWbemServices,
        _com: ComApartment,
    }
    impl NativeBrightness {
        pub fn new() -> Result<Self, String> {
            unsafe {
                CoInitializeEx(None, COINIT_MULTITHREADED)
                    .ok()
                    .map_err(|e| e.to_string())?;
                let apartment = ComApartment;
                let locator: IWbemLocator =
                    CoCreateInstance(&WbemLocator, None, CLSCTX_INPROC_SERVER)
                        .map_err(|e| e.to_string())?;
                let empty = BSTR::new();
                let services = locator
                    .ConnectServer(
                        &BSTR::from("ROOT\\WMI"),
                        &empty,
                        &empty,
                        &empty,
                        0,
                        &empty,
                        None,
                    )
                    .map_err(|e| e.to_string())?;
                CoSetProxyBlanket(
                    &services,
                    RPC_C_AUTHN_WINNT,
                    RPC_C_AUTHZ_NONE,
                    None,
                    RPC_C_AUTHN_LEVEL_CALL,
                    RPC_C_IMP_LEVEL_IMPERSONATE,
                    None,
                    EOAC_NONE,
                )
                .map_err(|e| e.to_string())?;
                Ok(Self {
                    services,
                    _com: apartment,
                })
            }
        }
        fn query(&self, query: &str) -> Result<Vec<IWbemClassObject>, String> {
            unsafe {
                let enumeration = self
                    .services
                    .ExecQuery(
                        &BSTR::from("WQL"),
                        &BSTR::from(query),
                        WBEM_FLAG_FORWARD_ONLY | WBEM_FLAG_RETURN_IMMEDIATELY,
                        None,
                    )
                    .map_err(|e| e.to_string())?;
                let mut objects = Vec::new();
                loop {
                    let mut next = [None];
                    let mut count = 0;
                    enumeration
                        .Next(1500, &mut next, &mut count)
                        .ok()
                        .map_err(|e| e.to_string())?;
                    if count == 0 {
                        break;
                    }
                    if let Some(o) = next[0].take() {
                        objects.push(o)
                    }
                }
                Ok(objects)
            }
        }
        fn number(object: &IWbemClassObject, key: PCWSTR) -> Result<u32, String> {
            unsafe {
                let mut v = VARIANT::default();
                object
                    .Get(key, 0, &mut v, None, None)
                    .map_err(|e| e.to_string())?;
                let result = match v.Anonymous.Anonymous.vt {
                    VT_UI1 => Ok(v.Anonymous.Anonymous.Anonymous.bVal as u32),
                    VT_I4 => Ok(v.Anonymous.Anonymous.Anonymous.lVal as u32),
                    VT_UI4 => Ok(v.Anonymous.Anonymous.Anonymous.ulVal),
                    _ => Err("Unexpected WMI number type".into()),
                };
                let _ = VariantClear(&mut v);
                result
            }
        }
        fn text(object: &IWbemClassObject, key: PCWSTR) -> Result<String, String> {
            unsafe {
                let mut v = VARIANT::default();
                object
                    .Get(key, 0, &mut v, None, None)
                    .map_err(|e| e.to_string())?;
                let result = if v.Anonymous.Anonymous.vt == VT_BSTR {
                    Ok(v.Anonymous.Anonymous.Anonymous.bstrVal.to_string())
                } else {
                    Err("Unexpected WMI text type".into())
                };
                let _ = VariantClear(&mut v);
                result
            }
        }
        pub fn internal(&self) -> Result<Option<MonitorBrightness>, String> {
            let rows = self.query("SELECT * FROM WmiMonitorBrightness WHERE Active=True")?;
            rows.first()
                .map(|o| {
                    Ok(MonitorBrightness {
                        id: Self::text(o, w!("InstanceName"))?,
                        name: "笔记本内屏".into(),
                        brightness: Self::number(o, w!("CurrentBrightness"))?,
                        internal: true,
                        primary: false,
                    })
                })
                .transpose()
        }
        pub fn list(&self) -> Result<Vec<MonitorBrightness>, String> {
            let mut result = Vec::new();
            if let Some(m) = self.internal()? {
                result.push(m)
            };
            result.extend(external(None)?);
            Ok(result)
        }
        pub fn set_internal(&self, value: u32) -> Result<(), String> {
            unsafe {
                let rows =
                    self.query("SELECT * FROM WmiMonitorBrightnessMethods WHERE Active=True")?;
                let target = rows.first().ok_or("Internal display is unavailable")?;
                let path = BSTR::from(Self::text(target, w!("__PATH"))?);
                let mut class = None;
                self.services
                    .GetObject(
                        &BSTR::from("WmiMonitorBrightnessMethods"),
                        WBEM_GENERIC_FLAG_TYPE(0),
                        None,
                        Some(&mut class),
                        None,
                    )
                    .map_err(|e| e.to_string())?;
                let mut input = None;
                class
                    .ok_or("Brightness class is unavailable")?
                    .GetMethod(w!("WmiSetBrightness"), 0, &mut input, std::ptr::null_mut())
                    .map_err(|e| e.to_string())?;
                let params = input
                    .ok_or("Brightness method is unavailable")?
                    .SpawnInstance(0)
                    .map_err(|e| e.to_string())?;
                let mut timeout = VARIANT::default();
                (*timeout.Anonymous.Anonymous).vt = VT_I4;
                (*timeout.Anonymous.Anonymous).Anonymous.lVal = 0;
                params
                    .Put(w!("Timeout"), 0, &timeout, 0)
                    .map_err(|e| e.to_string())?;
                let mut brightness = VARIANT::default();
                (*brightness.Anonymous.Anonymous).vt = VT_UI1;
                (*brightness.Anonymous.Anonymous).Anonymous.bVal = value.min(100) as u8;
                params
                    .Put(w!("Brightness"), 0, &brightness, 0)
                    .map_err(|e| e.to_string())?;
                let mut out = None;
                self.services
                    .ExecMethod(
                        &path,
                        &BSTR::from("WmiSetBrightness"),
                        WBEM_GENERIC_FLAG_TYPE(0),
                        None,
                        &params,
                        Some(&mut out),
                        None,
                    )
                    .map_err(|e| e.to_string())?;
                if let Some(out) = out {
                    if Self::number(&out, w!("ReturnValue"))? != 0 {
                        return Err("Windows rejected brightness change".into());
                    }
                };
                Ok(())
            }
        }
    }
    struct Enumeration {
        rows: Vec<MonitorBrightness>,
        write: Option<(String, u32)>,
        error: Option<String>,
    }
    unsafe extern "system" fn enum_monitor(
        h: HMONITOR,
        _: HDC,
        _: *mut RECT,
        data: LPARAM,
    ) -> windows::core::BOOL {
        unsafe {
            let state = &mut *(data.0 as *mut Enumeration);
            let mut mi = MONITORINFOEXW::default();
            mi.monitorInfo.cbSize = std::mem::size_of::<MONITORINFOEXW>() as u32;
            if !GetMonitorInfoW(h, &mut mi as *mut _ as *mut MONITORINFO).as_bool() {
                return true.into();
            }
            let mut device = DISPLAY_DEVICEW::default();
            device.cb = std::mem::size_of::<DISPLAY_DEVICEW>() as u32;
            let _ = EnumDisplayDevicesW(
                PCWSTR(mi.szDevice.as_ptr()),
                0,
                &mut device,
                EDD_GET_DEVICE_INTERFACE_NAME,
            );
            let id = String::from_utf16_lossy(&device.DeviceID)
                .trim_end_matches('\0')
                .to_string();
            let id = if id.is_empty() {
                String::from_utf16_lossy(&mi.szDevice)
                    .trim_end_matches('\0')
                    .to_string()
            } else {
                id
            };
            let mut count = 0;
            if GetNumberOfPhysicalMonitorsFromHMONITOR(h, &mut count).is_err() {
                return true.into();
            }
            let mut physical = vec![PHYSICAL_MONITOR::default(); count as usize];
            if GetPhysicalMonitorsFromHMONITOR(h, &mut physical).is_ok() {
                for (i, p) in physical.iter().enumerate() {
                    let (mut lo, mut raw, mut hi) = (0, 0, 0);
                    if GetMonitorBrightness(p.hPhysicalMonitor, &mut lo, &mut raw, &mut hi) == 0
                        || hi <= lo
                    {
                        continue;
                    }
                    let key = if count > 1 {
                        format!("{id}:{i}")
                    } else {
                        id.clone()
                    };
                    if let Some((target, value)) = &state.write {
                        if target == &key {
                            let raw = lo + ((hi - lo) * value.min(&100) + 50) / 100;
                            if SetMonitorBrightness(p.hPhysicalMonitor, raw) == 0 {
                                state.error = Some("External brightness change failed".into())
                            }
                        }
                    }
                    state.rows.push(MonitorBrightness {
                        id: key,
                        name: if mi.monitorInfo.dwFlags & 1 != 0 {
                            "主屏 · 外接显示器".into()
                        } else {
                            "外接显示器".into()
                        },
                        brightness: ((raw - lo) * 100) / (hi - lo),
                        internal: false,
                        primary: mi.monitorInfo.dwFlags & 1 != 0,
                    });
                }
                let _ = DestroyPhysicalMonitors(&physical);
            };
            true.into()
        }
    }
    pub fn external(write: Option<(String, u32)>) -> Result<Vec<MonitorBrightness>, String> {
        let mut state = Enumeration {
            rows: vec![],
            write,
            error: None,
        };
        unsafe {
            let _ = EnumDisplayMonitors(
                None,
                None,
                Some(enum_monitor),
                LPARAM(&mut state as *mut _ as isize),
            );
        }
        if let Some(e) = state.error {
            Err(e)
        } else {
            Ok(state.rows)
        }
    }
    struct PowerContext {
        sender: Sender<u32>,
    }
    pub struct BrightnessNotifications {
        registration: isize,
        _context: Box<PowerContext>,
    }
    impl BrightnessNotifications {
        pub fn register(sender: Sender<u32>) -> Result<Self, String> {
            let mut context = Box::new(PowerContext { sender });
            let parameters = DEVICE_NOTIFY_SUBSCRIBE_PARAMETERS {
                Callback: Some(power_callback),
                Context: (&mut *context as *mut PowerContext).cast(),
            };
            let mut handle = std::ptr::null_mut();
            let guid = windows::core::GUID::from_u128(0x8ffee2c6_2d01_46be_adb9_398addc5b4ff);
            let status = unsafe {
                PowerSettingRegisterNotification(
                    &guid,
                    DEVICE_NOTIFY_CALLBACK,
                    HANDLE(
                        (&parameters as *const DEVICE_NOTIFY_SUBSCRIBE_PARAMETERS)
                            .cast_mut()
                            .cast(),
                    ),
                    &mut handle,
                )
            };
            if status.0 != 0 {
                return Err(format!("Brightness notification error {}", status.0));
            }
            Ok(Self {
                registration: handle as isize,
                _context: context,
            })
        }
    }
    unsafe extern "system" fn power_callback(
        context: *const c_void,
        _: u32,
        setting: *const c_void,
    ) -> u32 {
        unsafe {
            if let (Some(c), Some(s)) = (
                (context as *const PowerContext).as_ref(),
                (setting as *const POWERBROADCAST_SETTING).as_ref(),
            ) {
                if s.DataLength == 4 {
                    let value = std::ptr::read_unaligned(s.Data.as_ptr().cast::<u32>());
                    if value <= 100 {
                        let _ = c.sender.send(value);
                    }
                }
            };
            0
        }
    }
    impl Drop for BrightnessNotifications {
        fn drop(&mut self) {
            unsafe {
                let _ = PowerSettingUnregisterNotification(HPOWERNOTIFY(self.registration));
            }
        }
    }
    pub fn register_brightness_hotkeys() -> Result<(), String> {
        unsafe {
            RegisterHotKey(None, 5101, MOD_CONTROL | MOD_ALT | MOD_NOREPEAT, 0x21)
                .map_err(|e| e.to_string())?;
            RegisterHotKey(None, 5102, MOD_CONTROL | MOD_ALT | MOD_NOREPEAT, 0x22)
                .map_err(|e| e.to_string())?;
        }
        Ok(())
    }
    pub fn take_hotkey() -> Option<i32> {
        unsafe {
            let mut m = MSG::default();
            if PeekMessageW(&mut m, None, WM_HOTKEY, WM_HOTKEY, PM_REMOVE).as_bool() {
                match m.wParam.0 {
                    5101 => Some(5),
                    5102 => Some(-5),
                    _ => None,
                }
            } else {
                None
            }
        }
    }
    pub fn unregister_hotkeys() {
        unsafe {
            let _ = UnregisterHotKey(None, 5101);
            let _ = UnregisterHotKey(None, 5102);
        }
    }
    pub fn media(action: &str) -> Result<(), String> {
        let key = match action {
            "play" => 0xb3,
            "next" => 0xb0,
            "previous" => 0xb1,
            _ => return Err("不支持的音乐操作".into()),
        };
        unsafe {
            keybd_event(key, 0, KEYBD_EVENT_FLAGS(0), 0);
            keybd_event(key, 0, KEYEVENTF_KEYUP, 0);
        }
        Ok(())
    }
    pub struct OwnedProcessJob(isize);
    impl OwnedProcessJob {
        pub fn attach(process_handle: isize) -> Result<Self, String> {
            use windows::Win32::System::JobObjects::*;
            unsafe {
                let job = CreateJobObjectW(None, None).map_err(|e| e.to_string())?;
                let mut limits = JOBOBJECT_EXTENDED_LIMIT_INFORMATION::default();
                limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
                if let Err(e) = SetInformationJobObject(
                    job,
                    JobObjectExtendedLimitInformation,
                    &limits as *const _ as *const c_void,
                    std::mem::size_of_val(&limits) as u32,
                )
                .and_then(|_| AssignProcessToJobObject(job, HANDLE(process_handle as *mut c_void)))
                {
                    let _ = CloseHandle(job);
                    return Err(e.to_string());
                }
                Ok(Self(job.0 as isize))
            }
        }
    }
    impl Drop for OwnedProcessJob {
        fn drop(&mut self) {
            unsafe {
                let _ = CloseHandle(HANDLE(self.0 as *mut c_void));
            }
        }
    }
    pub fn theme_snapshot() -> (bool, String) {
        unsafe {
            let sub = w!("Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize");
            let mut n = 1u32;
            let mut size = 4;
            let _ = RegGetValueW(
                HKEY_CURRENT_USER,
                sub,
                w!("AppsUseLightTheme"),
                RRF_RT_REG_DWORD,
                None,
                Some(&mut n as *mut _ as *mut c_void),
                Some(&mut size),
            );
            let mut wallpaper = vec![0u16; 32768];
            let _ = SystemParametersInfoW(
                SPI_GETDESKWALLPAPER,
                wallpaper.len() as u32,
                Some(wallpaper.as_mut_ptr().cast()),
                SYSTEM_PARAMETERS_INFO_UPDATE_FLAGS(0),
            );
            (
                n == 0,
                String::from_utf16_lossy(&wallpaper)
                    .trim_end_matches('\0')
                    .to_string(),
            )
        }
    }
}
#[cfg(windows)]
pub use native::*;
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn range_maps_endpoints_and_clamps() {
        let r = BrightnessRange { min: 20, max: 80 };
        assert_eq!(r.raw(0), 20);
        assert_eq!(r.raw(100), 80);
        assert_eq!(r.raw(50), 50);
        assert_eq!(r.logical(50), 50);
        assert_eq!(r.logical(0), 0);
        assert_eq!(r.logical(100), 100);
    }
    #[test]
    fn range_rejects_zero_width_and_overflow() {
        assert!(!BrightnessRange { min: 20, max: 20 }.valid());
        assert!(!BrightnessRange { min: 20, max: 101 }.valid());
        assert!(BrightnessRange::default().valid());
    }
}
