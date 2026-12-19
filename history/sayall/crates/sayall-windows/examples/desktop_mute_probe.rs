#![cfg_attr(windows, windows_subsystem = "windows")]
#[cfg(windows)]
fn main() {
    use windows::Win32::Foundation::HWND;
    use windows::Win32::Media::Audio::Endpoints::IAudioEndpointVolume;
    use windows::Win32::Media::Audio::{
        eMultimedia, eRender, IMMDeviceEnumerator, MMDeviceEnumerator,
    };
    use windows::Win32::System::Com::{
        CoCreateInstance, CoInitializeEx, CoUninitialize, CLSCTX_ALL, COINIT_APARTMENTTHREADED,
    };
    use windows::Win32::UI::WindowsAndMessaging::IsIconic;
    let args: Vec<String> = std::env::args().collect();
    let hwnd = HWND(args[1].parse::<usize>().unwrap() as *mut _);
    unsafe { CoInitializeEx(None, COINIT_APARTMENTTHREADED) }
        .ok()
        .unwrap();
    let enumerator: IMMDeviceEnumerator =
        unsafe { CoCreateInstance(&MMDeviceEnumerator, None, CLSCTX_ALL) }.unwrap();
    let device = unsafe { enumerator.GetDefaultAudioEndpoint(eRender, eMultimedia) }.unwrap();
    let volume: IAudioEndpointVolume = unsafe { device.Activate(CLSCTX_ALL, None) }.unwrap();
    let observe = || serde_json::json!({"muted":unsafe{volume.GetMute()}.unwrap().as_bool(),"level":unsafe{volume.GetMasterVolumeLevelScalar()}.unwrap(),"windowMinimized":unsafe{IsIconic(hwnd)}.as_bool()});
    let before = observe();
    let first = sayall_windows::desktop_actions::toggle();
    let hidden = observe();
    std::thread::sleep(std::time::Duration::from_secs(2));
    let second = sayall_windows::desktop_actions::restore_for_exit();
    let restored = observe();
    let report = serde_json::json!({"before":before,"hidden":hidden,"restored":restored,"first":first,"second":second});
    std::fs::write(&args[2], serde_json::to_vec_pretty(&report).unwrap()).unwrap();
    drop(volume);
    drop(device);
    drop(enumerator);
    unsafe { CoUninitialize() };
}
#[cfg(not(windows))]
fn main() {}
