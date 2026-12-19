/*

水仙花数是指一个N位正整数（N>=3），它的每个位上的数字的N次幂之和等于它本身。
例如：153 = 13 + 53+ 33。本题要求编写程序,计算所有N位水仙花数。

输入格式：

输入在一行中给出一个正整数N（3<=N<=7）。

输出格式：

按递增顺序输出所有N位水仙花数，每个数字占一行。
*/#include <stdio.h>

int main() {
	printf("请输入一个正整数：");
	int n=0;
	int a=1;
	int b=1;
	int c=0;
	int d=0;
	int e=1;
	int f=1;
	int g=0;
	int sum=0;
	scanf("%d",&n);
	while(a<n){b*=10;
	a++;
	}
	c=b*10;
	while(b<c){
		
		d=b;
		while(d>0){
		
		
		e=d%10;
		d=d/10;
	a=1;
		while(a<n){f=e*f;
	a++;
	}
		sum=sum+f;
	}
	}
		
		if(sum==b){printf("%d\n",sum);
		}
		
		
		
		b++;
	}
	
	
	
	
    system("pause");
    return 0;
}








