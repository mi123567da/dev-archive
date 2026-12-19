#include <stdio.h>

int main() {
	
	printf("请输入一个长度（厘米），我会帮您把他转换为英制长度\n");
	int cm=0;
	scanf("%d",&cm);
	double total=cm/30.48;
	int foot=(int)total;
	double inch1=(total-foot)*12;
    int inch = (int)(inch1 + 0.5); 	
	printf("转换为英制单位为 %d英尺 %d英寸\n",foot,inch);
	
	
    system("pause");
    return 0;
}
