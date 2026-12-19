/*分数可以表示为“分子/分母”的形式。编写一个程序，
要求用户输入一个分数，然后将其约分为最简分式。
简分式是指分子和分母不具有可以约分的成分了。
如6/12可以被约分为1/2。当分子大于分母时，
不需要表达为整数又分数的形式，即11/8还是11/8；
而当分子分母相等时，仍然表达为1/1的分数形式。

输入格式：

输入在一行中给出一个分数，
分子和分母中间以斜杠“/”分隔，
如：12/34表示34分之12。
分子和分母都是正整数
（不包含0，如果不清楚正整数的定义的话）。

提示：在scanf的格式字符串中加入“/”，
让scanf来处理这个斜杠。
*/
#include <stdio.h>

int main() {
	int m,n;
	scanf("%d / %d",&m,&n);
	//printf("%d,%d",m,n); 
	int temp_m=m;
	int temp_n=n;
	 
	while(temp_n !=0){
		int temp=temp_n;
		temp_n=temp_m%temp_n;
		temp_m=temp;
	}
	int a=temp_m;
	
	m/=a;
	n/=a;
	printf("%d/%d",m,n);
	getchar();
    return 0;
}








