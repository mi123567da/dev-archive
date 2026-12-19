//! 矢量地图几何预处理（earcutr 凹多边形三角剖分）、路网 A* 贴路引擎与防重叠标注算法。

use std::cmp::Ordering;
use std::collections::{BinaryHeap, HashMap};

use crate::graph::{CampusGraph, N};
use crate::map_data::{BOUNDARY, BUILDINGS, GREEN, HEIGHT, PITCH, PLACES, ROADS, WATER, WIDTH};

pub struct TriangulatedPoly {
    pub vertices: Vec<(f32, f32)>,
    pub indices: Vec<u32>,
}

pub struct SceneMeshes {
    pub land: TriangulatedPoly,
    pub groves: Vec<TriangulatedPoly>,
    pub waters: Vec<TriangulatedPoly>,
    pub courts: Vec<TriangulatedPoly>,
    pub buildings: Vec<TriangulatedPoly>,
}

fn triangulate_ring(ring: &[(f32, f32)]) -> TriangulatedPoly {
    let mut pts: Vec<(f32, f32)> = ring.to_vec();
    if pts.len() >= 2 {
        let first = pts[0];
        let last = pts[pts.len() - 1];
        if (first.0 - last.0).abs() < 0.01 && (first.1 - last.1).abs() < 0.01 {
            pts.pop();
        }
    }
    if pts.len() < 3 {
        return TriangulatedPoly {
            vertices: Vec::new(),
            indices: Vec::new(),
        };
    }
    let mut flat = Vec::with_capacity(pts.len() * 2);
    for &(x, y) in &pts {
        flat.push(x as f64);
        flat.push(y as f64);
    }
    let idx = earcutr::earcut(&flat, &[], 2).unwrap_or_default();
    let indices = idx.into_iter().map(|i| i as u32).collect();
    TriangulatedPoly {
        vertices: pts,
        indices,
    }
}

impl SceneMeshes {
    pub fn build() -> Self {
        Self {
            land: triangulate_ring(BOUNDARY),
            groves: GREEN.iter().map(|r| triangulate_ring(r)).collect(),
            waters: WATER.iter().map(|r| triangulate_ring(r)).collect(),
            courts: PITCH.iter().map(|r| triangulate_ring(r)).collect(),
            buildings: BUILDINGS.iter().map(|r| triangulate_ring(r)).collect(),
        }
    }
}

#[derive(Copy, Clone)]
struct OrdF32(f32);

impl PartialEq for OrdF32 {
    fn eq(&self, other: &Self) -> bool {
        self.0.to_bits() == other.0.to_bits()
    }
}
impl Eq for OrdF32 {}

impl PartialOrd for OrdF32 {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

impl Ord for OrdF32 {
    fn cmp(&self, other: &Self) -> Ordering {
        // 小顶堆反转比较
        other.0.total_cmp(&self.0)
    }
}

#[derive(Copy, Clone, Eq, PartialEq)]
struct AStarState {
    f_score: OrdF32,
    g_score: OrdF32,
    node: usize,
}

impl Ord for AStarState {
    fn cmp(&self, other: &Self) -> Ordering {
        self.f_score
            .cmp(&other.f_score)
            .then_with(|| self.node.cmp(&other.node))
    }
}

impl PartialOrd for AStarState {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

pub struct RoadNetwork {
    pub coords: Vec<(f32, f32)>,
    pub adj: Vec<Vec<(usize, f32)>>,
}

#[inline]
fn dist_2d(a: (f32, f32), b: (f32, f32)) -> f32 {
    (a.0 - b.0).hypot(a.1 - b.1)
}

fn polyline_len(pts: &[(f32, f32)]) -> f32 {
    pts.windows(2).map(|w| dist_2d(w[0], w[1])).sum()
}

/// 相距不超过该值的道路顶点并成同一个路网节点。
const MERGE_TOL: f32 = 1.0;
/// 每个途径点参与吸附的最近候选节点个数。
const SNAP_CANDIDATES: usize = 5;
/// 途径点与最近路网节点超过该距离时视为无法吸附。
const SNAP_LIMIT: f32 = 120.0;
/// 绕路保护：单腿路网路径超过 max(DETOUR_FACTOR × 直线距离, 直线距离 + DETOUR_SLACK) 时改为直连短接。
const DETOUR_FACTOR: f32 = 2.2;
const DETOUR_SLACK: f32 = 60.0;
/// 途径点离绘制折线超过该距离时补一条短接虚线。
const CONNECT_MIN: f32 = 3.0;
/// 折线去重与折返判定用的坐标容差。
const DEDUP_EPS: f32 = 0.5;
/// 逐级放大的补桥阈值，最后一级不限距离，保证全图连通。
const BRIDGE_THRESHOLDS: [f32; 5] = [16.0, 32.0, 64.0, 128.0, f32::INFINITY];

fn get_or_insert_node(
    pt: (f32, f32),
    grid: &mut HashMap<(i32, i32), Vec<usize>>,
    coords: &mut Vec<(f32, f32)>,
    adj: &mut Vec<Vec<(usize, f32)>>,
) -> usize {
    let cx = (pt.0 / MERGE_TOL).floor() as i32;
    let cy = (pt.1 / MERGE_TOL).floor() as i32;
    for dx in -1..=1 {
        for dy in -1..=1 {
            if let Some(members) = grid.get(&(cx + dx, cy + dy)) {
                for &i in members {
                    if dist_2d(coords[i], pt) <= MERGE_TOL {
                        return i;
                    }
                }
            }
        }
    }
    let id = coords.len();
    coords.push(pt);
    adj.push(Vec::new());
    grid.entry((cx, cy)).or_default().push(id);
    id
}

struct UnionFind {
    parent: Vec<usize>,
}

impl UnionFind {
    fn new(n: usize) -> Self {
        Self {
            parent: (0..n).collect(),
        }
    }

    fn find(&mut self, mut x: usize) -> usize {
        while self.parent[x] != x {
            self.parent[x] = self.parent[self.parent[x]];
            x = self.parent[x];
        }
        x
    }

    fn union(&mut self, a: usize, b: usize) -> bool {
        let ra = self.find(a);
        let rb = self.find(b);
        if ra == rb {
            return false;
        }
        self.parent[ra] = rb;
        true
    }
}

/// 找出分属不同连通分量、相距不超过 threshold 的节点对（threshold 为无穷大时不限距离）。
fn candidate_bridges(
    coords: &[(f32, f32)],
    uf: &mut UnionFind,
    threshold: f32,
) -> Vec<(f32, usize, usize)> {
    let n = coords.len();
    let mut out = Vec::new();
    if threshold.is_finite() {
        let mut buckets: HashMap<(i32, i32), Vec<usize>> = HashMap::new();
        for (i, &(x, y)) in coords.iter().enumerate() {
            buckets
                .entry(((x / threshold).floor() as i32, (y / threshold).floor() as i32))
                .or_default()
                .push(i);
        }
        for (&(cx, cy), members) in &buckets {
            for dx in -1..=1 {
                for dy in -1..=1 {
                    let Some(others) = buckets.get(&(cx + dx, cy + dy)) else {
                        continue;
                    };
                    for &i in members {
                        for &j in others {
                            if i < j && uf.find(i) != uf.find(j) {
                                let gap = dist_2d(coords[i], coords[j]);
                                if gap <= threshold {
                                    out.push((gap, i, j));
                                }
                            }
                        }
                    }
                }
            }
        }
    } else {
        for i in 0..n {
            for j in i + 1..n {
                if uf.find(i) != uf.find(j) {
                    out.push((dist_2d(coords[i], coords[j]), i, j));
                }
            }
        }
    }
    out
}

/// 单个腿的绘制方案：贴路折线，以及是否触发绕路保护、需要改为直连短接。
struct LegPlan {
    pts: Vec<(f32, f32)>,
    direct: bool,
}

impl RoadNetwork {
    pub fn build() -> Self {
        let mut grid: HashMap<(i32, i32), Vec<usize>> = HashMap::new();
        let mut coords: Vec<(f32, f32)> = Vec::new();
        let mut adj: Vec<Vec<(usize, f32)>> = Vec::new();

        for &(_kind, pts) in ROADS {
            let mut prev: Option<usize> = None;
            for &pt in pts {
                let cur = get_or_insert_node(pt, &mut grid, &mut coords, &mut adj);
                if let Some(p) = prev {
                    if p != cur {
                        let w = dist_2d(coords[p], coords[cur]);
                        adj[p].push((cur, w));
                        adj[cur].push((p, w));
                    }
                }
                prev = Some(cur);
            }
        }

        // 并查集 + 迭代补桥：阈值 16→32→64→128→不限。每一轮找出相距在阈值内、分属不同分量的节点对，
        // 按距离从小到大（Kruskal 式）连成桥边（权 = 实际距离），重算分量，直到该阈值下没有可补的。
        let n = coords.len();
        let mut uf = UnionFind::new(n);
        for threshold in BRIDGE_THRESHOLDS {
            loop {
                let mut cand = candidate_bridges(&coords, &mut uf, threshold);
                cand.sort_by(|a, b| {
                    a.0.total_cmp(&b.0)
                        .then_with(|| a.1.cmp(&b.1))
                        .then_with(|| a.2.cmp(&b.2))
                });
                let mut added = 0usize;
                for (gap, i, j) in cand {
                    if uf.union(i, j) {
                        adj[i].push((j, gap));
                        adj[j].push((i, gap));
                        added += 1;
                    }
                }
                if added == 0 {
                    break;
                }
            }
        }

        Self { coords, adj }
    }

    /// 欧氏距离下离 pt 最近的至多 k 个路网节点（距离不超过 limit），按距离升序。
    fn nearest_candidates(&self, pt: (f32, f32), k: usize, limit: f32) -> Vec<(f32, usize)> {
        let mut all: Vec<(f32, usize)> = self
            .coords
            .iter()
            .enumerate()
            .map(|(i, &c)| (dist_2d(c, pt), i))
            .filter(|&(d, _)| d <= limit)
            .collect();
        all.sort_by(|a, b| a.0.total_cmp(&b.0).then_with(|| a.1.cmp(&b.1)));
        all.truncate(k);
        all
    }

    pub fn nearest_node(&self, pt: (f32, f32), limit: f32) -> Option<usize> {
        self.nearest_candidates(pt, 1, limit).first().map(|&(_, i)| i)
    }

    pub fn astar(&self, start: usize, goal: usize) -> Option<Vec<usize>> {
        if start == goal {
            return Some(vec![start]);
        }
        let n = self.coords.len();
        let mut g_score = vec![f32::INFINITY; n];
        let mut came: Vec<Option<usize>> = vec![None; n];
        let mut heap = BinaryHeap::new();

        g_score[start] = 0.0;
        heap.push(AStarState {
            f_score: OrdF32(dist_2d(self.coords[start], self.coords[goal])),
            g_score: OrdF32(0.0),
            node: start,
        });

        while let Some(AStarState {
            g_score: OrdF32(so_far),
            node: cur,
            ..
        }) = heap.pop()
        {
            if cur == goal {
                let mut path = vec![cur];
                let mut k = cur;
                while let Some(prev) = came[k] {
                    path.push(prev);
                    k = prev;
                }
                path.reverse();
                return Some(path);
            }
            if so_far > g_score[cur] {
                continue;
            }
            for &(nbr, w) in &self.adj[cur] {
                let cand = so_far + w;
                if cand < g_score[nbr] {
                    g_score[nbr] = cand;
                    came[nbr] = Some(cur);
                    let est = dist_2d(self.coords[nbr], self.coords[goal]);
                    heap.push(AStarState {
                        f_score: OrdF32(cand + est),
                        g_score: OrdF32(cand),
                        node: nbr,
                    });
                }
            }
        }
        None
    }

    /// 为整条途径点序列统一选取吸附节点：每一步的代价 = 途径点到节点的距离 + 实际路网路径长度，用 DP 取总代价最小的组合。
    fn snap_sequence(&self, cands: &[Vec<(f32, usize)>]) -> Option<Vec<usize>> {
        if cands.iter().any(|c| c.is_empty()) {
            return None;
        }
        let mut cost: Vec<f32> = cands[0].iter().map(|&(d, _)| d).collect();
        let mut back: Vec<Vec<Option<usize>>> = Vec::new();
        for t in 1..cands.len() {
            let mut new_cost = vec![f32::INFINITY; cands[t].len()];
            let mut new_back = vec![None; cands[t].len()];
            for (jb, &(db, b)) in cands[t].iter().enumerate() {
                for (ia, &(_, a)) in cands[t - 1].iter().enumerate() {
                    let Some(leg) = self.astar(a, b) else {
                        continue;
                    };
                    let leg_pts: Vec<(f32, f32)> = leg.iter().map(|&k| self.coords[k]).collect();
                    let c = cost[ia] + polyline_len(&leg_pts) + db;
                    if c < new_cost[jb] {
                        new_cost[jb] = c;
                        new_back[jb] = Some(ia);
                    }
                }
            }
            back.push(new_back);
            cost = new_cost;
        }
        let mut idx = (0..cost.len()).min_by(|&p, &q| cost[p].total_cmp(&cost[q]))?;
        if !cost[idx].is_finite() {
            return None;
        }
        let mut nodes = vec![cands[cands.len() - 1][idx].1];
        for t in (1..cands.len()).rev() {
            idx = back[t - 1][idx]?;
            nodes.push(cands[t - 1][idx].1);
        }
        nodes.reverse();
        Some(nodes)
    }

    /// 逐腿规划：吸附节点 + 路网 A* 路径，并标记触发绕路保护、需要改为直连短接的腿。
    fn plan_legs(&self, waypoints: &[(f32, f32)]) -> (Vec<Option<usize>>, Vec<LegPlan>) {
        let cands: Vec<Vec<(f32, usize)>> = waypoints
            .iter()
            .map(|&p| self.nearest_candidates(p, SNAP_CANDIDATES, SNAP_LIMIT))
            .collect();
        let nodes: Vec<Option<usize>> = match self.snap_sequence(&cands) {
            Some(v) => v.into_iter().map(Some).collect(),
            None => waypoints.iter().map(|&p| self.nearest_node(p, SNAP_LIMIT)).collect(),
        };

        let mut legs = Vec::new();
        for i in 0..waypoints.len().saturating_sub(1) {
            let straight = dist_2d(waypoints[i], waypoints[i + 1]);
            let road = match (nodes[i], nodes[i + 1]) {
                (Some(a), Some(b)) => self
                    .astar(a, b)
                    .map(|leg| leg.iter().map(|&k| self.coords[k]).collect::<Vec<_>>()),
                _ => None,
            };
            match road {
                Some(pts) => {
                    // 绕路保护：路网路径远长于两点直线距离时，宁可画短直线
                    let too_long = polyline_len(&pts) > (DETOUR_FACTOR * straight).max(straight + DETOUR_SLACK);
                    legs.push(LegPlan {
                        pts,
                        direct: too_long,
                    });
                }
                None => legs.push(LegPlan {
                    pts: Vec::new(),
                    direct: true,
                }),
            }
        }
        (nodes, legs)
    }

    /// 把有序途径地点序列贴合到实际绘制道路几何上，并返回短接虚线。
    pub fn road_route(
        &self,
        waypoints: &[(f32, f32)],
    ) -> (Vec<(f32, f32)>, Vec<((f32, f32), (f32, f32))>) {
        if waypoints.is_empty() {
            return (Vec::new(), Vec::new());
        }
        let m = waypoints.len();
        let (_nodes, legs) = self.plan_legs(waypoints);

        let mut raw_pts: Vec<(f32, f32)> = Vec::new();
        let mut connectors = Vec::new();
        // 被直连短接腿覆盖的途径点不再另补短接虚线
        let mut covered = vec![false; m];
        for (i, leg) in legs.iter().enumerate() {
            if leg.direct {
                covered[i] = true;
                covered[i + 1] = true;
                // 返回值只有一条连续折线，路线中段的直连腿没有断点可用，画成经过两个途径点的短直线；
                // 位于首尾的直连腿则不进折线，画成起点到终点的短接虚线
                let mid = i > 0 && i + 1 < m - 1;
                if mid {
                    raw_pts.push(waypoints[i]);
                    raw_pts.push(waypoints[i + 1]);
                } else {
                    connectors.push((waypoints[i], waypoints[i + 1]));
                }
            } else {
                raw_pts.extend_from_slice(&leg.pts);
            }
        }
        if raw_pts.is_empty() {
            raw_pts.push(waypoints[0]);
        }

        // 用栈去掉任意长度的原路折返：新点与序列中较早的某点重合时，其后到栈顶的一段是“走出去又回来”的环路，整段删除
        let mut cleaned: Vec<(f32, f32)> = Vec::new();
        for &pt in &raw_pts {
            if cleaned
                .last()
                .is_some_and(|&last| dist_2d(pt, last) < DEDUP_EPS)
            {
                continue;
            }
            let mut hit = None;
            for k in (0..cleaned.len()).rev() {
                if dist_2d(pt, cleaned[k]) < DEDUP_EPS {
                    hit = Some(k);
                    break;
                }
            }
            match hit {
                Some(k) => cleaned.truncate(k + 1),
                None => cleaned.push(pt),
            }
        }

        // 途径点离清洗后的折线太远（吸附节点被当成折返删掉等）时，补一条到折线最近顶点的短接虚线
        for (i, &wp) in waypoints.iter().enumerate() {
            if covered[i] || cleaned.is_empty() {
                continue;
            }
            let mut best = (f32::INFINITY, wp);
            for &v in &cleaned {
                let d = dist_2d(wp, v);
                if d < best.0 {
                    best = (d, v);
                }
            }
            if best.0 > CONNECT_MIN {
                connectors.push((wp, best.1));
            }
        }

        (cleaned, connectors)
    }
}

pub struct LabelPlacement {
    pub id: usize,
    pub x: f32,
    pub y: f32,
    pub text: &'static str,
    pub priority: bool,
}

fn text_width_approx(text: &str, size: f32) -> f32 {
    size * text
        .chars()
        .map(|ch| if ch.is_ascii() { 0.55 } else { 1.0 })
        .sum::<f32>()
}

fn boxes_overlap(a: (f32, f32, f32, f32), b: (f32, f32, f32, f32), pad: f32) -> bool {
    !(a.2 + pad <= b.0 || a.0 - pad >= b.2 || a.3 + pad <= b.1 || a.1 - pad >= b.3)
}

/// 贪心防重叠地名摆放：重点地标优先占位，其余地点避开已占区域。
pub fn compute_place_labels(graph: &CampusGraph, size: f32) -> Vec<LabelPlacement> {
    let is_priority = |id: usize| {
        matches!(
            id,
            0 | 8 | 9 | 42 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 18 | 56 | 83 | 87 | 46 | 43 | 31
        )
    };

    let mut order: Vec<usize> = (0..N).collect();
    order.sort_by_key(|&id| if is_priority(id) { 0 } else { 1 });

    let mut placed_boxes: Vec<(f32, f32, f32, f32)> = Vec::with_capacity(N);
    let mut result = Vec::with_capacity(N);

    for id in order {
        let (x, y) = PLACES[id];
        let text = graph.locations[id].name;
        let w = text_width_approx(text, size);
        let h = size * 1.35;
        let gap = size * 0.5;

        let mut candidates = Vec::with_capacity(40);
        for step in 0..5 {
            let push = gap + (step as f32) * size * 1.1;
            candidates.extend_from_slice(&[
                (x + push, y - h / 2.0),
                (x - push - w, y - h / 2.0),
                (x - w / 2.0, y - push - h),
                (x - w / 2.0, y + push),
                (x + push * 0.75, y - push * 0.75 - h),
                (x - push * 0.75 - w, y - push * 0.75 - h),
                (x + push * 0.75, y + push * 0.75),
                (x - push * 0.75 - w, y + push * 0.75),
            ]);
        }

        let mut best: Option<(f32, f32, f32, f32)> = None;
        let mut fallback: Option<(f32, f32, f32, f32)> = None;
        for (mut left, mut top) in candidates {
            left = left.clamp(6.0, WIDTH - w - 6.0);
            top = top.clamp(6.0, HEIGHT - h - 6.0);
            let bx = (left, top, left + w, top + h);
            if fallback.is_none() {
                fallback = Some(bx);
            }
            if placed_boxes
                .iter()
                .any(|&other| boxes_overlap(bx, other, 1.5))
            {
                continue;
            }
            best = Some(bx);
            break;
        }

        let chosen = best.or(fallback).unwrap();
        placed_boxes.push(chosen);
        result.push(LabelPlacement {
            id,
            x: chosen.0,
            y: (chosen.1 + chosen.3) / 2.0,
            text,
            priority: is_priority(id),
        });
    }

    result.sort_by_key(|l| l.id);
    result
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::algo::dijkstra;
    use crate::graph::{CampusGraph, EDGES, N};
    use std::time::Instant;

    fn place_wps(ids: &[usize]) -> Vec<(f32, f32)> {
        ids.iter().map(|&id| PLACES[id]).collect()
    }

    /// 绘制总像素长度 = 实线折线 + 短接虚线
    fn drawn_len(pts: &[(f32, f32)], conns: &[((f32, f32), (f32, f32))]) -> f32 {
        polyline_len(pts) + conns.iter().map(|&(a, b)| dist_2d(a, b)).sum::<f32>()
    }

    /// 折线里是否有顶点再次出现（即存在 ≥3 个点的原路折返）
    fn revisit_count(pts: &[(f32, f32)]) -> usize {
        let mut count = 0usize;
        for i in 0..pts.len() {
            if pts[..i].iter().any(|&q| dist_2d(q, pts[i]) < DEDUP_EPS) {
                count += 1;
            }
        }
        count
    }

    fn component_count(net: &RoadNetwork) -> usize {
        let mut seen = vec![false; net.coords.len()];
        let mut count = 0usize;
        for start in 0..net.coords.len() {
            if seen[start] {
                continue;
            }
            count += 1;
            seen[start] = true;
            let mut stack = vec![start];
            while let Some(u) = stack.pop() {
                for &(v, _) in &net.adj[u] {
                    if !seen[v] {
                        seen[v] = true;
                        stack.push(v);
                    }
                }
            }
        }
        count
    }

    /// 两点之间按路网行走的像素长度 = 两端接入段 + 路网折线
    fn road_px_of_edge(net: &RoadNetwork, u: usize, v: usize) -> (f32, f32, f32, bool) {
        let wps = [PLACES[u], PLACES[v]];
        let (nodes, legs) = net.plan_legs(&wps);
        let (a, b) = (nodes[0].unwrap(), nodes[1].unwrap());
        let road = polyline_len(&legs[0].pts);
        (
            dist_2d(wps[0], net.coords[a]) + road + dist_2d(wps[1], net.coords[b]),
            road,
            dist_2d(wps[0], wps[1]),
            legs[0].direct,
        )
    }

    /// 升序数组的中位数（偶数个时取中间两个的平均）
    fn median(sorted: &[f32]) -> f32 {
        let n = sorted.len();
        if n % 2 == 1 {
            sorted[n / 2]
        } else {
            (sorted[n / 2 - 1] + sorted[n / 2]) / 2.0
        }
    }

    #[test]
    fn road_network_is_fully_connected() {
        // 修复前：节点 2215、边 2375、连通分量 2 个（主分量占 99.91%，图近似一棵树，任意两点几乎只有唯一路径）
        let t0 = Instant::now();
        let net = RoadNetwork::build();
        let build_ms = t0.elapsed().as_secs_f64() * 1000.0;
        let edges: usize = net.adj.iter().map(|a| a.len()).sum::<usize>() / 2;
        let comps = component_count(&net);
        println!(
            "[net] nodes={} edges={} components={} build={:.1} ms",
            net.coords.len(),
            edges,
            comps,
            build_ms
        );
        assert_eq!(comps, 1, "路网应只有一个连通分量");
        assert!(
            build_ms < 1000.0,
            "RoadNetwork::build() 应控制在 1 秒内，实际 {:.1} ms",
            build_ms
        );
    }

    #[test]
    fn case_software_to_material_route_is_short() {
        // 修复前同一用例的绘制长度（折线 272.2 + 接入虚线 40.0），由诊断脚本对旧实现逐行复刻测得
        const BEFORE_PX: f32 = 312.2;
        let net = RoadNetwork::build();
        let g = CampusGraph::new();
        let r = dijkstra(&g, 18, 19).unwrap();
        let wps = place_wps(&r.path);
        let straight = dist_2d(PLACES[18], PLACES[19]);
        let (pts, conns) = net.road_route(&wps);
        let total = drawn_len(&pts, &conns);
        println!(
            "[case 18->19] path={:?} straight={:.1} px | before={:.1} px ({:.2}x) | after={:.1} px ({:.2}x, {} pts, {} connectors)",
            r.path,
            straight,
            BEFORE_PX,
            BEFORE_PX / straight,
            total,
            total / straight,
            pts.len(),
            conns.len()
        );
        assert!(
            total <= 3.0 * straight,
            "18→19 绘制长度 {:.1} 应不超过 {:.1}",
            total,
            3.0 * straight
        );
        assert_eq!(revisit_count(&pts), 0);
    }

    #[test]
    fn case_software_to_qiuyuan_has_no_retrace() {
        let net = RoadNetwork::build();
        // 修复前最短路对应的途径点序列：18→17→85→39→40→6→7（1240 米），修复前绘制长度 632.8 px
        const BEFORE_PX: f32 = 632.8;
        let old_wps = place_wps(&[18, 17, 85, 39, 40, 6, 7]);
        let straight_sum: f32 = old_wps.windows(2).map(|w| dist_2d(w[0], w[1])).sum();
        let (pts, conns) = net.road_route(&old_wps);
        let total = drawn_len(&pts, &conns);
        let revisits = revisit_count(&pts);
        println!(
            "[case 18->7 waypoints 18,17,85,39,40,6,7] straight_sum={:.1} px | before={:.1} px | after={:.1} px ({:.2}x, {} pts, {} connectors, {} revisits)",
            straight_sum,
            BEFORE_PX,
            total,
            total / straight_sum,
            pts.len(),
            conns.len(),
            revisits
        );
        assert_eq!(revisits, 0, "绘制折线不应存在原路折返");
        assert!(
            total <= 3.0 * straight_sum,
            "18→7 绘制长度 {:.1} 应不超过 {:.1}",
            total,
            3.0 * straight_sum
        );

        // 补上力行楼—楸苑这条边之后的当前最短路
        let g = CampusGraph::new();
        let r = dijkstra(&g, 18, 7).unwrap();
        let wps = place_wps(&r.path);
        let sum: f32 = wps.windows(2).map(|w| dist_2d(w[0], w[1])).sum();
        let (pts2, conns2) = net.road_route(&wps);
        let total2 = drawn_len(&pts2, &conns2);
        println!(
            "[case 18->7 current path={:?} distance={} m] straight_sum={:.1} px | after={:.1} px ({:.2}x, {} pts, {} connectors, {} revisits)",
            r.path,
            r.distance,
            sum,
            total2,
            total2 / sum,
            pts2.len(),
            conns2.len(),
            revisit_count(&pts2)
        );
        assert_eq!(revisit_count(&pts2), 0);
        assert!(total2 <= 3.0 * sum);
    }

    #[test]
    fn all_graph_edges_detour_statistics() {
        // 修复前同一统计（诊断脚本对旧实现复刻测得）：中位数 1.670，最大值 39.73，大于 2.5 的 28 条
        let net = RoadNetwork::build();
        let mut ratios: Vec<f32> = Vec::new();
        let mut unsnapped = 0usize;
        let mut direct_legs = 0usize;
        let mut worst = (0.0_f32, 0usize, 0usize);
        for &(u, v, _) in EDGES.iter() {
            let (_, road, straight, direct) = road_px_of_edge(&net, u, v);
            if !road.is_finite() {
                unsnapped += 1;
                continue;
            }
            if direct {
                direct_legs += 1;
            }
            let ratio = road / straight;
            if ratio > worst.0 {
                worst = (ratio, u, v);
            }
            ratios.push(ratio);
        }
        ratios.sort_by(|a, b| a.total_cmp(b));
        let over = ratios.iter().filter(|&&r| r > 2.5).count();
        println!(
            "[edges n={}] road/straight median={:.3} max={:.3} ({}->{}) >2.5: {} | direct-legs={} unsnapped={}",
            ratios.len(),
            median(&ratios),
            ratios[ratios.len() - 1],
            worst.1,
            worst.2,
            over,
            direct_legs,
            unsnapped
        );
        assert_eq!(unsnapped, 0, "全部图边的两个端点都应能吸附到路网");
        assert!(median(&ratios) < 1.5);
    }

    #[test]
    fn lixing_qiuyuan_edge_weight_estimate() {
        // 新增边 力行楼(38)—楸苑(7) 的权值推算：w = 两地按路网行走的像素长度 × 米/像素系数，取整到 10 米。
        let net = RoadNetwork::build();
        let edge_weight = |u: usize, v: usize| {
            EDGES
                .iter()
                .find(|&&(a, b, _)| (a == u && b == v) || (a == v && b == u))
                .map(|&(_, _, w)| w)
                .unwrap()
        };
        let mut all: Vec<f32> = Vec::new();
        for &(u, v, w) in EDGES.iter() {
            if (u, v) == (7, 38) || (u, v) == (38, 7) {
                continue;
            }
            let (px, _, _, _) = road_px_of_edge(&net, u, v);
            all.push(w as f32 / px);
        }
        all.sort_by(|a, b| a.total_cmp(b));
        let k_all = median(&all);
        let mut local: Vec<f32> = Vec::new();
        for &(u, v) in &[(18, 17), (17, 19), (19, 38), (6, 7)] {
            let (px, _, _, _) = road_px_of_edge(&net, u, v);
            local.push(edge_weight(u, v) as f32 / px);
        }
        local.sort_by(|a, b| a.total_cmp(b));
        let k_local = median(&local);
        let (px38_7, _, straight, _) = road_px_of_edge(&net, 38, 7);
        let k = (k_all + k_local) / 2.0;
        let estimate = (px38_7 * k / 10.0).round() * 10.0;
        println!(
            "[edge 38-7] px={:.1} (straight {:.1}) | k_all={:.4} k_local={:.4} avg={:.4} | raw={:.1} m -> {} m (in EDGES: {})",
            px38_7,
            straight,
            k_all,
            k_local,
            k,
            px38_7 * k,
            estimate,
            edge_weight(38, 7)
        );
        assert_eq!(estimate, edge_weight(38, 7) as f32);
    }

    #[test]
    fn road_network_and_triangulation_ready() {
        let meshes = SceneMeshes::build();
        assert!(!meshes.land.indices.is_empty());
        assert_eq!(meshes.waters.len(), WATER.len());
        assert_eq!(meshes.buildings.len(), BUILDINGS.len());

        let net = RoadNetwork::build();
        let g = CampusGraph::new();
        let r = dijkstra(&g, 42, 8).unwrap();
        let wps: Vec<(f32, f32)> = r.path.iter().map(|&id| PLACES[id]).collect();
        let (pts, _) = net.road_route(&wps);
        assert!(pts.len() >= 10);

        let labels = compute_place_labels(&g, 15.0);
        assert_eq!(labels.len(), N);
    }
}
