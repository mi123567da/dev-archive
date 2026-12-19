//! Windows 桌面与系统静音组合动作。只使用公共 Shell / Core Audio API。

trait Backend {
    type Saved;
    fn capture(&self) -> Result<Self::Saved, String>;
    fn mute(&self, saved: &Self::Saved, entering: bool) -> Result<(), String>;
    fn desktop(&self, saved: &Self::Saved, entering: bool) -> Result<(), String>;
}

fn restore<B: Backend>(state: &mut Option<B::Saved>, backend: &B) -> Result<(), String> {
    let Some(saved) = state.as_ref() else {
        return Ok(());
    };
    // 窗口恢复失败也必须尝试恢复声音；失败时保留状态，下一次可重试。
    let windows = backend.desktop(saved, false);
    let audio = backend.mute(saved, false);
    windows.and(audio)?;
    *state = None;
    Ok(())
}

fn transition<B: Backend>(state: &mut Option<B::Saved>, backend: &B) -> Result<(), String> {
    if state.is_some() {
        return restore(state, backend);
    }
    *state = Some(backend.capture()?);
    let saved = state.as_ref().unwrap();
    if let Err(error) = backend
        .mute(saved, true)
        .and_then(|_| backend.desktop(saved, true))
    {
        let rollback = restore(state, backend);
        return Err(match rollback {
            Ok(()) => error,
            Err(_) => format!("{error}；恢复尚未完成，请再次按键重试"),
        });
    }
    Ok(())
}

#[cfg(windows)]
pub fn toggle() -> Result<(), String> {
    native::run(false)
}
#[cfg(windows)]
pub fn restore_for_exit() -> Result<(), String> {
    native::run(true)
}
#[cfg(not(windows))]
pub fn toggle() -> Result<(), String> {
    Err("当前环境不支持桌面与静音切换".into())
}
#[cfg(not(windows))]
pub fn restore_for_exit() -> Result<(), String> {
    Ok(())
}
#[cfg(windows)]
pub fn close_taskbar_windows() -> Result<(), String> {
    native::close_windows()
}
#[cfg(not(windows))]
pub fn close_taskbar_windows() -> Result<(), String> {
    Err("当前环境不支持关闭任务栏窗口".into())
}

#[cfg(windows)]
mod native {
    use super::*;
    use std::sync::Mutex;
    use windows::core::{BOOL, HSTRING};
    use windows::Win32::Foundation::{HWND, LPARAM, WPARAM};
    use windows::Win32::Media::Audio::Endpoints::IAudioEndpointVolume;
    use windows::Win32::Media::Audio::{
        eMultimedia, eRender, IMMDeviceEnumerator, MMDeviceEnumerator,
    };
    use windows::Win32::System::Com::{
        CoCreateInstance, CoInitializeEx, CoUninitialize, CLSCTX_ALL, COINIT_APARTMENTTHREADED,
    };
    use windows::Win32::UI::Shell::{IShellDispatch, Shell};
    use windows::Win32::UI::WindowsAndMessaging::*;

    struct Saved {
        endpoint: String,
        muted: bool,
        windows: Vec<(usize, u32, bool)>,
        minimize_requested: std::cell::Cell<bool>,
    }
    static STATE: Mutex<Option<Saved>> = Mutex::new(None);
    struct Native;
    struct Apartment(bool);
    impl Drop for Apartment {
        fn drop(&mut self) {
            if self.0 {
                unsafe { CoUninitialize() };
            }
        }
    }
    fn endpoint(id: &str) -> windows::core::Result<IAudioEndpointVolume> {
        let enumerator: IMMDeviceEnumerator =
            unsafe { CoCreateInstance(&MMDeviceEnumerator, None, CLSCTX_ALL) }?;
        let device = unsafe { enumerator.GetDevice(&HSTRING::from(id)) }?;
        unsafe { device.Activate(CLSCTX_ALL, None) }
    }
    unsafe extern "system" fn collect(hwnd: HWND, param: LPARAM) -> BOOL {
        let values = &mut *(param.0 as *mut Vec<(usize, u32, bool)>);
        let style = GetWindowLongW(hwnd, GWL_STYLE) as u32;
        let tool = GetWindowLongW(hwnd, GWL_EXSTYLE) as u32 & WS_EX_TOOLWINDOW.0 != 0;
        let owner = GetWindow(hwnd, GW_OWNER).unwrap_or_default();
        let mut cloaked = 0u32;
        let _ = windows::Win32::Graphics::Dwm::DwmGetWindowAttribute(
            hwnd,
            windows::Win32::Graphics::Dwm::DWMWA_CLOAKED,
            (&mut cloaked as *mut u32).cast(),
            4,
        );
        if IsWindowVisible(hwnd).as_bool()
            && !IsIconic(hwnd).as_bool()
            && style & WS_MINIMIZEBOX.0 != 0
            && !tool
            && owner.0.is_null()
            && cloaked == 0
        {
            let mut pid = 0;
            GetWindowThreadProcessId(hwnd, Some(&mut pid));
            values.push((hwnd.0 as usize, pid, IsZoomed(hwnd).as_bool()));
        }
        BOOL::from(true)
    }
    impl Backend for Native {
        type Saved = Saved;
        fn capture(&self) -> Result<Saved, String> {
            let enumerator: IMMDeviceEnumerator =
                unsafe { CoCreateInstance(&MMDeviceEnumerator, None, CLSCTX_ALL) }
                    .map_err(|_| "无法访问系统音量")?;
            let device = unsafe { enumerator.GetDefaultAudioEndpoint(eRender, eMultimedia) }
                .map_err(|_| "没有默认播放设备")?;
            let id = unsafe { device.GetId() }.map_err(|_| "无法读取播放设备")?;
            let endpoint = unsafe { id.to_string() };
            unsafe { windows::Win32::System::Com::CoTaskMemFree(Some(id.0.cast())) };
            let endpoint = endpoint.map_err(|_| "无法读取播放设备")?;
            let volume: IAudioEndpointVolume =
                unsafe { device.Activate(CLSCTX_ALL, None) }.map_err(|_| "无法访问系统静音状态")?;
            let muted = unsafe { volume.GetMute() }
                .map_err(|_| "无法读取系统静音状态")?
                .as_bool();
            let mut windows = Vec::new();
            unsafe { EnumWindows(Some(collect), LPARAM(&mut windows as *mut _ as isize)) }
                .map_err(|_| "无法读取窗口状态")?;
            Ok(Saved {
                endpoint,
                muted,
                windows,
                minimize_requested: std::cell::Cell::new(false),
            })
        }
        fn mute(&self, saved: &Saved, entering: bool) -> Result<(), String> {
            let volume = endpoint(&saved.endpoint).map_err(|_| "无法访问原播放设备")?;
            let target = entering || saved.muted;
            unsafe { volume.SetMute(target, std::ptr::null()) }.map_err(|_| "系统静音设置失败")?;
            if unsafe { volume.GetMute() }
                .map_err(|_| "无法检查系统静音状态")?
                .as_bool()
                != target
            {
                return Err("系统静音状态未生效".into());
            }
            Ok(())
        }
        fn desktop(&self, saved: &Saved, entering: bool) -> Result<(), String> {
            if !entering && !saved.minimize_requested.get() {
                return Ok(());
            }
            let shell: IShellDispatch = unsafe { CoCreateInstance(&Shell, None, CLSCTX_ALL) }
                .map_err(|_| "无法访问系统桌面")?;
            if entering {
                saved.minimize_requested.set(true);
            }
            unsafe {
                if entering {
                    shell.MinimizeAll()
                } else {
                    shell.UndoMinimizeALL()
                }
            }
            .map_err(|_| "桌面切换失败")?;
            for _ in 0..20 {
                let matched = saved
                    .windows
                    .iter()
                    .all(|(handle, old_pid, was_maximized)| unsafe {
                        let hwnd = HWND(*handle as *mut _);
                        let mut pid = 0;
                        GetWindowThreadProcessId(hwnd, Some(&mut pid));
                        if !IsWindow(Some(hwnd)).as_bool() || pid != *old_pid {
                            return true;
                        }
                        if entering {
                            IsIconic(hwnd).as_bool() || !IsWindowVisible(hwnd).as_bool()
                        } else {
                            if IsIconic(hwnd).as_bool() {
                                let _ = ShowWindow(
                                    hwnd,
                                    if *was_maximized {
                                        SW_SHOWMAXIMIZED
                                    } else {
                                        SW_RESTORE
                                    },
                                );
                            }
                            !IsIconic(hwnd).as_bool()
                        }
                    });
                if matched {
                    return Ok(());
                }
                std::thread::sleep(std::time::Duration::from_millis(50));
            }
            Err("部分窗口未完成桌面切换".into())
        }
    }
    pub(super) fn run(exit: bool) -> Result<(), String> {
        let mut state = STATE.lock().unwrap_or_else(|p| p.into_inner());
        if exit && state.is_none() {
            return Ok(());
        }
        let initialized = unsafe { CoInitializeEx(None, COINIT_APARTMENTTHREADED) };
        if initialized.is_err() && initialized.0 as u32 != 0x80010106 {
            return Err("系统服务初始化失败".into());
        }
        let _apartment = Apartment(initialized.is_ok());
        let result = if exit {
            restore(&mut state, &Native)
        } else {
            transition(&mut state, &Native)
        };
        crate::gatt_note(format!(
            "desktop_mute phase=completed active={} terminal_result={}",
            state.is_some(),
            if result.is_ok() { "passed" } else { "failed" }
        ));
        result
    }

    unsafe extern "system" fn collect_close(hwnd: HWND, param: LPARAM) -> BOOL {
        let values = &mut *(param.0 as *mut Vec<(usize, u32)>);
        let style = GetWindowLongW(hwnd, GWL_STYLE) as u32;
        let extended = GetWindowLongW(hwnd, GWL_EXSTYLE) as u32;
        let owner = GetWindow(hwnd, GW_OWNER).unwrap_or_default();
        let mut cloaked = 0u32;
        let _ = windows::Win32::Graphics::Dwm::DwmGetWindowAttribute(
            hwnd,
            windows::Win32::Graphics::Dwm::DWMWA_CLOAKED,
            (&mut cloaked as *mut u32).cast(),
            4,
        );
        let mut class = [0u16; 256];
        let len = GetClassNameW(hwnd, &mut class).max(0) as usize;
        let class = String::from_utf16_lossy(&class[..len]);
        let shell = matches!(
            class.as_str(),
            "Progman" | "WorkerW" | "Shell_TrayWnd" | "Shell_SecondaryTrayWnd"
        );
        if taskbar_candidate(
            IsWindowVisible(hwnd).as_bool(),
            cloaked != 0,
            style,
            extended,
            !owner.0.is_null(),
            shell,
        ) {
            let mut pid = 0;
            GetWindowThreadProcessId(hwnd, Some(&mut pid));
            values.push((hwnd.0 as usize, pid));
        }
        BOOL::from(true)
    }
    fn taskbar_candidate(
        visible: bool,
        cloaked: bool,
        style: u32,
        extended: u32,
        owned: bool,
        shell: bool,
    ) -> bool {
        visible
            && !cloaked
            && !shell
            && style & (WS_DISABLED.0 | WS_CHILD.0) == 0
            && extended & WS_EX_TOOLWINDOW.0 == 0
            && (extended & WS_EX_NOACTIVATE.0 == 0 || extended & WS_EX_APPWINDOW.0 != 0)
            && (!owned || extended & WS_EX_APPWINDOW.0 != 0)
    }
    #[cfg(test)]
    mod close_tests {
        use super::*;
        #[test]
        fn excludes_hidden_background_shell_tool_and_save_dialog_parents() {
            assert!(taskbar_candidate(true, false, 0, 0, false, false));
            assert!(taskbar_candidate(
                true,
                false,
                WS_MINIMIZE.0,
                0,
                false,
                false
            ));
            assert!(!taskbar_candidate(false, false, 0, 0, false, false));
            assert!(!taskbar_candidate(true, false, 0, 0, false, true));
            assert!(!taskbar_candidate(
                true,
                false,
                0,
                WS_EX_TOOLWINDOW.0,
                false,
                false
            ));
            assert!(!taskbar_candidate(
                true,
                false,
                WS_DISABLED.0,
                0,
                false,
                false
            ));
            assert!(!taskbar_candidate(true, false, 0, 0, true, false));
        }
    }
    pub(super) fn close_windows() -> Result<(), String> {
        // 如果处于桌面/静音模式，先恢复声音，避免关窗后留在静音状态。
        run(true)?;
        let mut targets: Vec<(usize, u32)> = Vec::new();
        unsafe { EnumWindows(Some(collect_close), LPARAM(&mut targets as *mut _ as isize)) }
            .map_err(|_| "无法读取任务栏窗口")?;
        let mut failed = 0;
        for (handle, old_pid) in &targets {
            let hwnd = HWND(*handle as *mut _);
            let mut pid = 0;
            unsafe {
                GetWindowThreadProcessId(hwnd, Some(&mut pid));
                if IsWindow(Some(hwnd)).as_bool()
                    && pid == *old_pid
                    && PostMessageW(Some(hwnd), WM_CLOSE, WPARAM(0), LPARAM(0)).is_err()
                {
                    failed += 1;
                }
            }
        }
        // WM_CLOSE 是关闭请求；应用可显示保存提示或拒绝，绝不强杀进程。
        crate::gatt_note(format!("desktop_close phase=requested target_count={} failed_count={failed} terminal_result=deferred", targets.len()));
        if failed == 0 {
            Ok(())
        } else {
            Err("部分应用未接受关闭请求".into())
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::cell::Cell;
    struct Fake {
        muted: Cell<bool>,
        desktop: Cell<bool>,
        fail_hide: bool,
        fail_audio_restore: Cell<bool>,
    }
    impl Backend for Fake {
        type Saved = bool;
        fn capture(&self) -> Result<bool, String> {
            Ok(self.muted.get())
        }
        fn mute(&self, saved: &bool, entering: bool) -> Result<(), String> {
            if !entering && self.fail_audio_restore.get() {
                return Err("audio".into());
            }
            self.muted.set(entering || *saved);
            Ok(())
        }
        fn desktop(&self, _: &bool, entering: bool) -> Result<(), String> {
            if entering && self.fail_hide {
                return Err("desktop".into());
            }
            self.desktop.set(entering);
            Ok(())
        }
    }
    fn fake(muted: bool, fail_hide: bool) -> Fake {
        Fake {
            muted: Cell::new(muted),
            desktop: Cell::new(false),
            fail_hide,
            fail_audio_restore: Cell::new(false),
        }
    }
    #[test]
    fn restores_original_mute_instead_of_blindly_unmuting() {
        for muted in [false, true] {
            let b = fake(muted, false);
            let mut state = None;
            transition(&mut state, &b).unwrap();
            assert!(b.muted.get() && b.desktop.get());
            transition(&mut state, &b).unwrap();
            assert_eq!(b.muted.get(), muted);
            assert!(!b.desktop.get());
            assert!(state.is_none());
        }
    }
    #[test]
    fn desktop_failure_rolls_back_mute() {
        let b = fake(false, true);
        let mut state = None;
        assert!(transition(&mut state, &b).is_err());
        assert!(!b.muted.get());
        assert!(state.is_none());
    }
    #[test]
    fn restore_failure_keeps_saved_state_for_retry() {
        let b = fake(false, false);
        let mut state = None;
        transition(&mut state, &b).unwrap();
        b.fail_audio_restore.set(true);
        assert!(transition(&mut state, &b).is_err());
        assert!(state.is_some());
        b.fail_audio_restore.set(false);
        restore(&mut state, &b).unwrap();
        assert!(state.is_none());
        assert!(!b.muted.get());
    }
}
