#include <iostream>
#include <string>
using namespace std;
const int MAXS = 10000;

struct Stack {
    char data[MAXS];
    int top;
};

void InitStack(Stack& s) { s.top = -1; }
bool Push(Stack& s, char c) {
    if (s.top == MAXS - 1) return false;
    s.data[++s.top] = c;
    return true;
}
bool Pop(Stack& s, char& c) {
    if (s.top == -1) return false;
    c = s.data[s.top--];
    return true;
}

// 循环队列保留一个空位，区分队满和队空。
struct Queue {
    char data[301];
    int front, rear;
};
void InitQueue(Queue& q) { q.front = q.rear = 0; }
bool EnQueue(Queue& q, char c) {
    if ((q.rear + 1) % 301 == q.front) return false;
    q.data[q.rear] = c;
    q.rear = (q.rear + 1) % 301;
    return true;
}
bool DeQueue(Queue& q, char& c) {
    if (q.front == q.rear) return false;
    c = q.data[q.front];
    q.front = (q.front + 1) % 301;
    return true;
}

// B档解释器允许多组不嵌套的括号，每组不能为空。
bool Valid(string text) {
    if (text.empty() || text.size() > 300) return false;
    bool opened = false;
    int count = 0;
    string allowed = "ABCaestdhnxgzklm";
    for (unsigned int j = 0; j < text.size(); j++) {
        char c = text[j];
        if (c == '(') {
            if (opened) return false;
            opened = true;
            count = 0;
        } else if (c == ')') {
            if (!opened || count == 0) return false;
            opened = false;
        } else {
            if (allowed.find(c) == string::npos) return false;
            if (opened) count++;
        }
    }
    return !opened;
}

bool Translate(string text, string& result) {
    if (!Valid(text)) return false;
    Stack s;
    InitStack(s);
    // 逆序入栈，使原串第一个字符先出栈。
    for (int j = (int)text.size() - 1; j >= 0; j--)
        if (!Push(s, text[j])) return false;
    result = "";
    char c;
    while (Pop(s, c)) {
        string rule = "";
        if (c == 'A') rule = "sae";
        else if (c == 'B') rule = "tAdA";
        else if (c == 'C') rule = "klm";
        else if (c == '(') {
            Queue q;
            InitQueue(q);
            while (Pop(s, c) && c != ')')
                if (!EnQueue(q, c)) return false;
            char theta;
            if (!DeQueue(q, theta)) return false;
            string rest = "";
            while (DeQueue(q, c)) rest += c;
            rule += theta;
            for (int j = (int)rest.size() - 1; j >= 0; j--) {
                rule += rest[j];
                rule += theta;
            }
        } else {
            result += c;
            if (result.size() > MAXS) return false;
        }
        // 展开后的串仍然逆序入栈，继续解释大写字母。
        for (int j = (int)rule.size() - 1; j >= 0; j--)
            if (!Push(s, rule[j])) return false;
    }
    return true;
}

string Chinese(string text) {
    string result = "";
    for (unsigned int j = 0; j < text.size(); j++) {
        switch (text[j]) {
        case 't': result += "天"; break;
        case 'd': result += "地"; break;
        case 's': result += "上"; break;
        case 'a': result += "一只"; break;
        case 'e': result += "鹅"; break;
        case 'h': result += "恨"; break;
        case 'n': result += "蛋"; break;
        case 'x': result += "下"; break;
        case 'g': result += "赶"; break;
        case 'z': result += "追"; break;
        case 'k': result += "我"; break;
        case 'l': result += "爱"; break;
        case 'm': result += "学习"; break;
        }
    }
    return result;
}

int main() {
    string text, result;
    cout << "Rules: A=sae B=tAdA C=klm; input q to exit\n";
    while (cin >> text && text != "q") {
        if (!Translate(text, result)) {
            cout << "Invalid input or capacity exceeded\n";
            continue;
        }
        cout << "Result=" << result << '\n';
        cout << "Chinese=" << Chinese(result) << '\n';
    }
    return 0;
}
