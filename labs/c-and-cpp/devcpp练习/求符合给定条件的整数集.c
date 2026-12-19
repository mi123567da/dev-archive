/*给定不超过6的正整数A，考虑从A开始的连续4个数字。
请输出所有由它们组成的无重复数字的3位数。
输入格式：

输入在一行中给出A。

输出格式：

输出满足条件的的3位数，要求从小到大，
每行6个整数。整数间以空格分隔，但行末不能有多余空格。*/
#include <stdio.h>

int main() {
	int A=0;
	int a,b,c;
	int count=0;
	printf("输入不超过6的正整数A，考虑从A开始的连续4个数字。\n我会输出所有由它们组成的无重复数字的3位数。\n");
	scanf("%d",&A);
	a=b=c=A;
	while(a<A+4){
		b=A;
		while(b<A+4){
			c=A; 
			while(c<A+4){
				  if(a != b && a != c && b != c) {
				  	printf("%d%d%d",a,b,c);
				    count++;
				        if(count%6==0){
				        printf("\n");}
				        else {printf(" ");}
				    }
			c++;}
		b++;}
	a++;}
	
	
    system("pause");
    return 0;
}

