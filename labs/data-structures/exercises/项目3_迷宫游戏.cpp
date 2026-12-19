#include <iostream>
#include <cstdlib>
#include <chrono>
using namespace std;
const int MAXN = 20;
int maze[MAXN][MAXN], rows, cols;
int dr[4] = {0, 1, 0, -1};
int dc[4] = {1, 0, -1, 0};

struct Step { int r, c, dir; };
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
    return r >= 0 && r < rows && c >= 0 && c < cols
        && maze[r][c] == 0;
}

// 用随机深度优先回溯挖出通道；偶数尺寸额外连接出口。
void Generate(unsigned int seed) {
    srand(seed);
    for (int r=0;r<rows;r++)
        for (int c=0;c<cols;c++) maze[r][c]=1;
    Step stack[MAXN*MAXN];
    int top=0;
    stack[0]={0,0,0}; maze[0][0]=0;
    while (top>=0) {
        int r=stack[top].r, c=stack[top].c;
        int options[4], count=0;
        for (int d=0;d<4;d++) {
            int nr=r+2*dr[d], nc=c+2*dc[d];
            if (nr>=0 && nr<rows && nc>=0 && nc<cols && maze[nr][nc]==1)
                options[count++]=d;
        }
        if (count==0) { top--; continue; }
        int d=options[rand()%count];
        maze[r+dr[d]][c+dc[d]]=0;
        r+=2*dr[d]; c+=2*dc[d]; maze[r][c]=0;
        stack[++top]={r,c,0};
    }
    int r=(rows-1)/2*2, c=(cols-1)/2*2;
    while (r<rows-1) maze[++r][c]=0;
    while (c<cols-1) maze[r][++c]=0;
}

// BFS记录父结点，返回当前位置到出口的最短距离和下一步。
int Shortest(int sr, int sc, int& nextR, int& nextC) {
    if (!Pass(sr,sc) || !Pass(rows-1,cols-1)) return -1;
    int dist[MAXN][MAXN], parentR[MAXN][MAXN], parentC[MAXN][MAXN];
    for (int r=0;r<rows;r++) for (int c=0;c<cols;c++) dist[r][c]=-1;
    Step queue[MAXN*MAXN]; int front=0,rear=0;
    queue[rear++]={sr,sc,0}; dist[sr][sc]=0;
    while (front<rear) {
        Step u=queue[front++];
        for (int d=0;d<4;d++) {
            int r=u.r+dr[d],c=u.c+dc[d];
            if (Pass(r,c) && dist[r][c]==-1) {
                dist[r][c]=dist[u.r][u.c]+1;
                parentR[r][c]=u.r; parentC[r][c]=u.c;
                queue[rear++]={r,c,0};
            }
        }
    }
    int r=rows-1,c=cols-1;
    if (dist[r][c]<0) return -1;
    nextR=sr; nextC=sc;
    while (r!=sr || c!=sc) {
        nextR=r; nextC=c;
        int pr=parentR[r][c],pc=parentC[r][c]; r=pr;c=pc;
    }
    return dist[rows-1][cols-1];
}

void PrintMaze(int pr = -1, int pc = -1) {
    for (int r = 0; r < rows; r++) {
        for (int c = 0; c < cols; c++) {
            char ch = maze[r][c] ? '#' : '.';
            if (r == 0 && c == 0) ch = 'S';
            if (r == rows - 1 && c == cols - 1) ch = 'E';
            if (r == pr && c == pc) ch = '@';
            cout << ch;
        }
        cout << '\n';
    }
}

bool FindPath() {
    if (!Pass(0, 0) || !Pass(rows - 1, cols - 1)) return false;
    bool visited[MAXN][MAXN] = {};
    LinkStack top = NULL;
    Push(top, {0, 0, 0});
    visited[0][0] = true;
    bool found = false;
    while (top != NULL) {
        Step& x = top->data;
        if (x.r == rows - 1 && x.c == cols - 1) {
            found = true;
            break;
        }
        if (x.dir == 4) {
            Pop(top); // 四个方向都走不通，退回上一位置。
            continue;
        }
        int d = x.dir++;
        int nr = x.r + dr[d], nc = x.c + dc[d];
        if (Pass(nr, nc) && !visited[nr][nc]) {
            visited[nr][nc] = true;
            Push(top, {nr, nc, 0});
        }
    }
    if (found) {
        Step path[MAXN * MAXN];
        int n = 0;
        for (Node* p = top; p != NULL; p = p->next)
            path[n++] = p->data;
        cout << "Path steps=" << n - 1 << '\n';
        for (int j = n - 1; j >= 0; j--) {
            // 方向 1/2/3/4 为东/南/西/北，终点记为 0。
            int d = j == 0 ? 0 : path[j].dir;
            cout << '(' << path[j].r + 1 << ','
                 << path[j].c + 1 << ',' << d << ") ";
        }
        cout << '\n';
    }
    while (top != NULL) Pop(top);
    return found;
}

void Play() {
    int nr,nc;
    int best=Shortest(0,0,nr,nc);
    if (best<0) { cout << "No path: cannot start game\n"; return; }
    int r=0,c=0,steps=0,bumps=0,hints=0;
    auto begin=chrono::steady_clock::now();
    cout << "w/a/s/d: move, h: hint, r: restart, q: quit; Enter after key\n";
    cout << "Shortest steps=" << best << '\n';
    PrintMaze(r,c);
    while (r!=rows-1 || c!=cols-1) {
        char key;
        if (!(cin>>key) || key=='q') { cout << "Game quit\n"; return; }
        if (key=='r') {
            r=c=steps=bumps=hints=0; begin=chrono::steady_clock::now();
            cout << "Restarted\n"; PrintMaze(r,c); continue;
        }
        if (key=='h') {
            int distance=Shortest(r,c,nr,nc); hints++;
            cout << "Hint next=(" << nr+1 << ',' << nc+1
                 << ") remaining=" << distance << '\n'; continue;
        }
        int d=-1;
        if (key=='d') d=0;
        if (key=='s') d=1;
        if (key=='a') d=2;
        if (key=='w') d=3;
        if (d==-1) { cout << "Unknown command\n"; continue; }
        nr=r+dr[d]; nc=c+dc[d];
        if (Pass(nr,nc)) { r=nr;c=nc;steps++; }
        else { bumps++;cout << "Blocked\n"; }
        PrintMaze(r,c);
    }
    long long seconds=chrono::duration_cast<chrono::seconds>(
        chrono::steady_clock::now()-begin).count();
    int score=100-2*(steps-best)-5*hints-2*bumps;
    if (score<0) score=0;
    cout << "You win! steps=" << steps << " shortest=" << best
         << " hints=" << hints << " bumps=" << bumps
         << " score=" << score << " seconds=" << seconds << '\n';
}

int main() {
    cout << "Input rows and columns (2..20):\n";
    if (!(cin >> rows >> cols) || rows < 2 || rows > 20
        || cols < 2 || cols > 20) return 1;
    int mode;
    cout << "1.Generate 2.Input matrix\n";
    if (!(cin >> mode)) return 1;
    if (mode == 1) {
        unsigned int seed;
        cout << "Input random seed:\n";
        if (!(cin >> seed)) return 1;
        Generate(seed);
    } else if (mode == 2) {
        cout << "Input matrix: 0=road 1=wall\n";
        for (int r = 0; r < rows; r++)
            for (int c = 0; c < cols; c++)
                if (!(cin >> maze[r][c]) || maze[r][c] < 0
                    || maze[r][c] > 1) return 1;
    } else return 1;
    PrintMaze();
    int choice;
    cout << "1.Play 2.Auto path 0.Exit\n";
    while (cin >> choice && choice != 0) {
        if (choice == 1) Play();
        else if (choice == 2) { if (!FindPath()) cout << "No path\n"; }
        else cout << "Invalid choice\n";
        cout << "1.Play 2.Auto path 0.Exit\n";
    }
    return 0;
}
