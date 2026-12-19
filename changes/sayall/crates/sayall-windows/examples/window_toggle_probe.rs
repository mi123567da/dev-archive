#![cfg_attr(windows, windows_subsystem = "windows")]

fn main() {
    let Some(target) = std::env::args().nth(1) else {
        std::process::exit(2);
    };
    if sayall_windows::app_launcher::toggle_or_launch(&target).is_err() {
        std::process::exit(1);
    }
}
