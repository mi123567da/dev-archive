/*水仙花数是指一个N位正整数（N>=3），
它的每个位上的数字的N次幂之和等于它本身。
例如：153 = 13 + 53+ 33。
本题要求编写程序,计算所有N位水仙花数。

输入格式：

输入在一行中给出一个正整数N（3<=N<=7）。

输出格式：

按递增顺序输出所有N位水仙花数，每个数字占一行。*/
#include <stdio.h>

int main() {
	int N =0; 
	printf("请输入N的值：");
	scanf("%d",&N); 
	
	int first=1;
	int min=1;
	 while(first<N){
	 	min=min*10;
	 	first++;
	 } 
	//printf("%d",min);//调试位数
	int t=min;
	int max=min*10;
	int p=0;//p是每一位的数字 
	int q=0;//q是去掉最小位的原数字 
	int i=0;
	int sum=0;
	for (t;t<max;t++){
		for(q=t;q>0;q=q){
		
		q=t;
		p=q%10;
		q=q/10;
		i=p;
		for(first=0;first<N;first++){
			i=i*p;
		}
		sum=sum+i;
	}
		if(sum=t){printf("%d",t);
		}
	}
	
	
	
	
    return 0;
}








