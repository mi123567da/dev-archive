#include <stdio.h>
#include <string.h>

#define MOD 20091119

// 计算10的幂次方并对MOD取模
long long power10(int exp) {
    long long result = 1;
    for (int i = 0; i < exp; i++) {
        result = (result * 10) % MOD;
    }
    return result;
}

// 字符串表示的数字对MOD取模
long long str_mod(char *str, int len) {
    long long result = 0;
    for (int i = 0; i < len; i++) {
        result = (result * 10 + (str[i] - '0')) % MOD;
    }
    return result;
}

int main() {
    char n_str[105];
    scanf("%s", n_str);
    int len = strlen(n_str);
    
    long long total = 0;
    
    // 1. 计算所有位数小于n的回文数数量
    for (int k = 1; k < len; k++) {
        int exp = (k - 1) / 2;
        long long add = (9 * power10(exp)) % MOD;
        total = (total + add) % MOD;
    }
    
    // 2. 计算与n位数相同的回文数数量
    int half_len = (len + 1) / 2;
    
    // 提取n的前半部分
    char prefix[105];
    strncpy(prefix, n_str, half_len);
    prefix[half_len] = '\0';
    
    // 计算最小前半部分值（如3位数的最小前半部分是10）
    long long min_val = power10(half_len - 1);
    
    // 计算n的前半部分数值
    long long pre_n_val = str_mod(prefix, half_len);
    
    // 前半部分小于n前半部分的回文数数量
    long long count = (pre_n_val - min_val + MOD) % MOD;
    
    // 构造前半部分对应的回文数
    char palindrome[105];
    strncpy(palindrome, prefix, half_len);
    
    // 根据数字长度的奇偶性构造完整的回文数
    int rev_start = (len % 2 == 0) ? half_len : half_len - 1;
    int idx = half_len;
    for (int i = rev_start - 1; i >= 0; i--) {
        palindrome[idx++] = prefix[i];
    }
    palindrome[idx] = '\0';
    
    // 比较构造的回文数是否小于等于n
    int cmp = strcmp(palindrome, n_str);
    if (cmp <= 0) {
        count = (count + 1) % MOD;
    }
    
    total = (total + count) % MOD;
    
    printf("%lld\n", total);
    
    return 0;
}
