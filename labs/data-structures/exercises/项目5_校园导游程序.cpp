#include <iostream>
#include <string>
using namespace std;
const int N = 10;
const int INF = 1000000;

struct Place {
    string name;
    string intro;
};
Place place[N] = {
    {"南门", "校园入口"}, {"教学楼", "公共课程教室"},
    {"图书馆", "借书和自习"}, {"行政楼", "办理学生事务"},
    {"实验楼", "课程实验场所"}, {"体育馆", "室内运动场所"},
    {"运动场", "室外体育活动"}, {"宿舍", "学生住宿区"},
    {"食堂", "学生就餐场所"}, {"公交站", "交通换乘地点"}
};
int graph[N][N];
bool visited[N];

void AddRoad(int a, int b, int distance) {
    graph[a][b] = graph[b][a] = distance;
}
void InitGraph() {
    for (int i = 0; i < N; i++)
        for (int j = 0; j < N; j++)
            graph[i][j] = i == j ? 0 : INF;
    // 距离单位为米，以下数值是用于算法验证的实验模型。
    AddRoad(0, 1, 100); AddRoad(1, 2, 120);
    AddRoad(2, 3, 80); AddRoad(3, 4, 90);
    AddRoad(4, 5, 110); AddRoad(5, 6, 100);
    AddRoad(6, 7, 120); AddRoad(7, 8, 90);
    AddRoad(8, 9, 110); AddRoad(9, 0, 150);
    AddRoad(1, 8, 160); AddRoad(2, 7, 140);
    AddRoad(3, 6, 180); AddRoad(0, 8, 260);
}
void ClearVisited() {
    for (int i = 0; i < N; i++) visited[i] = false;
}
void ListPlaces() {
    for (int i = 0; i < N; i++)
        cout << i << ' ' << place[i].name << ' '
             << place[i].intro << '\n';
}
void DFS(int u) {
    visited[u] = true;
    cout << u << ' ';
    for (int v = 0; v < N; v++)
        if (u != v && graph[u][v] < INF && !visited[v]) DFS(v);
}
void BFS(int start) {
    int queue[N], front = 0, rear = 0;
    ClearVisited();
    queue[rear++] = start;
    visited[start] = true;
    while (front < rear) {
        int u = queue[front++];
        cout << u << ' ';
        for (int v = 0; v < N; v++) {
            if (u != v && graph[u][v] < INF && !visited[v]) {
                queue[rear++] = v;
                visited[v] = true;
            }
        }
    }
}

void Dijkstra(int start, int finish) {
    int dist[N], previous[N];
    bool done[N] = {};
    for (int i = 0; i < N; i++) {
        dist[i] = INF;
        previous[i] = -1;
    }
    dist[start] = 0;
    for (int k = 0; k < N; k++) {
        int u = -1;
        for (int i = 0; i < N; i++)
            if (!done[i] && (u == -1 || dist[i] < dist[u])) u = i;
        if (u == -1 || dist[u] == INF) break;
        done[u] = true;
        for (int v = 0; v < N; v++) {
            if (!done[v] && graph[u][v] < INF
                && dist[u] + graph[u][v] < dist[v]) {
                dist[v] = dist[u] + graph[u][v];
                previous[v] = u;
            }
        }
    }
    if (dist[finish] == INF) {
        cout << "No route\n";
        return;
    }
    int path[N], count = 0;
    for (int v = finish; v != -1; v = previous[v]) path[count++] = v;
    cout << "Distance=" << dist[finish] << "m\n";
    for (int i = count - 1; i >= 0; i--) {
        cout << path[i] << '(' << place[path[i]].name << ')';
        if (i != 0) cout << " -> ";
    }
    cout << '\n';
}

int main() {
    InitGraph();
    int choice;
    while (true) {
        cout << "\n1.List 2.Info 3.DFS 4.BFS 5.Shortest 0.Exit\n";
        if (!(cin >> choice) || choice == 0) break;
        if (choice == 1) { ListPlaces(); continue; }
        if (choice < 2 || choice > 5) {
            cout << "Invalid choice\n";
            continue;
        }
        int a, b;
        cout << "Input place ID (0..9):\n";
        if (!(cin >> a)) return 1;
        if (a < 0 || a >= N) {
            cout << "Invalid place\n";
            continue;
        }
        if (choice == 2)
            cout << place[a].name << ':' << place[a].intro << '\n';
        else if (choice == 3) { ClearVisited(); DFS(a); cout << '\n'; }
        else if (choice == 4) { BFS(a); cout << '\n'; }
        else {
            cout << "Input destination ID:\n";
            if (!(cin >> b)) return 1;
            if (b < 0 || b >= N) cout << "Invalid place\n";
            else Dijkstra(a, b);
        }
    }
    return 0;
}
