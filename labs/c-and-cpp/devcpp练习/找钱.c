#include <stdio.h>

int main()
{
	int  price=0;
	int bill=0;
	
	printf("请输入你给出的面值\n");
	scanf("%d",&bill);
	printf("请输入你购买东西的价格\n");
	scanf("%d",&price);
	int charge=bill-price;
	if(charge>0){
	
	printf("应该找您%d元\n",charge);
    }else{printf("您还需支付%d元\n",-charge);
	}
	system("pause");
	return 0;
}
