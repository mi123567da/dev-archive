#include<stdio.h>
int main()
{
	int hour1, min1;
	int hour2, min2;
	printf("我会帮你计算两个时间的时间差\n请输入第一个时间，格式为“小时 分钟”\n");
	scanf("%d %d",&hour1,&min1);
	printf("请输入第二个时间，格式为“小时 分钟”\n");
	scanf("%d %d",&hour2,&min2);
	int t1=hour1*60+min1;
	int t2=hour2*60+min2;
	int t=t2-t1;
	if(t<0) {
	t=-t;
	}
	
	printf("时间差是%d小时间，%d分钟\n",t/60,t%60);
	
	system("pause");
	return 0;
}
