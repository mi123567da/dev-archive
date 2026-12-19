/*本题要求编写程序，计算2个正整数的和、差、积、商并输出。题目保证输入和输出全部在整型范围内。
输入格式：

输入在一行中给出2个正整数A和B。

输出格式：

在4行中按照格式“A 运算符 B = 结果”顺序输出和、差、积、商。*/
#include <stdio.h>
int main()
{
    int a = 0; // 先声明变量
    int b = 0;

    scanf("%d", &a); // 再使用变量
    scanf("%d", &b);

    int x = a + b; // 在获取输入值后再进行计算
    int y = a - b;
    int z = a * b;
    int w = a / b;

    printf("%d + %d = %d\n", a, b, x); // 添加空格和换行符
    printf("%d - %d = %d\n", a, b, y);
    printf("%d * %d = %d\n", a, b, z);
    printf("%d / %d = %d\n", a, b, w);
    return 0;
}