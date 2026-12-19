/*输入格式：

输入在一行中给出3个正整数，顺序对应球A、B、C的重量。

输出格式：

在一行中输出唯一的那个不一样的球。

输入样例：
1 1 2*/
#include <stdio.h>

int main() {
	int a,b,c=0;
	scanf ("%d %d %d",&a,&b,&c);
	if(a=b){printf("c");
	}else if(a=c){printf("b");}
	else{printf("c");
	}
	
    system("pause");
    return 0;
}
