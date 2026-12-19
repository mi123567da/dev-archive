#include <stdio.h>

int main() {
	int a=0;
	int b=0;
	
	
	printf("请输入两个整数，我将给你展示他们之间的四则运算\n"); 
	scanf("%d",&a);
	scanf("%d",&b);
	int X,Y,Z,W;
	X=a+b;
	Y=a-b;
	Z=a*b;
	W=a/b;
	
	
	printf("他们之间的四则运算为\n"); 
	printf("%d+%d=%d\n",a,b,X);
	printf("%d-%d=%d\n",a,b,Y);
	printf("%d*%d=%d\n",a,b,Z);
	  if (b != 0) {
        int W = a / b;
        printf("%d / %d = %d(只保留整数)\n", a, b, W);
    } else {
        printf("%d / %d = 错误：除数不能为零！\n", a, b);
    }
    getchar(); 

    return 0;
}
