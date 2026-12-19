// 数据结构与算法实践 实验3：迷宫游戏
// 单文件 C++17 实现：矩阵迷宫、随机生成、链栈非递归求路、循环队列 BFS 提示、终端游戏。
// 坐标与三元组约定：迷宫内部坐标从 1 开始；方向 1=东、2=南、3=西、4=北；
// (i,j,d) 表示从 (i,j) 沿 d 走到下一格，路径最后一格的方向记为 0。
#include <algorithm>
#include <chrono>
#include <cstddef>
#include <cstdint>
#include <iostream>
#include <string>
#include <utility>
#include <vector>

namespace lab3 {

    constexpr int kMinSize = 2;
    constexpr int kMaxSize = 20;

    struct Position {
        int row = 0;
        int col = 0;
    };

    bool operator==(Position a, Position b) {
        return a.row == b.row && a.col == b.col;
    }

    bool operator!=(Position a, Position b) {
        return !(a == b);
    }

    // 方向编号与题目约定一致：1 东、2 南、3 西、4 北。
    constexpr int kDr[5] = { 0, 0, 1, 0, -1 };
    constexpr int kDc[5] = { 0, 1, 0, -1, 0 };

    struct Step {
        Position pos;
        int dir = 0;  // 下一步尝试的方向；终点保留为 0
    };

    // 固定算法的 64 位随机数发生器，保证同一 seed 在不同 C++17 平台生成同一张地图。
    class Random {
    public:
        explicit Random(std::uint64_t seed) : state_(seed + 0x9e3779b97f4a7c15ULL) {}

        std::uint64_t next() {
            std::uint64_t z = (state_ += 0x9e3779b97f4a7c15ULL);
            z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9ULL;
            z = (z ^ (z >> 27)) * 0x94d049bb133111ebULL;
            return z ^ (z >> 31);
        }

        std::size_t below(std::size_t bound) {
            return bound == 0 ? 0 : static_cast<std::size_t>(next() % bound);
        }

    private:
        std::uint64_t state_;
    };

    // 链式栈：题目要求以链表作存储结构，这里用模板实现，便于保存 Step。
    template <typename T>
    class LinkedStack {
    public:
        LinkedStack() = default;
        LinkedStack(const LinkedStack&) = delete;
        LinkedStack& operator=(const LinkedStack&) = delete;
        ~LinkedStack() { clear(); }

        void push(const T& value) {
            Node* node = new Node{ value, top_ };
            top_ = node;
            ++size_;
        }

        bool pop() {
            if (top_ == nullptr) {
                return false;
            }
            Node* old = top_;
            top_ = top_->next;
            delete old;
            --size_;
            return true;
        }

        T& top() { return top_->value; }
        const T& top() const { return top_->value; }
        bool empty() const { return top_ == nullptr; }
        std::size_t size() const { return size_; }

        void clear() {
            while (top_ != nullptr) {
                Node* old = top_;
                top_ = top_->next;
                delete old;
            }
            size_ = 0;
        }

        // 从栈顶到栈底取元素，用于把“出口到入口”的栈内容反转为输出顺序。
        std::vector<T> toVector() const {
            std::vector<T> values;
            values.reserve(size_);
            for (Node* p = top_; p != nullptr; p = p->next) {
                values.push_back(p->value);
            }
            return values;
        }

    private:
        struct Node {
            T value;
            Node* next;
        };
        Node* top_ = nullptr;
        std::size_t size_ = 0;
    };

    // 循环队列：BFS 的先进先出容器，容量在构造时按 R*C 给定。
    template <typename T>
    class CircularQueue {
    public:
        explicit CircularQueue(std::size_t capacity)
            : data_(capacity + 1), head_(0), tail_(0), count_(0), capacity_(capacity) {}

        bool enqueue(const T& value) {
            if (count_ == capacity_) {
                return false;
            }
            data_[tail_] = value;
            tail_ = (tail_ + 1) % data_.size();
            ++count_;
            return true;
        }

        bool dequeue(T& value) {
            if (count_ == 0) {
                return false;
            }
            value = data_[head_];
            head_ = (head_ + 1) % data_.size();
            --count_;
            return true;
        }

        bool empty() const { return count_ == 0; }
        std::size_t size() const { return count_; }

    private:
        std::vector<T> data_;
        std::size_t head_;
        std::size_t tail_;
        std::size_t count_;
        std::size_t capacity_;
    };

    class Maze {
    public:
        Maze(int rows, int cols)
            : rows_(rows), cols_(cols),
            grid_(static_cast<std::size_t>(rows + 2),
                std::vector<int>(static_cast<std::size_t>(cols + 2), 1)) {}

        int rows() const { return rows_; }
        int cols() const { return cols_; }
        Position entrance() const { return { 1, 1 }; }
        Position exit() const { return { rows_, cols_ }; }

        bool inside(Position p) const {
            return p.row >= 1 && p.row <= rows_ && p.col >= 1 && p.col <= cols_;
        }

        bool isOpen(Position p) const {
            return inside(p) && grid_[static_cast<std::size_t>(p.row)]
                [static_cast<std::size_t>(p.col)] == 0;
        }

        void set(Position p, int value) {
            if (inside(p)) {
                grid_[static_cast<std::size_t>(p.row)]
                    [static_cast<std::size_t>(p.col)] = value;
            }
        }

        // 按行优先读入 R*C 个 0/1；外圈边界始终保持为墙。
        bool load(const std::vector<int>& cells) {
            if (cells.size() != static_cast<std::size_t>(rows_ * cols_)) {
                return false;
            }
            for (int r = 1; r <= rows_; ++r) {
                for (int c = 1; c <= cols_; ++c) {
                    const int value = cells[static_cast<std::size_t>((r - 1) * cols_ + (c - 1))];
                    if (value != 0 && value != 1) {
                        return false;
                    }
                    grid_[static_cast<std::size_t>(r)][static_cast<std::size_t>(c)] = value;
                }
            }
            return true;
        }

        // 随机深度优先挖通奇数格网，再补一条出口连接通道，最后随机开少量环路。
        void generate(std::uint64_t seed) {
            for (auto& row : grid_) {
                std::fill(row.begin(), row.end(), 1);
            }

            Random random(seed);
            LinkedStack<Position> cells;
            set({ 1, 1 }, 0);
            cells.push({ 1, 1 });

            while (!cells.empty()) {
                const Position current = cells.top();
                Position options[4];
                int count = 0;
                for (int d = 1; d <= 4; ++d) {
                    const Position next{ current.row + 2 * kDr[d],
                                        current.col + 2 * kDc[d] };
                    if (inside(next) &&
                        grid_[static_cast<std::size_t>(next.row)]
                        [static_cast<std::size_t>(next.col)] == 1) {
                        options[count++] = next;
                    }
                }

                if (count == 0) {
                    cells.pop();
                    continue;
                }

                const Position next = options[random.below(static_cast<std::size_t>(count))];
                set({ (current.row + next.row) / 2, (current.col + next.col) / 2 }, 0);
                set(next, 0);
                cells.push(next);
            }

            // 偶数行或列没有奇数格网节点，用一条 L 形通道把出口接回格网。
            const int targetRow = (rows_ % 2 == 1) ? rows_ : rows_ - 1;
            const int targetCol = (cols_ % 2 == 1) ? cols_ : cols_ - 1;
            for (int r = std::min(rows_, targetRow); r <= std::max(rows_, targetRow); ++r) {
                set({ r, cols_ }, 0);
            }
            for (int c = std::min(cols_, targetCol); c <= std::max(cols_, targetCol); ++c) {
                set({ targetRow, c }, 0);
            }

            // 少量环路让地图不只有唯一通路，也给“提示”和最短距离留出比较空间。
            for (int r = 1; r <= rows_; ++r) {
                for (int c = 1; c <= cols_; ++c) {
                    const Position p{ r, c };
                    if (isOpen(p) || p == entrance() || p == exit()) {
                        continue;
                    }
                    const bool vertical =
                        isOpen({ r - 1, c }) && isOpen({ r + 1, c });
                    const bool horizontal =
                        isOpen({ r, c - 1 }) && isOpen({ r, c + 1 });
                    if ((vertical || horizontal) && random.below(100) < 8) {
                        set(p, 0);
                    }
                }
            }
        }

    private:
        int rows_;
        int cols_;
        std::vector<std::vector<int>> grid_;
    };

    void printMaze(const Maze& maze, Position player = { -1, -1 },
        const std::vector<std::vector<bool>>* trail = nullptr) {
        for (int r = 1; r <= maze.rows(); ++r) {
            for (int c = 1; c <= maze.cols(); ++c) {
                const Position p{ r, c };
                char ch = maze.isOpen(p) ? '.' : '#';
                if (trail != nullptr && (*trail)[static_cast<std::size_t>(r)]
                    [static_cast<std::size_t>(c)]) {
                    ch = '+';
                }
                if (p == maze.entrance()) {
                    ch = 'S';
                }
                if (p == maze.exit()) {
                    ch = 'E';
                }
                if (p == player) {
                    ch = '@';
                }
                std::cout << ch;
            }
            std::cout << '\n';
        }
    }

    struct SearchResult {
        bool found = false;
        std::vector<Step> path;  // 入口 -> 出口
        std::size_t visited = 0;

        int moves() const {
            return path.empty() ? 0 : static_cast<int>(path.size()) - 1;
        }
    };

    // 链栈非递归深度优先搜索。方向顺序固定为东、南、西、北。
    SearchResult findPath(const Maze& maze) {
        const Position start = maze.entrance();
        const Position target = maze.exit();
        if (!maze.isOpen(start) || !maze.isOpen(target)) {
            return {};
        }

        const int rows = maze.rows();
        const int cols = maze.cols();
        std::vector<std::vector<bool>> visited(
            static_cast<std::size_t>(rows + 2),
            std::vector<bool>(static_cast<std::size_t>(cols + 2), false));

        LinkedStack<Step> stack;
        stack.push({ start, 0 });
        visited[static_cast<std::size_t>(start.row)]
            [static_cast<std::size_t>(start.col)] = true;
        std::size_t visitedCount = 1;

        while (!stack.empty()) {
            Step& current = stack.top();
            if (current.pos == target) {
                std::vector<Step> topDown = stack.toVector();
                std::reverse(topDown.begin(), topDown.end());
                return { true, std::move(topDown), visitedCount };
            }

            if (current.dir == 4) {
                stack.pop();
                continue;
            }

            const int dir = ++current.dir;
            const Position next{ current.pos.row + kDr[dir],
                                current.pos.col + kDc[dir] };
            if (maze.isOpen(next) &&
                !visited[static_cast<std::size_t>(next.row)]
                [static_cast<std::size_t>(next.col)]) {
                visited[static_cast<std::size_t>(next.row)]
                    [static_cast<std::size_t>(next.col)] = true;
                ++visitedCount;
                stack.push({ next, 0 });
            }
        }

        return { false, {}, visitedCount };
    }

    struct HintResult {
        bool reachable = false;
        int distance = -1;
        Position next;  // 从起点走向出口的下一步
    };

    // 循环队列 BFS，求最短距离并回溯出下一步；不修改迷宫。
    HintResult shortestPath(const Maze& maze, Position start) {
        const Position target = maze.exit();
        if (!maze.isOpen(start) || !maze.isOpen(target)) {
            return {};
        }

        const int rows = maze.rows();
        const int cols = maze.cols();
        std::vector<std::vector<int>> distance(
            static_cast<std::size_t>(rows + 2),
            std::vector<int>(static_cast<std::size_t>(cols + 2), -1));
        std::vector<std::vector<Position>> parent(
            static_cast<std::size_t>(rows + 2),
            std::vector<Position>(static_cast<std::size_t>(cols + 2), { -1, -1 }));

        CircularQueue<Position> queue(static_cast<std::size_t>(rows) *
            static_cast<std::size_t>(cols));
        distance[static_cast<std::size_t>(start.row)]
            [static_cast<std::size_t>(start.col)] = 0;
        parent[static_cast<std::size_t>(start.row)]
            [static_cast<std::size_t>(start.col)] = start;
        queue.enqueue(start);

        Position current;
        while (!queue.empty()) {
            queue.dequeue(current);
            if (current == target) {
                break;
            }
            for (int d = 1; d <= 4; ++d) {
                const Position next{ current.row + kDr[d], current.col + kDc[d] };
                if (maze.isOpen(next) &&
                    distance[static_cast<std::size_t>(next.row)]
                    [static_cast<std::size_t>(next.col)] == -1) {
                    distance[static_cast<std::size_t>(next.row)]
                        [static_cast<std::size_t>(next.col)] =
                        distance[static_cast<std::size_t>(current.row)]
                        [static_cast<std::size_t>(current.col)] + 1;
                    parent[static_cast<std::size_t>(next.row)]
                        [static_cast<std::size_t>(next.col)] = current;
                    queue.enqueue(next);
                }
            }
        }

        const int best = distance[static_cast<std::size_t>(target.row)]
            [static_cast<std::size_t>(target.col)];
        if (best < 0) {
            return {};
        }

        Position step = target;
        while (!(parent[static_cast<std::size_t>(step.row)]
            [static_cast<std::size_t>(step.col)] == start)) {
            step = parent[static_cast<std::size_t>(step.row)]
                [static_cast<std::size_t>(step.col)];
        }

        return { true, best, step };
    }

    class Game {
    public:
        explicit Game(const Maze& maze)
            : maze_(maze),
            player_(maze.entrance()),
            trail_(static_cast<std::size_t>(maze.rows() + 2),
                std::vector<bool>(static_cast<std::size_t>(maze.cols() + 2), false)) {}

        void run() {
            const HintResult route = shortestPath(maze_, maze_.entrance());
            if (!route.reachable) {
                std::cout << "No path: cannot start game\n";
                return;
            }

            std::cout << "Commands: w=up, a=left, s=down, d=right, h=hint, r=restart, q=quit\n";
            std::cout << "Shortest steps=" << route.distance << "\n";
            reset();
            draw();

            while (true) {
                std::string command;
                if (!(std::cin >> command)) {
                    std::cout << "Game quit\n";
                    return;
                }
                if (command.size() != 1) {
                    std::cout << "Unknown command\n";
                    continue;
                }

                const char key = command[0];
                if (key == 'q') {
                    std::cout << "Game quit\n";
                    return;
                }
                if (key == 'r') {
                    reset();
                    std::cout << "Restarted\n";
                    draw();
                    continue;
                }
                if (key == 'h') {
                    showHint();
                    continue;
                }

                int dir = 0;
                if (key == 'd') dir = 1;
                if (key == 's') dir = 2;
                if (key == 'a') dir = 3;
                if (key == 'w') dir = 4;
                if (dir == 0) {
                    std::cout << "Unknown command\n";
                    continue;
                }

                const Position next{ player_.row + kDr[dir],
                                    player_.col + kDc[dir] };
                if (!maze_.isOpen(next)) {
                    ++bumps_;
                    std::cout << "Blocked\n";
                    draw();
                    continue;
                }

                trail_[static_cast<std::size_t>(player_.row)]
                    [static_cast<std::size_t>(player_.col)] = true;
                player_ = next;
                ++steps_;
                draw();

                if (player_ == maze_.exit()) {
                    finish(route.distance);
                    return;
                }
            }
        }

    private:
        void reset() {
            player_ = maze_.entrance();
            steps_ = 0;
            hints_ = 0;
            bumps_ = 0;
            started_ = std::chrono::steady_clock::now();
            for (auto& row : trail_) {
                std::fill(row.begin(), row.end(), false);
            }
        }

        void draw() const {
            printMaze(maze_, player_, &trail_);
            std::cout << '\n';
        }

        void showHint() {
            const HintResult hint = shortestPath(maze_, player_);
            if (!hint.reachable) {
                std::cout << "No path\n";
                return;
            }
            ++hints_;
            std::cout << "Hint next=(" << hint.next.row << "," << hint.next.col
                << ") remaining=" << hint.distance << "\n";
        }

        void finish(int shortest) {
            const long long seconds = std::chrono::duration_cast<std::chrono::seconds>(
                std::chrono::steady_clock::now() - started_).count();
            const int penalty = 2 * (steps_ - shortest) + 5 * hints_ + 2 * bumps_;
            const int score = std::clamp(100 - penalty, 0, 100);
            std::cout << "You win! steps=" << steps_ << " shortest=" << shortest
                << " hints=" << hints_ << " bumps=" << bumps_
                << " score=" << score << " seconds=" << seconds << "\n";
        }

        const Maze& maze_;
        Position player_;
        std::vector<std::vector<bool>> trail_;
        int steps_ = 0;
        int hints_ = 0;
        int bumps_ = 0;
        std::chrono::steady_clock::time_point started_{};
    };

}  // namespace lab3

int main() {
    using namespace lab3;

    std::cout << "Maze Game (C++17)\n";
    std::cout << "Input rows and columns (2..20):\n";
    int rows = 0;
    int cols = 0;
    if (!(std::cin >> rows >> cols)) {
        std::cout << "Invalid input\n";
        return 1;
    }
    if (rows < kMinSize || rows > kMaxSize ||
        cols < kMinSize || cols > kMaxSize) {
        std::cout << "Invalid size: rows and columns must be in [2,20]\n";
        return 1;
    }

    Maze maze(rows, cols);
    std::cout << "1.Generate 2.Input matrix\n";
    int mode = 0;
    if (!(std::cin >> mode)) {
        std::cout << "Invalid input\n";
        return 1;
    }

    if (mode == 1) {
        unsigned long long seed = 0;
        std::cout << "Input random seed:\n";
        if (!(std::cin >> seed)) {
            std::cout << "Invalid input\n";
            return 1;
        }
        maze.generate(seed);
        std::cout << "Generated with seed=" << seed << "\n";
    }
    else if (mode == 2) {
        std::cout << "Input " << rows << "x" << cols
            << " matrix, 0=road 1=wall, row by row:\n";
        std::vector<int> cells;
        cells.reserve(static_cast<std::size_t>(rows * cols));
        for (int i = 0; i < rows * cols; ++i) {
            int value = 0;
            if (!(std::cin >> value) || (value != 0 && value != 1)) {
                std::cout << "Invalid matrix value\n";
                return 1;
            }
            cells.push_back(value);
        }
        if (!maze.load(cells)) {
            std::cout << "Invalid matrix\n";
            return 1;
        }
    }
    else {
        std::cout << "Invalid mode\n";
        return 1;
    }

    std::cout << "Map:\n";
    printMaze(maze);
    std::cout << "1.Play 2.Auto path 0.Exit\n";

    int choice = 0;
    while (std::cin >> choice && choice != 0) {
        if (choice == 1) {
            Game game(maze);
            game.run();
        }
        else if (choice == 2) {
            const SearchResult result = findPath(maze);
            if (!result.found) {
                std::cout << "No path\n";
            }
            else {
                std::cout << "Path steps=" << result.moves() << "\n";
                for (const Step& step : result.path) {
                    std::cout << "(" << step.pos.row << "," << step.pos.col
                        << "," << step.dir << ") ";
                }
                std::cout << "\n";
            }
        }
        else {
            std::cout << "Invalid choice\n";
        }
        std::cout << "1.Play 2.Auto path 0.Exit\n";
    }

    return 0;
}