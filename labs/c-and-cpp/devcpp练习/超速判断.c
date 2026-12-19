#include <stdio.h>

int main() {
	printf("请输入车速，我会帮你判断是否超速:\n");
	int v=0;
	 scanf("%d",&v);
	 int S=0;
	if(v>60){
	printf("Speed: %d - speeding\n",v);
	}else{
	printf("Speed: %d - OK\n",v);}
	
	
	
	
    system("pause");
    return 0;
}
