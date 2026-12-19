//! 「云大漫步 · 纯 Rust 版」桌面交互图形界面。

use std::time::{Duration, Instant};

use eframe::egui::{
    self, Align2, Color32, FontData, FontDefinitions, FontFamily, FontId, Mesh, Pos2,
    Rounding, Sense, Shape, Stroke, Vec2,
};

use crate::algo::{
    bfs, dfs, dijkstra, plan_tour, RouteResult, TourResult, TraversalResult, TOUR_PRESETS,
};
use crate::graph::{place_category, CampusGraph, N};
use crate::map_data::{GATE_MARKS, HEIGHT, PLACES, ROADS, WIDTH};
use crate::router::{compute_place_labels, LabelPlacement, RoadNetwork, SceneMeshes, TriangulatedPoly};
use crate::svg_export::export_route_svg;

const PAPER: Color32 = Color32::from_rgb(238, 243, 248);
const PAPER_SOFT: Color32 = Color32::from_rgb(227, 235, 243);
const LAND: Color32 = Color32::from_rgb(243, 247, 242);
const GROVE: Color32 = Color32::from_rgb(216, 234, 216);
const WATER: Color32 = Color32::from_rgb(169, 214, 229);
const WATER_EDGE: Color32 = Color32::from_rgb(110, 168, 190);
const BUILDING: Color32 = Color32::from_rgb(226, 232, 240);
const BUILDING_EDGE: Color32 = Color32::from_rgb(198, 208, 222);
const COURT: Color32 = Color32::from_rgb(203, 226, 204);
const COURT_EDGE: Color32 = Color32::from_rgb(166, 204, 168);
const ROAD: Color32 = Color32::from_rgb(255, 255, 255);
const ROAD_EDGE: Color32 = Color32::from_rgb(203, 213, 225);
const LANE: Color32 = Color32::from_rgb(248, 250, 252);
const LANE_EDGE: Color32 = Color32::from_rgb(219, 227, 236);
const INK: Color32 = Color32::from_rgb(30, 41, 59);
const MUTED: Color32 = Color32::from_rgb(100, 116, 139);
const PINE: Color32 = Color32::from_rgb(30, 78, 121);
const ROUTE: Color32 = Color32::from_rgb(224, 90, 43);
const END_RED: Color32 = Color32::from_rgb(192, 57, 43);
const PANEL: Color32 = Color32::from_rgb(250, 252, 255);
const BORDER: Color32 = Color32::from_rgb(209, 219, 230);
const SOFT_TINT: Color32 = Color32::from_rgb(236, 242, 249);

#[derive(Debug, Clone)]
pub enum CliPreset {
    None,
    Route { start: String, end: String },
    Bfs { start: String },
    Tour { preset_idx: usize },
    Invalid { start: String, end: String },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum TabMode {
    Route,
    Traversal,
    Tour,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum PickTarget {
    Start,
    End,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum TravAlgo {
    Bfs,
    Dfs,
}

pub struct CampusApp {
    graph: CampusGraph,
    meshes: SceneMeshes,
    road_net: RoadNetwork,
    labels: Vec<LabelPlacement>,

    tab: TabMode,
    zoom: f32,
    pan: Vec2,
    hovered: Option<usize>,

    // 两点寻路状态
    start_input: String,
    end_input: String,
    pick_target: PickTarget,
    route_res: Option<RouteResult>,
    route_geom: Vec<(f32, f32)>,
    route_connectors: Vec<((f32, f32), (f32, f32))>,
    route_start_id: Option<usize>,
    route_end_id: Option<usize>,

    // 校园遍历状态
    trav_input: String,
    trav_algo: TravAlgo,
    trav_res: Option<TraversalResult>,
    trav_step: usize,
    trav_playing: bool,
    trav_last_tick: Instant,

    // 新生导游多点路线状态
    tour_preset_idx: Option<usize>,
    tour_stops: Vec<usize>,
    tour_res: Option<TourResult>,
    tour_geom: Vec<(f32, f32)>,
    tour_connectors: Vec<((f32, f32), (f32, f32))>,

    status_msg: String,
    status_error: bool,
    pending_focus_points: Option<Vec<usize>>,
}

impl CampusApp {
    pub fn new(cc: &eframe::CreationContext<'_>, preset: CliPreset) -> Self {
        install_chinese_font(&cc.egui_ctx);
        apply_warm_theme(&cc.egui_ctx);

        let graph = CampusGraph::new();
        let meshes = SceneMeshes::build();
        let road_net = RoadNetwork::build();
        let labels = compute_place_labels(&graph, 14.0);

        let mut app = Self {
            graph,
            meshes,
            road_net,
            labels,
            tab: TabMode::Route,
            zoom: 1.0,
            pan: Vec2::ZERO,
            hovered: None,
            start_input: String::new(),
            end_input: String::new(),
            pick_target: PickTarget::Start,
            route_res: None,
            route_geom: Vec::new(),
            route_connectors: Vec::new(),
            route_start_id: None,
            route_end_id: None,
            trav_input: "00 · 北门".to_owned(),
            trav_algo: TravAlgo::Bfs,
            trav_res: None,
            trav_step: 0,
            trav_playing: false,
            trav_last_tick: Instant::now(),
            tour_preset_idx: Some(0),
            tour_stops: TOUR_PRESETS[0].2.to_vec(),
            tour_res: None,
            tour_geom: Vec::new(),
            tour_connectors: Vec::new(),
            status_msg: "直接点地图圆点，或下拉搜索起点和终点".to_owned(),
            status_error: false,
            pending_focus_points: None,
        };

        match preset {
            CliPreset::None => {}
            CliPreset::Route { start, end } | CliPreset::Invalid { start, end } => {
                app.tab = TabMode::Route;
                app.start_input = start;
                app.end_input = end;
                app.query_route(true);
            }
            CliPreset::Bfs { start } => {
                app.tab = TabMode::Traversal;
                app.trav_input = start;
                app.trav_algo = TravAlgo::Bfs;
                app.start_traversal(false);
            }
            CliPreset::Tour { preset_idx } => {
                app.tab = TabMode::Tour;
                let idx = preset_idx.min(TOUR_PRESETS.len() - 1);
                app.select_tour_preset(idx);
            }
        }

        app
    }

    fn format_place(&self, id: usize) -> String {
        format!("{:02} · {}", id, self.graph.locations[id].name)
    }

    fn clear_route(&mut self) {
        self.start_input.clear();
        self.end_input.clear();
        self.route_res = None;
        self.route_geom.clear();
        self.route_connectors.clear();
        self.route_start_id = None;
        self.route_end_id = None;
        self.pick_target = PickTarget::Start;
        self.status_msg = "路线已清空，点地图或输地名重新选起点".to_owned();
        self.status_error = false;
    }

    fn swap_route(&mut self) {
        std::mem::swap(&mut self.start_input, &mut self.end_input);
        if !self.start_input.trim().is_empty() && !self.end_input.trim().is_empty() {
            self.query_route(false);
        }
    }

    fn query_route(&mut self, focus: bool) {
        let s_raw = self.start_input.trim().to_owned();
        let e_raw = self.end_input.trim().to_owned();
        if s_raw.is_empty() || e_raw.is_empty() {
            self.route_res = None;
            self.route_geom.clear();
            self.route_connectors.clear();
            self.status_msg = "先填好或点选起点和终点".to_owned();
            self.status_error = true;
            return;
        }
        let s_id = match self.graph.resolve_place(&s_raw) {
            Some(id) => id,
            None => {
                self.route_res = None;
                self.route_geom.clear();
                self.route_connectors.clear();
                self.route_start_id = None;
                self.route_end_id = None;
                self.status_msg = format!("没找到起点“{s_raw}”，旧路线已清，核对下地名或编号（0～94）");
                self.status_error = true;
                return;
            }
        };
        let e_id = match self.graph.resolve_place(&e_raw) {
            Some(id) => id,
            None => {
                self.route_res = None;
                self.route_geom.clear();
                self.route_connectors.clear();
                self.route_start_id = Some(s_id);
                self.route_end_id = None;
                self.status_msg = format!("没找到终点“{e_raw}”，旧路线已清，核对下地名或编号（0～94）");
                self.status_error = true;
                return;
            }
        };

        self.start_input = self.format_place(s_id);
        self.end_input = self.format_place(e_id);
        self.route_start_id = Some(s_id);
        self.route_end_id = Some(e_id);

        if let Some(res) = dijkstra(&self.graph, s_id, e_id) {
            let wps: Vec<(f32, f32)> = res.path.iter().map(|&id| PLACES[id]).collect();
            let (pts, conns) = self.road_net.road_route(&wps);
            self.route_geom = pts;
            self.route_connectors = conns;
            if s_id == e_id {
                self.status_msg = format!("起点和终点都是“{}”，步行 0 米", self.graph.locations[s_id].name);
            } else {
                self.status_msg = format!(
                    "{} → {}，共 {} 米，路过 {} 处地点",
                    self.graph.locations[s_id].name,
                    self.graph.locations[e_id].name,
                    res.distance,
                    res.path.len()
                );
            }
            if focus {
                self.pending_focus_points = Some(res.path.clone());
            }
            self.route_res = Some(res);
            self.status_error = false;
        } else {
            self.route_res = None;
            self.route_geom.clear();
            self.route_connectors.clear();
            self.status_msg = "这两处暂时走不通".to_owned();
            self.status_error = true;
        }
    }

    fn start_traversal(&mut self, animate: bool) {
        let raw = self.trav_input.trim().to_owned();
        let Some(start_id) = self.graph.resolve_place(&raw) else {
            self.trav_res = None;
            self.trav_step = 0;
            self.trav_playing = false;
            self.status_msg = format!("找不到“{raw}”，换个起点试试");
            self.status_error = true;
            return;
        };
        self.trav_input = self.format_place(start_id);
        let res = match self.trav_algo {
            TravAlgo::Bfs => bfs(&self.graph, start_id),
            TravAlgo::Dfs => dfs(&self.graph, start_id),
        };
        if let Some(t) = res {
            let algo_name = if self.trav_algo == TravAlgo::Bfs { "BFS" } else { "DFS" };
            self.trav_step = if animate { 1 } else { t.order.len() };
            self.trav_playing = animate;
            self.trav_last_tick = Instant::now();
            self.status_msg = format!(
                "{algo_name} 从“{}”出发，覆盖全部 {} 个地点。",
                self.graph.locations[start_id].name,
                t.order.len()
            );
            self.status_error = false;
            self.trav_res = Some(t);
        }
    }

    fn select_tour_preset(&mut self, idx: usize) {
        self.tour_preset_idx = Some(idx);
        self.tour_stops = TOUR_PRESETS[idx].2.to_vec();
        self.recompute_tour(true);
    }

    fn recompute_tour(&mut self, focus: bool) {
        if self.tour_stops.len() < 2 {
            self.tour_res = None;
            self.tour_geom.clear();
            self.tour_connectors.clear();
            self.status_msg = "至少选 2 个停留点才能串成路线".to_owned();
            self.status_error = false;
            return;
        }
        if let Some(tour) = plan_tour(&self.graph, &self.tour_stops) {
            let wps: Vec<(f32, f32)> = tour.full_path.iter().map(|&id| PLACES[id]).collect();
            let (pts, conns) = self.road_net.road_route(&wps);
            self.tour_geom = pts;
            self.tour_connectors = conns;
            self.status_msg = format!(
                "共 {} 个停留点，全程步行 {} 米",
                self.tour_stops.len(),
                tour.distance
            );
            self.status_error = false;
            if focus {
                self.pending_focus_points = Some(tour.full_path.clone());
            }
            self.tour_res = Some(tour);
        }
    }

    fn handle_map_pick(&mut self, id: usize) {
        match self.tab {
            TabMode::Route => {
                let text = self.format_place(id);
                match self.pick_target {
                    PickTarget::Start => {
                        self.start_input = text;
                        self.route_start_id = Some(id);
                        self.pick_target = PickTarget::End;
                        if self.end_input.trim().is_empty() {
                            self.status_msg = format!("起点已定“{}”，接着点地图选终点", self.graph.locations[id].name);
                            self.status_error = false;
                        } else {
                            self.query_route(false);
                        }
                    }
                    PickTarget::End => {
                        self.end_input = text;
                        self.route_end_id = Some(id);
                        if !self.start_input.trim().is_empty() {
                            self.query_route(false);
                        } else {
                            self.pick_target = PickTarget::Start;
                            self.status_msg = format!("终点已定“{}”，再去选个起点", self.graph.locations[id].name);
                            self.status_error = false;
                        }
                    }
                }
            }
            TabMode::Traversal => {
                self.trav_input = self.format_place(id);
                self.start_traversal(true);
            }
            TabMode::Tour => {
                if self.tour_stops.last().copied() != Some(id) {
                    self.tour_preset_idx = None;
                    self.tour_stops.push(id);
                    self.recompute_tour(false);
                }
            }
        }
    }

    fn export_svg_dialog(&mut self) {
        let (pts, conns, wps, title, dist) = match self.tab {
            TabMode::Route => {
                let Some(ref r) = self.route_res else { return };
                let t = format!(
                    "{} → {}",
                    self.graph.locations[r.path[0]].name,
                    self.graph.locations[*r.path.last().unwrap()].name
                );
                (
                    self.route_geom.clone(),
                    self.route_connectors.clone(),
                    r.path.clone(),
                    t,
                    r.distance,
                )
            }
            TabMode::Tour => {
                let Some(ref t) = self.tour_res else { return };
                let title = format!(
                    "{} → {}（{} 站）",
                    self.graph.locations[self.tour_stops[0]].name,
                    self.graph.locations[*self.tour_stops.last().unwrap()].name,
                    self.tour_stops.len()
                );
                (
                    self.tour_geom.clone(),
                    self.tour_connectors.clone(),
                    self.tour_stops.clone(),
                    title,
                    t.distance,
                )
            }
            TabMode::Traversal => return,
        };

        let svg = export_route_svg(&self.graph, &self.labels, &pts, &conns, &wps, &title, dist);
        if let Some(path) = rfd::FileDialog::new()
            .add_filter("SVG 矢量图", &["svg"])
            .set_file_name("云大漫步路线图.svg")
            .save_file()
        {
            match std::fs::write(&path, svg) {
                Ok(_) => {
                    self.status_msg = format!("路线图已保存到：{}", path.display());
                    self.status_error = false;
                }
                Err(e) => {
                    self.status_msg = format!("保存失败：{e}");
                    self.status_error = true;
                }
            }
        }
    }

    fn draw_sidebar(&mut self, ui: &mut egui::Ui) {
        ui.add_space(6.0);
        ui.label(
            egui::RichText::new("示例大学 · 示例校区")
                .size(12.0)
                .color(MUTED),
        );
        ui.label(
            egui::RichText::new("云大漫步")
                .size(28.0)
                .strong()
                .color(INK),
        );
        ui.label(
            egui::RichText::new("95 处地点 · 校园步行导览图")
                .size(12.0)
                .color(MUTED),
        );
        ui.add_space(8.0);
        ui.separator();
        ui.add_space(6.0);

        // 模式切换分段栏
        ui.horizontal(|ui| {
            let modes = [
                (TabMode::Route, "两点寻路"),
                (TabMode::Traversal, "校园遍历"),
                (TabMode::Tour, "新生导游"),
            ];
            for (mode, label) in modes {
                let active = self.tab == mode;
                let btn = egui::Button::new(
                    egui::RichText::new(label)
                        .size(13.5)
                        .strong()
                        .color(if active { PANEL } else { INK }),
                )
                .fill(if active { PINE } else { SOFT_TINT })
                .rounding(Rounding::same(8.0))
                .min_size(Vec2::new(98.0, 32.0));
                if ui.add(btn).clicked() {
                    self.tab = mode;
                    if mode == TabMode::Tour && self.tour_res.is_none() {
                        self.recompute_tour(false);
                    }
                    if mode == TabMode::Traversal && self.trav_res.is_none() {
                        self.start_traversal(false);
                    }
                }
            }
        });
        ui.add_space(10.0);

        match self.tab {
            TabMode::Route => self.draw_route_tab(ui),
            TabMode::Traversal => self.draw_traversal_tab(ui),
            TabMode::Tour => self.draw_tour_tab(ui),
        }
    }

    fn place_autocomplete_combo(graph: &CampusGraph, ui: &mut egui::Ui, id_salt: &str, text: &mut String) -> bool {
        let mut enter_pressed = false;
        let resp = ui.add_sized(
            [ui.available_width() - 32.0, 30.0],
            egui::TextEdit::singleline(text)
                .hint_text("搜地名或编号（0～94），如 图书馆")
                .margin(Vec2::new(8.0, 6.0)),
        );
        if resp.lost_focus() && ui.input(|i| i.key_pressed(egui::Key::Enter)) {
            enter_pressed = true;
        }
        let q = text.trim().to_owned();
        egui::ComboBox::from_id_salt(id_salt)
            .width(26.0)
            .selected_text("")
            .show_ui(ui, |ui| {
                let mut count = 0;
                for loc in graph.locations {
                    let item = format!("{:02} · {}", loc.id, loc.name);
                    if q.is_empty() || item.contains(&q) {
                        if ui.selectable_label(false, &item).clicked() {
                            *text = item;
                            enter_pressed = true;
                        }
                        count += 1;
                        if count >= 24 {
                            break;
                        }
                    }
                }
            });
        enter_pressed
    }

    fn draw_route_tab(&mut self, ui: &mut egui::Ui) {
        let step_text = if self.pick_target == PickTarget::Start {
            "第 1 步 · 先选起点"
        } else {
            "第 2 步 · 再选终点"
        };
        ui.label(egui::RichText::new(step_text).size(14.0).strong().color(PINE));
        ui.add_space(6.0);

        // 起点输入
        ui.horizontal(|ui| {
            ui.label(egui::RichText::new("起点").size(12.5).color(MUTED));
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                let active = self.pick_target == PickTarget::Start;
                let lbl = if active { "正在地图选点 →" } else { "从地图上选 →" };
                if ui
                    .add(
                        egui::Label::new(
                            egui::RichText::new(lbl)
                                .size(11.5)
                                .color(if active { PINE } else { MUTED }),
                        )
                        .sense(egui::Sense::click()),
                    )
                    .clicked()
                {
                    self.pick_target = PickTarget::Start;
                }
            });
        });
        let mut s_enter = false;
        ui.horizontal(|ui| {
            s_enter = Self::place_autocomplete_combo(&self.graph, ui, "start_combo", &mut self.start_input);
        });
        ui.add_space(6.0);

        // 终点输入
        ui.horizontal(|ui| {
            ui.label(egui::RichText::new("终点").size(12.5).color(MUTED));
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                let active = self.pick_target == PickTarget::End;
                let lbl = if active { "正在地图选点 →" } else { "从地图上选 →" };
                if ui
                    .add(
                        egui::Label::new(
                            egui::RichText::new(lbl)
                                .size(11.5)
                                .color(if active { PINE } else { MUTED }),
                        )
                        .sense(egui::Sense::click()),
                    )
                    .clicked()
                {
                    self.pick_target = PickTarget::End;
                }
            });
        });
        let mut e_enter = false;
        ui.horizontal(|ui| {
            e_enter = Self::place_autocomplete_combo(&self.graph, ui, "end_combo", &mut self.end_input);
        });

        if s_enter || e_enter {
            if !self.start_input.trim().is_empty() && !self.end_input.trim().is_empty() {
                self.query_route(true);
            }
        }

        ui.add_space(8.0);
        ui.horizontal(|ui| {
            if ui
                .add(
                    egui::Button::new(egui::RichText::new("互换起终点").size(13.0).color(INK))
                        .fill(SOFT_TINT)
                        .rounding(Rounding::same(8.0))
                        .min_size(Vec2::new(146.0, 34.0)),
                )
                .clicked()
            {
                self.swap_route();
            }
            if ui
                .add(
                    egui::Button::new(egui::RichText::new("清空").size(13.0).color(INK))
                        .fill(SOFT_TINT)
                        .rounding(Rounding::same(8.0))
                        .min_size(Vec2::new(146.0, 34.0)),
                )
                .clicked()
            {
                self.clear_route();
            }
        });
        ui.add_space(6.0);
        if ui
            .add(
                egui::Button::new(
                    egui::RichText::new("查步行路线  →")
                        .size(14.5)
                        .strong()
                        .color(PANEL),
                )
                .fill(PINE)
                .rounding(Rounding::same(10.0))
                .min_size(Vec2::new(ui.available_width(), 40.0)),
            )
            .clicked()
        {
            self.query_route(true);
        }

        ui.add_space(6.0);
        ui.label(
            egui::RichText::new(&self.status_msg)
                .size(12.0)
                .color(if self.status_error { END_RED } else { MUTED }),
        );
        ui.add_space(8.0);

        // 距离结果卡片
        egui::Frame::none()
            .fill(PAPER)
            .stroke(Stroke::new(1.0_f32, BORDER))
            .rounding(Rounding::same(10.0))
            .inner_margin(Vec2::new(14.0, 12.0))
            .show(ui, |ui| {
                ui.set_width(ui.available_width());
                ui.label(egui::RichText::new("步行距离").size(11.5).color(MUTED));
                let (dist_str, meta_str) = if let Some(ref r) = self.route_res {
                    let mins = ((r.distance as f32) / 75.0).ceil() as u32;
                    (
                        format!("{}", r.distance),
                        format!("步行约 {} 分钟（75 米/分）· 路过 {} 处", mins, r.path.len()),
                    )
                } else {
                    ("—".to_owned(), "选好起终点，这里会算最短距离".to_owned())
                };
                ui.horizontal(|ui| {
                    ui.label(egui::RichText::new(dist_str).size(32.0).strong().color(INK));
                    ui.label(egui::RichText::new("米").size(13.0).color(MUTED));
                });
                ui.label(egui::RichText::new(meta_str).size(12.0).color(MUTED));
                ui.add_space(8.0);
                let can_export = self.route_res.is_some();
                if ui
                    .add_enabled(
                        can_export,
                        egui::Button::new(egui::RichText::new("保存 SVG 路线图").size(12.5))
                            .fill(SOFT_TINT)
                            .rounding(Rounding::same(8.0))
                            .min_size(Vec2::new(ui.available_width(), 32.0)),
                    )
                    .clicked()
                {
                    self.export_svg_dialog();
                }
            });

        ui.add_space(10.0);
        ui.label(egui::RichText::new("沿途地点").size(12.0).color(MUTED));
        ui.add_space(4.0);
        egui::ScrollArea::vertical()
            .id_salt("route_stops_scroll")
            .max_height(ui.available_height())
            .show(ui, |ui| {
                if let Some(ref r) = self.route_res {
                    for (idx, &pid) in r.path.iter().enumerate() {
                        let leg = if idx > 0 {
                            format!("（+{} m）", r.leg_distances[idx - 1])
                        } else {
                            "（起点）".to_owned()
                        };
                        ui.horizontal(|ui| {
                            ui.label(
                                egui::RichText::new(format!("{:02}", idx + 1))
                                    .size(12.0)
                                    .color(MUTED),
                            );
                            ui.label(
                                egui::RichText::new(self.graph.locations[pid].name)
                                    .size(13.5)
                                    .color(INK),
                            );
                            ui.label(egui::RichText::new(leg).size(11.5).color(MUTED));
                        });
                    }
                } else {
                    ui.label(
                        egui::RichText::new("还没查路线，查好后会按顺序列出沿途地点")
                            .size(12.0)
                            .color(MUTED),
                    );
                }
            });
    }

    fn draw_traversal_tab(&mut self, ui: &mut egui::Ui) {
        ui.label(egui::RichText::new("全校遍历（BFS / DFS）").size(14.0).strong().color(PINE));
        ui.add_space(6.0);

        ui.label(egui::RichText::new("从哪儿出发（可输地名，也能点地图）").size(12.0).color(MUTED));
        let entered = ui
            .horizontal(|ui| Self::place_autocomplete_combo(&self.graph, ui, "trav_combo", &mut self.trav_input))
            .inner;

        ui.add_space(6.0);
        ui.horizontal(|ui| {
            if ui
                .selectable_label(self.trav_algo == TravAlgo::Bfs, "广度优先 (BFS)")
                .clicked()
            {
                self.trav_algo = TravAlgo::Bfs;
                self.start_traversal(true);
            }
            if ui
                .selectable_label(self.trav_algo == TravAlgo::Dfs, "深度优先 (DFS)")
                .clicked()
            {
                self.trav_algo = TravAlgo::Dfs;
                self.start_traversal(true);
            }
        });
        if entered {
            self.start_traversal(true);
        }

        ui.add_space(8.0);
        ui.horizontal(|ui| {
            if ui
                .add(
                    egui::Button::new(egui::RichText::new("逐步播放").size(13.0).color(PANEL))
                        .fill(PINE)
                        .rounding(Rounding::same(8.0))
                        .min_size(Vec2::new(96.0, 34.0)),
                )
                .clicked()
            {
                self.start_traversal(true);
            }
            if ui
                .add(
                    egui::Button::new(egui::RichText::new("全部展开").size(13.0).color(INK))
                        .fill(SOFT_TINT)
                        .rounding(Rounding::same(8.0))
                        .min_size(Vec2::new(96.0, 34.0)),
                )
                .clicked()
            {
                self.start_traversal(false);
            }
            let pause_lbl = if self.trav_playing { "暂停" } else { "继续" };
            if ui
                .add(
                    egui::Button::new(egui::RichText::new(pause_lbl).size(13.0).color(INK))
                        .fill(SOFT_TINT)
                        .rounding(Rounding::same(8.0))
                        .min_size(Vec2::new(96.0, 34.0)),
                )
                .clicked()
            {
                self.trav_playing = !self.trav_playing;
            }
        });

        ui.add_space(6.0);
        ui.label(
            egui::RichText::new(&self.status_msg)
                .size(12.0)
                .color(if self.status_error { END_RED } else { MUTED }),
        );
        ui.add_space(6.0);

        if let Some(ref tr) = self.trav_res {
            let total = tr.order.len();
            let shown = self.trav_step.min(total);
            ui.add(egui::ProgressBar::new(shown as f32 / total as f32).text(format!("已访问 {shown} / {total} 处地点")));
            ui.add_space(8.0);
            ui.label(egui::RichText::new("经过顺序").size(12.0).color(MUTED));
            egui::ScrollArea::vertical()
                .id_salt("trav_order_scroll")
                .max_height(ui.available_height())
                .show(ui, |ui| {
                    for (idx, &pid) in tr.order.iter().take(shown).enumerate() {
                        ui.horizontal(|ui| {
                            ui.label(egui::RichText::new(format!("{:02}", idx + 1)).size(11.5).color(MUTED));
                            ui.label(egui::RichText::new(self.graph.locations[pid].name).size(13.0).color(INK));
                            ui.label(
                                egui::RichText::new(format!("第{}层", tr.depths[pid]))
                                    .size(11.5)
                                    .color(PINE),
                            );
                        });
                    }
                });
        }
    }

    fn draw_tour_tab(&mut self, ui: &mut egui::Ui) {
        ui.label(egui::RichText::new("C 档 · 新生多站路线").size(14.0).strong().color(PINE));
        ui.add_space(6.0);
        ui.label(egui::RichText::new("点下方选预设路线，也能点地图加停留点").size(12.0).color(MUTED));
        ui.add_space(6.0);

        for (idx, &(title, desc, _)) in TOUR_PRESETS.iter().enumerate() {
            let active = self.tour_preset_idx == Some(idx);
            let btn = egui::Button::new(
                egui::RichText::new(format!("{title}  ·  {desc}"))
                    .size(12.0)
                    .color(if active { PANEL } else { INK }),
            )
            .fill(if active { PINE } else { SOFT_TINT })
            .rounding(Rounding::same(8.0))
            .min_size(Vec2::new(ui.available_width(), 34.0));
            if ui.add(btn).clicked() {
                self.select_tour_preset(idx);
            }
            ui.add_space(4.0);
        }

        ui.add_space(4.0);
        ui.horizontal(|ui| {
            if ui
                .add(
                    egui::Button::new(egui::RichText::new("清空停留点").size(12.5).color(INK))
                        .fill(SOFT_TINT)
                        .rounding(Rounding::same(8.0))
                        .min_size(Vec2::new(146.0, 32.0)),
                )
                .clicked()
            {
                self.tour_preset_idx = None;
                self.tour_stops.clear();
                self.recompute_tour(false);
            }
            let can_export = self.tour_res.is_some();
            if ui
                .add_enabled(
                    can_export,
                    egui::Button::new(egui::RichText::new("保存 SVG 路线图").size(12.5))
                        .fill(SOFT_TINT)
                        .rounding(Rounding::same(8.0))
                        .min_size(Vec2::new(146.0, 32.0)),
                )
                .clicked()
            {
                self.export_svg_dialog();
            }
        });

        ui.add_space(6.0);
        ui.label(
            egui::RichText::new(&self.status_msg)
                .size(12.0)
                .color(if self.status_error { END_RED } else { MUTED }),
        );
        ui.add_space(6.0);

        if let Some(ref tour) = self.tour_res {
            egui::Frame::none()
                .fill(PAPER)
                .stroke(Stroke::new(1.0_f32, BORDER))
                .rounding(Rounding::same(10.0))
                .inner_margin(Vec2::new(12.0, 10.0))
                .show(ui, |ui| {
                    ui.set_width(ui.available_width());
                    let mins = ((tour.distance as f32) / 75.0).ceil() as u32;
                    ui.horizontal(|ui| {
                        ui.label(egui::RichText::new(format!("{}", tour.distance)).size(28.0).strong().color(INK));
                        ui.label(egui::RichText::new(format!("米 · 约 {mins} 分钟")).size(12.5).color(MUTED));
                    });
                });
            ui.add_space(6.0);
        }

        ui.label(egui::RichText::new("各站顺序和距离").size(12.0).color(MUTED));
        let mut remove_idx: Option<usize> = None;
        egui::ScrollArea::vertical()
            .id_salt("tour_legs_scroll")
            .max_height(ui.available_height())
            .show(ui, |ui| {
                for (i, &pid) in self.tour_stops.iter().enumerate() {
                    ui.horizontal(|ui| {
                        ui.label(
                            egui::RichText::new(format!("第 {} 站", i + 1))
                                .size(12.0)
                                .strong()
                                .color(PINE),
                        );
                        ui.label(
                            egui::RichText::new(self.graph.locations[pid].name)
                                .size(13.0)
                                .color(INK),
                        );
                        if ui.small_button("×").clicked() {
                            remove_idx = Some(i);
                        }
                    });
                    if let Some(ref tour) = self.tour_res {
                        if let Some(leg) = tour.legs.get(i) {
                            let names: Vec<&str> = leg
                                .path
                                .iter()
                                .map(|&id| self.graph.locations[id].name)
                                .collect();
                            ui.label(
                                egui::RichText::new(format!("  ↓ {} 米，经 {}", leg.distance, names.join(" → ")))
                                    .size(11.5)
                                    .color(MUTED),
                            );
                        }
                    }
                }
            });
        if let Some(idx) = remove_idx {
            self.tour_preset_idx = None;
            self.tour_stops.remove(idx);
            self.recompute_tour(false);
        }
    }

    fn draw_map_area(&mut self, ui: &mut egui::Ui, ctx: &egui::Context) {
        // 顶部标题与缩放控制条
        ui.horizontal(|ui| {
            ui.vertical(|ui| {
                ui.label(egui::RichText::new("把校园，慢慢走一遍。").size(22.0).strong().color(INK));
                ui.label(
                    egui::RichText::new("95 处地点 · 119 条路 · 点圆点选点 · 滚轮缩放 · 按住拖动")
                        .size(12.0)
                        .color(MUTED),
                );
            });
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if ui
                    .add(
                        egui::Button::new(egui::RichText::new("聚焦路线").size(12.5))
                            .fill(PANEL)
                            .rounding(Rounding::same(6.0)),
                    )
                    .clicked()
                {
                    let pts = match self.tab {
                        TabMode::Route => self.route_res.as_ref().map(|r| r.path.clone()),
                        TabMode::Tour => self.tour_res.as_ref().map(|t| t.full_path.clone()),
                        TabMode::Traversal => None,
                    };
                    if let Some(p) = pts {
                        self.pending_focus_points = Some(p);
                    }
                }
                if ui
                    .add(
                        egui::Button::new(egui::RichText::new("全图").size(12.5))
                            .fill(PANEL)
                            .rounding(Rounding::same(6.0)),
                    )
                    .clicked()
                {
                    self.zoom = 1.0;
                    self.pan = Vec2::ZERO;
                }
                if ui
                    .add(
                        egui::Button::new(egui::RichText::new(" + ").size(13.0))
                            .fill(PANEL)
                            .rounding(Rounding::same(6.0)),
                    )
                    .clicked()
                {
                    self.zoom = (self.zoom * 1.25).clamp(0.7, 5.5);
                }
                ui.label(egui::RichText::new(format!("{:.1}×", self.zoom)).size(12.5).color(INK));
                if ui
                    .add(
                        egui::Button::new(egui::RichText::new(" − ").size(13.0))
                            .fill(PANEL)
                            .rounding(Rounding::same(6.0)),
                    )
                    .clicked()
                {
                    self.zoom = (self.zoom / 1.25).clamp(0.7, 5.5);
                }
            });
        });

        ui.add_space(6.0);

        let footer_h = 54.0;
        let canvas_h = (ui.available_height() - footer_h).max(260.0);
        let (rect, response) = ui.allocate_exact_size(
            Vec2::new(ui.available_width(), canvas_h),
            Sense::click_and_drag(),
        );

        let unit = (rect.width() / WIDTH).min(rect.height() / HEIGHT) * 0.96;

        // 处理待聚焦路线视野
        if let Some(ids) = self.pending_focus_points.take() {
            if !ids.is_empty() {
                let mut min_x = f32::INFINITY;
                let mut max_x = f32::NEG_INFINITY;
                let mut min_y = f32::INFINITY;
                let mut max_y = f32::NEG_INFINITY;
                for &id in &ids {
                    let (x, y) = PLACES[id];
                    min_x = min_x.min(x);
                    max_x = max_x.max(x);
                    min_y = min_y.min(y);
                    max_y = max_y.max(y);
                }
                let span_x = (max_x - min_x).max(260.0);
                let span_y = (max_y - min_y).max(200.0);
                let fit_z = ((rect.width() * 0.72) / (span_x * unit))
                    .min((rect.height() * 0.72) / (span_y * unit))
                    .clamp(1.0, 2.6);
                self.zoom = fit_z;
                let cx = (min_x + max_x) * 0.5 - WIDTH * 0.5;
                let cy = (min_y + max_y) * 0.5 - HEIGHT * 0.5;
                self.pan = Vec2::new(cx, cy);
            }
        }

        let scale = unit * self.zoom;
        let center = rect.center();
        let map_center = Vec2::new(WIDTH * 0.5, HEIGHT * 0.5) + self.pan;

        let to_screen = |mx: f32, my: f32| -> Pos2 {
            Pos2::new(
                center.x + (mx - map_center.x) * scale,
                center.y + (my - map_center.y) * scale,
            )
        };
        let to_map = |sp: Pos2| -> (f32, f32) {
            (
                map_center.x + (sp.x - center.x) / scale,
                map_center.y + (sp.y - center.y) / scale,
            )
        };

        // 鼠标滚轮缩放（以指针位置为中心）
        if response.hovered() {
            let scroll = ctx.input(|i| i.raw_scroll_delta.y);
            if scroll.abs() > 0.1 {
                if let Some(pointer) = ctx.input(|i| i.pointer.hover_pos()) {
                    let before = to_map(pointer);
                    let factor = if scroll > 0.0 { 1.15 } else { 1.0 / 1.15 };
                    let new_zoom = (self.zoom * factor).clamp(0.7, 5.5);
                    self.zoom = new_zoom;
                    let new_scale = unit * self.zoom;
                    let new_mc_x = before.0 - (pointer.x - center.x) / new_scale;
                    let new_mc_y = before.1 - (pointer.y - center.y) / new_scale;
                    self.pan = Vec2::new(new_mc_x - WIDTH * 0.5, new_mc_y - HEIGHT * 0.5);
                }
            }
        }

        // 平移与双击复位
        if response.dragged_by(egui::PointerButton::Primary)
            || response.dragged_by(egui::PointerButton::Secondary)
        {
            let delta = response.drag_delta();
            self.pan -= delta / scale;
        }
        if response.double_clicked() {
            self.zoom = 1.0;
            self.pan = Vec2::ZERO;
        }

        // 悬停探测与点击选点
        self.hovered = None;
        if let Some(pointer) = response.hover_pos() {
            let mut best_id = None;
            let mut best_d2 = 18.0_f32 * 18.0;
            for (id, &(mx, my)) in PLACES.iter().enumerate() {
                let sp = to_screen(mx, my);
                let d2 = (sp.x - pointer.x).powi(2) + (sp.y - pointer.y).powi(2);
                if d2 < best_d2 {
                    best_d2 = d2;
                    best_id = Some(id);
                }
            }
            self.hovered = best_id;
            if response.clicked() {
                if let Some(id) = best_id {
                    self.handle_map_pick(id);
                }
            }
        }

        // 遍历动画步进
        if self.tab == TabMode::Traversal && self.trav_playing {
            if let Some(ref tr) = self.trav_res {
                if self.trav_step < tr.order.len() {
                    if self.trav_last_tick.elapsed() >= Duration::from_millis(70) {
                        self.trav_step += 1;
                        self.trav_last_tick = Instant::now();
                    }
                    ctx.request_repaint_after(Duration::from_millis(70));
                } else {
                    self.trav_playing = false;
                }
            }
        }

        // 开始绘制地图画布
        let painter = ui.painter_at(rect);
        painter.rect_filled(rect, Rounding::same(6.0), PAPER_SOFT);
        painter.rect_stroke(rect, Rounding::same(6.0), Stroke::new(1.0_f32, BORDER));

        let draw_mesh = |poly: &TriangulatedPoly, fill: Color32| {
            if poly.indices.is_empty() {
                return;
            }
            let mut mesh = Mesh::default();
            for &(x, y) in &poly.vertices {
                mesh.colored_vertex(to_screen(x, y), fill);
            }
            mesh.indices.extend_from_slice(&poly.indices);
            painter.add(Shape::mesh(mesh));
        };

        let draw_outline = |poly: &TriangulatedPoly, stroke_color: Color32, w: f32| {
            if poly.vertices.len() < 3 {
                return;
            }
            let pts: Vec<Pos2> = poly.vertices.iter().map(|&(x, y)| to_screen(x, y)).collect();
            painter.add(Shape::closed_line(pts, Stroke::new(w, stroke_color)));
        };

        draw_mesh(&self.meshes.land, LAND);
        for g in &self.meshes.groves {
            draw_mesh(g, GROVE);
        }
        for w in &self.meshes.waters {
            draw_mesh(w, WATER);
            draw_outline(w, WATER_EDGE, (1.0 * scale).max(0.7));
        }
        for c in &self.meshes.courts {
            draw_mesh(c, COURT);
            draw_outline(c, COURT_EDGE, (0.9 * scale).max(0.6));
        }
        for b in &self.meshes.buildings {
            draw_mesh(b, BUILDING);
            draw_outline(b, BUILDING_EDGE, (0.7 * scale).max(0.5));
        }

        // 绘制支路与主干道
        for pass_kind in [0u8, 1u8] {
            for &(kind, pts) in ROADS {
                if kind != pass_kind || pts.len() < 2 {
                    continue;
                }
                let s_pts: Vec<Pos2> = pts.iter().map(|&(x, y)| to_screen(x, y)).collect();
                let (ec, fc, ew, fw) = if kind == 1 {
                    (ROAD_EDGE, ROAD, (8.2 * scale).max(2.0), (5.8 * scale).max(1.2))
                } else {
                    (LANE_EDGE, LANE, (3.6 * scale).max(1.2), (2.0 * scale).max(0.8))
                };
                painter.add(Shape::line(s_pts.clone(), Stroke::new(ew, ec)));
                painter.add(Shape::line(s_pts, Stroke::new(fw, fc)));
            }
        }

        // 校界松绿外框
        draw_outline(&self.meshes.land, PINE, (2.6 * scale).max(1.6));

        // 叠加遍历树边或贴路导航线
        match self.tab {
            TabMode::Route => {
                self.paint_route_overlay(&painter, &to_screen, &self.route_geom, &self.route_connectors);
            }
            TabMode::Tour => {
                self.paint_route_overlay(&painter, &to_screen, &self.tour_geom, &self.tour_connectors);
            }
            TabMode::Traversal => {
                if let Some(ref tr) = self.trav_res {
                    let shown = self.trav_step.min(tr.order.len());
                    let mut active_set = [false; N];
                    for &u in tr.order.iter().take(shown) {
                        active_set[u] = true;
                    }
                    for &(u, v) in &tr.tree_edges {
                        if active_set[u] && active_set[v] {
                            let pa = to_screen(PLACES[u].0, PLACES[u].1);
                            let pb = to_screen(PLACES[v].0, PLACES[v].1);
                            painter.line_segment([pa, pb], Stroke::new(2.2_f32, PINE));
                        }
                    }
                }
            }
        }

        // 确定需要高亮的节点集合
        let mut highlighted = [false; N];
        if self.tab == TabMode::Route {
            if let Some(ref r) = self.route_res {
                for &id in &r.path {
                    highlighted[id] = true;
                }
            }
        } else if self.tab == TabMode::Tour {
            if let Some(ref t) = self.tour_res {
                for &id in &t.full_path {
                    highlighted[id] = true;
                }
            }
        } else if self.tab == TabMode::Traversal {
            if let Some(ref tr) = self.trav_res {
                for &id in tr.order.iter().take(self.trav_step.min(tr.order.len())) {
                    highlighted[id] = true;
                }
            }
        }

        // 确定带有起终点/停留序号徽章的地点，标签右移避让，防止圆章压字
        let mut has_badge = [false; N];
        match self.tab {
            TabMode::Route => {
                if let Some(sid) = self.route_start_id {
                    has_badge[sid] = true;
                }
                if let Some(eid) = self.route_end_id {
                    has_badge[eid] = true;
                }
            }
            TabMode::Tour => {
                for &sid in &self.tour_stops {
                    has_badge[sid] = true;
                }
            }
            TabMode::Traversal => {
                if let Some(ref tr) = self.trav_res {
                    if let Some(&sid) = tr.order.first() {
                        has_badge[sid] = true;
                    }
                }
            }
        }

        // 绘制 95 地点圆点与智能分层标签
        let show_all_labels = self.zoom >= 1.45;
        for lbl in &self.labels {
            let (mx, my) = PLACES[lbl.id];
            let sp = to_screen(mx, my);
            if !rect.contains(sp) {
                continue;
            }
            let is_hover = self.hovered == Some(lbl.id);
            let is_hi = highlighted[lbl.id];
            let r = if is_hover {
                6.2
            } else if is_hi {
                4.8
            } else if lbl.priority {
                4.0
            } else {
                3.0
            };
            let dot_fill = if is_hover || (self.tab == TabMode::Traversal && is_hi) {
                PINE
            } else if is_hi {
                ROUTE
            } else {
                INK
            };
            painter.circle_filled(sp, r, dot_fill);
            painter.circle_stroke(sp, r, Stroke::new(1.4_f32, PANEL));

            if show_all_labels || lbl.priority || is_hover || is_hi || has_badge[lbl.id] {
                let mut lpos = to_screen(lbl.x, lbl.y);
                if has_badge[lbl.id] {
                    lpos = Pos2::new(sp.x + 15.0, sp.y - 2.0);
                }
                let font_size = if is_hover || is_hi || has_badge[lbl.id] { 13.0 } else { 11.5 };
                let text_color = if is_hover { PINE } else { INK };
                if has_badge[lbl.id] {
                    // 带徽章的地点：标签一律排在徽章右侧，并垫一块半透明底色，避免被徽章或路线压住
                    let font = FontId::proportional(font_size);
                    let galley = painter.layout_no_wrap(lbl.text.to_owned(), font.clone(), text_color);
                    let size = galley.size();
                    let bg = egui::Rect::from_min_max(
                        Pos2::new(lpos.x - 3.0, lpos.y - size.y / 2.0 - 1.0),
                        Pos2::new(lpos.x + size.x + 3.0, lpos.y + size.y / 2.0 + 1.0),
                    );
                    painter.rect_filled(bg, 3.0, Color32::from_rgba_premultiplied(250, 252, 255, 214));
                    painter.galley(Pos2::new(lpos.x, lpos.y - size.y / 2.0), galley, text_color);
                } else {
                    painter.text(lpos, Align2::LEFT_CENTER, lbl.text, FontId::proportional(font_size), text_color);
                }
            }
        }

        for &(name, gx, gy) in GATE_MARKS {
            let sp = to_screen(gx, gy);
            if rect.contains(sp) {
                painter.circle_filled(sp, 4.4, PINE);
                painter.circle_stroke(sp, 4.4, Stroke::new(1.6_f32, PANEL));
                painter.text(
                    Pos2::new(sp.x + 8.0, sp.y),
                    Align2::LEFT_CENTER,
                    name,
                    FontId::proportional(12.5),
                    PINE,
                );
            }
        }

        // 起终点或导游序号大徽章
        match self.tab {
            TabMode::Route => {
                if let Some(sid) = self.route_start_id {
                    self.paint_badge(&painter, to_screen(PLACES[sid].0, PLACES[sid].1), "起", PINE);
                }
                if let Some(eid) = self.route_end_id {
                    self.paint_badge(&painter, to_screen(PLACES[eid].0, PLACES[eid].1), "终", END_RED);
                }
            }
            TabMode::Tour => {
                for (i, &sid) in self.tour_stops.iter().enumerate() {
                    let bg = if i == 0 {
                        PINE
                    } else if i + 1 == self.tour_stops.len() {
                        END_RED
                    } else {
                        ROUTE
                    };
                    self.paint_badge(
                        &painter,
                        to_screen(PLACES[sid].0, PLACES[sid].1),
                        &format!("{}", i + 1),
                        bg,
                    );
                }
            }
            TabMode::Traversal => {
                if let Some(ref tr) = self.trav_res {
                    if let Some(&sid) = tr.order.first() {
                        self.paint_badge(&painter, to_screen(PLACES[sid].0, PLACES[sid].1), "起", PINE);
                    }
                }
            }
        }

        // 底部地点详情状态栏
        ui.add_space(6.0);
        egui::Frame::none()
            .fill(PANEL)
            .stroke(Stroke::new(1.0_f32, BORDER))
            .rounding(Rounding::same(6.0))
            .inner_margin(Vec2::new(12.0, 8.0))
            .show(ui, |ui| {
                ui.set_width(ui.available_width());
                if let Some(hid) = self.hovered {
                    let loc = self.graph.locations[hid];
                    let (cat, _) = place_category(hid, loc.name);
                    let adj_names: Vec<&str> = self
                        .graph
                        .neighbors(hid)
                        .iter()
                        .take(5)
                        .map(|&(nid, _)| self.graph.locations[nid].name)
                        .collect();
                    ui.label(
                        egui::RichText::new(format!(
                            "{:02} · {} [{}] ｜ {}（直连：{}）",
                            loc.id,
                            loc.name,
                            cat,
                            loc.description,
                            adj_names.join("、")
                        ))
                        .size(12.5)
                        .color(INK),
                    );
                } else {
                    ui.label(
                        egui::RichText::new(
                            "鼠标停在圆点上就能看简介和直连路，滚轮放大可显示全部 95 处地名",
                        )
                        .size(12.0)
                        .color(MUTED),
                    );
                }
            });
    }

    fn paint_route_overlay(
        &self,
        painter: &egui::Painter,
        to_screen: &dyn Fn(f32, f32) -> Pos2,
        pts: &[(f32, f32)],
        connectors: &[((f32, f32), (f32, f32))],
    ) {
        if pts.len() >= 2 {
            let s_pts: Vec<Pos2> = pts.iter().map(|&(x, y)| to_screen(x, y)).collect();
            painter.add(Shape::line(s_pts.clone(), Stroke::new(7.5_f32, PANEL)));
            painter.add(Shape::line(s_pts, Stroke::new(3.8_f32, ROUTE)));
        }
        for &((ax, ay), (bx, by)) in connectors {
            let pa = to_screen(ax, ay);
            let pb = to_screen(bx, by);
            for seg in Shape::dashed_line(&[pa, pb], Stroke::new(2.2_f32, ROUTE), 6.0, 4.0) {
                painter.add(seg);
            }
        }
    }

    fn paint_badge(&self, painter: &egui::Painter, center: Pos2, label: &str, fill: Color32) {
        painter.circle_filled(center, 11.5, fill);
        painter.circle_stroke(center, 11.5, Stroke::new(2.2_f32, PANEL));
        painter.text(
            center,
            Align2::CENTER_CENTER,
            label,
            FontId::proportional(11.5),
            PANEL,
        );
    }
}

impl eframe::App for CampusApp {
    fn update(&mut self, ctx: &egui::Context, _frame: &mut eframe::Frame) {
        egui::SidePanel::left("control_panel")
            .exact_width(340.0)
            .resizable(false)
            .frame(
                egui::Frame::none()
                    .fill(PANEL)
                    .stroke(Stroke::new(1.0_f32, BORDER))
                    .inner_margin(Vec2::new(16.0, 14.0)),
            )
            .show(ctx, |ui| {
                self.draw_sidebar(ui);
            });

        egui::CentralPanel::default()
            .frame(
                egui::Frame::none()
                    .fill(PAPER)
                    .inner_margin(Vec2::new(16.0, 14.0)),
            )
            .show(ctx, |ui| {
                self.draw_map_area(ui, ctx);
            });
    }
}

fn install_chinese_font(ctx: &egui::Context) {
    let mut fonts = FontDefinitions::default();
    let candidates = [
        std::path::PathBuf::from(std::env::var_os("SystemRoot").unwrap_or_default()).join("Fonts").join("msyh.ttc"),
        std::path::PathBuf::from(std::env::var_os("SystemRoot").unwrap_or_default()).join("Fonts").join("msyh.ttf"),
        std::path::PathBuf::from(std::env::var_os("SystemRoot").unwrap_or_default()).join("Fonts").join("simhei.ttf"),
        std::path::PathBuf::from(std::env::var_os("SystemRoot").unwrap_or_default()).join("Fonts").join("simsun.ttc"),
    ];
    for path in candidates {
        if let Ok(bytes) = std::fs::read(path) {
            fonts
                .font_data
                .insert("win_cjk".to_owned(), FontData::from_owned(bytes));
            fonts
                .families
                .entry(FontFamily::Proportional)
                .or_default()
                .insert(0, "win_cjk".to_owned());
            fonts
                .families
                .entry(FontFamily::Monospace)
                .or_default()
                .insert(0, "win_cjk".to_owned());
            break;
        }
    }
    ctx.set_fonts(fonts);
}

fn apply_warm_theme(ctx: &egui::Context) {
    let mut visuals = egui::Visuals::light();
    visuals.panel_fill = PANEL;
    visuals.window_fill = PAPER;
    visuals.extreme_bg_color = PANEL;
    visuals.widgets.noninteractive.bg_fill = PAPER_SOFT;
    visuals.widgets.inactive.bg_fill = SOFT_TINT;
    visuals.widgets.inactive.fg_stroke = Stroke::new(1.0_f32, INK);
    visuals.widgets.hovered.bg_fill = GROVE;
    visuals.widgets.hovered.fg_stroke = Stroke::new(1.0_f32, INK);
    visuals.widgets.active.bg_fill = Color32::from_rgb(207, 224, 240);
    visuals.selection.bg_fill = PINE;
    visuals.selection.stroke = Stroke::new(1.0_f32, PANEL);
    visuals.widgets.inactive.rounding = Rounding::same(8.0);
    visuals.widgets.hovered.rounding = Rounding::same(8.0);
    visuals.widgets.active.rounding = Rounding::same(8.0);
    ctx.set_visuals(visuals);
}
