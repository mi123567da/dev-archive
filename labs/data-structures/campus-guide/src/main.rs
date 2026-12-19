#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod algo;
mod app;
mod graph;
mod map_data;
mod router;
mod svg_export;

use app::{CampusApp, CliPreset};

fn parse_cli_preset() -> CliPreset {
    let args: Vec<String> = std::env::args().skip(1).collect();
    if args.is_empty() {
        return CliPreset::None;
    }
    match args[0].as_str() {
        "--route" if args.len() >= 3 => CliPreset::Route {
            start: args[1].clone(),
            end: args[2].clone(),
        },
        "--invalid" if args.len() >= 3 => CliPreset::Invalid {
            start: args[1].clone(),
            end: args[2].clone(),
        },
        "--bfs" if args.len() >= 2 => CliPreset::Bfs {
            start: args[1].clone(),
        },
        "--tour" if args.len() >= 2 => CliPreset::Tour {
            preset_idx: args[1].parse::<usize>().unwrap_or(0),
        },
        _ => CliPreset::None,
    }
}

fn main() -> eframe::Result<()> {
    let preset = parse_cli_preset();
    let options = eframe::NativeOptions {
        viewport: eframe::egui::ViewportBuilder::default()
            .with_position([48.0, 24.0])
            .with_inner_size([1320.0, 780.0])
            .with_min_inner_size([980.0, 620.0])
            .with_title("云大漫步 · 示例大学示例校区"),
        ..Default::default()
    };

    eframe::run_native(
        "云大漫步 · 示例大学示例校区",
        options,
        Box::new(move |cc| Ok(Box::new(CampusApp::new(cc, preset)))),
    )
}
