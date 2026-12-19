#include <stdio.h>

int main()
{
    printf("输入一个9以内的数，我将给你打出它的位数的乘法表格\n");
    int n;
    scanf("%d", &n);
    printf("%d位的乘法口诀表如下所示\n", n);
    int i, j;
    i = 1;
    while (i <= n)
    {
        j = 1;
        while (j <= i)
        {
            printf("%d*%d=%d", j, i, i * j);
            if (i * j < 10)
            {
                printf("   ");
            }
            else
            {
                printf("  ");
            }

            j++;
        }
        printf("\n");
        i++;
    }
    return 0;
}