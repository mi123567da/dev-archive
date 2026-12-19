//! 高清矢量 SVG 导出：与主画布共享同一份校园底图与贴路几何。

use std::fmt::Write as _;

use crate::graph::CampusGraph;
use crate::map_data::{
    BOUNDARY, BUILDINGS, GATE_MARKS, GREEN, HEIGHT, PITCH, PLACES, ROADS, WATER, WIDTH,
};
use crate::router::LabelPlacement;

fn fmt_pts(pts: &[(f32, f32)]) -> String {
    let mut s = String::new();
    for (i, &(x, y)) in pts.iter().enumerate() {
        if i > 0 {
            s.push(' ');
        }
        let _ = write!(s, "{x:.1},{y:.1}");
    }
    s
}

pub fn export_route_svg(
    graph: &CampusGraph,
    labels: &[LabelPlacement],
    route_pts: &[(f32, f32)],
    connectors: &[((f32, f32), (f32, f32))],
    waypoint_ids: &[usize],
    title: &str,
    distance: u32,
) -> String {
    let mut svg = String::with_capacity(64 * 1024);
    let _ = writeln!(
        svg,
        r##"<?xml version="1.0" encoding="utf-8"?>
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}" width="{w}" height="{h}">
  <rect width="{w}" height="{h}" fill="#eef3f8"/>
  <polygon points="{land}" fill="#f3f7f2"/>"##,
        w = WIDTH as u32,
        h = HEIGHT as u32,
        land = fmt_pts(BOUNDARY)
    );

    for ring in GREEN {
        let _ = writeln!(
            svg,
            r##"  <polygon points="{}" fill="#d8ead8"/>"##,
            fmt_pts(ring)
        );
    }
    for ring in WATER {
        let _ = writeln!(
            svg,
            r##"  <polygon points="{}" fill="#a9d6e5" stroke="#6ea8be" stroke-width="1.2"/>"##,
            fmt_pts(ring)
        );
    }
    for ring in PITCH {
        let _ = writeln!(
            svg,
            r##"  <polygon points="{}" fill="#cbe2cc" stroke="#a6cca8" stroke-width="1.0"/>"##,
            fmt_pts(ring)
        );
    }
    for ring in BUILDINGS {
        let _ = writeln!(
            svg,
            r##"  <polygon points="{}" fill="#e2e8f0" stroke="#cbd5e1" stroke-width="0.7"/>"##,
            fmt_pts(ring)
        );
    }

    for &(kind, pts) in ROADS {
        let wide = kind == 1;
        let p = fmt_pts(pts);
        let edge = if wide { "#cbd5e1" } else { "#dbe3ec" };
        let ew = if wide { "8.5" } else { "3.8" };
        let fill = if wide { "#ffffff" } else { "#f8fafc" };
        let fw = if wide { "6.0" } else { "2.2" };
        let _ = writeln!(
            svg,
            r##"  <polyline points="{p}" fill="none" stroke="{edge}" stroke-width="{ew}" stroke-linecap="round" stroke-linejoin="round"/>"##
        );
        let _ = writeln!(
            svg,
            r##"  <polyline points="{p}" fill="none" stroke="{fill}" stroke-width="{fw}" stroke-linecap="round" stroke-linejoin="round"/>"##
        );
    }

    let _ = writeln!(
        svg,
        r##"  <polygon points="{}" fill="none" stroke="#1e4e79" stroke-width="3.0" stroke-linejoin="round"/>"##,
        fmt_pts(BOUNDARY)
    );

    if !route_pts.is_empty() {
        let p = fmt_pts(route_pts);
        let _ = writeln!(
            svg,
            r##"  <polyline points="{p}" fill="none" stroke="#ffffff" stroke-width="9.0" stroke-linecap="round" stroke-linejoin="round" stroke-opacity="0.92"/>"##
        );
        let _ = writeln!(
            svg,
            r##"  <polyline points="{p}" fill="none" stroke="#e05a2b" stroke-width="4.5" stroke-linecap="round" stroke-linejoin="round"/>"##
        );
    }
    for &((ax, ay), (bx, by)) in connectors {
        let _ = writeln!(
            svg,
            r##"  <line x1="{ax:.1}" y1="{ay:.1}" x2="{bx:.1}" y2="{by:.1}" stroke="#e05a2b" stroke-width="2.6" stroke-dasharray="6 6" stroke-linecap="round" opacity="0.7"/>"##
        );
    }

    for lbl in labels {
        let (x, y) = PLACES[lbl.id];
        let lx = lbl.x;
        let ly = lbl.y + 5.0;
        let t = lbl.text;
        let _ = writeln!(
            svg,
            r##"  <circle cx="{x:.1}" cy="{y:.1}" r="3.4" fill="#1e293b" stroke="#ffffff" stroke-width="1.6"/>"##
        );
        let _ = writeln!(
            svg,
            r##"  <text x="{lx:.1}" y="{ly:.1}" font-family="Microsoft YaHei, sans-serif" font-size="14" font-weight="600" fill="#1e293b" stroke="#f3f7f2" stroke-width="3" paint-order="stroke">{t}</text>"##
        );
    }

    for &(name, gx, gy) in GATE_MARKS {
        let tx = gx + 12.0;
        let ty = gy + 5.0;
        let _ = writeln!(
            svg,
            r##"  <circle cx="{gx:.1}" cy="{gy:.1}" r="4.2" fill="#1e4e79" stroke="#ffffff" stroke-width="1.8"/>"##
        );
        let _ = writeln!(
            svg,
            r##"  <text x="{tx:.1}" y="{ty:.1}" font-family="Microsoft YaHei, sans-serif" font-size="14" font-weight="600" fill="#1e4e79" stroke="#f3f7f2" stroke-width="3" paint-order="stroke">{name}</text>"##
        );
    }

    for (idx, &pid) in waypoint_ids.iter().enumerate() {
        let (wx, wy) = PLACES[pid];
        let fill = if idx == 0 {
            "#1e4e79"
        } else if idx + 1 == waypoint_ids.len() {
            "#c0392b"
        } else {
            "#e05a2b"
        };
        let _ = writeln!(
            svg,
            r##"  <circle cx="{wx:.1}" cy="{wy:.1}" r="7.5" fill="{fill}" stroke="#ffffff" stroke-width="2.5"/>"##
        );
    }

    let cx = WIDTH / 2.0;
    let fy = HEIGHT - 40.0;
    let n = graph.locations.len();
    let _ = writeln!(
        svg,
        r##"  <text x="{cx:.0}" y="58" text-anchor="middle" font-family="Microsoft YaHei, sans-serif" font-size="22" font-weight="700" fill="#1e293b">{title}　{distance} 米</text>"##
    );
    let _ = writeln!(
        svg,
        r##"  <text x="52" y="{fy:.0}" font-family="Microsoft YaHei, sans-serif" font-size="13" fill="#64748b">示例大学示例校区步行导览图 · 共 {n} 处地点</text>
</svg>"##
    );
    svg
}
