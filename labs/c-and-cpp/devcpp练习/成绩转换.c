/*本题要求编写程序将一个百分制成绩转换为五分制成绩。转换规则：

大于等于90分为A；
小于90且大于等于80为B；
小于80且大于等于70为C；
小于70且大于等于60为D；
小于60为E。
输入格式：

输入在一行中给出1个整数的百分制成绩。

输出格式：

在一行中输出对应的五分制成绩。*/
#include <stdio.h>

int main() {
	printf("请输入你的成绩（百分制）：");
	int grade=0;
	scanf("%d",&grade);
	if(grade>=100){printf("呵呵，满分不是100吗？\n");}
	else if(grade>=90){printf("您的成绩转换为等级制为A\n");}
	else if(grade>=80){printf("您的成绩转换为等级制为B\n");}
	else if(grade>=70){printf("你的成绩转换为等级制为C\n");}
	else if(grade>=60){printf("你的成绩转换为等级制为D\n");}
	else {printf("E\n");}

    system("pause");
    return 0;
}

