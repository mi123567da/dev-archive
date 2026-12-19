#include <stdio.h>

int main()
{
	int a,b;
	printf("请输入两个自然数，我会告诉你哪个比较大\n");
	scanf("%d %d",&a,&b);
	
	int max=a;
	if(a<b)max=b;
	printf("大的那个是%d\n",max) ;
	
	system("pause");
	return 0;
}
