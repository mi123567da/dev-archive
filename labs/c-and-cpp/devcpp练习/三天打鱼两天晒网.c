#include <stdio.h>

int main() {
	printf("请输入一个日期，我会帮你判断他是在打鱼还是晒网\n");
	int day=0;
	int day1=0;
	scanf("%d",&day);
	day1=day%5;
	if(day==4 || 0){printf("他在晒网\n");
	} else {printf("他在打渔\n"); 
	}
	
	
	
    system("pause");
    return 0;
}
