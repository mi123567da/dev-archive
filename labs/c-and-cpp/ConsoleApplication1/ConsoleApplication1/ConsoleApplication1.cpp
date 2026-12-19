#include "complex.h"
#include <iostream>
#include <limits>
#include <cmath>
#include <stdexcept>
#ifdef _WIN32
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#endif
using namespace std;

// 不合法输入由主循环统一处理，清除失败状态后允许重新选择。
Complex readComplex(const char* prompt) {
    cout << prompt << "（依次输入实部和虚部，如 3 4）：\n";
    double real, imag;
    if (!(cin >> real >> imag) || !isfinite(real) || !isfinite(imag))
        throw runtime_error("请输入两个有限的数字。");
    return createComplex(real, imag);
}

int main(int argc, char* argv[]) {
#ifdef _WIN32
    SetConsoleOutputCP(CP_UTF8);
    SetConsoleCP(CP_UTF8);
#endif
    if (argc > 1 && string(argv[1]) == "--gui")
        return desktopCalculator();
    for (;;) {
        cout << "\n========== 复数计算器 ==========\n"
             << "1. 两个复数的四则运算\n"
             << "2. 实数与复数的混合表达式\n"
             << "3. 查看复数的实部和虚部\n"
             << "4. 打开桌面计算器\n"
             << "0. 退出\n请选择：";
        int choice;
        if (!(cin >> choice)) {
            if (cin.eof()) break;
            cin.clear();
            cin.ignore(numeric_limits<streamsize>::max(), '\n');
            cout << "选项必须是数字。\n";
            continue;
        }
        if (choice == 0) break;
        try {
            if (choice == 1) {
                Complex a = readComplex("第一个复数");
                Complex b = readComplex("第二个复数");
                cout << "a = "; printComplex(a);
                cout << "\nb = "; printComplex(b);
                cout << "\na + b = "; printComplex(addComplex(a, b));
                cout << "\na - b = "; printComplex(subtractComplex(a, b));
                cout << "\na * b = "; printComplex(multiplyComplex(a, b));
                cout << "\na / b = ";
                if (b.real == 0 && b.imag == 0)
                    cout << "除数不能为零";
                else printComplex(divideComplex(a, b));
                cout << '\n';
            } else if (choice == 2) {
                cin.ignore(numeric_limits<streamsize>::max(), '\n');
                cout << "输入表达式，如 (1+2i)*(3-4i)+5：\n";
                string expression;
                if (!getline(cin, expression)) break;
                Complex z = calculate(expression);
                cout << "结果 = "; printComplex(z); cout << '\n';
            } else if (choice == 3) {
                Complex z = readComplex("复数");
                cout << "实部 = " << realPart(z)
                     << "，虚部 = " << imagPart(z) << '\n';
            } else if (choice == 4) {
                desktopCalculator();
            } else cout << "没有这个选项，请重新选择。\n";
        } catch (const exception& e) {
            cout << "错误：" << e.what() << '\n';
            if (cin.fail()) {
                cin.clear();
                cin.ignore(numeric_limits<streamsize>::max(), '\n');
            }
        }
    }
    return 0;
}
