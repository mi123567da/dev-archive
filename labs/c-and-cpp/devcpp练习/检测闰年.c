#include<stdio.h>
int main(){
    int y;
    int a = 0;
    scanf("%d", &y);
    
    if(y % 100 == 0){
        if(y % 400 == 0){
            a = 1;
        }
    } else {
        if(y % 4 == 0){a = 1;
        }
    }
    
    printf("%d", a);
    return 0;
}
