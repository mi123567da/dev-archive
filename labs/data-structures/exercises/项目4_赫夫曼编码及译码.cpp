#include <iostream>
#include <string>
#include <algorithm>
#include <limits>
using namespace std;
const int MAXN = 256;

struct HTNode {
    int weight;
    int parent, left, right;
    unsigned char ch;
};
HTNode ht[2 * MAXN];
string code[MAXN];
int leaves = 0, root = 0;

// 在没有父结点的结点中，选出权值最小的两个。
void Select(int end, int& a, int& b) {
    a = b = 0;
    for (int i = 1; i <= end; i++) {
        if (ht[i].parent != 0) continue;
        if (a == 0 || ht[i].weight < ht[a].weight) {
            b = a;
            a = i;
        } else if (b == 0 || ht[i].weight < ht[b].weight) {
            b = i;
        }
    }
}

bool Build(int freq[]) {
    leaves = 0;
    for (int c = 0; c < MAXN; c++) {
        code[c] = "";
        if (freq[c] > 0) {
            leaves++;
            ht[leaves] = {freq[c], 0, 0, 0, (unsigned char)c};
        }
    }
    if (leaves == 0) return false;
    root = 2 * leaves - 1;
    for (int i = leaves + 1; i <= root; i++) {
        int a, b;
        Select(i - 1, a, b);
        ht[i] = {ht[a].weight + ht[b].weight, 0, a, b, 0};
        ht[a].parent = ht[b].parent = i;
    }
    for (int i = 1; i <= leaves; i++) {
        string bits = "";
        int child = i, p = ht[i].parent;
        while (p != 0) {
            bits += ht[p].left == child ? '0' : '1';
            child = p;
            p = ht[p].parent;
        }
        reverse(bits.begin(), bits.end());
        if (bits.empty()) bits = "0"; // 单字符情况。
        code[ht[i].ch] = bits;
    }
    return true;
}

void Visit(int p) {
    if (p <= leaves) cout << (int)ht[p].ch << ' ';
    else cout << "* ";
}
void PreOrder(int p) {
    if (p == 0) return;
    Visit(p);
    PreOrder(ht[p].left);
    PreOrder(ht[p].right);
}
void InOrder(int p) {
    if (p == 0) return;
    InOrder(ht[p].left);
    Visit(p);
    InOrder(ht[p].right);
}
void PostOrder(int p) {
    if (p == 0) return;
    PostOrder(ht[p].left);
    PostOrder(ht[p].right);
    Visit(p);
}

bool Encode(string text, string& bits) {
    bits = "";
    for (unsigned int i = 0; i < text.size(); i++) {
        unsigned char c = (unsigned char)text[i];
        if (code[c].empty()) return false;
        bits += code[c];
    }
    return true;
}
bool Decode(string bits, string& text) {
    text = "";
    int p = root;
    for (unsigned int i = 0; i < bits.size(); i++) {
        if (bits[i] != '0' && bits[i] != '1') return false;
        if (leaves == 1) {
            if (bits[i] != '0') return false;
            text += ht[1].ch;
            continue;
        }
        p = bits[i] == '0' ? ht[p].left : ht[p].right;
        if (p <= leaves) {
            text += ht[p].ch;
            p = root;
        }
    }
    return p == root; // 结束时停在内部结点，说明编码不完整。
}

// 一般树使用孩子表；二叉树使用左孩子、右兄弟表示。
struct GeneralTree {
    int n, count[MAXN+1], child[MAXN+1][MAXN];
};
struct BinaryTree {
    int left[MAXN+1], right[MAXN+1];
};
void ToBinary(const GeneralTree& g, BinaryTree& b) {
    for (int i=0;i<=g.n;i++) b.left[i]=b.right[i]=0;
    for (int u=1;u<=g.n;u++) {
        if (g.count[u]>0) b.left[u]=g.child[u][0];
        for (int j=1;j<g.count[u];j++)
            b.right[g.child[u][j-1]]=g.child[u][j];
    }
}
void FromBinary(const BinaryTree& b, int u, GeneralTree& g) {
    g.count[u]=0;
    for (int v=b.left[u];v!=0;v=b.right[v]) {
        g.child[u][g.count[u]++]=v;
        FromBinary(b,v,g);
    }
}
void ConversionDemo() {
    static GeneralTree g, restored;
    BinaryTree b;
    cout << "Tree node count (1..256), then parent of nodes 2..n; root=1\n";
    if (!(cin>>g.n) || g.n<1 || g.n>MAXN) {cout<<"Invalid tree\n";return;}
    for (int i=1;i<=g.n;i++) g.count[i]=0;
    for (int v=2;v<=g.n;v++) {
        int parent;
        if (!(cin>>parent) || parent<1 || parent>=v) {cout<<"Invalid parent\n";return;}
        g.child[parent][g.count[parent]++]=v;
    }
    ToBinary(g,b); restored.n=g.n; FromBinary(b,1,restored);
    bool same=true;
    for (int u=1;u<=g.n;u++) {
        cout << "Node="<<u<<" Left="<<b.left[u]<<" Right="<<b.right[u]<<" Children=";
        if (g.count[u]!=restored.count[u]) same=false;
        for (int j=0;j<restored.count[u];j++) {
            cout << restored.child[u][j] << ' ';
            if (g.child[u][j]!=restored.child[u][j]) same=false;
        }
        cout << '\n';
    }
    cout << "Tree roundtrip=" << (same?"OK":"FAIL") << '\n';
}

int main() {
    int freq[MAXN] = {};
    int mode;
    cout << "1.Count text 2.Input byte frequencies 3.Tree conversion\n";
    if (!(cin >> mode)) return 1;
    if (mode == 3) { ConversionDemo(); return 0; }
    if (mode == 1) {
        cin.ignore(numeric_limits<streamsize>::max(), '\n');
        string sample;
        cout << "Input sample text (1..1000 bytes):\n";
        getline(cin, sample);
        if (sample.empty() || sample.size() > 1000) return 1;
        for (unsigned int i = 0; i < sample.size(); i++)
            freq[(unsigned char)sample[i]]++;
    } else if (mode == 2) {
        int n;
        cout << "Input number of symbols, then byte(0..255) weight:\n";
        if (!(cin >> n) || n < 1 || n > MAXN) return 1;
        for (int i = 0; i < n; i++) {
            int c, w;
            if (!(cin >> c >> w) || c < 0 || c > 255
                || w < 1 || w > 100000 || freq[c] != 0) return 1;
            freq[c] = w;
        }
    } else return 1;
    if (!Build(freq)) return 1;
    int wpl = 0;
    for (int i = 1; i <= leaves; i++) {
        unsigned char c = ht[i].ch;
        cout << "Byte=" << (int)c << " Weight=" << ht[i].weight
             << " Code=" << code[c] << '\n';
        // 单叶树的路径长度为 0，但通信编码仍约定为 0。
        if (leaves > 1) wpl += ht[i].weight * (int)code[c].size();
    }
    cout << "WPL=" << wpl << '\n';
    cout << "Pre: "; PreOrder(root); cout << '\n';
    cout << "In: "; InOrder(root); cout << '\n';
    cout << "Post: "; PostOrder(root); cout << '\n';
    if (mode == 2) cin.ignore(numeric_limits<streamsize>::max(), '\n');
    int choice;
    string text, bits;
    while (true) {
        cout << "1.Encode 2.Decode 0.Exit\n";
        if (!(cin >> choice) || choice == 0) break;
        cin.ignore(numeric_limits<streamsize>::max(), '\n');
        if (choice == 1) {
            getline(cin, text);
            if (Encode(text, bits)) cout << "Bits=" << bits << '\n';
            else cout << "Unknown character\n";
        } else if (choice == 2) {
            getline(cin, bits);
            if (Decode(bits, text)) cout << "Text=" << text << '\n';
            else cout << "Invalid code\n";
        } else cout << "Invalid choice\n";
    }
    return 0;
}
