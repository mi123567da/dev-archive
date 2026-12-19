#include <stdio.h>

int main() {
    int n;
    printf("请输入一个3~7的数字，我将给你所有这个位的水仙花数（每个位上的数字的三次幂之和等于它本身）\n") ;
    scanf("%d", &n);
	printf("%d位的水仙花数是\n",n) ;
    int first = 1;
    int i = 1;
    while (i < n) {
        first *= 10;
        i++;
    }

    i = first;
    while (i < first * 10) {
        int t = i;
        int sum = 0;
        do {
            int d = t % 10;
            t /= 10;
            int p = 1;
            int j = 0;
            while (j < n) {
                p *= d;
                j++;
            }
            sum += p;
        } while (t > 0);
        if (sum == i) {
            printf("%d\n", i);
        }
        i++;
    }
    return 0;
}
