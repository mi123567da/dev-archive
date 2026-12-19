#include<stdio.h>
//判断一个数字是否是质数
int isPrime (int num){
	if(num<=1) return 0;
	if(num==2) return 1;
	if(num%2==0)return 0;
	for(num=3;i*i<=num;i+=2){
		if(num%i==0){return 0;
		}
	}
	return 1;
}
