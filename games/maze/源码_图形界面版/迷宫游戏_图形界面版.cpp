// 实验三 · 迷宫游戏（Windows 图形界面版）
//
// 单文件 C++17 实现，包含：
//   * 随机 DFS 挖洞生成地图
//   * 链栈非递归深度优先寻路（求一条通路）
//   * 循环队列广度优先搜索（求最短步数与下一步提示）
//   * 手动移动、撞墙统计、BFS 提示、自动寻路、重开、随机地图与手动输入矩阵
//   * 取景器：大图默认只显示居中 20×20 视口，滚轮缩放、右键拖动、0 键复位，玩家/探头自动跟随
//   * 支持 2–999 阶迷宫、窗口自由缩放 / F11 全屏以及 10×10 起步的连续闯关模式
//   * 通关结算页：逐项列出最短 / 实际 / 多走步数、撞墙、提示、用时、自动辅助与计分分解

#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0601
#endif
#define NOMINMAX
#ifndef UNICODE
#define UNICODE
#endif
#define _UNICODE
#define WIN32_LEAN_AND_MEAN

#include <windows.h>
#include <windowsx.h>
#include <commctrl.h>
#include <shellapi.h>
#include <uxtheme.h>

#include <algorithm>
#include <cerrno>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdlib>
#include <cstdio>
#include <cstring>
#include <cwchar>
#include <cwctype>
#include <string>
#include <vector>

// ---------------------------------------------------------------------------
// 核心数据结构与迷宫算法
// ---------------------------------------------------------------------------

const int MAXN = 999;
int rows = 11, cols = 11;
static std::vector<uint8_t> g_maze(11 * 11, 1);
int dr[4] = {0, 1, 0, -1};   // 东、南、西、北
int dc[4] = {1, 0, -1, 0};

static inline uint8_t& MazeAt(int r, int c) {
    return g_maze[static_cast<size_t>(r) * static_cast<size_t>(cols) + static_cast<size_t>(c)];
}

static inline size_t CellIdx(int r, int c) {
    return static_cast<size_t>(r) * static_cast<size_t>(cols) + static_cast<size_t>(c);
}

static void ResizeMaze(int r, int c, uint8_t fillVal = 1) {
    rows = r;
    cols = c;
    g_maze.assign(static_cast<size_t>(rows) * static_cast<size_t>(cols), fillVal);
}

struct Step {
    int r, c, dir;
};

struct Node {
    Step data;
    Node* next;
};

typedef Node* LinkStack;

void Push(LinkStack& top, Step x) {
    Node* p = new Node;
    p->data = x;
    p->next = top;
    top = p;
}

void Pop(LinkStack& top) {
    Node* p = top;
    top = top->next;
    delete p;
}

bool Pass(int r, int c) {
    if (r < 0 || r >= rows || c < 0 || c >= cols) return false;
    size_t idx = CellIdx(r, c);
    return idx < g_maze.size() && g_maze[idx] == 0;
}

// 用顺序栈执行随机深度优先回溯挖通道；偶数尺寸额外连接出口。
void Generate(unsigned int seed) {
    std::srand(seed);
    ResizeMaze(rows, cols, 1);

    std::vector<Step> stack;
    stack.reserve(static_cast<size_t>((rows + 1) / 2) * static_cast<size_t>((cols + 1) / 2) + 4);
    stack.push_back({0, 0, 0});
    MazeAt(0, 0) = 0;

    while (!stack.empty()) {
        int r = stack.back().r, c = stack.back().c;
        int options[4], count = 0;
        for (int d = 0; d < 4; ++d) {
            int nr = r + 2 * dr[d], nc = c + 2 * dc[d];
            if (nr >= 0 && nr < rows && nc >= 0 && nc < cols &&
                MazeAt(nr, nc) == 1)
                options[count++] = d;
        }
        if (count == 0) {
            stack.pop_back();
            continue;
        }
        int d = options[std::rand() % count];
        MazeAt(r + dr[d], c + dc[d]) = 0;
        r += 2 * dr[d];
        c += 2 * dc[d];
        MazeAt(r, c) = 0;
        stack.push_back({r, c, 0});
    }

    int r = (rows - 1) / 2 * 2;
    int c = (cols - 1) / 2 * 2;
    while (r < rows - 1) MazeAt(++r, c) = 0;
    while (c < cols - 1) MazeAt(r, ++c) = 0;

    // 按约 5% 概率打通少量纯分隔两条走廊的内部单薄墙体，形成适度环路以便对比 DFS 与 BFS 路径长度。
    for (int rr = 1; rr < rows - 1; ++rr) {
        for (int cc = 1; cc < cols - 1; ++cc) {
            if (MazeAt(rr, cc) != 1) continue;
            bool horizBridge = (MazeAt(rr, cc - 1) == 0 && MazeAt(rr, cc + 1) == 0 &&
                                MazeAt(rr - 1, cc) == 1 && MazeAt(rr + 1, cc) == 1);
            bool vertBridge  = (MazeAt(rr - 1, cc) == 0 && MazeAt(rr + 1, cc) == 0 &&
                                MazeAt(rr, cc - 1) == 1 && MazeAt(rr, cc + 1) == 1);
            if ((horizBridge || vertBridge) && (std::rand() % 100 < 5)) {
                MazeAt(rr, cc) = 0;
            }
        }
    }
}

// BFS 记录父结点，返回当前位置到出口的最短距离和下一步。
int Shortest(int sr, int sc, int& nextR, int& nextC) {
    if (!Pass(sr, sc) || !Pass(rows - 1, cols - 1)) return -1;

    const size_t total = static_cast<size_t>(rows) * static_cast<size_t>(cols);
    std::vector<int> dist(total, -1);
    std::vector<int> parent(total, -1);
    std::vector<int> queue;
    queue.reserve(total);

    int startIdx = static_cast<int>(CellIdx(sr, sc));
    int endIdx = static_cast<int>(CellIdx(rows - 1, cols - 1));
    queue.push_back(startIdx);
    dist[static_cast<size_t>(startIdx)] = 0;

    size_t front = 0;
    while (front < queue.size()) {
        int u = queue[front++];
        if (u == endIdx) break;
        int ur = u / cols, uc = u % cols;
        int ud = dist[static_cast<size_t>(u)];
        for (int d = 0; d < 4; ++d) {
            int nr = ur + dr[d], nc = uc + dc[d];
            if (Pass(nr, nc)) {
                size_t ni = CellIdx(nr, nc);
                if (dist[ni] == -1) {
                    dist[ni] = ud + 1;
                    parent[ni] = u;
                    queue.push_back(static_cast<int>(ni));
                }
            }
        }
    }

    if (dist[static_cast<size_t>(endIdx)] < 0) return -1;

    nextR = sr;
    nextC = sc;
    int cur = endIdx;
    while (cur != startIdx && cur >= 0) {
        nextR = cur / cols;
        nextC = cur % cols;
        cur = parent[static_cast<size_t>(cur)];
    }
    return dist[static_cast<size_t>(endIdx)];
}

// 同一套 BFS 记录父结点，重建从当前位置到出口的完整最短路径。
bool ShortestPathFrom(int sr, int sc, std::vector<Step>& outPath) {
    outPath.clear();
    if (!Pass(sr, sc) || !Pass(rows - 1, cols - 1)) return false;

    const size_t total = static_cast<size_t>(rows) * static_cast<size_t>(cols);
    std::vector<int> dist(total, -1);
    std::vector<int> parent(total, -1);
    std::vector<int> queue;
    queue.reserve(total);

    int startIdx = static_cast<int>(CellIdx(sr, sc));
    int endIdx = static_cast<int>(CellIdx(rows - 1, cols - 1));
    queue.push_back(startIdx);
    dist[static_cast<size_t>(startIdx)] = 0;

    size_t front = 0;
    while (front < queue.size()) {
        int u = queue[front++];
        if (u == endIdx) break;
        int ur = u / cols, uc = u % cols;
        int ud = dist[static_cast<size_t>(u)];
        for (int d = 0; d < 4; ++d) {
            int nr = ur + dr[d], nc = uc + dc[d];
            if (Pass(nr, nc)) {
                size_t ni = CellIdx(nr, nc);
                if (dist[ni] == -1) {
                    dist[ni] = ud + 1;
                    parent[ni] = u;
                    queue.push_back(static_cast<int>(ni));
                }
            }
        }
    }

    if (dist[static_cast<size_t>(endIdx)] < 0) return false;

    std::vector<Step> rev;
    rev.reserve(static_cast<size_t>(dist[static_cast<size_t>(endIdx)]) + 1);
    int cur = endIdx;
    while (cur != startIdx && cur >= 0) {
        rev.push_back({cur / cols, cur % cols, 0});
        cur = parent[static_cast<size_t>(cur)];
    }
    rev.push_back({sr, sc, 0});
    outPath.assign(rev.rbegin(), rev.rend());
    return true;
}

// 预跑相同的链栈深搜，给压栈、回溯和找到出口的动画分配时间。
static size_t CountDfsOperations() {
    if (!Pass(0, 0)) return 0;

    const size_t total = static_cast<size_t>(rows) * static_cast<size_t>(cols);
    std::vector<uint8_t> visited(total, 0);
    LinkStack top = nullptr;
    Push(top, {0, 0, 0});
    visited[0] = 1;

    size_t work = 0;
    while (top != nullptr) {
        Step& x = top->data;
        if (x.r == rows - 1 && x.c == cols - 1) {
            ++work;
            break;
        }
        if (x.dir == 4) {
            ++work;
            Pop(top);
            continue;
        }

        int d = x.dir++;
        int nr = x.r + dr[d], nc = x.c + dc[d];
        if (Pass(nr, nc)) {
            size_t ni = CellIdx(nr, nc);
            if (!visited[ni]) {
                visited[ni] = 1;
                Push(top, {nr, nc, 0});
                ++work;
            }
        }
    }

    while (top != nullptr) Pop(top);
    return work;
}

// 默认演示地图：11×11 手工矩阵。第一个 BFS 提示向东；从起点按上撞边界。
static const int kDefaultMaze[11][11] = {
    {0,0,0,1,0,0,0,0,0,0,0},
    {1,1,0,1,0,1,0,1,1,1,1},
    {0,0,0,1,0,1,0,1,0,0,0},
    {0,1,0,1,0,1,0,1,0,1,0},
    {0,1,0,0,0,1,0,0,0,1,0},
    {0,1,1,1,1,1,0,1,1,1,0},
    {0,0,0,0,0,1,0,0,0,0,0},
    {1,1,1,1,0,1,1,1,0,1,0},
    {0,0,0,1,0,1,0,0,0,1,0},
    {0,1,1,1,0,1,1,1,1,1,0},
    {0,0,0,0,0,0,0,0,0,0,0},
};

// ---------------------------------------------------------------------------
// 配色、字体与布局
// ---------------------------------------------------------------------------

static const COLORREF kBg          = RGB(238, 240, 243);
static const COLORREF kCard        = RGB(255, 255, 255);
static const COLORREF kCardBorder  = RGB(214, 219, 226);
static const COLORREF kCardShadow  = RGB(228, 232, 238);
static const COLORREF kInk         = RGB(17, 20, 26);
static const COLORREF kMuted       = RGB(96, 104, 118);
static const COLORREF kFaint       = RGB(142, 150, 163);
static const COLORREF kAccent      = RGB(24, 28, 36);
static const COLORREF kAccentDark  = RGB(12, 15, 20);
static const COLORREF kAccentSoft  = RGB(236, 239, 244);
static const COLORREF kGold        = RGB(235, 87, 36);
static const COLORREF kGoldDark    = RGB(190, 62, 20);
static const COLORREF kGoldSoft    = RGB(254, 238, 231);
static const COLORREF kBlue        = RGB(37, 99, 235);
static const COLORREF kBlueDark    = RGB(29, 78, 216);
static const COLORREF kBlueSoft    = RGB(235, 242, 255);
static const COLORREF kGreen       = RGB(16, 148, 102);
static const COLORREF kGreenDark   = RGB(11, 110, 76);
static const COLORREF kGreenSoft   = RGB(230, 246, 239);
static const COLORREF kRed         = RGB(217, 45, 56);
static const COLORREF kRedSoft     = RGB(254, 232, 234);
static const COLORREF kBoardBase   = RGB(22, 25, 32);
static const COLORREF kWall        = RGB(38, 43, 54);
static const COLORREF kWallHot     = RGB(52, 58, 72);
static const COLORREF kCorridor    = RGB(249, 250, 252);
static const COLORREF kStartTile   = RGB(216, 243, 230);
static const COLORREF kExitTile    = RGB(254, 228, 220);
static const COLORREF kPathTile    = RGB(219, 234, 254);
static const COLORREF kHintTile    = RGB(255, 241, 228);
static const COLORREF kHoverTile   = RGB(235, 241, 248);
static const COLORREF kDeadTile    = RGB(186, 194, 205);
static const COLORREF kDeadBorder  = RGB(152, 162, 176);
static const COLORREF kProbeHead   = RGB(18, 64, 186);
static const COLORREF kBtnBg       = RGB(246, 248, 250);
static const COLORREF kBtnBorder   = RGB(205, 211, 220);
static const COLORREF kBtnPressed  = RGB(232, 236, 242);
static const COLORREF kStatusBg    = RGB(246, 248, 251);
static const COLORREF kStatusLine  = RGB(216, 222, 230);
static const COLORREF kDialogBg    = RGB(243, 245, 248);
static const COLORREF kWhite       = RGB(255, 255, 255);
static const COLORREF kBlack       = RGB(17, 20, 26);

static const wchar_t kMainClass[]   = L"MazeGameExperiment3Main";
static const wchar_t kBoardClass[]  = L"MazeGameExperiment3Board";
static const wchar_t kManualClass[] = L"MazeGameExperiment3Manual";
static const wchar_t kAppTitle[]    = L"迷宫游戏 · 实验三";
static const wchar_t kManualTitle[] = L"手动矩阵 · 迷宫游戏";

enum ControlId {
    IDC_BOARD = 1000,
    IDC_UP = 1001,
    IDC_LEFT = 1002,
    IDC_RIGHT = 1003,
    IDC_DOWN = 1004,
    IDC_HINT = 1010,
    IDC_DFS = 1011,
    IDC_RESTART = 1012,
    IDC_AUTO = 1013,
    IDC_STATUS = 1020,
    IDC_ROWS_EDIT = 1030,
    IDC_COLS_EDIT = 1031,
    IDC_SEED_EDIT = 1032,
    IDC_RANDOM = 1040,
    IDC_MANUAL = 1041,
    IDC_CAMPAIGN = 1042,

    IDC_M_ROW = 2001,
    IDC_M_COL = 2002,
    IDC_M_MATRIX = 2003,
    IDC_M_ERROR = 2004,
    IDC_M_APPLY = 2005,
    IDC_M_CANCEL = 2006,
};

struct Box {
    int x = 0, y = 0, w = 0, h = 0;
    RECT rect() const {
        RECT r = {x, y, x + w, y + h};
        return r;
    }
};

static HINSTANCE g_inst = nullptr;
static HICON g_appIcon = nullptr;
static HICON g_appIconSm = nullptr;
static int g_uiDpi = 96;

static HWND g_hMain = nullptr;
static HWND g_hBoard = nullptr;
static HWND g_hUp = nullptr, g_hLeft = nullptr, g_hRight = nullptr, g_hDown = nullptr;
static HWND g_hHint = nullptr, g_hDfs = nullptr, g_hRestart = nullptr, g_hAuto = nullptr;
static HWND g_hStatus = nullptr;
static HWND g_hRowsEdit = nullptr, g_hColsEdit = nullptr, g_hSeedEdit = nullptr;
static HWND g_hRandom = nullptr, g_hManual = nullptr, g_hCampaign = nullptr;
static HWND g_hManualDlg = nullptr;

static std::vector<HWND> g_tabOrder;

static Box g_leftCard, g_opsCard, g_mapCard, g_boardBox, g_statsBox, g_legendBox;
static Box g_upBox, g_leftBox, g_centerBox, g_rightBox, g_downBox;
static Box g_hintBox, g_dfsBox, g_autoBox, g_restartBox, g_statusBox;
static Box g_rowEditBox, g_colEditBox, g_seedEditBox, g_randomBox, g_campaignBox, g_manualBox;

// 全屏切换状态
static bool g_isFullscreen = false;
static DWORD g_savedStyle = 0;
static DWORD g_savedExStyle = 0;
static WINDOWPLACEMENT g_savedPlacement = {};

static HFONT g_fontTitle = nullptr, g_fontH1 = nullptr, g_fontH2 = nullptr;
static HFONT g_fontH3 = nullptr, g_fontBody = nullptr, g_fontBodyBold = nullptr;
static HFONT g_fontSmall = nullptr, g_fontSmallBold = nullptr;
static HFONT g_fontButton = nullptr, g_fontButtonSmall = nullptr;
static HFONT g_fontStatValue = nullptr, g_fontStatLabel = nullptr;
static HFONT g_fontMono = nullptr, g_fontMonoSmall = nullptr, g_fontToken = nullptr;

static HBRUSH g_brBg = nullptr, g_brCard = nullptr, g_brWhite = nullptr;
static HBRUSH g_brDialog = nullptr, g_brAccent = nullptr, g_brInk = nullptr;

static int D(int v) {
    return MulDiv(v, g_uiDpi, 96);
}

static int ClampInt(int v, int lo, int hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

static double ClampDouble(double v, double lo, double hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

static COLORREF MixColor(COLORREF a, COLORREF b, int pct) {
    int p = ClampInt(pct, 0, 100);
    return RGB(
        (GetRValue(a) * (100 - p) + GetRValue(b) * p) / 100,
        (GetGValue(a) * (100 - p) + GetGValue(b) * p) / 100,
        (GetBValue(a) * (100 - p) + GetBValue(b) * p) / 100);
}

static COLORREF Darken(COLORREF c, int delta) {
    return RGB(ClampInt(GetRValue(c) - delta, 0, 255),
               ClampInt(GetGValue(c) - delta, 0, 255),
               ClampInt(GetBValue(c) - delta, 0, 255));
}

static COLORREF Lighten(COLORREF c, int delta) {
    return RGB(ClampInt(GetRValue(c) + delta, 0, 255),
               ClampInt(GetGValue(c) + delta, 0, 255),
               ClampInt(GetBValue(c) + delta, 0, 255));
}

// ---------------------------------------------------------------------------
// 运行状态
// ---------------------------------------------------------------------------

enum class MapKind { Default, Random, Manual, Campaign };
enum class Tone { Info, Success, Warn, Error };

struct GameRound {
    int playerR = 0;
    int playerC = 0;
    int steps = 0;
    int bumps = 0;
    int hints = 0;
    bool playable = false;
    bool won = false;
    int shortest = -1;
    bool hintActive = false;
    int hintR = -1;
    int hintC = -1;
    int hintDistance = 0;
    bool showDfs = false;
    std::vector<Step> dfsPath;
    bool dfsRunning = false;
    LinkStack dfsTop = nullptr;
    std::vector<uint8_t> dfsVisited;
    std::vector<uint8_t> dfsCellState;
    int dfsHeadR = -1;
    int dfsHeadC = -1;
    int dfsExplored = 0;
    int dfsBacktracks = 0;
    size_t dfsOperations = 0;
    bool autoRunning = false;
    bool usedAuto = false;
    std::vector<Step> autoPath;
    size_t autoIndex = 0;
    std::chrono::steady_clock::time_point startedAt{};
    std::chrono::steady_clock::time_point animationStartedAt{};
    long long finalSeconds = 0;
    int finalScore = 0;
};

static GameRound g_game;
static MapKind g_mapKind = MapKind::Default;
static unsigned int g_mapSeed = 2026;
static DWORD g_bumpFlashUntil = 0;
static int g_bumpFlashR = -1, g_bumpFlashC = -1;
static int g_hoverR = -1, g_hoverC = -1;
static bool g_trackingLeave = false;
static int g_lastTimerSecond = -1;

// 闯关从 10×10 开始，每关行列各加 5，最后一关取尺寸上限。
constexpr int kCampaignStartSize = 10;
constexpr int kCampaignSizeStep = 5;
constexpr int kCampaignLastLevel = 1 + (MAXN - kCampaignStartSize + kCampaignSizeStep - 1) / kCampaignSizeStep;

static int CampaignSize(int level) {
    return std::min(MAXN, kCampaignStartSize + (level - 1) * kCampaignSizeStep);
}

static bool g_campaignMode = false;
static int  g_campaignLevel = 1;
static int  g_campaignCleared = 0;
static int  g_campaignTotalScore = 0;
static unsigned int g_campaignBaseSeed = 2026;
// 已计入闯关累计的最高关卡：同一关重玩再通关只刷新结算页，不重复累计关数与总分
static int  g_campaignCreditLevel = 0;
// 本次通关是否计入了闯关累计，以及计入的关卡加权分
static bool g_roundCreditCounted = false;
static int  g_roundCreditPoints = 0;

// 取景器状态：大图默认只看居中的 20×20，滚轮缩放、右键拖动、0 键复位。
static const int kViewMax = 20;          // 大图默认只看 20×20
static double g_zoom = 1.0;              // 1.0 = 刚好按 20×20 适配
static double g_centerR = -1.0;         // 视野中心（格子坐标，<0 表示用地图中心）
static double g_centerC = -1.0;
static bool   g_panning = false;        // 右键拖动中
static POINT  g_panStart{};
static double g_panCenterR = 0.0, g_panCenterC = 0.0;
static bool   g_zoomHintShown = false;  // 状态栏只提示一次取景器用法

static std::wstring g_statusTitle = L"就绪";
static std::wstring g_statusDetail;
static Tone g_statusTone = Tone::Info;

static bool g_manualOpen = false;

// ---------------------------------------------------------------------------
// 基础文本与 GDI 辅助
// ---------------------------------------------------------------------------

static std::wstring GetWindowTextString(HWND hwnd) {
    int n = GetWindowTextLengthW(hwnd);
    if (n <= 0) return std::wstring();
    std::vector<wchar_t> buf(static_cast<size_t>(n) + 1, L'\0');
    GetWindowTextW(hwnd, buf.data(), n + 1);
    return std::wstring(buf.data(), static_cast<size_t>(n));
}

static void FillRectColor(HDC dc, const RECT& rc, COLORREF color) {
    HBRUSH br = CreateSolidBrush(color);
    FillRect(dc, &rc, br);
    DeleteObject(br);
}

static void FillRoundRectColor(HDC dc, const RECT& rc, int radius,
                               COLORREF fill, COLORREF border, int borderWidth = 1,
                               HPEN customPen = nullptr) {
    HBRUSH br = CreateSolidBrush(fill);
    HPEN pen = customPen ? customPen : CreatePen(PS_SOLID, borderWidth, border);
    HGDIOBJ oldBrush = SelectObject(dc, br);
    HGDIOBJ oldPen = SelectObject(dc, pen);
    RoundRect(dc, rc.left, rc.top, rc.right, rc.bottom, radius, radius);
    SelectObject(dc, oldPen);
    SelectObject(dc, oldBrush);
    if (!customPen) DeleteObject(pen);
    DeleteObject(br);
}

static void DrawTextIn(HDC dc, const std::wstring& text, RECT rc, HFONT font,
                       COLORREF color, UINT flags) {
    if (text.empty() || font == nullptr) return;
    HGDIOBJ oldFont = SelectObject(dc, font);
    int oldBkMode = SetBkMode(dc, TRANSPARENT);
    COLORREF oldColor = SetTextColor(dc, color);
    DrawTextW(dc, text.c_str(), static_cast<int>(text.size()), &rc,
              flags | DT_NOPREFIX);
    SetTextColor(dc, oldColor);
    SetBkMode(dc, oldBkMode);
    SelectObject(dc, oldFont);
}

static int MeasureTextWidth(HDC dc, const std::wstring& text, HFONT font) {
    HGDIOBJ oldFont = SelectObject(dc, font);
    SIZE sz = {};
    GetTextExtentPoint32W(dc, text.c_str(), static_cast<int>(text.size()), &sz);
    SelectObject(dc, oldFont);
    return sz.cx;
}

static HFONT MakeFont(int tenthsOfPt, int weight, const wchar_t* face = L"Microsoft YaHei UI") {
    return CreateFontW(
        -MulDiv(tenthsOfPt, g_uiDpi, 720), 0, 0, 0, weight, FALSE, FALSE, FALSE,
        DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
        CLEARTYPE_QUALITY, DEFAULT_PITCH | FF_DONTCARE, face);
}

static void CreateUiFonts() {
    g_fontTitle       = MakeFont(260, FW_SEMIBOLD);
    g_fontH1          = MakeFont(175, FW_SEMIBOLD);
    g_fontH2          = MakeFont(148, FW_SEMIBOLD);
    g_fontH3          = MakeFont(122, FW_SEMIBOLD);
    g_fontBody        = MakeFont(100, FW_NORMAL);
    g_fontBodyBold    = MakeFont(100, FW_SEMIBOLD);
    g_fontSmall       = MakeFont(88, FW_NORMAL);
    g_fontSmallBold   = MakeFont(88, FW_SEMIBOLD);
    g_fontButton      = MakeFont(108, FW_SEMIBOLD);
    g_fontButtonSmall = MakeFont(94, FW_SEMIBOLD);
    g_fontStatValue   = MakeFont(156, FW_SEMIBOLD);
    g_fontStatLabel   = MakeFont(84, FW_NORMAL);
    g_fontMono        = MakeFont(105, FW_NORMAL, L"Consolas");
    g_fontMonoSmall   = MakeFont(84, FW_SEMIBOLD, L"Consolas");
    g_fontToken       = MakeFont(102, FW_BOLD);
}

static void DestroyUiFonts() {
    HFONT fonts[] = {
        g_fontTitle, g_fontH1, g_fontH2, g_fontH3, g_fontBody, g_fontBodyBold,
        g_fontSmall, g_fontSmallBold, g_fontButton, g_fontButtonSmall,
        g_fontStatValue, g_fontStatLabel, g_fontMono, g_fontMonoSmall, g_fontToken,
    };
    for (HFONT f : fonts)
        if (f) DeleteObject(f);
}

static void CreateUiBrushes() {
    g_brBg = CreateSolidBrush(kBg);
    g_brCard = CreateSolidBrush(kCard);
    g_brWhite = CreateSolidBrush(kWhite);
    g_brDialog = CreateSolidBrush(kDialogBg);
    g_brAccent = CreateSolidBrush(kAccent);
    g_brInk = CreateSolidBrush(kInk);
}

static void DestroyUiBrushes() {
    HBRUSH brushes[] = {g_brBg, g_brCard, g_brWhite, g_brDialog, g_brAccent, g_brInk};
    for (HBRUSH b : brushes)
        if (b) DeleteObject(b);
}

// ---------------------------------------------------------------------------
// 布局
// ---------------------------------------------------------------------------

static void BuildLayout(int clientW = -1, int clientH = -1) {
    if (clientW <= 0) clientW = D(1200);
    if (clientH <= 0) clientH = D(820);

    int pad = D(24);
    int colGap = D(16);
    int topY = D(96);
    int sideW = (clientW >= D(1080)) ? D(432) : std::max(D(390), clientW * 38 / 100);
    int sideX = clientW - pad - sideW;
    int leftW = std::max(D(460), sideX - colGap - pad);
    int bodyH = std::max(D(540), clientH - topY - pad);

    g_leftCard = {pad, topY, leftW, bodyH};
    g_opsCard  = {sideX, topY, sideW, D(470)};
    g_mapCard  = {sideX, topY + D(470) + D(16), sideW,
                  std::max(D(190), bodyH - D(470) - D(16))};

    g_statsBox  = {g_leftCard.x + D(18), g_leftCard.y + g_leftCard.h - D(86),
                   g_leftCard.w - D(36), D(70)};
    g_legendBox = {g_leftCard.x + D(18), g_statsBox.y - D(26),
                   g_leftCard.w - D(36), D(20)};

    int boardTop = g_leftCard.y + D(76);
    int boardW = std::max(D(240), g_leftCard.w - D(56));
    int boardH = std::max(D(240), g_legendBox.y - D(12) - boardTop);
    g_boardBox = {g_leftCard.x + D(28), boardTop, boardW, boardH};

    int ox = g_opsCard.x;
    int oy = g_opsCard.y;
    int omx = D(28);
    int oiw = g_opsCard.w - 2 * omx;
    int dgap = D(14);
    int dbtnW = (oiw - 2 * dgap) / 3;
    int col0 = ox + omx;
    int col1 = col0 + dbtnW + dgap;
    int col2 = col1 + dbtnW + dgap;

    g_upBox     = {col1, oy + D(74),  dbtnW, D(52)};
    g_leftBox   = {col0, oy + D(132), dbtnW, D(52)};
    g_centerBox = {col1, oy + D(132), dbtnW, D(52)};
    g_rightBox  = {col2, oy + D(132), dbtnW, D(52)};
    g_downBox   = {col1, oy + D(190), dbtnW, D(52)};

    int agap = D(12);
    int actW = (oiw - agap) / 2;
    int act0 = ox + omx;
    int act1 = act0 + actW + agap;

    g_hintBox    = {act0, oy + D(256), actW, D(46)};
    g_dfsBox     = {act1, oy + D(256), actW, D(46)};
    g_autoBox    = {act0, oy + D(308), actW, D(46)};
    g_restartBox = {act1, oy + D(308), actW, D(46)};
    g_statusBox  = {act0, oy + D(360), oiw,  D(94)};

    int mx = g_mapCard.x;
    int my = g_mapCard.y;
    int mw = g_mapCard.w;
    int miw = mw - D(56);
    int editY = my + D(50);

    g_rowEditBox  = {mx + D(50), editY, D(54), D(32)};
    g_colEditBox  = {g_rowEditBox.x + g_rowEditBox.w + D(30), editY, D(54), D(32)};
    int seedX = g_colEditBox.x + g_colEditBox.w + D(44);
    g_seedEditBox = {seedX, editY, std::max(D(80), (mx + mw - D(28)) - seedX), D(32)};

    int gap3 = D(8);
    int bw3 = (miw - 2 * gap3) / 3;
    int btnY = my + D(94);
    g_randomBox   = {mx + D(28), btnY, bw3, D(38)};
    g_campaignBox = {mx + D(28) + bw3 + gap3, btnY, bw3, D(38)};
    g_manualBox   = {mx + D(28) + 2 * (bw3 + gap3), btnY, miw - 2 * (bw3 + gap3), D(38)};
}

static void RelayoutControls() {
    if (!g_hMain) return;
    struct Pair { HWND h; const Box* b; };
    const Pair items[] = {
        {g_hBoard, &g_boardBox},
        {g_hUp, &g_upBox},
        {g_hLeft, &g_leftBox},
        {g_hRight, &g_rightBox},
        {g_hDown, &g_downBox},
        {g_hHint, &g_hintBox},
        {g_hDfs, &g_dfsBox},
        {g_hAuto, &g_autoBox},
        {g_hRestart, &g_restartBox},
        {g_hStatus, &g_statusBox},
        {g_hRowsEdit, &g_rowEditBox},
        {g_hColsEdit, &g_colEditBox},
        {g_hSeedEdit, &g_seedEditBox},
        {g_hRandom, &g_randomBox},
        {g_hCampaign, &g_campaignBox},
        {g_hManual, &g_manualBox},
    };
    HDWP hdwp = BeginDeferWindowPos(static_cast<int>(sizeof(items) / sizeof(items[0])));
    if (!hdwp) {
        for (const Pair& it : items) {
            if (it.h) {
                MoveWindow(it.h, it.b->x, it.b->y, it.b->w, it.b->h, TRUE);
            }
        }
        return;
    }
    for (const Pair& it : items) {
        if (it.h) {
            hdwp = DeferWindowPos(hdwp, it.h, nullptr, it.b->x, it.b->y, it.b->w, it.b->h,
                                  SWP_NOZORDER | SWP_NOACTIVATE);
        }
    }
    EndDeferWindowPos(hdwp);
}

// ---------------------------------------------------------------------------
// 游戏状态与文案
// ---------------------------------------------------------------------------

static long long ElapsedSeconds() {
    if (g_game.won && g_game.finalSeconds >= 0) return g_game.finalSeconds;
    auto now = std::chrono::steady_clock::now();
    auto sec = std::chrono::duration_cast<std::chrono::seconds>(now - g_game.startedAt).count();
    return sec < 0 ? 0 : sec;
}

static std::wstring FormatTime(long long seconds) {
    if (seconds < 0) seconds = 0;
    long long h = seconds / 3600;
    long long m = (seconds % 3600) / 60;
    long long s = seconds % 60;
    wchar_t buf[48];
    if (h > 0)
        std::swprintf(buf, 48, L"%lld:%02lld:%02lld", h, m, s);
    else
        std::swprintf(buf, 48, L"%02lld:%02lld", m, s);
    return std::wstring(buf);
}

static std::wstring CellText(int r, int c) {
    std::wstring out = L"(";
    out += std::to_wstring(r + 1);
    out += L", ";
    out += std::to_wstring(c + 1);
    out += L")";
    return out;
}

static const wchar_t* DirName(int d) {
    static const wchar_t* names[4] = {L"东", L"南", L"西", L"北"};
    return (d >= 0 && d < 4) ? names[d] : L"未知";
}

static const wchar_t* DirArrow(int d) {
    static const wchar_t* arrows[4] = {L"→", L"↓", L"←", L"↑"};
    return (d >= 0 && d < 4) ? arrows[d] : L"?";
}

static std::wstring MapKindName() {
    switch (g_mapKind) {
    case MapKind::Random: return L"随机生成";
    case MapKind::Manual: return L"手动矩阵";
    case MapKind::Campaign: return L"闯关第 " + std::to_wstring(g_campaignLevel) + L" 关";
    case MapKind::Default:
    default: return L"默认演示地图";
    }
}

static std::wstring MapKindShort() {
    switch (g_mapKind) {
    case MapKind::Random: return L"随机";
    case MapKind::Manual: return L"手动";
    case MapKind::Campaign: return L"闯关 L" + std::to_wstring(g_campaignLevel);
    case MapKind::Default:
    default: return L"默认演示";
    }
}

static std::wstring MapModeDisplay() {
    std::wstring s = MapKindName();
    s += L" · ";
    s += std::to_wstring(rows);
    s += L" × ";
    s += std::to_wstring(cols);
    if (g_mapKind == MapKind::Random || g_mapKind == MapKind::Campaign) {
        s += L" · 种子 ";
        s += std::to_wstring(g_mapSeed);
    }
    return s;
}

static std::wstring ScoreGrade(int score) {
    if (score >= 95) return L"S";
    if (score >= 85) return L"A";
    if (score >= 70) return L"B";
    if (score >= 55) return L"C";
    return L"D";
}

// 计分明细：每一项都单独保留，供通关结算页逐行展示与手工核对。
//   基础分 = round(100 × 最短步数 ÷ 实际步数)，上限 100
//   提示   每次扣 5，最多扣 30        撞墙 每次扣 2，最多扣 20
//   自动辅助（自动寻路）扣 15         最终得分 = 基础分 − 各项扣分，限定 0–100
//   不设计时奖励：用时只作展示，不参与计分。
struct ScoreBreakdown {
    double baseRaw = 0.0;   // 未取整的基础分
    int base = 0;           // 取整后的基础分（0–100）
    int hintPenalty = 0;    // 提示扣分（0–30）
    int bumpPenalty = 0;    // 撞墙扣分（0–20）
    int autoPenalty = 0;    // 自动辅助扣分（0 或 15）
    int total = 0;          // 最终得分（0–100）
};

static ScoreBreakdown ComputeScoreBreakdown() {
    ScoreBreakdown sb;
    if (!g_game.playable) return sb;
    int steps = std::max(1, g_game.steps);
    int shortest = std::max(1, g_game.shortest);
    sb.baseRaw = 100.0 * static_cast<double>(shortest) / static_cast<double>(steps);
    sb.base = ClampInt(static_cast<int>(std::lround(sb.baseRaw)), 0, 100);
    sb.hintPenalty = std::min(30, std::max(0, g_game.hints) * 5);
    sb.bumpPenalty = std::min(20, std::max(0, g_game.bumps) * 2);
    sb.autoPenalty = g_game.usedAuto ? 15 : 0;
    sb.total = ClampInt(sb.base - sb.hintPenalty - sb.bumpPenalty - sb.autoPenalty, 0, 100);
    return sb;
}

// 通关时冻结的计分明细（结算页按此显示，之后统计变化也不影响已结算的数值）
static ScoreBreakdown g_finalBreakdown;

static void SetStatus(const std::wstring& title, const std::wstring& detail, Tone tone) {
    g_statusTitle = title;
    g_statusDetail = detail;
    g_statusTone = tone;
    if (g_hStatus) {
        std::wstring full = title;
        full += L"\r\n";
        full += detail;
        SetWindowTextW(g_hStatus, full.c_str());
        InvalidateRect(g_hStatus, nullptr, FALSE);
    }
}

static void SyncMapFields() {
    wchar_t buf[32];
    std::swprintf(buf, 32, L"%d", rows);
    if (g_hRowsEdit) SetWindowTextW(g_hRowsEdit, buf);
    std::swprintf(buf, 32, L"%d", cols);
    if (g_hColsEdit) SetWindowTextW(g_hColsEdit, buf);
}

static void InvalidateGameUi() {
    if (g_hBoard) InvalidateRect(g_hBoard, nullptr, FALSE);
    if (g_hMain) InvalidateRect(g_hMain, nullptr, FALSE);
    if (g_hStatus) InvalidateRect(g_hStatus, nullptr, FALSE);
}

static void FreeLinkStack(LinkStack& top) {
    while (top != nullptr) Pop(top);
}

static void StopAuto(bool silent);
static void StopDfsAnim(bool clearOverlay);

static void UpdateControlStates() {
    bool canMove = g_game.playable && !g_game.won && !g_game.autoRunning;
    bool campaignNext = g_campaignMode && g_game.won && rows < MAXN;
    EnableWindow(g_hUp, canMove ? TRUE : FALSE);
    EnableWindow(g_hLeft, canMove ? TRUE : FALSE);
    EnableWindow(g_hRight, canMove ? TRUE : FALSE);
    EnableWindow(g_hDown, canMove ? TRUE : FALSE);
    EnableWindow(g_hHint, (canMove || campaignNext) ? TRUE : FALSE);
    EnableWindow(g_hDfs, !g_game.autoRunning ? TRUE : FALSE);
    EnableWindow(g_hRestart, (g_game.playable || g_game.won) ? TRUE : FALSE);
    EnableWindow(g_hAuto,
                 ((g_game.playable && !g_game.won) || g_game.autoRunning) ? TRUE : FALSE);

    const wchar_t* hintText = campaignNext ? L"下一关 →" : L"提示下一步";
    if (g_hHint && GetWindowTextString(g_hHint) != hintText)
        SetWindowTextW(g_hHint, hintText);

    const wchar_t* dfsText = g_game.dfsRunning
                                 ? L"停止深搜"
                                 : (g_game.showDfs ? L"清除深搜轨迹" : L"深搜显示路径");
    std::wstring current = GetWindowTextString(g_hDfs);
    if (current != dfsText)
        SetWindowTextW(g_hDfs, dfsText);

    const wchar_t* autoText = g_game.autoRunning ? L"停止自动" : L"自动寻路";
    if (g_hAuto && GetWindowTextString(g_hAuto) != autoText)
        SetWindowTextW(g_hAuto, autoText);

    const wchar_t* campText = g_campaignMode ? L"退出闯关" : L"闯关模式";
    if (g_hCampaign && GetWindowTextString(g_hCampaign) != campText)
        SetWindowTextW(g_hCampaign, campText);

    InvalidateRect(g_hUp, nullptr, FALSE);
    InvalidateRect(g_hLeft, nullptr, FALSE);
    InvalidateRect(g_hRight, nullptr, FALSE);
    InvalidateRect(g_hDown, nullptr, FALSE);
    InvalidateRect(g_hHint, nullptr, FALSE);
    InvalidateRect(g_hDfs, nullptr, FALSE);
    if (g_hAuto) InvalidateRect(g_hAuto, nullptr, FALSE);
    InvalidateRect(g_hRestart, nullptr, FALSE);
    if (g_hCampaign) InvalidateRect(g_hCampaign, nullptr, FALSE);
}

static void ResetRoundCounters() {
    StopAuto(true);
    StopDfsAnim(true);
    g_game.playerR = 0;
    g_game.playerC = 0;
    g_game.steps = 0;
    g_game.bumps = 0;
    g_game.hints = 0;
    g_game.won = false;
    g_game.hintActive = false;
    g_game.hintR = -1;
    g_game.hintC = -1;
    g_game.hintDistance = 0;
    g_game.showDfs = false;
    g_game.dfsPath.clear();
    g_game.finalSeconds = 0;
    g_game.finalScore = 0;
    g_game.usedAuto = false;
    g_game.startedAt = std::chrono::steady_clock::now();
    g_bumpFlashUntil = 0;
    g_bumpFlashR = -1;
    g_bumpFlashC = -1;
    g_hoverR = g_hoverC = -1;
    g_lastTimerSecond = -1;
}

static void ComputePlayableFromStart() {
    int nr = 0, nc = 0;
    g_game.shortest = Shortest(0, 0, nr, nc);
    g_game.playable = g_game.shortest >= 0;
}

static void CenterViewOnCell(int r, int c);

static void LoadDefaultMap() {
    ResizeMaze(11, 11, 1);
    for (int r = 0; r < rows; ++r)
        for (int c = 0; c < cols; ++c)
            MazeAt(r, c) = static_cast<uint8_t>(kDefaultMaze[r][c]);
    g_mapKind = MapKind::Default;
}

static void LoadCurrentManualMap(const std::vector<uint8_t>& src, int r, int c) {
    int nr = ClampInt(r, 2, MAXN);
    int nc = ClampInt(c, 2, MAXN);
    ResizeMaze(nr, nc, 1);
    size_t need = static_cast<size_t>(nr) * static_cast<size_t>(nc);
    for (size_t i = 0; i < need && i < src.size(); ++i)
        g_maze[i] = src[i] ? 1 : 0;
    g_mapKind = MapKind::Manual;
}

static void BeginGameRoundAfterMapLoad() {
    g_zoom = 1.0;
    g_panning = false;
    ResetRoundCounters();
    ComputePlayableFromStart();
    SyncMapFields();
    CenterViewOnCell(0, 0);
    UpdateControlStates();
    InvalidateGameUi();
}

// ---------------------------------------------------------------------------
// 自绘基础
// ---------------------------------------------------------------------------

static void DrawCard(HDC dc, const Box& box) {
    RECT r = box.rect();
    FillRoundRectColor(dc, r, D(6), kCard, kCardBorder, 1);
}

static HPEN MakePen(COLORREF color, int width) {
    return CreatePen(PS_SOLID, width, color);
}

static void DrawShortcutChip(HDC dc, RECT rc, const std::wstring& key,
                             COLORREF btnBg, bool darkBtn) {
    COLORREF bg = darkBtn ? MixColor(kWhite, btnBg, 84) : RGB(236, 240, 245);
    COLORREF border = darkBtn ? MixColor(kWhite, btnBg, 62) : RGB(202, 209, 220);
    COLORREF fg = darkBtn ? kWhite : kInk;
    FillRoundRectColor(dc, rc, D(3), bg, border, 1);
    RECT tr = rc;
    DrawTextIn(dc, key, tr, g_fontMonoSmall, fg,
               DT_CENTER | DT_VCENTER | DT_SINGLELINE);
}

static bool ButtonIsHot(HWND hwnd) {
    return GetPropW(hwnd, L"MazeHot") != nullptr;
}

static void DrawOwnerButton(const DRAWITEMSTRUCT* dis) {
    if (!dis || dis->CtlType != ODT_BUTTON) return;

    HWND hwnd = dis->hwndItem;
    const int id = static_cast<int>(dis->CtlID);
    HDC dc = dis->hDC;
    RECT rc = dis->rcItem;
    std::wstring label = GetWindowTextString(hwnd);

    bool disabled = (dis->itemState & ODS_DISABLED) != 0;
    bool pressed = (dis->itemState & ODS_SELECTED) != 0;
    bool focused = GetFocus() == hwnd;
    bool hot = ButtonIsHot(hwnd);

    bool manualButton = (id == IDC_M_APPLY || id == IDC_M_CANCEL);

    COLORREF bg = kBtnBg;
    COLORREF border = kBtnBorder;
    COLORREF fg = kInk;
    int radius = D(5);
    HFONT font = g_fontButtonSmall;
    std::wstring shortcut;

    switch (id) {
    case IDC_UP:
    case IDC_LEFT:
    case IDC_RIGHT:
    case IDC_DOWN:
        bg = kBtnBg;
        border = kBtnBorder;
        fg = kInk;
        font = g_fontButton;
        radius = D(6);
        break;

    case IDC_HINT:
        if (g_campaignMode && g_game.won && rows < MAXN) {
            bg = kGreen;
            border = kGreenDark;
            fg = kWhite;
            shortcut = L"↵";
        } else {
            bg = kAccent;
            border = kAccent;
            fg = kWhite;
            shortcut = L"H";
        }
        font = g_fontButtonSmall;
        break;

    case IDC_DFS:
        if (g_game.showDfs) {
            bg = kBlue;
            border = kBlueDark;
            fg = kWhite;
        } else {
            bg = kBlueSoft;
            border = RGB(178, 202, 246);
            fg = kBlueDark;
        }
        shortcut = L"F";
        font = g_fontButtonSmall;
        break;

    case IDC_AUTO:
        if (g_game.autoRunning) {
            bg = kGreenSoft;
            border = RGB(167, 218, 198);
            fg = kGreenDark;
        } else {
            bg = kGreen;
            border = kGreenDark;
            fg = kWhite;
        }
        shortcut = L"G";
        font = g_fontButtonSmall;
        break;

    case IDC_RESTART:
        bg = kBtnBg;
        border = kBtnBorder;
        fg = kInk;
        shortcut = L"R";
        font = g_fontButtonSmall;
        radius = D(5);
        break;

    case IDC_RANDOM:
        bg = kAccent;
        border = kAccent;
        fg = kWhite;
        font = g_fontButtonSmall;
        break;

    case IDC_CAMPAIGN:
        if (g_campaignMode) {
            bg = kGold;
            border = kGoldDark;
            fg = kWhite;
        } else {
            bg = kGoldSoft;
            border = RGB(240, 184, 166);
            fg = kGoldDark;
        }
        font = g_fontButtonSmall;
        break;

    case IDC_MANUAL:
        bg = kCard;
        border = kBtnBorder;
        fg = kInk;
        font = g_fontButtonSmall;
        break;

    case IDC_M_APPLY:
        bg = kAccent;
        border = kAccent;
        fg = kWhite;
        font = g_fontButton;
        break;

    case IDC_M_CANCEL:
        bg = kCard;
        border = kBtnBorder;
        fg = kInk;
        font = g_fontButton;
        break;

    default:
        break;
    }

    bool darkBtn = (fg == kWhite);
    if (disabled) {
        bg = RGB(244, 246, 248);
        border = RGB(224, 228, 234);
        fg = RGB(165, 173, 184);
        darkBtn = false;
    } else if (pressed) {
        bg = Darken(bg, 10);
        border = Darken(border, 10);
    } else if (hot) {
        if (bg == kAccent) {
            bg = RGB(42, 48, 60);
            border = RGB(42, 48, 60);
        } else {
            bg = Lighten(bg, 6);
            border = Darken(border, 10);
        }
    }

    int w = rc.right - rc.left;
    int h = rc.bottom - rc.top;
    if (w <= 0 || h <= 0) return;

    HDC mem = CreateCompatibleDC(dc);
    HBITMAP bmp = CreateCompatibleBitmap(dc, w, h);
    if (!mem || !bmp) {
        if (bmp) DeleteObject(bmp);
        if (mem) DeleteDC(mem);
        return;
    }
    HGDIOBJ oldBmp = SelectObject(mem, bmp);
    RECT localRc = {0, 0, w, h};

    FillRect(mem, &localRc, manualButton ? g_brDialog : g_brCard);

    RECT shape = localRc;
    InflateRect(&shape, -D(1), -D(1));
    if (pressed) OffsetRect(&shape, 0, D(1));
    FillRoundRectColor(mem, shape, radius, bg, border, 1);

    RECT textRect = shape;
    if (!shortcut.empty()) {
        RECT chip = {shape.right - D(26), shape.top + (shape.bottom - shape.top - D(20)) / 2,
                     shape.right - D(8), shape.top + (shape.bottom - shape.top + D(20)) / 2};
        DrawShortcutChip(mem, chip, shortcut, bg, darkBtn);
        textRect.right -= D(28);
    }

    if (id == IDC_UP || id == IDC_LEFT || id == IDC_RIGHT || id == IDC_DOWN) {
        textRect.left += D(4);
        textRect.right -= D(4);
    }

    DrawTextIn(mem, label, textRect, font, fg,
               DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);

    if (focused && !disabled) {
        RECT focusRect = shape;
        InflateRect(&focusRect, -D(4), -D(4));
        DrawFocusRect(mem, &focusRect);
    }

    BitBlt(dc, rc.left, rc.top, w, h, mem, 0, 0, SRCCOPY);
    SelectObject(mem, oldBmp);
    DeleteObject(bmp);
    DeleteDC(mem);
}

static void DrawStatusPane(const DRAWITEMSTRUCT* dis) {
    if (!dis) return;
    HDC dc = dis->hDC;
    RECT rc = dis->rcItem;
    int w = rc.right - rc.left;
    int h = rc.bottom - rc.top;
    if (w <= 0 || h <= 0) return;

    HDC mem = CreateCompatibleDC(dc);
    HBITMAP bmp = CreateCompatibleBitmap(dc, w, h);
    if (!mem || !bmp) {
        if (bmp) DeleteObject(bmp);
        if (mem) DeleteDC(mem);
        return;
    }
    HGDIOBJ oldBmp = SelectObject(mem, bmp);
    RECT localRc = {0, 0, w, h};

    FillRect(mem, &localRc, g_brCard);

    RECT pane = localRc;
    InflateRect(&pane, -D(1), -D(1));
    FillRoundRectColor(mem, pane, D(5), kStatusBg, kStatusLine, 1);

    COLORREF barColor = kBlue;
    switch (g_statusTone) {
    case Tone::Success: barColor = kGreen; break;
    case Tone::Warn: barColor = kGold; break;
    case Tone::Error: barColor = kRed; break;
    case Tone::Info:
    default: barColor = kBlue; break;
    }

    int barW = std::max(2, D(3));
    RECT bar = {pane.left + D(10), pane.top + D(10),
                pane.left + D(10) + barW, pane.bottom - D(10)};
    FillRectColor(mem, bar, barColor);

    RECT titleRect = {pane.left + D(20), pane.top + D(9),
                      pane.right - D(12), pane.top + D(31)};
    DrawTextIn(mem, g_statusTitle, titleRect, g_fontSmallBold, kInk,
               DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);

    RECT detailRect = {pane.left + D(20), pane.top + D(34),
                       pane.right - D(12), pane.bottom - D(7)};
    DrawTextIn(mem, g_statusDetail, detailRect, g_fontSmall, kMuted,
               DT_LEFT | DT_TOP | DT_WORDBREAK | DT_END_ELLIPSIS);

    BitBlt(dc, rc.left, rc.top, w, h, mem, 0, 0, SRCCOPY);
    SelectObject(mem, oldBmp);
    DeleteObject(bmp);
    DeleteDC(mem);
}

static void DrawHeader(HDC dc, int W) {
    RECT accent = {0, 0, W, D(2)};
    FillRectColor(dc, accent, kAccent);

    int ix = D(24), iy = D(28), isz = D(36);
    RECT icon = {ix, iy, ix + isz, iy + isz};
    FillRoundRectColor(dc, icon, D(6), kAccent, RGB(52, 58, 72), 1);

    POINT mazePts[6] = {
        {ix + D(9),  iy + D(10)},
        {ix + D(26), iy + D(10)},
        {ix + D(26), iy + D(18)},
        {ix + D(10), iy + D(18)},
        {ix + D(10), iy + D(26)},
        {ix + D(20), iy + D(26)},
    };
    HPEN wp = MakePen(kWhite, std::max(2, D(2)));
    HGDIOBJ oldWp = SelectObject(dc, wp);
    Polyline(dc, mazePts, 6);
    SelectObject(dc, oldWp);
    DeleteObject(wp);

    HGDIOBJ oldSBr = SelectObject(dc, GetStockObject(DC_BRUSH));
    HGDIOBJ oldSPen = SelectObject(dc, GetStockObject(NULL_PEN));
    SetDCBrushColor(dc, kGreen);
    Ellipse(dc, ix + D(6), iy + D(7), ix + D(13), iy + D(14));
    SelectObject(dc, oldSPen);
    SelectObject(dc, oldSBr);

    RECT exitDot = {ix + D(22), iy + D(23), ix + D(29), iy + D(30)};
    FillRoundRectColor(dc, exitDot, D(2), kGold, kGold, 1);

    RECT titleRect = {D(74), D(15), D(360), D(56)};
    DrawTextIn(dc, L"迷宫游戏", titleRect, g_fontTitle, kInk,
               DT_LEFT | DT_TOP | DT_SINGLELINE);

    int titleWidth = MeasureTextWidth(dc, L"迷宫游戏", g_fontTitle);
    int tagW = MeasureTextWidth(dc, L"LAB 03", g_fontMonoSmall) + D(14);
    RECT tag = {D(74) + titleWidth + D(12), D(24),
                D(74) + titleWidth + D(12) + tagW, D(24) + D(21)};
    FillRoundRectColor(dc, tag, D(3), RGB(230, 234, 240), RGB(208, 214, 224), 1);
    DrawTextIn(dc, L"LAB 03", tag, g_fontMonoSmall, kInk,
               DT_CENTER | DT_VCENTER | DT_SINGLELINE);

    RECT subtitle = {D(75), D(53), D(820), D(76)};
    DrawTextIn(dc, L"链栈非递归 DFS 过程演示 · 队列 BFS 最短路径", subtitle,
               g_fontBody, kMuted, DT_LEFT | DT_TOP | DT_SINGLELINE);

    std::wstring spec1 = std::to_wstring(rows) + L" × " + std::to_wstring(cols) +
                         L"  ·  " + MapKindShort();
    RECT b1 = {W - D(24) - D(300), D(24), W - D(24), D(44)};
    DrawTextIn(dc, spec1, b1, g_fontMonoSmall, kInk,
               DT_RIGHT | DT_VCENTER | DT_SINGLELINE);
    RECT b2 = {W - D(24) - D(360), D(46), W - D(24), D(66)};
    DrawTextIn(dc, L"STACK DFS  /  QUEUE BFS  ·  2–999 · F11 全屏", b2, g_fontMonoSmall, kMuted,
               DT_RIGHT | DT_VCENTER | DT_SINGLELINE);

    HPEN pen = MakePen(kCardBorder, 1);
    HGDIOBJ oldPen2 = SelectObject(dc, pen);
    MoveToEx(dc, D(24), D(91), nullptr);
    LineTo(dc, W - D(24), D(91));
    SelectObject(dc, oldPen2);
    DeleteObject(pen);
}

static void DrawBoardCardChrome(HDC dc) {
    RECT title = {g_leftCard.x + D(28), g_leftCard.y + D(16),
                  g_leftCard.x + D(360), g_leftCard.y + D(52)};
    DrawTextIn(dc, L"迷宫棋盘", title, g_fontH1, kInk,
               DT_LEFT | DT_TOP | DT_SINGLELINE);

    RECT sub = {g_leftCard.x + D(29), g_leftCard.y + D(50),
                g_leftCard.x + g_leftCard.w - D(28), g_leftCard.y + D(71)};
    DrawTextIn(dc, L"点击相邻格或方向键移动 · 滚轮缩放 · 右键拖动 · 0 复位 · F11 全屏", sub, g_fontSmall, kMuted,
               DT_LEFT | DT_TOP | DT_SINGLELINE | DT_END_ELLIPSIS);

    std::wstring badge = MapKindShort();
    badge += L" · ";
    badge += std::to_wstring(rows);
    badge += L" × ";
    badge += std::to_wstring(cols);
    int bw = MeasureTextWidth(dc, badge, g_fontMonoSmall) + D(18);
    RECT pill = {g_leftCard.x + g_leftCard.w - D(28) - bw, g_leftCard.y + D(20),
                 g_leftCard.x + g_leftCard.w - D(28), g_leftCard.y + D(43)};
    FillRoundRectColor(dc, pill, D(3), RGB(241, 244, 248), kCardBorder, 1);
    DrawTextIn(dc, badge, pill, g_fontMonoSmall, kInk,
               DT_CENTER | DT_VCENTER | DT_SINGLELINE);
}

static void DrawStats(HDC dc) {
    RECT box = g_statsBox.rect();
    FillRoundRectColor(dc, box, D(5), RGB(247, 249, 251), kCardBorder, 1);

    std::wstring labels[6] = {L"步数", L"BFS 最短", L"提示", L"撞墙", L"用时", L"成绩"};
    std::wstring values[6];
    values[0] = std::to_wstring(g_game.steps);
    values[1] = g_game.shortest >= 0 ? std::to_wstring(g_game.shortest) : L"—";
    values[2] = std::to_wstring(g_game.hints);
    values[3] = std::to_wstring(g_game.bumps);
    values[4] = g_game.playable ? FormatTime(ElapsedSeconds()) : L"—";
    if (g_game.won)
        values[5] = std::to_wstring(g_game.finalScore) + L" " + ScoreGrade(g_game.finalScore);
    else
        values[5] = L"—";

    int left = box.left;
    int width = (box.right - box.left) / 6;
    for (int i = 0; i < 6; ++i) {
        int right = (i == 5) ? box.right : left + width;
        RECT cell = {left, box.top, right, box.bottom};
        RECT labelRect = {cell.left, cell.top + D(8), cell.right, cell.top + D(28)};
        RECT valueRect = {cell.left, cell.top + D(27), cell.right, cell.bottom - D(5)};
        DrawTextIn(dc, labels[i], labelRect, g_fontStatLabel, kMuted,
                   DT_CENTER | DT_VCENTER | DT_SINGLELINE);
        COLORREF vc = kInk;
        if (i == 5 && g_game.won) vc = kGold;
        if (i == 1) vc = kGreen;
        DrawTextIn(dc, values[i], valueRect, g_fontStatValue, vc,
                   DT_CENTER | DT_VCENTER | DT_SINGLELINE);

        if (i > 0) {
            HPEN pen = MakePen(RGB(224, 229, 236), 1);
            HGDIOBJ old = SelectObject(dc, pen);
            MoveToEx(dc, cell.left, cell.top + D(13), nullptr);
            LineTo(dc, cell.left, cell.bottom - D(13));
            SelectObject(dc, old);
            DeleteObject(pen);
        }
        left = right;
    }
}

static void DrawLegend(HDC dc) {
    int x = g_legendBox.x;
    int cy = g_legendBox.y + g_legendBox.h / 2;
    int marker = D(13);
    int gap = D(7);
    int between = D(13);

    auto item = [&](const std::wstring& label, int type) {
        RECT m = {x, cy - marker / 2, x + marker, cy + marker / 2};
        if (type == 0) { // S
            FillRoundRectColor(dc, m, D(3), kStartTile, RGB(144, 212, 178), 1);
            DrawTextIn(dc, L"S", m, g_fontSmallBold, kGreenDark,
                       DT_CENTER | DT_VCENTER | DT_SINGLELINE);
        } else if (type == 1) { // E
            FillRoundRectColor(dc, m, D(3), kExitTile, RGB(240, 184, 166), 1);
            DrawTextIn(dc, L"E", m, g_fontSmallBold, kGoldDark,
                       DT_CENTER | DT_VCENTER | DT_SINGLELINE);
        } else if (type == 2) { // wall
            FillRoundRectColor(dc, m, D(3), kWall, kBoardBase, 1);
        } else if (type == 3) { // DFS path
            HPEN pen = MakePen(kBlue, D(3));
            HGDIOBJ old = SelectObject(dc, pen);
            MoveToEx(dc, m.left + D(1), cy, nullptr);
            LineTo(dc, m.right - D(1), cy);
            SelectObject(dc, old);
            DeleteObject(pen);
        } else if (type == 6) { // dead-end backtracked
            FillRoundRectColor(dc, m, D(3), kDeadTile, kDeadBorder, 1);
        } else if (type == 4) { // hint
            FillRoundRectColor(dc, m, D(3), kHintTile, kGold, 1);
            HBRUSH br = CreateSolidBrush(kGold);
            HGDIOBJ old = SelectObject(dc, br);
            HGDIOBJ oldPen = SelectObject(dc, GetStockObject(NULL_PEN));
            Ellipse(dc, m.left + D(4), cy - D(2), m.left + D(8), cy + D(2));
            SelectObject(dc, oldPen);
            SelectObject(dc, old);
            DeleteObject(br);
        } else { // player
            HBRUSH br = CreateSolidBrush(kGold);
            HGDIOBJ old = SelectObject(dc, br);
            HPEN pen = MakePen(kWhite, D(1));
            HGDIOBJ oldPen = SelectObject(dc, pen);
            Ellipse(dc, m.left + D(1), m.top + D(1), m.right - D(1), m.bottom - D(1));
            SelectObject(dc, oldPen);
            SelectObject(dc, old);
            DeleteObject(pen);
            DeleteObject(br);
        }
        x += marker + gap;
        int w = MeasureTextWidth(dc, label, g_fontSmall);
        RECT tr = {x, g_legendBox.y, x + w + D(2), g_legendBox.y + g_legendBox.h};
        DrawTextIn(dc, label, tr, g_fontSmall, kMuted,
                   DT_LEFT | DT_VCENTER | DT_SINGLELINE);
        x += w + between;
    };

    item(L"S 起点", 0);
    item(L"E 出口", 1);
    item(L"墙", 2);
    item(L"DFS 路径", 3);
    item(L"已探错路", 6);
    item(L"BFS 提示", 4);
    item(L"玩家", 5);
}

static void DrawOpsCardChrome(HDC dc) {
    RECT title = {g_opsCard.x + D(28), g_opsCard.y + D(16),
                  g_opsCard.x + D(300), g_opsCard.y + D(50)};
    DrawTextIn(dc, L"操作面板", title, g_fontH1, kInk,
               DT_LEFT | DT_TOP | DT_SINGLELINE);

    RECT sub = {g_opsCard.x + D(28), g_opsCard.y + D(48),
                g_opsCard.rect().right - D(26), g_opsCard.y + D(68)};
    DrawTextIn(dc, L"WASD / 方向键 · H 提示 · F 深搜 · G 自动", sub, g_fontSmall, kMuted,
               DT_LEFT | DT_TOP | DT_SINGLELINE | DT_END_ELLIPSIS);

    RECT cp = g_centerBox.rect();
    FillRoundRectColor(dc, cp, D(5), RGB(247, 249, 251), kCardBorder, 1);

    HBRUSH br = CreateSolidBrush(kGold);
    HGDIOBJ old = SelectObject(dc, br);
    HGDIOBJ oldPen = SelectObject(dc, GetStockObject(NULL_PEN));
    int px = cp.left + D(18), py = cp.top + cp.bottom - cp.top == 0 ? 0 : cp.top + (cp.bottom - cp.top) / 2;
    int pr = D(7);
    Ellipse(dc, px - pr, py - pr, px + pr, py + pr);
    SelectObject(dc, oldPen);
    SelectObject(dc, old);
    DeleteObject(br);

    RECT lab = {cp.left + D(31), cp.top + D(7), cp.right - D(5), cp.top + D(25)};
    DrawTextIn(dc, L"玩家", lab, g_fontSmall, kMuted,
               DT_LEFT | DT_VCENTER | DT_SINGLELINE);
    RECT val = {cp.left + D(31), cp.top + D(22), cp.right - D(5), cp.bottom - D(4)};
    DrawTextIn(dc, CellText(g_game.playerR, g_game.playerC), val, g_fontBodyBold, kInk,
               DT_LEFT | DT_VCENTER | DT_SINGLELINE);
}

static void DrawMapCardChrome(HDC dc) {
    RECT title = {g_mapCard.x + D(28), g_mapCard.y + D(15),
                  g_mapCard.x + D(300), g_mapCard.y + D(44)};
    DrawTextIn(dc, L"地图设置", title, g_fontH2, kInk,
               DT_LEFT | DT_TOP | DT_SINGLELINE);

    RECT hint = {g_mapCard.rect().right - D(180), g_mapCard.y + D(18),
                 g_mapCard.rect().right - D(28), g_mapCard.y + D(40)};
    DrawTextIn(dc, L"随机 / 闯关 / 手动", hint, g_fontSmall, kMuted,
               DT_RIGHT | DT_VCENTER | DT_SINGLELINE);

    // 字段标签由父窗口绘制，实际输入框是子控件。
    RECT rowLab = {g_mapCard.x + D(28), g_rowEditBox.y, g_rowEditBox.x - D(4),
                   g_rowEditBox.y + g_rowEditBox.h};
    DrawTextIn(dc, L"行", rowLab, g_fontSmall, kMuted,
               DT_LEFT | DT_VCENTER | DT_SINGLELINE);
    RECT colLab = {g_colEditBox.x - D(22), g_colEditBox.y, g_colEditBox.x - D(3),
                   g_colEditBox.y + g_colEditBox.h};
    DrawTextIn(dc, L"列", colLab, g_fontSmall, kMuted,
               DT_LEFT | DT_VCENTER | DT_SINGLELINE);
    RECT seedLab = {g_seedEditBox.x - D(34), g_seedEditBox.y, g_seedEditBox.x - D(3),
                    g_seedEditBox.y + g_seedEditBox.h};
    DrawTextIn(dc, L"种子", seedLab, g_fontSmall, kMuted,
               DT_LEFT | DT_VCENTER | DT_SINGLELINE);

    RECT info1 = {g_mapCard.x + D(28), g_mapCard.y + D(140),
                  g_mapCard.rect().right - D(28), g_mapCard.y + D(160)};
    DrawTextIn(dc, L"当前：" + MapModeDisplay(), info1, g_fontSmall, kInk,
               DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);

    RECT info2 = {g_mapCard.x + D(28), g_mapCard.y + D(162),
                  g_mapCard.rect().right - D(28), g_mapCard.y + D(184)};
    std::wstring subHint = g_campaignMode
        ? (L"闯关已过 " + std::to_wstring(g_campaignCleared) + L" 关 · 累计 " +
           std::to_wstring(g_campaignTotalScore) + L" 分")
        : std::wstring(L"支持 2–999 阶；闯关从 10×10 起，每关行列各加 5。");
    DrawTextIn(dc, subHint, info2,
               g_fontSmall, kMuted,
               DT_LEFT | DT_TOP | DT_SINGLELINE | DT_END_ELLIPSIS);
}

static void PaintMainWindow(HDC dc, int W, int H) {
    RECT all = {0, 0, W, H};
    FillRect(dc, &all, g_brBg);

    DrawHeader(dc, W);
    DrawCard(dc, g_leftCard);
    DrawCard(dc, g_opsCard);
    DrawCard(dc, g_mapCard);

    DrawBoardCardChrome(dc);
    DrawStats(dc);
    DrawLegend(dc);
    DrawOpsCardChrome(dc);
    DrawMapCardChrome(dc);
}

// ---------------------------------------------------------------------------
// 棋盘绘制与鼠标映射
// ---------------------------------------------------------------------------

struct GridMetrics {
    int ox = 0, oy = 0, cell = 0, gap = 1;
    double cellF = 20.0;
};

// 未缩放时的基准格子：按「最多 20×20」适配，保证大图默认只显示 20 格
static int ComputeBaseCell(int availW, int availH) {
    int visR = std::min(rows, kViewMax);
    int visC = std::min(cols, kViewMax);
    int cell = std::min(availW / std::max(1, visC), availH / std::max(1, visR));
    cell = std::min(cell, D(110));
    return std::max(cell, 1);
}

// 允许缩到「整张地图刚好放进棋盘」为止（支持到 999×999 全览）
static double MinZoom(int availW, int availH) {
    int base = ComputeBaseCell(availW, availH);
    double fit = std::min(static_cast<double>(availW) / std::max(1, cols),
                          static_cast<double>(availH) / std::max(1, rows)) / base;
    return std::max(1e-4, std::min(1.0, fit));
}

static double ComputeCellF(int availW, int availH) {
    int base = ComputeBaseCell(availW, availH);
    double raw = base * g_zoom;
    return (raw >= 6.0) ? std::floor(raw) : std::max(0.05, raw);
}

static GridMetrics ComputeGrid(HWND hwnd) {
    RECT rc;
    GetClientRect(hwnd, &rc);
    int w = rc.right - rc.left;
    int h = rc.bottom - rc.top;
    int pad = D(10);
    int availW = std::max(1, w - 2 * pad);
    int availH = std::max(1, h - 2 * pad);
    double cellF = ComputeCellF(availW, availH);
    int cell = std::max(1, static_cast<int>(std::round(cellF)));
    int gridW = std::max(1, static_cast<int>(std::round(cellF * cols)));
    int gridH = std::max(1, static_cast<int>(std::round(cellF * rows)));

    GridMetrics gm;
    double cr = (g_centerR >= 0) ? g_centerR : (rows - 1) / 2.0;
    double cc = (g_centerC >= 0) ? g_centerC : (cols - 1) / 2.0;

    if (gridW <= availW) {
        gm.ox = (w - gridW) / 2;
    } else {
        int ox = w / 2 - static_cast<int>(std::floor((cc + 0.5) * cellF));
        int loX = w - pad - gridW, hiX = pad;
        if (loX > hiX) std::swap(loX, hiX);
        gm.ox = ClampInt(ox, loX, hiX);
    }

    if (gridH <= availH) {
        gm.oy = (h - gridH) / 2;
    } else {
        int oy = h / 2 - static_cast<int>(std::floor((cr + 0.5) * cellF));
        int loY = h - pad - gridH, hiY = pad;
        if (loY > hiY) std::swap(loY, hiY);
        gm.oy = ClampInt(oy, loY, hiY);
    }

    gm.cellF = cellF;
    gm.cell = cell;
    gm.gap = (cellF < 12.0) ? 0 : std::max(1, static_cast<int>(cellF) / 26);
    return gm;
}

static void ClampViewCenter(HWND hwnd) {
    if (!hwnd) return;
    RECT rc;
    GetClientRect(hwnd, &rc);
    int w = rc.right - rc.left, h = rc.bottom - rc.top;
    int pad = D(10);
    int availW = std::max(1, w - 2 * pad);
    int availH = std::max(1, h - 2 * pad);
    double cellF = ComputeCellF(availW, availH);
    double gridW = cellF * cols;
    double gridH = cellF * rows;

    if (gridW <= availW) {
        g_centerC = (cols - 1) / 2.0;
    } else {
        double halfC = (w / 2.0 - pad) / cellF;
        double minC = halfC - 0.5;
        double maxC = cols - halfC - 0.5;
        if (minC > maxC) g_centerC = (cols - 1) / 2.0;
        else g_centerC = ClampDouble(g_centerC < 0 ? (cols - 1) / 2.0 : g_centerC, minC, maxC);
    }

    if (gridH <= availH) {
        g_centerR = (rows - 1) / 2.0;
    } else {
        double halfR = (h / 2.0 - pad) / cellF;
        double minR = halfR - 0.5;
        double maxR = rows - halfR - 0.5;
        if (minR > maxR) g_centerR = (rows - 1) / 2.0;
        else g_centerR = ClampDouble(g_centerR < 0 ? (rows - 1) / 2.0 : g_centerR, minR, maxR);
    }
}

static void CenterViewOnCell(int r, int c) {
    g_centerR = static_cast<double>(r);
    g_centerC = static_cast<double>(c);
    ClampViewCenter(g_hBoard);
}

static bool BoardCellAtPoint(HWND hwnd, POINT pt, int& outR, int& outC) {
    GridMetrics gm = ComputeGrid(hwnd);
    if (gm.cellF <= 0.0) return false;
    int c = static_cast<int>(std::floor((pt.x - gm.ox) / gm.cellF));
    int r = static_cast<int>(std::floor((pt.y - gm.oy) / gm.cellF));
    if (r < 0 || r >= rows || c < 0 || c >= cols)
        return false;
    outR = r;
    outC = c;
    return true;
}

// 自动跟随：探头走出视口时，把视野挪到让它可见（四周留一格余量）。
static void EnsureVisibleCell(int r, int c) {
    if (!g_hBoard) return;
    RECT rc;
    GetClientRect(g_hBoard, &rc);
    int w = rc.right - rc.left, h = rc.bottom - rc.top;
    int availW = std::max(1, w - 2 * D(10));
    int availH = std::max(1, h - 2 * D(10));
    GridMetrics gm = ComputeGrid(g_hBoard);
    bool fitW = gm.cellF * cols <= availW;   // 该方向整图可见，不动
    bool fitH = gm.cellF * rows <= availH;
    if (fitW && fitH) return;

    double effC = (w / 2.0 - gm.ox) / gm.cellF - 0.5;
    double effR = (h / 2.0 - gm.oy) / gm.cellF - 0.5;
    double x = gm.ox + c * gm.cellF;
    double y = gm.oy + r * gm.cellF;
    double m = std::max<double>(gm.cellF, D(14));
    double deltaC = 0.0, deltaR = 0.0;
    if (!fitW) {
        if (x < m)                             deltaC = -((m - x) / gm.cellF);
        else if (x + gm.cellF > w - m)         deltaC = (x + gm.cellF - (w - m)) / gm.cellF;
    }
    if (!fitH) {
        if (y < m)                             deltaR = -((m - y) / gm.cellF);
        else if (y + gm.cellF > h - m)         deltaR = (y + gm.cellF - (h - m)) / gm.cellF;
    }
    if (deltaC != 0.0 || deltaR != 0.0) {
        g_centerC = effC + deltaC;
        g_centerR = effR + deltaR;
        ClampViewCenter(g_hBoard);
        InvalidateRect(g_hBoard, nullptr, FALSE);
    }
}

// 一键复位取景器：缩放回 1.0、视野居中跟随当前玩家。
static void ResetView() {
    g_zoom = 1.0;
    g_panning = false;
    CenterViewOnCell(g_game.playerR, g_game.playerC);
    if (g_hBoard) InvalidateRect(g_hBoard, nullptr, FALSE);
}

// 右键拖动中：按按下时的视野中心加上鼠标位移（换算成格数）得到新中心。
static void ApplyPan(HWND hwnd, int x, int y) {
    if (!g_panning) return;
    GridMetrics gm = ComputeGrid(hwnd);
    int dx = x - g_panStart.x;
    int dy = y - g_panStart.y;
    if (gm.cellF <= 0.0) return;
    double newC = g_panCenterC - dx / gm.cellF;
    double newR = g_panCenterR - dy / gm.cellF;
    if (std::abs(newC - g_centerC) < 1e-9 && std::abs(newR - g_centerR) < 1e-9) return;
    g_centerC = newC;
    g_centerR = newR;
    ClampViewCenter(hwnd);
    InvalidateRect(hwnd, nullptr, FALSE);
}

static inline uint32_t ColorToBgra(COLORREF c) {
    return (0xFFu << 24) |
           (static_cast<uint32_t>(GetRValue(c)) << 16) |
           (static_cast<uint32_t>(GetGValue(c)) << 8) |
           static_cast<uint32_t>(GetBValue(c));
}

static void DrawBoardCell(HDC dc, const GridMetrics& gm, int r, int c) {
    int gap = gm.gap;
    RECT cell = {
        gm.ox + c * gm.cell + gap / 2,
        gm.oy + r * gm.cell + gap / 2,
        gm.ox + (c + 1) * gm.cell - gap / 2,
        gm.oy + (r + 1) * gm.cell - gap / 2,
    };

    bool wall = MazeAt(r, c) != 0;
    bool isStart = (r == 0 && c == 0);
    bool isEnd = (r == rows - 1 && c == cols - 1);
    bool hint = g_game.hintActive && r == g_game.hintR && c == g_game.hintC;
    bool player = (r == g_game.playerR && c == g_game.playerC);
    bool hover = (r == g_hoverR && c == g_hoverC);
    bool adjacentHover = hover && !wall && g_game.playable && !g_game.won &&
                         (std::abs(r - g_game.playerR) + std::abs(c - g_game.playerC) == 1);

    COLORREF fill = wall ? kWall : kCorridor;
    COLORREF border = wall ? MixColor(kWall, kBoardBase, 45) : RGB(226, 230, 237);

    if (!wall) {
        if (isStart) {
            fill = (gm.cell < D(22)) ? RGB(22, 163, 114) : kStartTile;
        }
        if (isEnd) {
            fill = (gm.cell < D(22)) ? RGB(235, 87, 36) : kExitTile;
        }
        if (g_game.showDfs) {
            size_t idx = CellIdx(r, c);
            unsigned char ds = (idx < g_game.dfsCellState.size()) ? g_game.dfsCellState[idx] : 0;
            if (ds == 2) {
                fill = (isStart || isEnd) ? MixColor(fill, kDeadTile, 75) : kDeadTile;
                border = kDeadBorder;
            } else if (ds == 1) {
                fill = MixColor(fill, kPathTile, 75);
            }
        }
        if (hint) fill = kHintTile;
        if (adjacentHover) fill = kHoverTile;
    }

    DWORD now = GetTickCount();
    if (now < g_bumpFlashUntil && r == g_bumpFlashR && c == g_bumpFlashC) {
        fill = MixColor(wall ? kWall : kCorridor, kRedSoft, 68);
        border = kRed;
    }

    HGDIOBJ oldBrush = SelectObject(dc, GetStockObject(DC_BRUSH));
    HGDIOBJ oldPen = SelectObject(dc, GetStockObject(DC_PEN));
    SetDCBrushColor(dc, fill);
    SetDCPenColor(dc, border);

    int radius = std::max(1, gm.cell / 16);
    if (gm.cell < 12) {
        Rectangle(dc, cell.left, cell.top, cell.right, cell.bottom);
    } else {
        RoundRect(dc, cell.left, cell.top, cell.right, cell.bottom, radius, radius);
    }

    if (adjacentHover) {
        SelectObject(dc, GetStockObject(NULL_BRUSH));
        SetDCPenColor(dc, kAccent);
        if (gm.cell < 12) {
            Rectangle(dc, cell.left + 1, cell.top + 1, cell.right - 1, cell.bottom - 1);
        } else {
            RoundRect(dc, cell.left + 1, cell.top + 1, cell.right - 1, cell.bottom - 1,
                      radius, radius);
        }
    }

    SelectObject(dc, oldPen);
    SelectObject(dc, oldBrush);

    if (wall) return;

    if (gm.cell >= D(22)) {
        if (isStart) {
            RECT sr = {cell.left + D(4), cell.top + D(3), cell.left + D(20), cell.top + D(19)};
            DrawTextIn(dc, L"S", sr, g_fontSmallBold,
                       player ? MixColor(kGreenDark, kCorridor, 20) : kGreenDark,
                       DT_LEFT | DT_TOP | DT_SINGLELINE);
        }
        if (isEnd) {
            RECT er = {cell.right - D(20), cell.bottom - D(19), cell.right - D(4), cell.bottom - D(3)};
            DrawTextIn(dc, L"E", er, g_fontSmallBold, kGoldDark,
                       DT_RIGHT | DT_BOTTOM | DT_SINGLELINE);
        }
    }

    if (hint) {
        RECT hr = cell;
        InflateRect(&hr, -D(2), -D(2));
        HPEN pen = MakePen(kGold, std::max(2, D(2)));
        HGDIOBJ old = SelectObject(dc, pen);
        HGDIOBJ oldB = SelectObject(dc, GetStockObject(NULL_BRUSH));
        if (gm.cell < 12) {
            Rectangle(dc, hr.left, hr.top, hr.right, hr.bottom);
        } else {
            RoundRect(dc, hr.left, hr.top, hr.right, hr.bottom, radius + D(2), radius + D(2));
        }
        SelectObject(dc, oldB);
        SelectObject(dc, old);
        DeleteObject(pen);
    }

    if (player) {
        int cx = cell.left + (cell.right - cell.left) / 2;
        int cy = cell.top + (cell.bottom - cell.top) / 2;
        int radiusP = std::max(2, std::min(static_cast<int>(gm.cell * 0.34), D(18)));

        if (gm.cell >= 14) {
            int shadow = std::max(1, D(2));
            HGDIOBJ ob = SelectObject(dc, GetStockObject(DC_BRUSH));
            HGDIOBJ op = SelectObject(dc, GetStockObject(NULL_PEN));
            SetDCBrushColor(dc, kGoldDark);
            Ellipse(dc, cx - radiusP + shadow, cy - radiusP + shadow,
                    cx + radiusP + shadow, cy + radiusP + shadow);
            SelectObject(dc, op);
            SelectObject(dc, ob);
        }

        HGDIOBJ ob = SelectObject(dc, GetStockObject(DC_BRUSH));
        SetDCBrushColor(dc, kGold);
        if (gm.cell >= 14) {
            HPEN whitePen = MakePen(kWhite, std::max(1, D(2)));
            HGDIOBJ op = SelectObject(dc, whitePen);
            Ellipse(dc, cx - radiusP, cy - radiusP, cx + radiusP, cy + radiusP);
            SelectObject(dc, op);
            DeleteObject(whitePen);
        } else {
            HGDIOBJ op = SelectObject(dc, GetStockObject(DC_PEN));
            SetDCPenColor(dc, kWhite);
            Ellipse(dc, cx - radiusP, cy - radiusP, cx + radiusP, cy + radiusP);
            SelectObject(dc, op);
        }
        SelectObject(dc, ob);

        if (gm.cell >= D(28)) {
            int drad = std::max(3, radiusP * 48 / 100);
            POINT star[4] = {
                {cx, cy - drad},
                {cx + drad, cy},
                {cx, cy + drad},
                {cx - drad, cy},
            };
            HGDIOBJ ob2 = SelectObject(dc, GetStockObject(DC_BRUSH));
            HGDIOBJ op2 = SelectObject(dc, GetStockObject(NULL_PEN));
            SetDCBrushColor(dc, kWhite);
            Polygon(dc, star, 4);
            SelectObject(dc, op2);
            SelectObject(dc, ob2);
        } else if (radiusP >= 3) {
            HGDIOBJ ob2 = SelectObject(dc, GetStockObject(DC_BRUSH));
            HGDIOBJ op2 = SelectObject(dc, GetStockObject(NULL_PEN));
            SetDCBrushColor(dc, kWhite);
            int d = std::max(1, radiusP / 3);
            Ellipse(dc, cx - d, cy - d, cx + d, cy + d);
            SelectObject(dc, op2);
            SelectObject(dc, ob2);
        }
    }
}

static void DrawDfsPath(HDC dc, const GridMetrics& gm) {
    if (!g_game.showDfs) return;
    std::vector<POINT> pts;
    pts.reserve(g_game.dfsPath.size());
    for (const Step& s : g_game.dfsPath) {
        if (s.r < 0 || s.r >= rows || s.c < 0 || s.c >= cols) continue;
        POINT p = {gm.ox + static_cast<int>(std::floor((s.c + 0.5) * gm.cellF)),
                   gm.oy + static_cast<int>(std::floor((s.r + 0.5) * gm.cellF))};
        if (pts.empty() || pts.back().x != p.x || pts.back().y != p.y)
            pts.push_back(p);
    }

    if (pts.size() >= 2) {
        int width = std::max(2, std::min(D(4), std::max(2, static_cast<int>(gm.cellF * 0.4))));
        int halo = width + (gm.cellF >= D(14) ? std::max(2, D(3)) : 2);
        if (gm.cellF >= 4.0) {
            HPEN haloPen = MakePen(kWhite, halo);
            HGDIOBJ old = SelectObject(dc, haloPen);
            Polyline(dc, pts.data(), static_cast<int>(pts.size()));
            SelectObject(dc, old);
            DeleteObject(haloPen);
        }

        HPEN bluePen = MakePen(kBlue, width);
        HGDIOBJ old = SelectObject(dc, bluePen);
        Polyline(dc, pts.data(), static_cast<int>(pts.size()));
        SelectObject(dc, old);
        DeleteObject(bluePen);

        if (gm.cellF >= D(18)) {
            HGDIOBJ oldBr = SelectObject(dc, GetStockObject(DC_BRUSH));
            HGDIOBJ oldPen = SelectObject(dc, GetStockObject(NULL_PEN));
            SetDCBrushColor(dc, kBlueDark);
            int rr = std::max(1, D(2));
            for (const POINT& p : pts) {
                Ellipse(dc, p.x - rr, p.y - rr, p.x + rr, p.y + rr);
            }
            SelectObject(dc, oldPen);
            SelectObject(dc, oldBr);
        }
    }

    if (g_game.dfsRunning && g_game.dfsHeadR >= 0 && g_game.dfsHeadR < rows &&
        g_game.dfsHeadC >= 0 && g_game.dfsHeadC < cols) {
        int hx = gm.ox + static_cast<int>(std::floor((g_game.dfsHeadC + 0.5) * gm.cellF));
        int hy = gm.oy + static_cast<int>(std::floor((g_game.dfsHeadR + 0.5) * gm.cellF));
        int pr = std::max(D(3), std::min(static_cast<int>(gm.cellF * 0.30), D(7)));
        HGDIOBJ oldBr = SelectObject(dc, GetStockObject(DC_BRUSH));
        SetDCBrushColor(dc, kProbeHead);
        if (gm.cellF >= 14.0) {
            HPEN wp = MakePen(kWhite, std::max(1, D(2)));
            HGDIOBJ oldPen = SelectObject(dc, wp);
            Ellipse(dc, hx - pr, hy - pr, hx + pr, hy + pr);
            SelectObject(dc, oldPen);
            DeleteObject(wp);
        } else {
            HGDIOBJ oldPen = SelectObject(dc, GetStockObject(DC_PEN));
            SetDCPenColor(dc, kWhite);
            Ellipse(dc, hx - pr, hy - pr, hx + pr, hy + pr);
            SelectObject(dc, oldPen);
        }
        SelectObject(dc, oldBr);
    }
}

static void DrawAutoPath(HDC dc, const GridMetrics& gm) {
    if (!g_game.autoRunning || g_game.autoPath.size() < 2) return;
    std::vector<POINT> pts;
    pts.reserve(g_game.autoPath.size() - g_game.autoIndex);
    for (size_t i = g_game.autoIndex; i < g_game.autoPath.size(); ++i) {
        const Step& s = g_game.autoPath[i];
        if (s.r < 0 || s.r >= rows || s.c < 0 || s.c >= cols) continue;
        POINT p = {gm.ox + static_cast<int>(std::floor((s.c + 0.5) * gm.cellF)),
                   gm.oy + static_cast<int>(std::floor((s.r + 0.5) * gm.cellF))};
        if (pts.empty() || pts.back().x != p.x || pts.back().y != p.y)
            pts.push_back(p);
    }
    if (pts.size() < 2) return;

    int width = std::max(2, std::min(D(4), std::max(2, static_cast<int>(gm.cellF * 0.4))));
    int halo = width + (gm.cellF >= D(14) ? std::max(2, D(3)) : 2);
    if (gm.cellF >= 4.0) {
        HPEN haloPen = MakePen(kWhite, halo);
        HGDIOBJ old = SelectObject(dc, haloPen);
        Polyline(dc, pts.data(), static_cast<int>(pts.size()));
        SelectObject(dc, old);
        DeleteObject(haloPen);
    }

    HPEN greenPen = MakePen(kGreen, width);
    HGDIOBJ old = SelectObject(dc, greenPen);
    Polyline(dc, pts.data(), static_cast<int>(pts.size()));
    SelectObject(dc, old);
    DeleteObject(greenPen);
}

// ---------------------------------------------------------------------------
// 通关结算页：布局函数同时供绘制与鼠标命中使用，保证“画在哪就能点哪”
// ---------------------------------------------------------------------------

struct ResultPageLayout {
    bool compact = false;
    RECT panel{};
    RECT accent{};
    RECT scoreLabel{};
    RECT scoreNum{};
    RECT title{};
    RECT sub{};
    RECT rule{};
    RECT secData{};
    RECT secScore{};
    RECT cells[8]{};
    RECT rows[5]{};        // [0..3] 基础分 / 提示 / 撞墙 / 自动辅助，[4] 最终得分
    RECT rowRule{};
    RECT btnPrimary{};
    RECT btnSecondary{};
    RECT note{};
};

static RECT MakeRect(int x, int y, int w, int h) {
    RECT r = {x, y, x + w, y + h};
    return r;
}

static void LayoutResultPage(int w, int h, ResultPageLayout& L) {
    L = ResultPageLayout();
    // 常规版整页约 D(513) 高；棋盘区放不下时切换紧凑版（约 D(401) 高），只压缩行距与留白，不缩小字号
    const bool cp = (h < D(530) || w < D(520));
    L.compact = cp;
    const int pad    = cp ? D(14) : D(22);
    const int accGap = cp ? D(10) : D(14);   // 顶部橙条与标题之间
    const int headH  = cp ? D(50) : D(62);
    const int titleH = cp ? D(30) : D(36);
    const int secH   = cp ? D(20) : D(24);
    const int cellH  = cp ? D(38) : D(46);
    const int rowH   = cp ? D(21) : D(26);
    const int totalH = cp ? D(26) : D(32);
    const int btnH   = cp ? D(36) : D(42);
    const int noteH  = cp ? D(16) : D(18);
    const int g1     = cp ? D(6)  : D(10);   // 标题区下方
    const int g2     = cp ? D(6)  : D(10);   // 分区之间
    const int g3     = cp ? D(8)  : D(14);   // 按钮上方
    const int g4     = cp ? D(4)  : D(6);    // 按钮与脚注之间

    const int contentH = 3 + accGap + headH + g1 + 1 + g2 + secH + 2 * cellH + g2 + secH +
                         4 * rowH + 1 + totalH + g3 + btnH + g4 + noteH;
    const int pw = std::min(D(520), w - D(12));
    const int ph = std::min(contentH + 2 * pad, h - D(12));
    const int px0 = (w - pw) / 2;
    const int py0 = (h - ph) / 2;
    L.panel = MakeRect(px0, py0, pw, ph);

    const int ix = px0 + pad;
    const int iw = pw - 2 * pad;
    const int scoreW = cp ? D(112) : D(132);
    int y = py0 + pad;

    L.accent = MakeRect(ix, y, iw, 3);
    y += 3 + accGap;

    L.scoreLabel = MakeRect(ix + iw - scoreW, y, scoreW, cp ? D(16) : D(18));
    L.scoreNum   = MakeRect(ix + iw - scoreW, y + (cp ? D(14) : D(16)), scoreW, headH - (cp ? D(14) : D(16)));
    L.title = MakeRect(ix, y, iw - scoreW - D(8), titleH);
    L.sub   = MakeRect(ix, y + titleH, iw - scoreW - D(8), headH - titleH);
    y += headH + g1;

    L.rule = MakeRect(ix, y, iw, 1);
    y += 1 + g2;

    L.secData = MakeRect(ix, y, iw, secH);
    y += secH;
    const int colW = iw / 4;
    for (int i = 0; i < 8; ++i) {
        int r = i / 4, c = i % 4;
        L.cells[i] = MakeRect(ix + c * colW, y + r * cellH, colW - D(6), cellH);
    }
    y += 2 * cellH + g2;

    L.secScore = MakeRect(ix, y, iw, secH);
    y += secH;
    for (int i = 0; i < 4; ++i)
        L.rows[i] = MakeRect(ix, y + i * rowH, iw, rowH);
    L.rowRule = MakeRect(ix, y + 4 * rowH, iw, 1);
    L.rows[4] = MakeRect(ix, y + 4 * rowH + 1, iw, totalH);
    y += 4 * rowH + 1 + totalH + g3;

    const int btnGap = D(10);
    const int btnW = (iw - btnGap) / 2;
    L.btnPrimary   = MakeRect(ix, y, btnW, btnH);
    L.btnSecondary = MakeRect(ix + btnW + btnGap, y, btnW, btnH);
    y += btnH + g4;

    L.note = MakeRect(ix, y, iw, noteH);
}

// 基础分小数：截断到两位小数并去掉末尾 0，保证“页面显示值 → 取整结果”始终对得上
static std::wstring FormatBaseRaw(double v) {
    if (!(v > 0.0)) v = 0.0;
    if (v > 100.0) v = 100.0;
    long long cents = static_cast<long long>(std::floor(v * 100.0 + 1e-6));
    long long whole = cents / 100;
    int frac = static_cast<int>(cents % 100);
    wchar_t buf[32];
    if (frac == 0)
        std::swprintf(buf, 32, L"%lld", whole);
    else if (frac % 10 == 0)
        std::swprintf(buf, 32, L"%lld.%d", whole, frac / 10);
    else
        std::swprintf(buf, 32, L"%lld.%02d", whole, frac);
    return std::wstring(buf);
}

static void DrawResultButton(HDC dc, const RECT& rc, const std::wstring& text, bool primary) {
    if (primary) {
        FillRoundRectColor(dc, rc, D(5), kAccent, kAccentDark, 1);
    } else {
        FillRoundRectColor(dc, rc, D(5), kWhite, kBtnBorder, 1);
    }
    DrawTextIn(dc, text, rc, g_fontButton, primary ? kWhite : kInk,
               DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);
}

static void DrawResultPage(HDC dc, int w, int h) {
    ResultPageLayout L;
    LayoutResultPage(w, h, L);
    const bool cp = L.compact;
    const ScoreBreakdown& sb = g_finalBreakdown;
    const int shortest = std::max(0, g_game.shortest);
    const int extra = std::max(0, g_game.steps - shortest);
    const std::wstring grade = ScoreGrade(g_game.finalScore);

    FillRoundRectColor(dc, L.panel, D(8), kCard, RGB(148, 157, 170), 1);
    FillRectColor(dc, L.accent, kGold);

    // ---- 标题区：左侧标题 + 地图信息，右侧最终得分 ----
    std::wstring title = g_campaignMode
        ? (L"第 " + std::to_wstring(g_campaignLevel) + L" 关 · 通关结算")
        : std::wstring(L"通关结算");
    std::wstring sub = (g_campaignMode ? std::wstring(L"闯关模式") : MapKindName()) +
                       L" · " + std::to_wstring(rows) + L" × " + std::to_wstring(cols);
    if (g_mapKind == MapKind::Random || g_mapKind == MapKind::Campaign) {
        sub += L" · 种子 " + std::to_wstring(g_mapSeed);
    }
    DrawTextIn(dc, title, L.title, cp ? g_fontH2 : g_fontH1, kInk,
               DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);
    DrawTextIn(dc, sub, L.sub, g_fontSmall, kMuted,
               DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);
    DrawTextIn(dc, L"最终得分", L.scoreLabel, g_fontSmall, kMuted,
               DT_RIGHT | DT_VCENTER | DT_SINGLELINE);
    DrawTextIn(dc, std::to_wstring(g_game.finalScore), L.scoreNum, g_fontTitle, kGold,
               DT_RIGHT | DT_VCENTER | DT_SINGLELINE);
    FillRectColor(dc, L.rule, kCardBorder);

    // ---- 本局数据：4 × 2 指标格 ----
    DrawTextIn(dc, L"本局数据", L.secData, g_fontSmallBold, kFaint,
               DT_LEFT | DT_VCENTER | DT_SINGLELINE);
    const wchar_t* labels[8] = {L"最短步数", L"实际步数", L"多走步数", L"撞墙次数",
                                L"提示次数", L"用时", L"自动辅助", L"评级"};
    std::wstring values[8];
    values[0] = std::to_wstring(shortest);
    values[1] = std::to_wstring(g_game.steps);
    values[2] = std::to_wstring(extra);
    values[3] = std::to_wstring(g_game.bumps);
    values[4] = std::to_wstring(g_game.hints);
    values[5] = FormatTime(g_game.finalSeconds);
    values[6] = g_game.usedAuto ? L"已使用" : L"未使用";
    values[7] = grade + L" 级";
    for (int i = 0; i < 8; ++i) {
        const RECT& c = L.cells[i];
        int cellH = static_cast<int>(c.bottom - c.top);
        int labelH = std::max(D(14), cellH * 9 / 20);
        RECT lr = {c.left, c.top, c.right, c.top + labelH};
        RECT vr = {c.left, c.top + labelH, c.right, c.bottom};
        DrawTextIn(dc, labels[i], lr, g_fontSmall, kMuted,
                   DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);
        COLORREF vc = kInk;
        if (i == 2) vc = (extra == 0) ? kGreenDark : kInk;
        if (i == 6) vc = g_game.usedAuto ? kGoldDark : kMuted;
        DrawTextIn(dc, values[i], vr, g_fontH3, vc,
                   DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);
    }

    // ---- 计分分解：每项一行，左名称 / 中算式 / 右分值，最下方合计 ----
    DrawTextIn(dc, L"计分分解", L.secScore, g_fontSmallBold, kFaint,
               DT_LEFT | DT_VCENTER | DT_SINGLELINE);
    const int labelW = cp ? D(72) : D(84);
    const int valueW = cp ? D(52) : D(64);
    auto splitRow = [&](const RECT& row, RECT& name, RECT& formula, RECT& value) {
        int gap = D(6);
        name    = {row.left, row.top, row.left + labelW, row.bottom};
        formula = {row.left + labelW, row.top, row.right - valueW - gap, row.bottom};
        value   = {row.right - valueW, row.top, row.right, row.bottom};
    };

    std::wstring baseFormula = L"100 × " + std::to_wstring(shortest) + L" ÷ " +
                               std::to_wstring(g_game.steps) + L" = " + FormatBaseRaw(sb.baseRaw);
    if (FormatBaseRaw(sb.baseRaw) != std::to_wstring(sb.base)) {
        baseFormula += L" → 取整 " + std::to_wstring(sb.base);
    }

    std::wstring hintFormula = std::to_wstring(g_game.hints) + L" 次 × -5";
    if (g_game.hints * 5 > 30) hintFormula += L"，封顶 -30";
    std::wstring bumpFormula = std::to_wstring(g_game.bumps) + L" 次 × -2";
    if (g_game.bumps * 2 > 20) bumpFormula += L"，封顶 -20";
    std::wstring autoFormula = g_game.usedAuto ? L"已使用自动寻路" : L"未使用自动寻路";

    std::wstring names[5] = {L"基础分", L"提示扣分", L"撞墙扣分", L"自动辅助", L"最终得分"};
    std::wstring formulas[5] = {baseFormula, hintFormula, bumpFormula, autoFormula, L""};
    std::wstring vals[5];
    int pens[4] = {sb.base, sb.hintPenalty, sb.bumpPenalty, sb.autoPenalty};
    for (int i = 0; i < 4; ++i) {
        vals[i] = (i == 0) ? std::to_wstring(pens[i])
                           : ((pens[i] > 0) ? L"-" + std::to_wstring(pens[i]) : L"0");
    }
    std::wstring totalFormula = std::to_wstring(sb.base);
    if (sb.hintPenalty) totalFormula += L" - " + std::to_wstring(sb.hintPenalty);
    if (sb.bumpPenalty) totalFormula += L" - " + std::to_wstring(sb.bumpPenalty);
    if (sb.autoPenalty) totalFormula += L" - " + std::to_wstring(sb.autoPenalty);
    int rawTotal = sb.base - sb.hintPenalty - sb.bumpPenalty - sb.autoPenalty;
    totalFormula += L" = " + std::to_wstring(rawTotal);
    if (rawTotal != sb.total) totalFormula += L"，限定 0–100";
    formulas[4] = totalFormula;
    vals[4] = std::to_wstring(sb.total);

    for (int i = 0; i < 4; ++i) {
        RECT name, formula, value;
        splitRow(L.rows[i], name, formula, value);
        DrawTextIn(dc, names[i], name, g_fontBody, kInk,
                   DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);
        DrawTextIn(dc, formulas[i], formula, g_fontSmall, kMuted,
                   DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);
        DrawTextIn(dc, vals[i], value, g_fontMono, (i > 0 && pens[i] > 0) ? kRed : kInk,
                   DT_RIGHT | DT_VCENTER | DT_SINGLELINE);
    }
    FillRectColor(dc, L.rowRule, kCardBorder);
    {
        RECT name, formula, value;
        splitRow(L.rows[4], name, formula, value);
        DrawTextIn(dc, names[4], name, g_fontBodyBold, kInk,
                   DT_LEFT | DT_VCENTER | DT_SINGLELINE);
        DrawTextIn(dc, formulas[4], formula, g_fontSmall, kMuted,
                   DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);
        DrawTextIn(dc, vals[4], value, g_fontH2, kGold,
                   DT_RIGHT | DT_VCENTER | DT_SINGLELINE);
    }

    // ---- 操作按钮与脚注 ----
    const bool hasNext = g_campaignMode && rows < MAXN;
    std::wstring primaryText = hasNext ? L"下一关 →" : (g_campaignMode ? L"重玩本关" : L"重玩本局");
    std::wstring secondaryText = g_campaignMode ? (hasNext ? L"重玩本关" : L"退出闯关")
                                                : L"新随机图";
    DrawResultButton(dc, L.btnPrimary, primaryText, true);
    DrawResultButton(dc, L.btnSecondary, secondaryText, false);

    std::wstring note;
    if (g_campaignMode) {
        note = g_roundCreditCounted
            ? (L"已计入闯关累计 +" + std::to_wstring(g_roundCreditPoints) + L" 分（共 " +
               std::to_wstring(g_campaignCleared) + L" 关 " + std::to_wstring(g_campaignTotalScore) + L" 分）")
            : std::wstring(L"本关已计过分，重玩成绩不重复累计");
        if (hasNext) note += L" · Enter / 空格 下一关";
        note += L" · R 重玩";
    } else {
        note = L"R 重玩本局 · 用时不计分：得分 = 基础分 − 提示 − 撞墙 − 自动辅助";
    }
    DrawTextIn(dc, note, L.note, g_fontSmall, kMuted,
               DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);
}

// 结算页按钮动作：主按钮在闯关时进入下一关，其余情况重玩；次按钮为重玩 / 退出闯关 / 新随机图
static void RestartRound();
static void AdvanceCampaignLevel();

static void ActivateResultButton(bool primary) {
    const bool hasNext = g_campaignMode && rows < MAXN;
    if (primary) {
        if (hasNext) AdvanceCampaignLevel();
        else RestartRound();
        return;
    }
    if (g_campaignMode) {
        if (hasNext) {
            RestartRound();
        } else if (g_hCampaign) {
            SendMessageW(g_hMain, WM_COMMAND, MAKEWPARAM(IDC_CAMPAIGN, BN_CLICKED),
                         reinterpret_cast<LPARAM>(g_hCampaign));
        }
    } else if (g_hRandom) {
        SendMessageW(g_hMain, WM_COMMAND, MAKEWPARAM(IDC_RANDOM, BN_CLICKED),
                     reinterpret_cast<LPARAM>(g_hRandom));
    }
}

static void DrawBoardOverlays(HDC dc, const GridMetrics& gm, int w, int h) {
    if (!g_game.playable) {
        int bw = std::min(w - D(24), D(390));
        RECT banner = {(w - bw) / 2, D(12), (w + bw) / 2, D(52)};
        FillRoundRectColor(dc, banner, D(5), kRedSoft, RGB(236, 176, 180), 1);
        DrawTextIn(dc, L"地图无解 · 出口不可达", banner, g_fontSmallBold, kRed,
                   DT_CENTER | DT_VCENTER | DT_SINGLELINE);
    }

    if (g_game.won) {
        DrawResultPage(dc, w, h);
    }

    (void)gm;
}

static void PaintBoard(HWND hwnd, HDC target, int w, int h) {
    HDC dc = target;

    HDC mem = CreateCompatibleDC(dc);
    HBITMAP bmp = CreateCompatibleBitmap(dc, std::max(1, w), std::max(1, h));
    HGDIOBJ oldBmp = SelectObject(mem, bmp);

    RECT all = {0, 0, w, h};
    FillRect(mem, &all, g_brCard);

    RECT board = {0, 0, w, h};
    FillRoundRectColor(mem, board, D(6), kBoardBase, kBoardBase, 1);

    GridMetrics gm = ComputeGrid(hwnd);
    int gridW = std::max(1, static_cast<int>(std::round(gm.cellF * cols)));
    int gridH = std::max(1, static_cast<int>(std::round(gm.cellF * rows)));

    HBRUSH base = CreateSolidBrush(kBoardBase);
    RECT gridRect = {gm.ox, gm.oy, gm.ox + gridW, gm.oy + gridH};
    FillRect(mem, &gridRect, base);
    DeleteObject(base);

    int cStart = std::max(0, static_cast<int>(std::floor((0 - gm.ox) / gm.cellF)) - 1);
    int cEnd   = std::min(cols - 1, static_cast<int>(std::floor((w - gm.ox) / gm.cellF)) + 1);
    int rStart = std::max(0, static_cast<int>(std::floor((0 - gm.oy) / gm.cellF)) - 1);
    int rEnd   = std::min(rows - 1, static_cast<int>(std::floor((h - gm.oy) / gm.cellF)) + 1);

    if (cStart <= cEnd && rStart <= rEnd) {
        if (gm.cellF >= 6.0) {
            for (int r = rStart; r <= rEnd; ++r)
                for (int c = cStart; c <= cEnd; ++c)
                    DrawBoardCell(mem, gm, r, c);
        } else {
            int visW = cEnd - cStart + 1;
            int visH = rEnd - rStart + 1;
            std::vector<uint32_t> pixels(static_cast<size_t>(visW) * static_cast<size_t>(visH));
            const uint32_t colWall  = ColorToBgra(kWall);
            const uint32_t colCorr  = ColorToBgra(kCorridor);
            const uint32_t colDead  = ColorToBgra(kDeadTile);
            const uint32_t colPath  = ColorToBgra(kPathTile);
            const uint32_t colStart = ColorToBgra(RGB(22, 163, 114));
            const uint32_t colExit  = ColorToBgra(RGB(235, 87, 36));
            const uint32_t colHint  = ColorToBgra(kGold);

            for (int r = rStart; r <= rEnd; ++r) {
                size_t rowOff = static_cast<size_t>(r - rStart) * static_cast<size_t>(visW);
                for (int c = cStart; c <= cEnd; ++c) {
                    size_t idx = CellIdx(r, c);
                    uint32_t col = (g_maze[idx] != 0) ? colWall : colCorr;
                    if (g_maze[idx] == 0) {
                        if (g_game.showDfs && idx < g_game.dfsCellState.size()) {
                            uint8_t ds = g_game.dfsCellState[idx];
                            if (ds == 2) col = colDead;
                            else if (ds == 1) col = colPath;
                        }
                        if (r == 0 && c == 0) col = colStart;
                        else if (r == rows - 1 && c == cols - 1) col = colExit;
                        if (g_game.hintActive && r == g_game.hintR && c == g_game.hintC) col = colHint;
                    }
                    pixels[rowOff + static_cast<size_t>(c - cStart)] = col;
                }
            }

            BITMAPINFO bmi = {};
            bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
            bmi.bmiHeader.biWidth = visW;
            bmi.bmiHeader.biHeight = -visH;
            bmi.bmiHeader.biPlanes = 1;
            bmi.bmiHeader.biBitCount = 32;
            bmi.bmiHeader.biCompression = BI_RGB;

            int dstX = gm.ox + static_cast<int>(std::floor(cStart * gm.cellF));
            int dstY = gm.oy + static_cast<int>(std::floor(rStart * gm.cellF));
            int dstR = gm.ox + static_cast<int>(std::round((cEnd + 1) * gm.cellF));
            int dstB = gm.oy + static_cast<int>(std::round((rEnd + 1) * gm.cellF));
            int dstW = std::max(1, dstR - dstX);
            int dstH = std::max(1, dstB - dstY);

            int oldMode = SetStretchBltMode(mem, COLORONCOLOR);
            StretchDIBits(mem, dstX, dstY, dstW, dstH,
                          0, 0, visW, visH, pixels.data(), &bmi, DIB_RGB_COLORS, SRCCOPY);
            SetStretchBltMode(mem, oldMode);

            // 全览微缩状态下依然醒目绘制起点、终点和玩家圆点
            auto drawMarker = [&](int mr, int mc, COLORREF fillCol, COLORREF penCol, int rad) {
                int cx = gm.ox + static_cast<int>(std::floor((mc + 0.5) * gm.cellF));
                int cy = gm.oy + static_cast<int>(std::floor((mr + 0.5) * gm.cellF));
                HGDIOBJ ob = SelectObject(mem, GetStockObject(DC_BRUSH));
                HGDIOBJ op = SelectObject(mem, GetStockObject(DC_PEN));
                SetDCBrushColor(mem, fillCol);
                SetDCPenColor(mem, penCol);
                Ellipse(mem, cx - rad, cy - rad, cx + rad, cy + rad);
                SelectObject(mem, op);
                SelectObject(mem, ob);
            };
            drawMarker(0, 0, RGB(22, 163, 114), kWhite, D(4));
            drawMarker(rows - 1, cols - 1, kGoldDark, kWhite, D(4));
            int pr = std::max(D(4), std::min(D(8), static_cast<int>(gm.cellF * 0.45) + 2));
            drawMarker(g_game.playerR, g_game.playerC, kGold, kWhite, pr);
        }
    }

    DrawDfsPath(mem, gm);
    DrawAutoPath(mem, gm);
    DrawBoardOverlays(mem, gm, w, h);

    BitBlt(dc, 0, 0, w, h, mem, 0, 0, SRCCOPY);
    SelectObject(mem, oldBmp);
    DeleteObject(bmp);
    DeleteDC(mem);
}

// ---------------------------------------------------------------------------
// 游戏动作
// ---------------------------------------------------------------------------

static void UpdateStatisticsOnly() {
    if (g_hMain) {
        RECT stats = g_statsBox.rect();
        InvalidateRect(g_hMain, &stats, FALSE);
        RECT center = g_centerBox.rect();
        InvalidateRect(g_hMain, &center, FALSE);
    }
    if (g_hBoard) InvalidateRect(g_hBoard, nullptr, FALSE);
}

static void AdvanceCampaignLevel();

static void WinRound() {
    if (g_game.won) return;   // 已结算过：绝不二次累计
    long long elapsed = ElapsedSeconds();
    g_game.won = true;
    g_game.finalSeconds = elapsed;
    g_finalBreakdown = ComputeScoreBreakdown();
    g_game.finalScore = g_finalBreakdown.total;
    g_game.hintActive = false;

    g_roundCreditCounted = false;
    g_roundCreditPoints = 0;
    if (g_campaignMode) {
        // 每一关只累计一次：首次通关计入，重玩本关再通关不再累加关数与总分
        if (g_campaignLevel > g_campaignCreditLevel) {
            g_campaignCreditLevel = g_campaignLevel;
            g_roundCreditCounted = true;
            ++g_campaignCleared;
            g_roundCreditPoints = g_game.finalScore * (10 + std::min(40, g_campaignLevel - 1)) / 10;
            g_campaignTotalScore += g_roundCreditPoints;
        }
    }

    std::wstring grade = ScoreGrade(g_game.finalScore);
    std::wstring detail = L"最短 ";
    detail += std::to_wstring(g_game.shortest);
    detail += L"，实走 ";
    detail += std::to_wstring(g_game.steps);
    detail += L"，提示 ";
    detail += std::to_wstring(g_game.hints);
    detail += L"，撞墙 ";
    detail += std::to_wstring(g_game.bumps);
    detail += L"，用时 ";
    detail += FormatTime(g_game.finalSeconds);
    detail += L"；计分 ";
    detail += std::to_wstring(g_finalBreakdown.base);
    if (g_finalBreakdown.hintPenalty) {
        detail += L" − " + std::to_wstring(g_finalBreakdown.hintPenalty);
    }
    if (g_finalBreakdown.bumpPenalty) {
        detail += L" − " + std::to_wstring(g_finalBreakdown.bumpPenalty);
    }
    if (g_finalBreakdown.autoPenalty) {
        detail += L" − " + std::to_wstring(g_finalBreakdown.autoPenalty);
    }
    detail += L" = " + std::to_wstring(g_game.finalScore) + L" 分（" + grade + L" 级）";
    if (g_campaignMode) {
        if (!g_roundCreditCounted) {
            detail += L"。本关已计过分，重玩成绩不重复累计";
        } else {
            detail += L"。已计入闯关累计 " + std::to_wstring(g_campaignTotalScore) + L" 分";
        }
        if (rows < MAXN) {
            const std::wstring nextSize = std::to_wstring(CampaignSize(g_campaignLevel + 1));
            detail += L"。按 Enter / 空格 或点“下一关 →”进入 ";
            detail += nextSize + L"×" + nextSize;
            detail += L"。";
        } else {
            detail += L"。已通关终极 999×999 关卡！";
        }
    } else {
        detail += L"。点“重玩本局”或按 R 再走一次。";
    }
    SetStatus(g_campaignMode ? (L"第 " + std::to_wstring(g_campaignLevel) + L" 关通关！")
                             : std::wstring(L"恭喜通关！"),
              detail, Tone::Success);

    UpdateControlStates();
    InvalidateGameUi();
}

static void TryMove(int d) {
    if (d < 0 || d > 3) return;
    if (g_game.autoRunning) StopAuto(false);
    if (g_game.dfsRunning) {
        StopDfsAnim(false);
        UpdateControlStates();
    }

    if (!g_game.playable) {
        SetStatus(L"当前地图无解", L"起点到出口不可达，请重新生成或手动输入有通路的矩阵。", Tone::Error);
        if (g_hBoard) InvalidateRect(g_hBoard, nullptr, FALSE);
        return;
    }
    if (g_game.won) {
        SetStatus(L"本局已通关",
                  g_campaignMode && rows < MAXN
                      ? L"按 Enter / 空格 或点“下一关 →”进入下一关。"
                      : L"按“重开本局”重新开始，或重新生成地图。",
                  Tone::Info);
        return;
    }

    int nr = g_game.playerR + dr[d];
    int nc = g_game.playerC + dc[d];
    if (!Pass(nr, nc)) {
        ++g_game.bumps;
        g_bumpFlashR = nr;
        g_bumpFlashC = nc;
        g_bumpFlashUntil = GetTickCount() + 420;
        std::wstring detail = L"向";
        detail += DirName(d);
        detail += (nr < 0 || nr >= rows || nc < 0 || nc >= cols)
                    ? L"是边界，位置不变。已撞墙 "
                    : L"是墙，位置不变。已撞墙 ";
        detail += std::to_wstring(g_game.bumps);
        detail += L" 次。提示：点“提示下一步”查看 BFS 给出的可行方向。";
        SetStatus(L"撞墙 +1", detail, Tone::Warn);
        UpdateStatisticsOnly();
        return;
    }

    g_game.playerR = nr;
    g_game.playerC = nc;
    ++g_game.steps;
    g_game.hintActive = false;
    g_bumpFlashUntil = 0;
    CenterViewOnCell(g_game.playerR, g_game.playerC);   // 大图始终尽量让玩家居于视口中央

    if (g_game.playerR == rows - 1 && g_game.playerC == cols - 1) {
        WinRound();
        return;
    }

    std::wstring title = L"向";
    title += DirName(d);
    title += L"移动一步";
    std::wstring detail = L"当前位置 ";
    detail += CellText(g_game.playerR, g_game.playerC);
    detail += L"。已走 ";
    detail += std::to_wstring(g_game.steps);
    detail += L" 步；BFS 最短 ";
    detail += std::to_wstring(g_game.shortest);
    detail += L" 步。";
    SetStatus(title, detail, Tone::Info);

    UpdateStatisticsOnly();
}

static void ShowHint() {
    if (g_game.dfsRunning) {
        StopDfsAnim(false);
        UpdateControlStates();
    }
    if (!g_game.playable) {
        SetStatus(L"当前地图无解", L"BFS 与 DFS 都无法从起点到达出口。", Tone::Error);
        if (g_hBoard) InvalidateRect(g_hBoard, nullptr, FALSE);
        return;
    }
    if (g_game.won) {
        SetStatus(L"本局已通关", L"先重开一局，才能继续使用提示。", Tone::Info);
        return;
    }

    int nextR = 0, nextC = 0;
    int dist = Shortest(g_game.playerR, g_game.playerC, nextR, nextC);
    if (dist < 0) {
        SetStatus(L"BFS 没有找到通路", L"当前位置或出口不可达，请检查地图。", Tone::Error);
        return;
    }

    int d = -1;
    for (int i = 0; i < 4; ++i) {
        if (nextR == g_game.playerR + dr[i] && nextC == g_game.playerC + dc[i]) {
            d = i;
            break;
        }
    }

    ++g_game.hints;
    g_game.hintActive = true;
    g_game.hintR = nextR;
    g_game.hintC = nextC;
    g_game.hintDistance = dist;

    std::wstring title = L"BFS 最短提示";
    std::wstring detail = L"下一步向";
    detail += DirName(d >= 0 ? d : 0);
    detail += L"，目标 ";
    detail += CellText(nextR, nextC);
    detail += L"；从当前位置到出口还需 ";
    detail += std::to_wstring(dist);
    detail += L" 步。点击高亮格或按 ";
    detail += DirArrow(d >= 0 ? d : 0);
    detail += L" 走一步。";
    SetStatus(title, detail, Tone::Info);

    UpdateStatisticsOnly();
}

static void StopDfsAnim(bool clearOverlay) {
    g_game.dfsRunning = false;
    if (g_hMain) KillTimer(g_hMain, 3);
    FreeLinkStack(g_game.dfsTop);
    g_game.dfsHeadR = -1;
    g_game.dfsHeadC = -1;
    if (clearOverlay) {
        g_game.showDfs = false;
        g_game.dfsPath.clear();
        size_t total = static_cast<size_t>(std::max(1, rows)) * static_cast<size_t>(std::max(1, cols));
        g_game.dfsVisited.assign(total, 0);
        g_game.dfsCellState.assign(total, 0);
        g_game.dfsExplored = 0;
        g_game.dfsBacktracks = 0;
    }
}

constexpr long long kDfsAnimationBudgetMs = 4500;
constexpr long long kBfsAnimationBudgetMs = 8000;
constexpr UINT kAnimationTickMs = 25;

static size_t AnimationProgress(size_t total, long long millisecondsPerStep, long long budgetMs) {
    const auto elapsed = std::chrono::duration_cast<std::chrono::milliseconds>(
        std::chrono::steady_clock::now() - g_game.animationStartedAt).count();
    const auto work = static_cast<long long>(total);
    const auto duration = std::min(budgetMs, work * millisecondsPerStep);
    return static_cast<size_t>(work * std::min<long long>(elapsed, duration) / duration);
}

static void StartDfsAnim() {
    const auto startedAt = std::chrono::steady_clock::now();
    StopAuto(true);
    StopDfsAnim(true);

    if (!Pass(0, 0)) {
        UpdateControlStates();
        SetStatus(L"链栈 DFS 无法启动", L"起点 (1, 1) 是墙，无法开始深度优先探索。", Tone::Error);
        InvalidateGameUi();
        return;
    }

    Push(g_game.dfsTop, {0, 0, 0});
    g_game.dfsVisited[0] = 1;
    g_game.dfsCellState[0] = 1;
    g_game.dfsPath.push_back({0, 0, 0});
    g_game.dfsHeadR = 0;
    g_game.dfsHeadC = 0;
    g_game.dfsExplored = 1;
    g_game.dfsBacktracks = 0;
    g_game.showDfs = true;
    g_game.dfsOperations = CountDfsOperations();
    g_game.dfsRunning = true;
    g_game.animationStartedAt = startedAt;
    UpdateControlStates();
    SetStatus(L"链栈深搜演示中",
              L"从起点 (1, 1) 压栈出发，蓝线为当前链栈路径，灰色为已回溯错路。",
              Tone::Info);
    InvalidateGameUi();
    if (SetTimer(g_hMain, 3, kAnimationTickMs, nullptr) == 0) {
        StopDfsAnim(true);
        UpdateControlStates();
        SetStatus(L"深搜定时器创建失败", L"系统资源不足，无法启动慢速演示。", Tone::Error);
        InvalidateGameUi();
    }
}

static void DfsAnimStep() {
    if (!g_game.dfsRunning) return;
    // 按实测经过的时间补齐进度，避免定时器延迟把演示拖长。
    const size_t target = AnimationProgress(g_game.dfsOperations, 85, kDfsAnimationBudgetMs);
    const size_t done = static_cast<size_t>(g_game.dfsExplored + g_game.dfsBacktracks - 1);
    if (target <= done) return;
    bool lastWasBacktrack = false;

    for (size_t stepIdx = done; stepIdx < target; ++stepIdx) {
        if (g_game.dfsTop == nullptr) {
            StopDfsAnim(false);
            UpdateControlStates();
            SetStatus(L"链栈 DFS 未找到通路",
                      L"栈已回退为空，灰色区域为所有已探索的死胡同。",
                      Tone::Error);
            InvalidateGameUi();
            return;
        }

        Step& x = g_game.dfsTop->data;
        if (x.r == rows - 1 && x.c == cols - 1) {
            size_t stepsCount = g_game.dfsPath.empty() ? 0 : (g_game.dfsPath.size() - 1);
            StopDfsAnim(false);
            UpdateControlStates();
            std::wstring detail = L"找到 " + std::to_wstring(stepsCount) +
                                  L" 步通路（蓝线）；共探索 " + std::to_wstring(g_game.dfsExplored) +
                                  L" 格、回溯 " + std::to_wstring(g_game.dfsBacktracks) +
                                  L" 次（灰色为已探错路）";
            if (g_game.shortest >= 0) {
                detail += L"；BFS 最短 " + std::to_wstring(g_game.shortest) + L" 步";
            }
            detail += L"。";
            SetStatus(L"深搜完成 · 已找到通路", detail, Tone::Success);
            InvalidateGameUi();
            return;
        }

        bool advanced = false;
        while (x.dir < 4) {
            int d = x.dir++;
            int nr = x.r + dr[d], nc = x.c + dc[d];
            if (Pass(nr, nc)) {
                size_t ni = CellIdx(nr, nc);
                if (!g_game.dfsVisited[ni]) {
                    g_game.dfsVisited[ni] = 1;
                    Push(g_game.dfsTop, {nr, nc, 0});
                    g_game.dfsCellState[ni] = 1;
                    g_game.dfsPath.push_back({nr, nc, 0});
                    g_game.dfsHeadR = nr;
                    g_game.dfsHeadC = nc;
                    ++g_game.dfsExplored;
                    lastWasBacktrack = false;
                    advanced = true;
                    break;
                }
            }
        }
        if (advanced) continue;

        size_t xi = CellIdx(x.r, x.c);
        if (xi < g_game.dfsCellState.size()) g_game.dfsCellState[xi] = 2;
        Pop(g_game.dfsTop);
        if (!g_game.dfsPath.empty()) g_game.dfsPath.pop_back();
        ++g_game.dfsBacktracks;
        lastWasBacktrack = true;

        if (g_game.dfsTop == nullptr) {
            StopDfsAnim(false);
            UpdateControlStates();
            std::wstring detail = L"栈已回退为空，共探索 " + std::to_wstring(g_game.dfsExplored) +
                                  L" 格、回溯 " + std::to_wstring(g_game.dfsBacktracks) +
                                  L" 次，灰色区域为所有已探索的死胡同。";
            SetStatus(L"链栈 DFS 未找到通路", detail, Tone::Error);
            InvalidateGameUi();
            return;
        }

        g_game.dfsHeadR = g_game.dfsTop->data.r;
        g_game.dfsHeadC = g_game.dfsTop->data.c;
    }

    EnsureVisibleCell(g_game.dfsHeadR, g_game.dfsHeadC);   // 探头走出视口时自动跟随
    if (lastWasBacktrack) {
        std::wstring detail = L"遇到死胡同，弹栈回溯至 " +
                              CellText(g_game.dfsHeadR, g_game.dfsHeadC) +
                              L" · 已探索 " + std::to_wstring(g_game.dfsExplored) +
                              L" 格 · 回溯 " + std::to_wstring(g_game.dfsBacktracks) + L" 次。";
        SetStatus(L"链栈深搜演示中 · 回溯", detail, Tone::Warn);
    } else {
        std::wstring detail = L"探索 " + std::to_wstring(g_game.dfsExplored) +
                              L" 格 · 回溯 " + std::to_wstring(g_game.dfsBacktracks) +
                              L" 次 · 当前路径 " +
                              std::to_wstring(g_game.dfsPath.empty() ? 0 : g_game.dfsPath.size() - 1) +
                              L" 步，探头 " + CellText(g_game.dfsHeadR, g_game.dfsHeadC) + L"。";
        SetStatus(L"链栈深搜演示中", detail, Tone::Info);
    }
    if (g_hBoard) InvalidateRect(g_hBoard, nullptr, FALSE);
}

static void ToggleDfsPath() {
    if (g_game.dfsRunning) {
        StopDfsAnim(false);
        UpdateControlStates();
        SetStatus(L"已暂停深搜演示",
                  L"已暂停深搜演示，灰色为已回溯错路，再点一次清除。",
                  Tone::Info);
        InvalidateGameUi();
        return;
    }

    if (g_game.showDfs) {
        StopDfsAnim(true);
        UpdateControlStates();
        SetStatus(L"已清除深搜轨迹",
                  L"蓝线通路与灰色已探错路已清除，可再次点“深搜显示路径”重新演示。",
                  Tone::Info);
        InvalidateGameUi();
        return;
    }

    StartDfsAnim();
}

static void RestartRound() {
    if (!g_game.playable) {
        SetStatus(L"无法重开", L"当前地图无解，请生成新地图或修改矩阵。", Tone::Error);
        return;
    }
    ResetRoundCounters();
    CenterViewOnCell(0, 0);
    UpdateControlStates();
    std::wstring detail = L"位置、计时、提示和撞墙统计都已清零；地图保持不变。BFS 最短 ";
    detail += std::to_wstring(g_game.shortest);
    detail += L" 步。";
    SetStatus(L"本局已重开", detail, Tone::Success);
    InvalidateGameUi();
}

// 停止自动寻路：清定时器与剩余路线，玩家停在当前格。
static void StopAuto(bool silent) {
    bool wasRunning = g_game.autoRunning;
    g_game.autoRunning = false;
    if (g_hMain) KillTimer(g_hMain, 2);
    g_game.autoPath.clear();
    g_game.autoIndex = 0;
    if (wasRunning && !silent) {
        UpdateControlStates();
        InvalidateGameUi();
    }
}

// 每次定时器触发推进（大图自动批处理步数），直到出口自动结算通关。
static void AutoStep() {
    if (!g_game.autoRunning) return;
    if (g_game.autoPath.empty() || g_game.autoIndex + 1 >= g_game.autoPath.size()) {
        StopAuto(true);
        if (!g_game.won) WinRound();
        return;
    }

    const size_t total = g_game.autoPath.size() - 1;
    const size_t target = AnimationProgress(total, 100, kBfsAnimationBudgetMs);
    if (target <= g_game.autoIndex) return;

    const Step& current = g_game.autoPath[target];
    g_game.playerR = current.r;
    g_game.playerC = current.c;
    g_game.steps += static_cast<int>(target - g_game.autoIndex);
    g_game.hintActive = false;
    g_game.autoIndex = target;
    CenterViewOnCell(g_game.playerR, g_game.playerC);

    if (target == total) {
        StopAuto(true);
        WinRound();
        return;
    }

    std::wstring detail = L"已走 " + std::to_wstring(g_game.autoIndex) + L" / " +
                          std::to_wstring(total) + L" 步，当前位置 " +
                          CellText(g_game.playerR, g_game.playerC) + L"。";
    SetStatus(L"自动寻路中", detail, Tone::Info);
    UpdateStatisticsOnly();
}

// 从当前位置按 BFS 最短路径开始自动前进；再点一次则暂停。
static void ToggleAuto() {
    if (g_game.autoRunning) {
        StopAuto(false);
        SetStatus(L"已暂停自动寻路",
                  L"可以继续用方向键手动走，或再点“自动寻路”从当前位置重新计算。",
                  Tone::Info);
        return;
    }
    if (!g_game.playable) {
        SetStatus(L"当前地图无解", L"起点到出口不可达，请先生成或载入有通路的地图。", Tone::Error);
        return;
    }
    if (g_game.won) {
        SetStatus(L"本局已通关", L"点“重开本局”后再演示自动寻路。", Tone::Info);
        return;
    }

    const auto startedAt = std::chrono::steady_clock::now();
    std::vector<Step> path;
    if (!ShortestPathFrom(g_game.playerR, g_game.playerC, path) || path.size() < 2) {
        SetStatus(L"自动寻路失败", L"当前位置到出口没有可走的路。", Tone::Error);
        return;
    }

    if (g_game.dfsRunning) {
        StopDfsAnim(false);
    }

    if (SetTimer(g_hMain, 2, kAnimationTickMs, nullptr) == 0) {
        UpdateControlStates();
        SetStatus(L"自动寻路定时器创建失败", L"系统资源不足，无法开始自动寻路。", Tone::Error);
        InvalidateGameUi();
        return;
    }
    const size_t pathSteps = path.size() - 1;
    g_game.autoPath = std::move(path);
    g_game.autoIndex = 0;
    g_game.animationStartedAt = startedAt;
    g_game.autoRunning = true;
    g_game.usedAuto = true;
    g_game.hintActive = false;
    // 自动寻路不记入“提示次数”，只在结算页按“自动辅助”一项扣 15 分，避免同一行为扣两次
    UpdateControlStates();
    std::wstring detail = L"沿 BFS 最短路径前进，共 " + std::to_wstring(pathSteps) +
                          L" 步。再点一次可暂停。";
    SetStatus(L"自动寻路开始", detail, Tone::Info);
    InvalidateGameUi();
}

static void TryBoardClick(int x, int y) {
    if (!g_game.playable) {
        SetStatus(L"当前地图无解", L"请生成新地图或手动输入有通路的矩阵。", Tone::Error);
        return;
    }
    if (g_game.won) {
        // 结算页期间只有页面内的按钮会触发跳转，避免误点棋盘直接跳过结算
        RECT rc = {};
        if (g_hBoard) GetClientRect(g_hBoard, &rc);
        ResultPageLayout L;
        LayoutResultPage(rc.right, rc.bottom, L);
        POINT pt = {x, y};
        if (PtInRect(&L.btnPrimary, pt)) {
            ActivateResultButton(true);
            return;
        }
        if (PtInRect(&L.btnSecondary, pt)) {
            ActivateResultButton(false);
            return;
        }
        if (g_campaignMode && rows < MAXN) {
            SetStatus(L"本局已通关",
                      L"点结算页的“下一关 →”进入下一关，点“重玩本关”再走一次；也可按 Enter / 空格 或 R。",
                      Tone::Info);
        } else {
            SetStatus(L"本局已通关",
                      g_campaignMode ? L"点结算页的“重玩本关”再走一次，或点“退出闯关”。"
                                     : L"点结算页的“重玩本局”再走一次，或点“新随机图”换一张地图。",
                      Tone::Info);
        }
        return;
    }

    POINT pt = {x, y};
    int r = 0, c = 0;
    if (!BoardCellAtPoint(g_hBoard, pt, r, c)) return;
    if (r == g_game.playerR && c == g_game.playerC) {
        SetStatus(L"这里是当前位置", L"点相邻的通道格，或使用方向键 / WASD 移动。", Tone::Info);
        return;
    }

    int rr = r - g_game.playerR;
    int cc = c - g_game.playerC;
    if (std::abs(rr) + std::abs(cc) != 1) {
        SetStatus(L"不能直接跳格", L"只能用鼠标点击与当前位置相邻的格子。", Tone::Info);
        return;
    }

    int d = -1;
    if (rr == 0 && cc == 1) d = 0;
    else if (rr == 1 && cc == 0) d = 1;
    else if (rr == 0 && cc == -1) d = 2;
    else if (rr == -1 && cc == 0) d = 3;
    if (d >= 0) TryMove(d);
}

// ---------------------------------------------------------------------------
// 地图加载 / 随机生成 / 手动矩阵
// ---------------------------------------------------------------------------

static bool ParseDimension(HWND edit, const wchar_t* label, int& value, std::wstring& error) {
    std::wstring text = GetWindowTextString(edit);
    if (text.empty()) {
        error = std::wstring(label) + L"不能为空。";
        return false;
    }
    wchar_t* end = nullptr;
    errno = 0;
    long v = std::wcstol(text.c_str(), &end, 10);
    while (end && *end && std::iswspace(*end)) ++end;
    if (errno != 0 || end == text.c_str() || (end && *end != L'\0') ||
        v < 2 || v > MAXN) {
        error = std::wstring(label) + L"必须是 2 到 999 的整数。";
        return false;
    }
    value = static_cast<int>(v);
    return true;
}

static bool ParseSeed(HWND edit, unsigned int& value, std::wstring& error) {
    std::wstring text = GetWindowTextString(edit);
    if (text.empty()) {
        error = L"随机种子不能为空。";
        return false;
    }
    wchar_t* end = nullptr;
    errno = 0;
    unsigned long long v = std::wcstoull(text.c_str(), &end, 10);
    while (end && *end && std::iswspace(*end)) ++end;
    if (errno != 0 || end == text.c_str() || (end && *end != L'\0') ||
        v > 0xFFFFFFFFULL) {
        error = L"随机种子必须是 0 到 4294967295 的整数。";
        return false;
    }
    value = static_cast<unsigned int>(v);
    return true;
}

static void LoadCampaignLevel(int level) {
    const int lv = ClampInt(level, 1, kCampaignLastLevel);
    const int sz = CampaignSize(lv);
    unsigned int seed = g_campaignBaseSeed + static_cast<unsigned int>(lv - 1);
    g_campaignLevel = lv;

    rows = sz;
    cols = sz;
    Generate(seed);
    g_mapKind = MapKind::Campaign;
    g_mapSeed = seed;

    wchar_t sbuf[32];
    std::swprintf(sbuf, 32, L"%u", seed);
    if (g_hSeedEdit) SetWindowTextW(g_hSeedEdit, sbuf);

    BeginGameRoundAfterMapLoad();

    std::wstring title = L"闯关第 " + std::to_wstring(g_campaignLevel) + L" 关（" +
                         std::to_wstring(rows) + L"×" + std::to_wstring(cols) + L"）";
    std::wstring detail = L"种子 " + std::to_wstring(seed) + L" · BFS 最短 " +
                          std::to_wstring(g_game.shortest) + L" 步 · 已过 " +
                          std::to_wstring(g_campaignCleared) + L" 关 · 累计 " +
                          std::to_wstring(g_campaignTotalScore) + L" 分。";
    SetStatus(title, detail, Tone::Info);
    InvalidateGameUi();
}

static void ToggleCampaignMode() {
    if (!g_campaignMode) {
        unsigned int baseSeed = 2026;
        std::wstring err;
        if (g_hSeedEdit && ParseSeed(g_hSeedEdit, baseSeed, err)) {
            g_campaignBaseSeed = baseSeed;
        } else {
            g_campaignBaseSeed = 2026;
        }
        g_campaignMode = true;
        g_campaignLevel = 1;
        g_campaignCleared = 0;
        g_campaignTotalScore = 0;
        g_campaignCreditLevel = 0;
        LoadCampaignLevel(1);
    } else {
        g_campaignMode = false;
        g_mapKind = MapKind::Random;
        UpdateControlStates();
        SetStatus(L"已退出闯关模式", L"恢复自由模式，可自定义 2–999 任意尺寸或手动输入矩阵。", Tone::Info);
        InvalidateGameUi();
    }
}

static void AdvanceCampaignLevel() {
    if (!g_campaignMode || !g_game.won) return;
    if (g_campaignLevel >= kCampaignLastLevel) {
        SetStatus(L"闯关终极达成！", L"已完成 999×999 终极关卡，共通关 " +
                  std::to_wstring(g_campaignCleared) + L" 关，总分 " +
                  std::to_wstring(g_campaignTotalScore) + L"。", Tone::Success);
        return;
    }
    LoadCampaignLevel(g_campaignLevel + 1);
}

static void GenerateRandomMap() {
    int newRows = 0, newCols = 0;
    unsigned int newSeed = 0;
    std::wstring err;

    if (!ParseDimension(g_hRowsEdit, L"行数", newRows, err) ||
        !ParseDimension(g_hColsEdit, L"列数", newCols, err)) {
        SetStatus(L"地图参数有误", err, Tone::Error);
        return;
    }
    if (!ParseSeed(g_hSeedEdit, newSeed, err)) {
        SetStatus(L"地图参数有误", err, Tone::Error);
        return;
    }

    g_campaignMode = false;
    rows = newRows;
    cols = newCols;
    Generate(newSeed);
    g_mapKind = MapKind::Random;
    g_mapSeed = newSeed;
    BeginGameRoundAfterMapLoad();

    std::wstring title = L"随机地图已生成";
    std::wstring detail = std::to_wstring(rows) + L" × " + std::to_wstring(cols) +
                          L"，种子 " + std::to_wstring(g_mapSeed) + L"。";
    if (g_game.playable) {
        detail += L"BFS 最短 ";
        detail += std::to_wstring(g_game.shortest);
        detail += L" 步。先点“提示下一步”，再按方向键或点击高亮格。";
        SetStatus(title, detail, Tone::Success);
    } else {
        detail += L"出口不可达，游戏未开始；可换种子或手动输入矩阵。";
        SetStatus(title + L" · 无解", detail, Tone::Error);
    }
    InvalidateGameUi();
}

static void ApplyManualMapFromDialog(const std::vector<uint8_t>& src, int r, int c) {
    g_campaignMode = false;
    LoadCurrentManualMap(src, r, c);
    BeginGameRoundAfterMapLoad();

    if (!g_game.playable) {
        SetStatus(L"手动矩阵已载入 · 无解",
                  L"起点或出口是墙，或两者不连通。地图已显示，但不能开始游戏；"
                  L"仍可点“深搜显示路径”查看栈回退结果。",
                  Tone::Error);
    } else {
        std::wstring detail = CellText(0, 0);
        detail += L" → ";
        detail += CellText(rows - 1, cols - 1);
        detail += L"；BFS 最短 ";
        detail += std::to_wstring(g_game.shortest);
        detail += L" 步。点击相邻格或方向键开始。";
        SetStatus(L"手动矩阵已载入", detail, Tone::Success);
    }
    InvalidateGameUi();
}

// ---------------------------------------------------------------------------
// 手动矩阵弹窗
// ---------------------------------------------------------------------------

struct ManualDialogContext {
    HWND owner = nullptr;
    HWND rowEdit = nullptr;
    HWND colEdit = nullptr;
    HWND matrixEdit = nullptr;
    HWND errorLabel = nullptr;
    HWND applyButton = nullptr;
    HWND cancelButton = nullptr;
    bool applied = false;
    int outRows = 0;
    int outCols = 0;
    std::vector<uint8_t> outMap;
};

static std::wstring FormatMatrixText() {
    std::wstring s;
    for (int r = 0; r < rows; ++r) {
        for (int c = 0; c < cols; ++c) {
            s += MazeAt(r, c) ? L'1' : L'0';
            if (c + 1 < cols) s += L' ';
        }
        if (r + 1 < rows) s += L"\r\n";
    }
    return s;
}

static std::wstring FormatDefaultMatrixText() {
    std::wstring s;
    for (int r = 0; r < 11; ++r) {
        for (int c = 0; c < 11; ++c) {
            s += kDefaultMaze[r][c] ? L'1' : L'0';
            if (c + 1 < 11) s += L' ';
        }
        if (r + 1 < 11) s += L"\r\n";
    }
    return s;
}

static bool ParseMatrixText(const std::wstring& text, int wantRows, int wantCols,
                            std::vector<uint8_t>& out, std::wstring& error) {
    int expected = wantRows * wantCols;
    out.assign(static_cast<size_t>(expected), 0);
    int count = 0;
    for (wchar_t ch : text) {
        if (std::iswspace(ch) || ch == L',' || ch == L'，') continue;
        uint8_t v = 0;
        if (ch == L'0' || ch == L'.' || ch == L's' || ch == L'S' ||
            ch == L'e' || ch == L'E')
            v = 0;
        else if (ch == L'1' || ch == L'#')
            v = 1;
        else {
            std::wstring bad(1, ch);
            error = L"矩阵中含有非法字符“" + bad + L"”。只接受 0/1、./#、S/E。";
            return false;
        }

        if (count >= expected) {
            error = L"矩阵格数过多：需要 " + std::to_wstring(wantRows) + L" × " +
                    std::to_wstring(wantCols) + L" = " + std::to_wstring(expected) +
                    L" 个格，已读到超过该数量。";
            return false;
        }
        out[static_cast<size_t>(count)] = v;
        ++count;
    }

    if (count < expected) {
        error = L"矩阵格数不足：需要 " + std::to_wstring(wantRows) + L" × " +
                std::to_wstring(wantCols) + L" = " + std::to_wstring(expected) +
                L" 个格，当前只有 " + std::to_wstring(count) + L" 个。";
        return false;
    }
    return true;
}

static ManualDialogContext* ManualCtx(HWND hwnd) {
    return reinterpret_cast<ManualDialogContext*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
}

static void CloseManualDialog(HWND hwnd) {
    if (IsWindow(hwnd)) DestroyWindow(hwnd);
}

static bool ApplyManualDialog(HWND hwnd) {
    ManualDialogContext* ctx = ManualCtx(hwnd);
    if (!ctx) return false;

    int newRows = 0, newCols = 0;
    std::wstring err;
    if (!ParseDimension(ctx->rowEdit, L"行数", newRows, err) ||
        !ParseDimension(ctx->colEdit, L"列数", newCols, err)) {
        SetWindowTextW(ctx->errorLabel, err.c_str());
        return false;
    }

    std::wstring matrixText = GetWindowTextString(ctx->matrixEdit);
    std::vector<uint8_t> parsed;
    if (!ParseMatrixText(matrixText, newRows, newCols, parsed, err)) {
        SetWindowTextW(ctx->errorLabel, err.c_str());
        return false;
    }

    SetWindowTextW(ctx->errorLabel, L"");
    ctx->applied = true;
    ctx->outRows = newRows;
    ctx->outCols = newCols;
    ctx->outMap = std::move(parsed);
    CloseManualDialog(hwnd);
    return true;
}

static LRESULT CALLBACK ButtonSubclassProc(HWND hwnd, UINT msg, WPARAM wParam,
                                           LPARAM lParam, UINT_PTR, DWORD_PTR);

static LRESULT CALLBACK ManualWndProc(HWND hwnd, UINT msg, WPARAM wParam, LPARAM lParam) {
    ManualDialogContext* ctx = ManualCtx(hwnd);

    switch (msg) {
    case WM_CREATE: {
        LPCREATESTRUCTW cs = reinterpret_cast<LPCREATESTRUCTW>(lParam);
        ctx = reinterpret_cast<ManualDialogContext*>(cs->lpCreateParams);
        SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(ctx));

        auto makeEdit = [&](int id, int x, int y, int w, int h, DWORD extraStyle,
                            HFONT font, int limit) -> HWND {
            HWND e = CreateWindowExW(
                0, L"EDIT", L"",
                WS_CHILD | WS_VISIBLE | WS_TABSTOP | WS_CLIPSIBLINGS | WS_BORDER | extraStyle,
                D(x), D(y), D(w), D(h), hwnd,
                reinterpret_cast<HMENU>(static_cast<INT_PTR>(id)), g_inst, nullptr);
            SendMessageW(e, WM_SETFONT, reinterpret_cast<WPARAM>(font), TRUE);
            SendMessageW(e, EM_SETLIMITTEXT, static_cast<WPARAM>(limit), 0);
            SendMessageW(e, EM_SETMARGINS, EC_LEFTMARGIN | EC_RIGHTMARGIN,
                         MAKELPARAM(D(5), D(5)));
            return e;
        };

        ctx->rowEdit = makeEdit(IDC_M_ROW, 72, 140, 54, 32,
                                ES_NUMBER | ES_CENTER, g_fontBody, 3);
        ctx->colEdit = makeEdit(IDC_M_COL, 190, 140, 54, 32,
                                ES_NUMBER | ES_CENTER, g_fontBody, 3);
        ctx->matrixEdit = makeEdit(IDC_M_MATRIX, 28, 208, 624, 332,
                                   ES_MULTILINE | ES_AUTOVSCROLL | ES_AUTOHSCROLL |
                                       ES_WANTRETURN | WS_VSCROLL | WS_HSCROLL,
                                   g_fontMono, 65536);
        ctx->errorLabel = CreateWindowExW(
            0, L"STATIC", L"",
            WS_CHILD | WS_VISIBLE | WS_CLIPSIBLINGS | SS_LEFT,
            D(28), D(548), D(624), D(28), hwnd,
            reinterpret_cast<HMENU>(static_cast<INT_PTR>(IDC_M_ERROR)), g_inst, nullptr);
        SendMessageW(ctx->errorLabel, WM_SETFONT, reinterpret_cast<WPARAM>(g_fontSmallBold), TRUE);

        auto makeButton = [&](int id, const wchar_t* text, int x, int y, int w, int h) -> HWND {
            HWND b = CreateWindowExW(
                0, L"BUTTON", text,
                WS_CHILD | WS_VISIBLE | WS_TABSTOP | WS_CLIPSIBLINGS | BS_OWNERDRAW,
                D(x), D(y), D(w), D(h), hwnd,
                reinterpret_cast<HMENU>(static_cast<INT_PTR>(id)), g_inst, nullptr);
            SetWindowSubclass(b, ButtonSubclassProc, 1, 0);
            return b;
        };
        ctx->cancelButton = makeButton(IDC_M_CANCEL, L"取消", 400, 584, 120, 42);
        ctx->applyButton  = makeButton(IDC_M_APPLY, L"应用矩阵", 532, 584, 120, 42);

        bool inlinePrefill = (static_cast<long long>(rows) * cols <= 2500);
        wchar_t buf[32];
        std::swprintf(buf, 32, L"%d", inlinePrefill ? rows : 11);
        SetWindowTextW(ctx->rowEdit, buf);
        std::swprintf(buf, 32, L"%d", inlinePrefill ? cols : 11);
        SetWindowTextW(ctx->colEdit, buf);
        SetWindowTextW(ctx->matrixEdit,
                       inlinePrefill ? FormatMatrixText().c_str()
                                     : FormatDefaultMatrixText().c_str());
        SetWindowTextW(ctx->errorLabel, L"");

        for (HWND e : {ctx->rowEdit, ctx->colEdit, ctx->matrixEdit})
            SendMessageW(e, EM_SETSEL, 0, 0);
        return 0;
    }

    case WM_ERASEBKGND:
        return 1;

    case WM_PAINT: {
        PAINTSTRUCT ps;
        HDC dc = BeginPaint(hwnd, &ps);
        RECT rc;
        GetClientRect(hwnd, &rc);
        HDC mem = CreateCompatibleDC(dc);
        HBITMAP bmp = CreateCompatibleBitmap(dc, rc.right, rc.bottom);
        HGDIOBJ oldBmp = SelectObject(mem, bmp);

        FillRect(mem, &rc, g_brDialog);
        RECT accent = {0, 0, rc.right, D(3)};
        FillRectColor(mem, accent, kAccent);

        RECT title = {D(28), D(18), rc.right - D(28), D(50)};
        DrawTextIn(mem, L"手动输入迷宫矩阵", title, g_fontH2, kInk,
                   DT_LEFT | DT_VCENTER | DT_SINGLELINE);

        RECT sub = {D(29), D(50), rc.right - D(28), D(74)};
        DrawTextIn(mem, L"入口为左上角，出口为右下角；支持 2–999（超大地图建议用随机生成）。",
                   sub, g_fontSmall, kMuted, DT_LEFT | DT_VCENTER | DT_SINGLELINE);

        RECT help = {D(28), D(84), rc.right - D(28), D(126)};
        FillRoundRectColor(mem, help, D(5), RGB(238, 242, 247), kCardBorder, 1);
        RECT helpText = {help.left + D(12), help.top, help.right - D(12), help.bottom};
        DrawTextIn(mem, L"支持连续数字或空格分隔：0 / . / S / E 为通道，1 / # 为墙。",
                   helpText, g_fontSmall, kInk,
                   DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);

        RECT rowLab = {D(28), D(140), D(68), D(172)};
        DrawTextIn(mem, L"行数", rowLab, g_fontBody, kInk,
                   DT_LEFT | DT_VCENTER | DT_SINGLELINE);
        RECT colLab = {D(143), D(140), D(186), D(172)};
        DrawTextIn(mem, L"列数", colLab, g_fontBody, kInk,
                   DT_LEFT | DT_VCENTER | DT_SINGLELINE);

        RECT matLab = {D(28), D(183), rc.right - D(28), D(205)};
        DrawTextIn(mem, L"矩阵内容（每行“列数”个格，共“行数 × 列数”个）",
                   matLab, g_fontSmallBold, kInk,
                   DT_LEFT | DT_VCENTER | DT_SINGLELINE);

        RECT note = {D(28), D(628), rc.right - D(28), rc.bottom - D(4)};
        DrawTextIn(mem, L"Ctrl+A 全选可粘贴新矩阵 · 取消不会改动当前地图",
                   note, g_fontSmall, kFaint,
                   DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);

        BitBlt(dc, 0, 0, rc.right, rc.bottom, mem, 0, 0, SRCCOPY);
        SelectObject(mem, oldBmp);
        DeleteObject(bmp);
        DeleteDC(mem);
        EndPaint(hwnd, &ps);
        return 0;
    }

    case WM_CTLCOLOREDIT: {
        HDC dc = reinterpret_cast<HDC>(wParam);
        SetTextColor(dc, kInk);
        SetBkColor(dc, kWhite);
        return reinterpret_cast<LRESULT>(g_brWhite);
    }

    case WM_CTLCOLORSTATIC: {
        HDC dc = reinterpret_cast<HDC>(wParam);
        SetTextColor(dc, kRed);
        SetBkColor(dc, kDialogBg);
        return reinterpret_cast<LRESULT>(g_brDialog);
    }

    case WM_DRAWITEM:
        DrawOwnerButton(reinterpret_cast<DRAWITEMSTRUCT*>(lParam));
        return TRUE;

    case WM_COMMAND: {
        int id = LOWORD(wParam);
        if (id == IDC_M_APPLY) {
            ApplyManualDialog(hwnd);
            return 0;
        }
        if (id == IDC_M_CANCEL || id == IDCANCEL) {
            CloseManualDialog(hwnd);
            return 0;
        }
        break;
    }

    case WM_CLOSE:
        CloseManualDialog(hwnd);
        return 0;

    case WM_DESTROY:
        if (g_hManualDlg == hwnd) g_hManualDlg = nullptr;
        // 唤醒外层模态消息循环。
        if (g_hMain) PostMessageW(g_hMain, WM_NULL, 0, 0);
        return 0;
    }

    return DefWindowProcW(hwnd, msg, wParam, lParam);
}

static void ShowManualDialog() {
    if (g_manualOpen) return;

    ManualDialogContext ctx;
    ctx.owner = g_hMain;

    RECT mainRect;
    GetWindowRect(g_hMain, &mainRect);
    int clientW = D(680);
    int clientH = D(650);
    RECT wr = {0, 0, clientW, clientH};
    DWORD style = WS_POPUP | WS_CAPTION | WS_SYSMENU | WS_CLIPCHILDREN;
    AdjustWindowRectEx(&wr, style, FALSE, WS_EX_CONTROLPARENT);
    int outerW = wr.right - wr.left;
    int outerH = wr.bottom - wr.top;

    int x = mainRect.left + ((mainRect.right - mainRect.left) - outerW) / 2;
    int y = mainRect.top + ((mainRect.bottom - mainRect.top) - outerH) / 2;
    MONITORINFO mi = {};
    mi.cbSize = sizeof(mi);
    HMONITOR mon = MonitorFromWindow(g_hMain, MONITOR_DEFAULTTONEAREST);
    if (GetMonitorInfoW(mon, &mi)) {
        x = ClampInt(x, mi.rcWork.left, std::max(mi.rcWork.left, mi.rcWork.right - outerW));
        y = ClampInt(y, mi.rcWork.top, std::max(mi.rcWork.top, mi.rcWork.bottom - outerH));
    }

    DWORD exStyle = WS_EX_CONTROLPARENT | WS_EX_DLGMODALFRAME;

    EnableWindow(g_hMain, FALSE);
    g_manualOpen = true;
    g_hManualDlg = CreateWindowExW(
        exStyle, kManualClass, kManualTitle, style,
        x, y, outerW, outerH, g_hMain, nullptr, g_inst, &ctx);
    if (!g_hManualDlg) {
        g_manualOpen = false;
        EnableWindow(g_hMain, TRUE);
        SetStatus(L"无法打开手动矩阵窗口", L"窗口创建失败，请重试。", Tone::Error);
        return;
    }

    ShowWindow(g_hManualDlg, SW_SHOW);
    UpdateWindow(g_hManualDlg);
    SetForegroundWindow(g_hManualDlg);
    SetFocus(ctx.rowEdit);

    MSG msg;
    while (g_hManualDlg && GetMessageW(&msg, nullptr, 0, 0) > 0) {
        if (!IsDialogMessageW(g_hManualDlg, &msg)) {
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
    }
    if (g_hMain && IsWindow(g_hMain)) {
        EnableWindow(g_hMain, TRUE);
        SetForegroundWindow(g_hMain);
        SetFocus(g_hBoard);
        InvalidateRect(g_hMain, nullptr, FALSE);
    }
    g_manualOpen = false;
    g_hManualDlg = nullptr;

    if (ctx.applied) {
        ApplyManualMapFromDialog(ctx.outMap, ctx.outRows, ctx.outCols);
    }
}

// ---------------------------------------------------------------------------
// 主窗口
// ---------------------------------------------------------------------------

static void OnRandomClicked() {
    GenerateRandomMap();
}

static void OnCampaignClicked() {
    ToggleCampaignMode();
}

static void OnManualClicked() {
    StopAuto(false);
    if (g_game.dfsRunning) {
        StopDfsAnim(false);
        UpdateControlStates();
        InvalidateGameUi();
    }
    ShowManualDialog();
}

static void UpdateInitialStatus() {
    if (g_game.playable) {
        std::wstring detail = L"棋盘 11 × 11，BFS 最短 ";
        detail += std::to_wstring(g_game.shortest);
        detail += L" 步。先点“↑ 上”演示撞墙；再点“提示下一步”，按 → 或点高亮格走一步；"
                  L"最后点“深搜显示路径”。";
        SetStatus(L"默认演示地图已就绪", detail, Tone::Info);
    } else {
        SetStatus(L"默认地图异常", L"起点到出口不可达，请检查内置矩阵。", Tone::Error);
    }
}

static void InitializeGameAtStartup() {
    LoadDefaultMap();
    wchar_t seedBuf[32];
    std::swprintf(seedBuf, 32, L"%u", g_mapSeed);
    if (g_hSeedEdit) SetWindowTextW(g_hSeedEdit, seedBuf);
    BeginGameRoundAfterMapLoad();
    UpdateInitialStatus();
}

static LRESULT CALLBACK BoardWndProc(HWND hwnd, UINT msg, WPARAM wParam, LPARAM lParam) {
    switch (msg) {
    case WM_ERASEBKGND:
        return 1;

    case WM_PAINT: {
        PAINTSTRUCT ps;
        HDC dc = BeginPaint(hwnd, &ps);
        RECT rc;
        GetClientRect(hwnd, &rc);
        PaintBoard(hwnd, dc, rc.right - rc.left, rc.bottom - rc.top);
        EndPaint(hwnd, &ps);
        return 0;
    }

    case WM_LBUTTONDOWN: {
        SetFocus(hwnd);
        int x = GET_X_LPARAM(lParam);
        int y = GET_Y_LPARAM(lParam);
        TryBoardClick(x, y);
        return 0;
    }

    // 滚轮缩放：以光标所在格为锚点，缩到「整图放进棋盘」为止，最大 6 倍。
    case WM_MOUSEWHEEL: {
        int delta = GET_WHEEL_DELTA_WPARAM(wParam);
        RECT rc;
        GetClientRect(hwnd, &rc);
        int w = rc.right - rc.left, h = rc.bottom - rc.top;
        int availW = std::max(1, w - 2 * D(10));
        int availH = std::max(1, h - 2 * D(10));
        double lo = MinZoom(availW, availH);
        double factor = (delta > 0) ? 1.15 : (1.0 / 1.15);
        double nz = ClampDouble(g_zoom * factor, lo, 6.0);
        if (std::abs(nz - g_zoom) < 1e-6) return 0;
        POINT pt{ GET_X_LPARAM(lParam), GET_Y_LPARAM(lParam) };
        ScreenToClient(hwnd, &pt);
        GridMetrics gm = ComputeGrid(hwnd);
        double cc = gm.cellF > 0.0 ? (pt.x - gm.ox) / gm.cellF : 0.0;
        double cr = gm.cellF > 0.0 ? (pt.y - gm.oy) / gm.cellF : 0.0;
        g_zoom = nz;
        double newCellF = ComputeCellF(availW, availH);
        // 让光标下的那格保持不动：pt.x = w/2 - (centerC+0.5)*newCellF + cc*newCellF
        g_centerC = cc - (pt.x - w / 2.0) / newCellF - 0.5;
        g_centerR = cr - (pt.y - h / 2.0) / newCellF - 0.5;
        ClampViewCenter(hwnd);
        g_hoverR = g_hoverC = -1;
        if (!g_zoomHintShown) {
            g_zoomHintShown = true;
            SetStatus(L"取景器已缩放",
                      L"滚轮缩放、右键拖动平移；按 0 复位到默认视野。", Tone::Info);
        }
        InvalidateRect(hwnd, nullptr, FALSE);
        return 0;
    }

    // 右键拖动平移视野。
    case WM_RBUTTONDOWN: {
        POINT pt{ GET_X_LPARAM(lParam), GET_Y_LPARAM(lParam) };
        g_panning = true;
        g_panStart = pt;
        g_panCenterR = (g_centerR >= 0) ? g_centerR : (rows - 1) / 2.0;
        g_panCenterC = (g_centerC >= 0) ? g_centerC : (cols - 1) / 2.0;
        SetCapture(hwnd);
        SetCursor(LoadCursorW(nullptr, IDC_SIZEALL));
        return 0;
    }

    case WM_RBUTTONUP:
        if (g_panning) {
            ApplyPan(hwnd, GET_X_LPARAM(lParam), GET_Y_LPARAM(lParam));
            g_panning = false;
            ReleaseCapture();
        }
        return 0;

    case WM_CAPTURECHANGED:
    case WM_KILLFOCUS:
        // 拖到窗口外 / 失去焦点时结束拖动，防止卡死。
        g_panning = false;
        if (msg == WM_KILLFOCUS) break;
        return 0;

    case WM_MOUSEMOVE: {
        if (g_panning) {
            ApplyPan(hwnd, GET_X_LPARAM(lParam), GET_Y_LPARAM(lParam));
            return 0;
        }
        if (!g_trackingLeave) {
            TRACKMOUSEEVENT tme = {};
            tme.cbSize = sizeof(tme);
            tme.dwFlags = TME_LEAVE;
            tme.hwndTrack = hwnd;
            TrackMouseEvent(&tme);
            g_trackingLeave = true;
        }
        int r = -1, c = -1;
        POINT pt = {GET_X_LPARAM(lParam), GET_Y_LPARAM(lParam)};
        BoardCellAtPoint(hwnd, pt, r, c);
        if (r != g_hoverR || c != g_hoverC) {
            g_hoverR = r;
            g_hoverC = c;
            InvalidateRect(hwnd, nullptr, FALSE);
        }
        return 0;
    }

    case WM_MOUSELEAVE:
        g_trackingLeave = false;
        if (g_hoverR != -1 || g_hoverC != -1) {
            g_hoverR = g_hoverC = -1;
            InvalidateRect(hwnd, nullptr, FALSE);
        }
        return 0;

    case WM_SETCURSOR:
        if (LOWORD(lParam) == HTCLIENT) {
            if (g_panning) {
                SetCursor(LoadCursorW(nullptr, IDC_SIZEALL));
                return TRUE;
            }
            POINT pt;
            GetCursorPos(&pt);
            ScreenToClient(hwnd, &pt);
            int r = -1, c = -1;
            bool hand = false;
            if (BoardCellAtPoint(hwnd, pt, r, c) &&
                g_game.playable && !g_game.won &&
                std::abs(r - g_game.playerR) + std::abs(c - g_game.playerC) == 1 &&
                MazeAt(r, c) == 0) {
                hand = true;
            }
            SetCursor(LoadCursorW(nullptr, hand ? IDC_HAND : IDC_ARROW));
            return TRUE;
        }
        break;

    case WM_GETDLGCODE:
        return DLGC_WANTARROWS;
    }
    return DefWindowProcW(hwnd, msg, wParam, lParam);
}

static LRESULT CALLBACK ButtonSubclassProc(HWND hwnd, UINT msg, WPARAM wParam,
                                           LPARAM lParam, UINT_PTR, DWORD_PTR) {
    switch (msg) {
    case WM_ERASEBKGND:
        return 1;
    case WM_MOUSEMOVE:
        if (!GetPropW(hwnd, L"MazeHot")) {
            SetPropW(hwnd, L"MazeHot", reinterpret_cast<HANDLE>(static_cast<ULONG_PTR>(1)));
            TRACKMOUSEEVENT tme = {};
            tme.cbSize = sizeof(tme);
            tme.dwFlags = TME_LEAVE;
            tme.hwndTrack = hwnd;
            TrackMouseEvent(&tme);
            InvalidateRect(hwnd, nullptr, FALSE);
        }
        break;
    case WM_MOUSELEAVE:
        RemovePropW(hwnd, L"MazeHot");
        InvalidateRect(hwnd, nullptr, FALSE);
        break;
    case WM_SETFOCUS:
    case WM_KILLFOCUS:
    case WM_ENABLE:
        InvalidateRect(hwnd, nullptr, FALSE);
        break;
    case WM_LBUTTONUP:
        InvalidateRect(hwnd, nullptr, FALSE);
        break;
    }
    return DefSubclassProc(hwnd, msg, wParam, lParam);
}

static LRESULT CALLBACK StatusSubclassProc(HWND hwnd, UINT msg, WPARAM wParam,
                                           LPARAM lParam, UINT_PTR, DWORD_PTR) {
    if (msg == WM_ERASEBKGND)
        return 1;
    return DefSubclassProc(hwnd, msg, wParam, lParam);
}

static HWND MakeMainButton(const wchar_t* text, int id, const Box& box) {
    HWND h = CreateWindowExW(
        0, L"BUTTON", text,
        WS_CHILD | WS_VISIBLE | WS_TABSTOP | WS_CLIPSIBLINGS | BS_OWNERDRAW,
        box.x, box.y, box.w, box.h, g_hMain,
        reinterpret_cast<HMENU>(static_cast<INT_PTR>(id)), g_inst, nullptr);
    SetWindowSubclass(h, ButtonSubclassProc, 1, 0);
    return h;
}

static HWND MakeMainEdit(int id, const Box& box, const wchar_t* initial,
                         int limit, DWORD extraStyle) {
    HWND e = CreateWindowExW(
        0, L"EDIT", initial,
        WS_CHILD | WS_VISIBLE | WS_TABSTOP | WS_CLIPSIBLINGS | WS_BORDER | extraStyle,
        box.x, box.y, box.w, box.h, g_hMain,
        reinterpret_cast<HMENU>(static_cast<INT_PTR>(id)), g_inst, nullptr);
    SendMessageW(e, WM_SETFONT, reinterpret_cast<WPARAM>(g_fontBody), TRUE);
    SendMessageW(e, EM_SETLIMITTEXT, static_cast<WPARAM>(limit), 0);
    SendMessageW(e, EM_SETMARGINS, EC_LEFTMARGIN | EC_RIGHTMARGIN,
                 MAKELPARAM(D(5), D(5)));
    return e;
}

static void CreateMainControls() {
    g_hBoard = CreateWindowExW(
        0, kBoardClass, L"迷宫棋盘",
        WS_CHILD | WS_VISIBLE | WS_TABSTOP | WS_CLIPSIBLINGS,
        g_boardBox.x, g_boardBox.y, g_boardBox.w, g_boardBox.h,
        g_hMain, reinterpret_cast<HMENU>(static_cast<INT_PTR>(IDC_BOARD)), g_inst, nullptr);

    g_hUp = MakeMainButton(L"↑ 上", IDC_UP, g_upBox);
    g_hLeft = MakeMainButton(L"← 左", IDC_LEFT, g_leftBox);
    g_hRight = MakeMainButton(L"右 →", IDC_RIGHT, g_rightBox);
    g_hDown = MakeMainButton(L"↓ 下", IDC_DOWN, g_downBox);
    g_hHint = MakeMainButton(L"提示下一步", IDC_HINT, g_hintBox);
    g_hDfs = MakeMainButton(L"深搜显示路径", IDC_DFS, g_dfsBox);
    g_hAuto = MakeMainButton(L"自动寻路", IDC_AUTO, g_autoBox);
    g_hRestart = MakeMainButton(L"重开本局", IDC_RESTART, g_restartBox);

    g_hStatus = CreateWindowExW(
        0, L"STATIC", L"",
        WS_CHILD | WS_VISIBLE | WS_CLIPSIBLINGS | SS_OWNERDRAW,
        g_statusBox.x, g_statusBox.y, g_statusBox.w, g_statusBox.h,
        g_hMain, reinterpret_cast<HMENU>(static_cast<INT_PTR>(IDC_STATUS)), g_inst, nullptr);
    SetWindowSubclass(g_hStatus, StatusSubclassProc, 1, 0);

    g_hRowsEdit = MakeMainEdit(IDC_ROWS_EDIT, g_rowEditBox, L"11", 3, ES_NUMBER | ES_CENTER);
    g_hColsEdit = MakeMainEdit(IDC_COLS_EDIT, g_colEditBox, L"11", 3, ES_NUMBER | ES_CENTER);
    g_hSeedEdit = MakeMainEdit(IDC_SEED_EDIT, g_seedEditBox, L"2026", 10, ES_NUMBER);
    g_hRandom = MakeMainButton(L"随机生成", IDC_RANDOM, g_randomBox);
    g_hCampaign = MakeMainButton(L"闯关模式", IDC_CAMPAIGN, g_campaignBox);
    g_hManual = MakeMainButton(L"手动矩阵…", IDC_MANUAL, g_manualBox);

    g_tabOrder = {
        g_hBoard, g_hUp, g_hLeft, g_hRight, g_hDown,
        g_hHint, g_hDfs, g_hAuto, g_hRestart,
        g_hRowsEdit, g_hColsEdit, g_hSeedEdit,
        g_hRandom, g_hCampaign, g_hManual,
    };
}

static void FocusNextControl(bool backwards) {
    if (g_tabOrder.empty()) return;
    HWND focus = GetFocus();
    int start = -1;
    for (int i = 0; i < static_cast<int>(g_tabOrder.size()); ++i) {
        if (g_tabOrder[i] == focus) {
            start = i;
            break;
        }
    }
    int count = static_cast<int>(g_tabOrder.size());
    for (int step = 1; step <= count; ++step) {
        int idx = start;
        if (idx < 0)
            idx = backwards ? count - step : step - 1;
        else
            idx = backwards ? (start - step + count * 2) % count : (start + step) % count;
        HWND cand = g_tabOrder[static_cast<size_t>(idx)];
        if (IsWindow(cand) && IsWindowVisible(cand) && IsWindowEnabled(cand)) {
            SetFocus(cand);
            return;
        }
    }
}

static bool IsEditFocus() {
    HWND focus = GetFocus();
    if (!focus) return false;
    wchar_t cls[32] = {};
    GetClassNameW(focus, cls, 31);
    return _wcsicmp(cls, L"Edit") == 0;
}

static void ToggleFullscreen() {
    if (!g_hMain) return;
    if (!g_isFullscreen) {
        g_savedStyle = static_cast<DWORD>(GetWindowLongPtrW(g_hMain, GWL_STYLE));
        g_savedExStyle = static_cast<DWORD>(GetWindowLongPtrW(g_hMain, GWL_EXSTYLE));
        g_savedPlacement.length = sizeof(WINDOWPLACEMENT);
        GetWindowPlacement(g_hMain, &g_savedPlacement);

        MONITORINFO mi = {};
        mi.cbSize = sizeof(mi);
        HMONITOR mon = MonitorFromWindow(g_hMain, MONITOR_DEFAULTTONEAREST);
        if (GetMonitorInfoW(mon, &mi)) {
            g_isFullscreen = true;
            SetWindowLongPtrW(g_hMain, GWL_STYLE,
                              (g_savedStyle & ~static_cast<DWORD>(WS_OVERLAPPEDWINDOW)) |
                                  WS_POPUP | WS_CLIPCHILDREN | WS_VISIBLE);
            SetWindowPos(g_hMain, HWND_TOP,
                         mi.rcMonitor.left, mi.rcMonitor.top,
                         mi.rcMonitor.right - mi.rcMonitor.left,
                         mi.rcMonitor.bottom - mi.rcMonitor.top,
                         SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
        }
    } else {
        g_isFullscreen = false;
        SetWindowLongPtrW(g_hMain, GWL_STYLE, static_cast<LONG_PTR>(g_savedStyle));
        SetWindowLongPtrW(g_hMain, GWL_EXSTYLE, static_cast<LONG_PTR>(g_savedExStyle));
        SetWindowPlacement(g_hMain, &g_savedPlacement);
        SetWindowPos(g_hMain, nullptr, 0, 0, 0, 0,
                     SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
    }
}

static bool HandleMainKey(WPARAM key, LPARAM lp) {
    if (g_manualOpen) return false;

    bool repeated = (lp & (1LL << 30)) != 0;
    if (key == VK_F11) {
        if (!repeated) ToggleFullscreen();
        return true;
    }
    if (key == VK_ESCAPE && g_isFullscreen) {
        if (!repeated) ToggleFullscreen();
        return true;
    }

    if (key == VK_TAB) {
        FocusNextControl((GetKeyState(VK_SHIFT) & 0x8000) != 0);
        return true;
    }

    // 编辑地图参数时保留文本编辑键。
    if (IsEditFocus()) {
        if (key == VK_RETURN) {
            HWND focus = GetFocus();
            if (focus == g_hSeedEdit || focus == g_hRowsEdit || focus == g_hColsEdit) {
                GenerateRandomMap();
                return true;
            }
        }
        return false;
    }

    switch (key) {
    case VK_UP:
    case 'W':
        TryMove(3);
        return true;
    case VK_DOWN:
    case 'S':
        TryMove(1);
        return true;
    case VK_LEFT:
    case 'A':
        TryMove(2);
        return true;
    case VK_RIGHT:
    case 'D':
        TryMove(0);
        return true;
    case 'H':
        if (!repeated) ShowHint();
        return true;
    case 'R':
        if (!repeated) RestartRound();
        return true;
    case 'F':
        if (!repeated) ToggleDfsPath();
        return true;
    case 'G':
        if (!repeated) ToggleAuto();
        return true;
    case '0':
    case VK_NUMPAD0:
        if (!repeated) ResetView();
        return true;
    case VK_RETURN:
    case VK_SPACE:
    case 'N':
        if (!repeated && g_campaignMode && g_game.won && rows < MAXN) {
            AdvanceCampaignLevel();
            return true;
        }
        return false;
    default:
        return false;
    }
}

static LRESULT CALLBACK MainWndProc(HWND hwnd, UINT msg, WPARAM wParam, LPARAM lParam) {
    switch (msg) {
    case WM_CREATE:
        g_hMain = hwnd;
        CreateMainControls();
        InitializeGameAtStartup();
        SetFocus(g_hBoard);
        SetTimer(hwnd, 1, 500, nullptr);
        return 0;

    case WM_GETMINMAXINFO: {
        if (!g_isFullscreen) {
            MINMAXINFO* mmi = reinterpret_cast<MINMAXINFO*>(lParam);
            RECT minWr = {0, 0, D(960), D(680)};
            AdjustWindowRectEx(&minWr, WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN, FALSE, 0);
            mmi->ptMinTrackSize.x = minWr.right - minWr.left;
            mmi->ptMinTrackSize.y = minWr.bottom - minWr.top;
        }
        return 0;
    }

    case WM_SIZE:
        if (wParam != SIZE_MINIMIZED) {
            int cw = LOWORD(lParam);
            int ch = HIWORD(lParam);
            if (cw > 0 && ch > 0) {
                BuildLayout(cw, ch);
                RelayoutControls();
                ClampViewCenter(g_hBoard);
                InvalidateGameUi();
            }
        }
        return 0;

    case WM_SYSKEYDOWN:
        if (!g_manualOpen && wParam == VK_RETURN && (lParam & (1LL << 29)) != 0) {
            ToggleFullscreen();
            return 0;
        }
        break;

    case WM_ERASEBKGND:
        return 1;

    case WM_PAINT: {
        PAINTSTRUCT ps;
        HDC dc = BeginPaint(hwnd, &ps);
        RECT rc;
        GetClientRect(hwnd, &rc);
        HDC mem = CreateCompatibleDC(dc);
        HBITMAP bmp = CreateCompatibleBitmap(dc, rc.right, rc.bottom);
        HGDIOBJ oldBmp = SelectObject(mem, bmp);

        PaintMainWindow(mem, rc.right, rc.bottom);
        BitBlt(dc, 0, 0, rc.right, rc.bottom, mem, 0, 0, SRCCOPY);

        SelectObject(mem, oldBmp);
        DeleteObject(bmp);
        DeleteDC(mem);
        EndPaint(hwnd, &ps);
        return 0;
    }

    case WM_DRAWITEM: {
        DRAWITEMSTRUCT* dis = reinterpret_cast<DRAWITEMSTRUCT*>(lParam);
        if (dis->CtlType == ODT_BUTTON) {
            DrawOwnerButton(dis);
            return TRUE;
        }
        if (dis->CtlID == IDC_STATUS) {
            DrawStatusPane(dis);
            return TRUE;
        }
        return FALSE;
    }

    case WM_COMMAND: {
        int id = LOWORD(wParam);
        if (id == IDC_UP) TryMove(3);
        else if (id == IDC_DOWN) TryMove(1);
        else if (id == IDC_LEFT) TryMove(2);
        else if (id == IDC_RIGHT) TryMove(0);
        else if (id == IDC_HINT) {
            if (g_campaignMode && g_game.won && rows < MAXN) AdvanceCampaignLevel();
            else ShowHint();
        }
        else if (id == IDC_DFS) ToggleDfsPath();
        else if (id == IDC_AUTO) ToggleAuto();
        else if (id == IDC_RESTART) RestartRound();
        else if (id == IDC_RANDOM) OnRandomClicked();
        else if (id == IDC_CAMPAIGN) OnCampaignClicked();
        else if (id == IDC_MANUAL) OnManualClicked();
        return 0;
    }

    case WM_CTLCOLOREDIT: {
        HDC dc = reinterpret_cast<HDC>(wParam);
        SetTextColor(dc, kInk);
        SetBkColor(dc, kWhite);
        return reinterpret_cast<LRESULT>(g_brWhite);
    }

    case WM_CTLCOLORSTATIC: {
        HDC dc = reinterpret_cast<HDC>(wParam);
        SetTextColor(dc, kInk);
        SetBkColor(dc, kCard);
        return reinterpret_cast<LRESULT>(g_brCard);
    }

    case WM_TIMER: {
        if (wParam == 3) {
            DfsAnimStep();
            return 0;
        }
        if (wParam == 2) {
            AutoStep();
            return 0;
        }
        if (wParam == 1) {
            if (!g_game.won && g_game.playable) {
                long long sec = ElapsedSeconds();
                if (static_cast<int>(sec) != g_lastTimerSecond) {
                    g_lastTimerSecond = static_cast<int>(sec);
                    RECT stats = g_statsBox.rect();
                    InvalidateRect(hwnd, &stats, FALSE);
                }
            }
            if (g_bumpFlashUntil != 0 && GetTickCount() >= g_bumpFlashUntil) {
                g_bumpFlashUntil = 0;
                if (g_hBoard) InvalidateRect(g_hBoard, nullptr, FALSE);
            }
            return 0;
        }
        break;
    }

    case WM_CLOSE:
        DestroyWindow(hwnd);
        return 0;

    case WM_DESTROY:
        KillTimer(hwnd, 1);
        KillTimer(hwnd, 2);
        StopDfsAnim(true);
        PostQuitMessage(0);
        return 0;
    }

    return DefWindowProcW(hwnd, msg, wParam, lParam);
}

// ---------------------------------------------------------------------------
// 入口与窗口初始化
// ---------------------------------------------------------------------------

static HICON CreateFallbackAppIcon(int size) {
    if (size < 16) size = 16;
    BITMAPV5HEADER bi = {};
    bi.bV5Size = sizeof(BITMAPV5HEADER);
    bi.bV5Width = size;
    bi.bV5Height = -size;
    bi.bV5Planes = 1;
    bi.bV5BitCount = 32;
    bi.bV5Compression = BI_BITFIELDS;
    bi.bV5RedMask   = 0x00FF0000;
    bi.bV5GreenMask = 0x0000FF00;
    bi.bV5BlueMask  = 0x000000FF;
    bi.bV5AlphaMask = 0xFF000000;

    HDC hdc = GetDC(nullptr);
    void* bits = nullptr;
    HBITMAP hColor = CreateDIBSection(hdc, reinterpret_cast<BITMAPINFO*>(&bi),
                                      DIB_RGB_COLORS, &bits, nullptr, 0);
    ReleaseDC(nullptr, hdc);
    if (!hColor || !bits) {
        if (hColor) DeleteObject(hColor);
        return nullptr;
    }

    uint32_t* px = static_cast<uint32_t*>(bits);
    double r = size * 0.18;
    for (int y = 0; y < size; ++y) {
        for (int x = 0; x < size; ++x) {
            double dx = 0.0, dy = 0.0;
            if (x < r) dx = r - x - 0.5;
            else if (x >= size - r) dx = x - (size - r) + 0.5;
            if (y < r) dy = r - y - 0.5;
            else if (y >= size - r) dy = y - (size - r) + 0.5;
            double dist = std::sqrt(dx * dx + dy * dy);
            uint32_t col = 0x00000000;
            if (dist <= r) {
                bool edge = (x == 0 || y == 0 || x == size - 1 || y == size - 1 || dist > r - 1.2);
                col = edge ? 0xFF343A48u : 0xFF181C24u;
            }
            px[y * size + x] = col;
        }
    }

    auto fillRectPx = [&](double x0, double y0, double x1, double y1, uint32_t argb) {
        int ix0 = ClampInt(static_cast<int>(std::floor(x0 * size)), 0, size - 1);
        int iy0 = ClampInt(static_cast<int>(std::floor(y0 * size)), 0, size - 1);
        int ix1 = ClampInt(static_cast<int>(std::ceil(x1 * size)), 1, size);
        int iy1 = ClampInt(static_cast<int>(std::ceil(y1 * size)), 1, size);
        for (int y = iy0; y < iy1; ++y)
            for (int x = ix0; x < ix1; ++x)
                px[y * size + x] = argb;
    };
    fillRectPx(0.24, 0.24, 0.76, 0.33, 0xFFFFFFFFu);
    fillRectPx(0.67, 0.24, 0.76, 0.54, 0xFFFFFFFFu);
    fillRectPx(0.24, 0.45, 0.76, 0.54, 0xFFFFFFFFu);
    fillRectPx(0.24, 0.45, 0.33, 0.76, 0xFFFFFFFFu);
    fillRectPx(0.24, 0.67, 0.56, 0.76, 0xFFFFFFFFu);
    fillRectPx(0.19, 0.19, 0.36, 0.36, 0xFF109466u);
    fillRectPx(0.62, 0.63, 0.79, 0.80, 0xFFEB5724u);

    HBITMAP hMask = CreateBitmap(size, size, 1, 1, nullptr);
    ICONINFO ii = {};
    ii.fIcon = TRUE;
    ii.hbmMask = hMask;
    ii.hbmColor = hColor;
    HICON hIcon = CreateIconIndirect(&ii);
    DeleteObject(hMask);
    DeleteObject(hColor);
    return hIcon;
}

static void RegisterWindowClasses() {
    WNDCLASSEXW wc = {};
    wc.cbSize = sizeof(wc);
    wc.style = 0;
    wc.lpfnWndProc = MainWndProc;
    wc.hInstance = g_inst;
    wc.hIcon = g_appIcon;
    wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    wc.hbrBackground = nullptr;
    wc.lpszClassName = kMainClass;
    wc.hIconSm = g_appIconSm ? g_appIconSm : g_appIcon;
    RegisterClassExW(&wc);

    wc = {};
    wc.cbSize = sizeof(wc);
    wc.style = 0;
    wc.lpfnWndProc = BoardWndProc;
    wc.hInstance = g_inst;
    wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    wc.hbrBackground = nullptr;
    wc.lpszClassName = kBoardClass;
    RegisterClassExW(&wc);

    wc = {};
    wc.cbSize = sizeof(wc);
    wc.style = 0;
    wc.lpfnWndProc = ManualWndProc;
    wc.hInstance = g_inst;
    wc.hIcon = g_appIcon;
    wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    wc.hbrBackground = nullptr;
    wc.lpszClassName = kManualClass;
    wc.hIconSm = g_appIconSm ? g_appIconSm : g_appIcon;
    RegisterClassExW(&wc);
}

static void ChooseUiDpi() {
    HDC screen = GetDC(nullptr);
    int sysDpi = 96;
    if (screen) {
        sysDpi = GetDeviceCaps(screen, LOGPIXELSX);
        ReleaseDC(nullptr, screen);
    }
    if (sysDpi <= 0) sysDpi = 96;

    RECT work = {};
    SystemParametersInfoW(SPI_GETWORKAREA, 0, &work, 0);
    int workW = std::max(800, static_cast<int>(work.right - work.left));
    int workH = std::max(600, static_cast<int>(work.bottom - work.top));

    DWORD style = WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN;
    RECT base = {0, 0, 1200, 820};
    AdjustWindowRectEx(&base, style, FALSE, 0);
    int chromeW = std::max(0, static_cast<int>((base.right - base.left) - 1200));
    int chromeH = std::max(0, static_cast<int>((base.bottom - base.top) - 820));

    int availableW = std::max(400, workW - chromeW - 16);
    int availableH = std::max(400, workH - chromeH - 16);
    double maxScaleW = static_cast<double>(availableW) / 1200.0;
    double maxScaleH = static_cast<double>(availableH) / 820.0;
    double sysScale = static_cast<double>(sysDpi) / 96.0;
    double scale = std::min(sysScale, std::min(maxScaleW, maxScaleH));
    int uiDpi = static_cast<int>(std::floor(scale * 96.0));
    if (uiDpi < 48) uiDpi = 48;
    if (uiDpi > sysDpi) uiDpi = sysDpi;
    g_uiDpi = uiDpi;
}

int WINAPI wWinMain(HINSTANCE hInstance, HINSTANCE, PWSTR, int nCmdShow) {
    g_inst = hInstance;

    SetProcessDPIAware();
    ChooseUiDpi();

    INITCOMMONCONTROLSEX icc = {};
    icc.dwSize = sizeof(icc);
    icc.dwICC = ICC_STANDARD_CLASSES;
    InitCommonControlsEx(&icc);

    g_appIcon = static_cast<HICON>(LoadImageW(
        hInstance, MAKEINTRESOURCEW(1), IMAGE_ICON, 32, 32, LR_DEFAULTCOLOR | LR_SHARED));
    if (!g_appIcon) g_appIcon = CreateFallbackAppIcon(32);
    if (!g_appIcon) g_appIcon = LoadIconW(nullptr, IDI_APPLICATION);

    g_appIconSm = static_cast<HICON>(LoadImageW(
        hInstance, MAKEINTRESOURCEW(1), IMAGE_ICON, 16, 16, LR_DEFAULTCOLOR | LR_SHARED));
    if (!g_appIconSm) g_appIconSm = CreateFallbackAppIcon(16);
    if (!g_appIconSm) g_appIconSm = g_appIcon;

    CreateUiFonts();
    CreateUiBrushes();
    RegisterWindowClasses();
    BuildLayout();

    DWORD style = WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN;
    DWORD exStyle = 0;

    int clientW = D(1200);
    int clientH = D(820);
    RECT wr = {0, 0, clientW, clientH};
    AdjustWindowRectEx(&wr, style, FALSE, exStyle);
    int outerW = wr.right - wr.left;
    int outerH = wr.bottom - wr.top;

    int x = (GetSystemMetrics(SM_CXSCREEN) - outerW) / 2;
    int y = (GetSystemMetrics(SM_CYSCREEN) - outerH) / 2;
    MONITORINFO mi = {};
    mi.cbSize = sizeof(mi);
    HMONITOR mon = MonitorFromPoint(POINT{0, 0}, MONITOR_DEFAULTTOPRIMARY);
    if (GetMonitorInfoW(mon, &mi)) {
        x = mi.rcWork.left + ((mi.rcWork.right - mi.rcWork.left) - outerW) / 2;
        y = mi.rcWork.top + ((mi.rcWork.bottom - mi.rcWork.top) - outerH) / 2;
    }

    g_hMain = CreateWindowExW(
        exStyle, kMainClass, kAppTitle, style,
        x, y, outerW, outerH, nullptr, nullptr, hInstance, nullptr);
    if (!g_hMain) {
        DestroyUiFonts();
        DestroyUiBrushes();
        return 1;
    }

    ShowWindow(g_hMain, nCmdShow);
    UpdateWindow(g_hMain);
    SetFocus(g_hBoard);

    MSG msg;
    while (GetMessageW(&msg, nullptr, 0, 0) > 0) {
        if (msg.message == WM_MOUSEWHEEL && !g_manualOpen && g_hBoard && IsWindow(g_hBoard)) {
            POINT pt{GET_X_LPARAM(msg.lParam), GET_Y_LPARAM(msg.lParam)};
            RECT br = {};
            GetWindowRect(g_hBoard, &br);
            if (PtInRect(&br, pt)) {
                SendMessageW(g_hBoard, WM_MOUSEWHEEL, msg.wParam, msg.lParam);
                continue;
            }
        }

        if (msg.message == WM_KEYDOWN && !g_manualOpen && g_hMain &&
            (msg.hwnd == g_hMain || IsChild(g_hMain, msg.hwnd))) {
            if (HandleMainKey(msg.wParam, msg.lParam))
                continue;
        }

        if (!IsDialogMessageW(g_hMain, &msg)) {
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
    }

    DestroyUiFonts();
    DestroyUiBrushes();
    return static_cast<int>(msg.wParam);
}
