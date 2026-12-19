#include <stdio.h>

int main() {
	int hour=0;
	int min=0;
	printf("请输入时间（格式：小时,分钟）：\n") ;
	scanf("%d,%d",&hour,&min);
	int time=hour*60+min;
	printf("请输入经过的时间（分钟）：");
	int t=0;
	scanf("%d",&t) ;
	int t2=time+t;
	if(t2>1440){t2=t2-1440;
	}
	int h1=t2/60;
	int m1=t2%60;
	printf("现在的时间是%d点%d分",h1,m1);
	
    system("pause");
    return 0;
}
