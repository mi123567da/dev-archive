/*张彤彧（浙江大学）
本题要求统计给定整数M和N区间内素数的个数并对它们求和
输入格式：
输入在一行中给出2个正整数M和N（1<=M<=N<=500）。
输出格式：
在一行中顺序输出M和N区间内素数的个数以及它们的和，
数字间以空格分隔。*/
#include <stdio.h>

int main() {
	int m,n;
	scanf("%d %d",&m,&n);
	int cnt=0;
	int sum=0;
	int q;
	//遍历mn之间的所有数字 
	for(q=m;q<=n;q++){
		int isPrime=1;//假设是质数
		
		//检查q是否是素数 
		int k;
		for(k=2;k<q;k++){
			if(q%k==0){
			isPrime=0;
			break; 
			}	
				
		}
		if(isPrime==1){
			cnt++;
			sum+=q;
		}
	}
	
	printf("%d,%d",cnt,sum);
	
	getchar ();
    return 0;
}








