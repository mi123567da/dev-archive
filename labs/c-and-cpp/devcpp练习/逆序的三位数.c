#include <stdio.h>

int main() {
	printf("输入一个正3位数，程序会输出按位逆序的数字。\n");
	int number=0;
	int n1,n2,n3=0;
	scanf("%d",&number); 

	n1=number%100%10;
	n2=number/10%10;
	n3=number/100;
	printf("按位逆序的数字为%d%d%d",n1,n2,n3);

    system("pause");
    return 0;
}
