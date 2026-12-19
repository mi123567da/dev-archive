#include<stdio.h>
int main()
{
	int x;
	int n=0;
	printf("请输入一个十位以内的数，我会告诉你这个数有几位") ; 
	scanf("%d",&x);
	do{
		n++;
		x/=10;
	}while(x>0);
	printf("这个数有%d位\n",n);
	
	system("pause");
	return 0;
 } 
