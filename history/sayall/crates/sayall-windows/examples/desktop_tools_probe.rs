use sayall_windows::desktop_tools::{BrightnessNotifications, NativeBrightness};
fn main() {
    let api = NativeBrightness::new().expect("native brightness initialization");
    let args: Vec<String> = std::env::args().collect();
    if args.get(1).map(String::as_str) == Some("set-internal") {
        api.set_internal(args[2].parse().unwrap())
            .expect("set internal brightness");
    }
    if args.get(1).map(String::as_str) == Some("watch") {
        let (tx, rx) = std::sync::mpsc::channel();
        let _notification = BrightnessNotifications::register(tx).expect("subscribe brightness");
        let end = std::time::Instant::now() + std::time::Duration::from_secs(30);
        while std::time::Instant::now() < end {
            if let Ok(value) = rx.recv_timeout(std::time::Duration::from_secs(1)) {
                println!("WINDOWS_BRIGHTNESS_EVENT={value}");
            }
        }
    }
    println!(
        "{}",
        serde_json::to_string(&api.list().expect("read brightness")).unwrap()
    );
}
