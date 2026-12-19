/*
 * 数据结构与算法实践 实验5：校园导游程序
 * 示例大学示例校区 · 16 个地点 / 21 条双向步行道路
 *
 * 编译：VS 2022 直接打开按 Ctrl+F5；或 g++ -std=c++14 及以上编译
 * 说明：权值取自校园参考路网中的估算距离，用于图遍历与最短路算法演示。
 */

#if defined(_WIN32)
#include <windows.h>
#endif

#include <algorithm>
#include <functional>
#include <iostream>
#include <queue>
#include <stdexcept>
#include <string>
#include <utility>
#include <vector>

namespace {

constexpr int kInf = 1000000000;

struct Place {
    std::string name;
    std::string intro;
};

struct Edge {
    int to;
    int meters;
};

struct RouteResult {
    bool reachable = false;
    int distance = 0;
    std::vector<int> path;
};

struct TourLeg {
    int from = -1;
    int to = -1;
    int distance = 0;
    std::vector<int> path;
};

struct TourResult {
    bool reachable = false;
    int distance = 0;
    std::vector<TourLeg> legs;
};

class CampusGuide {
public:
    explicit CampusGuide(std::vector<Place> places)
        : places_(std::move(places)), roads_(places_.size()) {}

    int size() const { return static_cast<int>(places_.size()); }

    bool valid(int id) const { return id >= 0 && id < size(); }

    const Place& place(int id) const {
        return places_.at(static_cast<std::size_t>(id));
    }

    void addRoad(int a, int b, int meters) {
        if (!valid(a) || !valid(b) || a == b || meters <= 0) {
            throw std::invalid_argument(u8"道路数据不合法");
        }
        roads_[a].push_back({b, meters});
        roads_[b].push_back({a, meters});
    }

    // 深度优先遍历：按邻接表的存储顺序递归访问，每个地点恰好输出一次。
    std::vector<int> dfs(int start) const {
        std::vector<int> order;
        if (!valid(start)) {
            return order;
        }
        std::vector<bool> visited(places_.size(), false);
        dfsVisit(start, visited, order);
        return order;
    }

    // 广度优先遍历：用 FIFO 队列按层扩展，入队时立即标记。
    std::vector<int> bfs(int start) const {
        std::vector<int> order;
        if (!valid(start)) {
            return order;
        }
        std::vector<bool> visited(places_.size(), false);
        std::queue<int> pending;
        visited[start] = true;
        pending.push(start);
        while (!pending.empty()) {
            const int u = pending.front();
            pending.pop();
            order.push_back(u);
            for (const Edge& edge : roads_[u]) {
                if (!visited[edge.to]) {
                    visited[edge.to] = true;
                    pending.push(edge.to);
                }
            }
        }
        return order;
    }

    // Dijkstra：非负权图上的单源最短路，priority_queue 保存暂定距离。
    RouteResult shortestPath(int start, int finish) const {
        RouteResult result;
        if (!valid(start) || !valid(finish)) {
            return result;
        }

        std::vector<int> dist(places_.size(), kInf);
        std::vector<int> previous(places_.size(), -1);
        using State = std::pair<int, int>;  // (距离, 顶点)
        std::priority_queue<State, std::vector<State>, std::greater<State>> pending;

        dist[start] = 0;
        pending.push({0, start});
        while (!pending.empty()) {
            const int currentDist = pending.top().first;
            const int u = pending.top().second;
            pending.pop();
            if (currentDist != dist[u]) {
                continue;  // 忽略已经过期的队列项
            }
            if (u == finish) {
                break;
            }
            for (const Edge& edge : roads_[u]) {
                const int nextDist = currentDist + edge.meters;
                if (nextDist < dist[edge.to]) {
                    dist[edge.to] = nextDist;
                    previous[edge.to] = u;
                    pending.push({nextDist, edge.to});
                }
            }
        }

        if (dist[finish] == kInf) {
            return result;  // 不可达
        }
        result.reachable = true;
        result.distance = dist[finish];
        for (int v = finish; v != -1; v = previous[v]) {
            result.path.push_back(v);
        }
        std::reverse(result.path.begin(), result.path.end());
        return result;
    }

    // 多段游览：按给定停留顺序，逐段求最短路并累计里程。
    TourResult planTour(const std::vector<int>& stops) const {
        TourResult tour;
        if (stops.empty() || !valid(stops.front())) {
            return tour;
        }
        tour.reachable = true;
        for (std::size_t i = 1; i < stops.size(); ++i) {
            if (!valid(stops[i])) {
                tour.reachable = false;
                tour.legs.clear();
                tour.distance = 0;
                return tour;
            }
            RouteResult leg = shortestPath(stops[i - 1], stops[i]);
            if (!leg.reachable) {
                tour.reachable = false;
                tour.legs.clear();
                tour.distance = 0;
                return tour;
            }
            tour.distance += leg.distance;
            tour.legs.push_back(
                TourLeg{stops[i - 1], stops[i], leg.distance, std::move(leg.path)});
        }
        return tour;
    }

private:
    void dfsVisit(int u, std::vector<bool>& visited, std::vector<int>& order) const {
        visited[u] = true;
        order.push_back(u);
        for (const Edge& edge : roads_[u]) {
            if (!visited[edge.to]) {
                dfsVisit(edge.to, visited, order);
            }
        }
    }

    std::vector<Place> places_;
    std::vector<std::vector<Edge>> roads_;
};

CampusGuide buildCampus() {
    std::vector<Place> places = {
        {u8"北门", u8"北侧入校点，可在此开始校园参观。"},
        {u8"明远楼", u8"行政办公地点，可从北门步行抵达。"},
        {u8"图书馆", u8"提供文献借阅与自习空间。"},
        {u8"文汇楼", u8"公共教学楼，本实验将其作为教学区停留点。"},
        {u8"泽湖", u8"湖区游览点，可从这里去梓苑就餐。"},
        {u8"梓苑·余味堂", u8"梓苑生活区的就餐点。"},
        {u8"楠苑·知味堂", u8"楠苑生活区的就餐点。"},
        {u8"楸苑", u8"学生住宿片区，连接南门和东侧运动区。"},
        {u8"东门·体育馆", u8"位于东侧的运动片区，本图合并为一个地点。"},
        {u8"南门", u8"南侧出入口，可作为行程终点。"},
        {u8"云呈广场", u8"北门内的广场。"},
        {u8"外国语学院", u8"院系教学地点，邻近文汇楼。"},
        {u8"文典广场", u8"连接文汇楼与云大会堂的广场。"},
        {u8"云大会堂", u8"会堂与报告活动地点。"},
        {u8"梨树园", u8"教学区附近的园景点。"},
        {u8"西附楼", u8"图书馆周边的附属建筑。"},
    };
    CampusGuide guide(std::move(places));
    guide.addRoad(0, 1, 570);
    guide.addRoad(0, 4, 610);
    guide.addRoad(0, 10, 100);
    guide.addRoad(1, 2, 770);
    guide.addRoad(1, 3, 480);
    guide.addRoad(1, 8, 1240);
    guide.addRoad(2, 3, 620);
    guide.addRoad(2, 6, 530);
    guide.addRoad(2, 7, 860);
    guide.addRoad(2, 15, 100);
    guide.addRoad(3, 4, 440);
    guide.addRoad(3, 5, 300);
    guide.addRoad(3, 11, 120);
    guide.addRoad(3, 14, 30);
    guide.addRoad(3, 12, 190);
    guide.addRoad(4, 5, 220);
    guide.addRoad(6, 7, 440);
    guide.addRoad(6, 9, 100);
    guide.addRoad(7, 8, 690);
    guide.addRoad(7, 9, 420);
    guide.addRoad(13, 12, 150);
    return guide;
}

void printMenu() {
    std::cout << u8"\n===== 校园导游程序 =====\n"
              << u8"1. 查看地点列表\n"
              << u8"2. 查看地点介绍\n"
              << u8"3. 深度优先遍历（DFS）\n"
              << u8"4. 广度优先遍历（BFS）\n"
              << u8"5. 任意两点最短路\n"
              << u8"6. 新生半日游（多段路线）\n"
              << u8"0. 退出\n";
}

bool readInt(const std::string& prompt, int& out) {
    std::string line;
    while (true) {
        std::cout << prompt << std::flush;
        if (!std::getline(std::cin, line)) {
            return false;  // 输入结束
        }
        std::size_t begin = 0;
        std::size_t end = line.size();
        auto isSpace = [](char c) {
            return c == ' ' || c == '\t' || c == '\r' || c == '\n';
        };
        while (begin < end && isSpace(line[begin])) {
            ++begin;
        }
        while (end > begin && isSpace(line[end - 1])) {
            --end;
        }
        std::size_t pos = begin;
        bool negative = false;
        if (pos < end && (line[pos] == '+' || line[pos] == '-')) {
            negative = (line[pos] == '-');
            ++pos;
        }
        bool ok = (pos < end);
        long long value = 0;
        for (; ok && pos < end; ++pos) {
            if (line[pos] < '0' || line[pos] > '9') {
                ok = false;
                break;
            }
            value = value * 10 + (line[pos] - '0');
            if (value > 1000000000LL) {
                ok = false;
            }
        }
        if (!ok) {
            std::cout << u8"输入无效，请输入一个整数。\n";
            continue;
        }
        out = static_cast<int>(negative ? -value : value);
        return true;
    }
}

std::string formatPath(const std::vector<int>& path, const CampusGuide& guide) {
    std::string text;
    for (std::size_t i = 0; i < path.size(); ++i) {
        if (i != 0) {
            text += " -> ";
        }
        text += std::to_string(path[i]);
        text += "(";
        text += guide.place(path[i]).name;
        text += ")";
    }
    return text;
}

void listPlaces(const CampusGuide& guide) {
    std::cout << u8"编号  地点            简介\n";
    for (int i = 0; i < guide.size(); ++i) {
        std::cout << i << "  " << guide.place(i).name << "  "
                  << guide.place(i).intro << "\n";
    }
}

void showPlace(const CampusGuide& guide, int id) {
    std::cout << u8"地点：" << guide.place(id).name << "\n"
              << u8"简介：" << guide.place(id).intro << "\n";
}

void runTour(const CampusGuide& guide) {
    const std::vector<int> stops = {10, 13, 2, 6, 9};
    const TourResult tour = guide.planTour(stops);
    if (!tour.reachable) {
        std::cout << u8"不可达：游览序列中存在无法连通的地点。\n";
        return;
    }

    std::cout << u8"新生半日游：云呈广场 -> 云大会堂 -> 图书馆"
                 u8" -> 楠苑·知味堂 -> 南门\n";
    for (std::size_t i = 0; i < tour.legs.size(); ++i) {
        const TourLeg& leg = tour.legs[i];
        std::cout << u8"第" << (i + 1) << u8"段 "
                  << guide.place(leg.from).name << " -> "
                  << guide.place(leg.to).name << u8"：" << leg.distance << " m\n"
                  << "  " << formatPath(leg.path, guide) << "\n";
    }
    std::cout << u8"全程：" << tour.distance << u8" m，停留 " << stops.size()
              << u8" 个地点（按分段最短路累计，不含停留时间）。\n";
}

}  // namespace

int main() {
#if defined(_WIN32)
    SetConsoleOutputCP(CP_UTF8);  // 让中文在 VS 的控制台窗口正常显示
#endif
    const CampusGuide guide = buildCampus();
    while (true) {
        printMenu();
        int choice = 0;
        if (!readInt(u8"请选择：", choice)) {
            std::cout << u8"输入结束，程序退出。\n";
            break;
        }
        if (choice == 0) {
            std::cout << u8"再见。\n";
            break;
        }
        if (choice == 1) {
            listPlaces(guide);
            continue;
        }
        if (choice == 6) {
            runTour(guide);
            continue;
        }
        if (choice < 2 || choice > 5) {
            std::cout << u8"无效菜单项，请输入 0 到 6。\n";
            continue;
        }

        int first = 0;
        if (!readInt(u8"请输入地点编号（0-15）：", first)) {
            std::cout << u8"输入结束，程序退出。\n";
            break;
        }
        if (!guide.valid(first)) {
            std::cout << u8"无效地点编号，请输入 0 到 15。\n";
            continue;
        }

        if (choice == 2) {
            showPlace(guide, first);
            continue;
        }
        if (choice == 3 || choice == 4) {
            const std::vector<int> order =
                (choice == 3) ? guide.dfs(first) : guide.bfs(first);
            std::cout << ((choice == 3) ? "DFS" : "BFS") << u8" 遍历顺序（"
                      << order.size() << u8" 个地点）：\n"
                      << formatPath(order, guide) << "\n";
            continue;
        }

        int second = 0;
        if (!readInt(u8"请输入终点编号（0-15）：", second)) {
            std::cout << u8"输入结束，程序退出。\n";
            break;
        }
        if (!guide.valid(second)) {
            std::cout << u8"无效地点编号，请输入 0 到 15。\n";
            continue;
        }
        if (first == second) {
            std::cout << u8"（起点与终点相同）\n";
        }
        const RouteResult route = guide.shortestPath(first, second);
        if (!route.reachable) {
            std::cout << u8"不可达：图中不存在连接两点的路径。\n";
            continue;
        }
        std::cout << u8"最短距离：" << route.distance << " m\n"
                  << u8"路线：" << formatPath(route.path, guide) << "\n";
    }
    return 0;
}
