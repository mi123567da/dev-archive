//! 校园导游图算法模块：BFS、DFS、小顶堆 Dijkstra 与新生多点游览规划。

use std::cmp::Reverse;
use std::collections::{BinaryHeap, VecDeque};

use crate::graph::{CampusGraph, INF, N};

#[derive(Debug, Clone)]
pub struct TraversalResult {
    pub order: Vec<usize>,
    pub depths: Vec<usize>,
    pub tree_edges: Vec<(usize, usize)>,
}

#[derive(Debug, Clone)]
pub struct RouteResult {
    pub distance: u32,
    pub path: Vec<usize>,
    pub leg_distances: Vec<u32>,
}

#[derive(Debug, Clone)]
#[allow(dead_code)]
pub struct TourLeg {
    pub from: usize,
    pub to: usize,
    pub distance: u32,
    pub path: Vec<usize>,
}

#[derive(Debug, Clone)]
pub struct TourResult {
    pub distance: u32,
    pub legs: Vec<TourLeg>,
    pub full_path: Vec<usize>,
}

/// 预设主题导览路线（C 档新生自动导游）。
pub const TOUR_PRESETS: [(&str, &str, &[usize]); 3] = [
    (
        "新生报到线",
        "云呈广场 → 云大会堂 → 图书馆 → 楠苑·知味堂 → 南门",
        &[80, 31, 2, 6, 9],
    ),
    (
        "校园风光游",
        "北门 → 泽湖 → 云山 → 玫瑰园 → 东门·体育馆",
        &[0, 4, 56, 63, 8],
    ),
    (
        "学习美食线",
        "文汇楼 → 图书馆 → 梓苑·余味堂 → 楠苑·知味堂 → 艾思奇广场",
        &[3, 2, 5, 6, 82],
    ),
];

/// 广度优先遍历（BFS）：按邻接点编号升序逐层扩展，入队即标记。
pub fn bfs(graph: &CampusGraph, start: usize) -> Option<TraversalResult> {
    if start >= N {
        return None;
    }
    let mut visited = [false; N];
    let mut depths = vec![usize::MAX; N];
    let mut queue = VecDeque::with_capacity(N);
    let mut order = Vec::with_capacity(N);
    let mut tree_edges = Vec::with_capacity(N - 1);

    visited[start] = true;
    depths[start] = 0;
    queue.push_back(start);

    while let Some(u) = queue.pop_front() {
        order.push(u);
        for &(v, _) in graph.neighbors(u) {
            if !visited[v] {
                visited[v] = true;
                depths[v] = depths[u] + 1;
                tree_edges.push((u, v));
                queue.push_back(v);
            }
        }
    }

    Some(TraversalResult {
        order,
        depths,
        tree_edges,
    })
}

/// 深度优先遍历（DFS）：递归深入邻接表各分支，记录发现次序与生成树边。
pub fn dfs(graph: &CampusGraph, start: usize) -> Option<TraversalResult> {
    if start >= N {
        return None;
    }
    let mut visited = [false; N];
    let mut depths = vec![usize::MAX; N];
    let mut order = Vec::with_capacity(N);
    let mut tree_edges = Vec::with_capacity(N - 1);

    fn visit(
        graph: &CampusGraph,
        u: usize,
        depth: usize,
        visited: &mut [bool; N],
        depths: &mut [usize],
        order: &mut Vec<usize>,
        tree_edges: &mut Vec<(usize, usize)>,
    ) {
        visited[u] = true;
        depths[u] = depth;
        order.push(u);
        for &(v, _) in graph.neighbors(u) {
            if !visited[v] {
                tree_edges.push((u, v));
                visit(graph, v, depth + 1, visited, depths, order, tree_edges);
            }
        }
    }

    visit(
        graph,
        start,
        0,
        &mut visited,
        &mut depths,
        &mut order,
        &mut tree_edges,
    );
    Some(TraversalResult {
        order,
        depths,
        tree_edges,
    })
}

/// 堆优化 Dijkstra 最短路径：使用 BinaryHeap<Reverse<(dist, node)>>，
/// 配合 Option<usize> 前驱表安全回溯 0 号（北门）节点。
pub fn dijkstra(graph: &CampusGraph, start: usize, end: usize) -> Option<RouteResult> {
    if start >= N || end >= N {
        return None;
    }
    let mut dist = [INF; N];
    let mut prev: [Option<usize>; N] = [None; N];
    let mut heap = BinaryHeap::new();

    dist[start] = 0;
    heap.push(Reverse((0u32, start)));

    while let Some(Reverse((d, u))) = heap.pop() {
        if d > dist[u] {
            continue;
        }
        if u == end {
            break;
        }
        for &(v, w) in graph.neighbors(u) {
            let cand = d.saturating_add(w);
            if cand < dist[v] {
                dist[v] = cand;
                prev[v] = Some(u);
                heap.push(Reverse((cand, v)));
            }
        }
    }

    if dist[end] == INF {
        return None;
    }

    let mut path = Vec::new();
    let mut cur = Some(end);
    while let Some(u) = cur {
        path.push(u);
        cur = if u == start { None } else { prev[u] };
    }
    path.reverse();

    let mut leg_distances = Vec::with_capacity(path.len().saturating_sub(1));
    for win in path.windows(2) {
        leg_distances.push(graph.weights[win[0]][win[1]]);
    }

    Some(RouteResult {
        distance: dist[end],
        path,
        leg_distances,
    })
}

/// 多段导游规划：按指定停留顺序逐段求最短路并累计全程米数。
pub fn plan_tour(graph: &CampusGraph, stops: &[usize]) -> Option<TourResult> {
    if stops.len() < 2 {
        return None;
    }
    let mut total_dist = 0u32;
    let mut legs = Vec::with_capacity(stops.len() - 1);
    let mut full_path = Vec::new();

    for (idx, win) in stops.windows(2).enumerate() {
        let res = dijkstra(graph, win[0], win[1])?;
        total_dist = total_dist.saturating_add(res.distance);
        if idx == 0 {
            full_path.extend_from_slice(&res.path);
        } else if res.path.len() > 1 {
            full_path.extend_from_slice(&res.path[1..]);
        }
        legs.push(TourLeg {
            from: win[0],
            to: win[1],
            distance: res.distance,
            path: res.path,
        });
    }

    Some(TourResult {
        distance: total_dist,
        legs,
        full_path,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn resolve_places_and_aliases() {
        let g = CampusGraph::new();
        assert_eq!(g.resolve_place("0"), Some(0));
        assert_eq!(g.resolve_place("02 · 图书馆"), Some(2));
        assert_eq!(g.resolve_place("图书馆"), Some(2));
        assert_eq!(g.resolve_place("东门"), Some(8));
        assert_eq!(g.resolve_place("知味堂"), Some(6));
        assert_eq!(g.resolve_place("地科学院"), Some(14));
        assert_eq!(g.resolve_place("95"), None);
        assert_eq!(g.resolve_place("未知地点"), None);
    }

    #[test]
    fn bfs_and_dfs_visit_all_95_places() {
        let g = CampusGraph::new();
        for start in 0..N {
            let b = bfs(&g, start).unwrap();
            assert_eq!(b.order.len(), N);
            assert_eq!(b.order[0], start);
            assert_eq!(b.tree_edges.len(), N - 1);
            let mut seen = [false; N];
            let mut prev_depth = 0;
            for &u in &b.order {
                assert!(!seen[u]);
                seen[u] = true;
                assert!(b.depths[u] >= prev_depth);
                prev_depth = b.depths[u];
            }

            let d = dfs(&g, start).unwrap();
            assert_eq!(d.order.len(), N);
            assert_eq!(d.order[0], start);
            assert_eq!(d.tree_edges.len(), N - 1);
            let mut seen_d = [false; N];
            for &u in &d.order {
                assert!(!seen_d[u]);
                seen_d[u] = true;
            }
        }
        assert!(bfs(&g, N).is_none());
        assert!(dfs(&g, N).is_none());
    }

    #[test]
    fn dijkstra_matches_floyd_all_9025_pairs() {
        let g = CampusGraph::new();
        let mut fw = *g.weights;
        for k in 0..N {
            for i in 0..N {
                if fw[i][k] == INF {
                    continue;
                }
                for j in 0..N {
                    if fw[k][j] == INF {
                        continue;
                    }
                    let cand = fw[i][k].saturating_add(fw[k][j]);
                    if cand < fw[i][j] {
                        fw[i][j] = cand;
                    }
                }
            }
        }

        for i in 0..N {
            for j in 0..N {
                let res = dijkstra(&g, i, j).unwrap();
                assert_eq!(res.distance, fw[i][j], "mismatch on {i} -> {j}");
                assert_eq!(res.path.first(), Some(&i));
                assert_eq!(res.path.last(), Some(&j));
                let sum: u32 = res.leg_distances.iter().sum();
                assert_eq!(sum, res.distance);
                for win in res.path.windows(2) {
                    assert_ne!(g.weights[win[0]][win[1]], INF);
                }
            }
        }
    }

    #[test]
    fn key_routes_and_presets_verified() {
        let g = CampusGraph::new();

        let r1 = dijkstra(&g, 0, 2).unwrap();
        assert_eq!(r1.distance, 1340);
        assert_eq!(r1.path, vec![0, 1, 2]);

        let r2 = dijkstra(&g, 2, 9).unwrap();
        assert_eq!(r2.distance, 630);
        assert_eq!(r2.path, vec![2, 6, 9]);

        let r3 = dijkstra(&g, 42, 8).unwrap();
        let names3: Vec<&str> = r3.path.iter().map(|&id| g.locations[id].name).collect();
        println!("西门(42)->东门·体育馆(8): {} m, {:?}", r3.distance, names3);
        assert_eq!(r3.distance, 2540);

        let r0 = dijkstra(&g, 0, 0).unwrap();
        assert_eq!(r0.distance, 0);
        assert_eq!(r0.path, vec![0]);

        for &(title, _, stops) in &TOUR_PRESETS {
            let t = plan_tour(&g, stops).unwrap();
            let leg_sum: u32 = t.legs.iter().map(|l| l.distance).sum();
            assert_eq!(t.distance, leg_sum);
            println!("预设路线 [{}]: {} m, {} 段", title, t.distance, t.legs.len());
            for leg in &t.legs {
                let leg_names: Vec<&str> =
                    leg.path.iter().map(|&id| g.locations[id].name).collect();
                println!(
                    "  {} -> {} : {} m ({:?})",
                    g.locations[leg.from].name,
                    g.locations[leg.to].name,
                    leg.distance,
                    leg_names
                );
            }
        }
    }
}
