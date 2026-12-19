#include "complex.h"
#include <iostream>
#include <sstream>
#include <iomanip>
#include <cmath>
#include <stdexcept>
#include <cctype>
#include <cstdlib>
#include <cerrno>
using namespace std;

// 检查运算结果，避免把溢出产生的无穷大作为正确答案。
static Complex checked(Complex z) {
    if (!isfinite(z.real) || !isfinite(z.imag))
        throw runtime_error("numeric overflow");
    return z;
}
Complex createComplex(double r, double i) { return checked({r, i}); }
double realPart(Complex z) { return z.real; }
double imagPart(Complex z) { return z.imag; }
Complex addComplex(Complex a, Complex b) {
    return checked({a.real + b.real, a.imag + b.imag});
}
Complex subtractComplex(Complex a, Complex b) {
    return checked({a.real - b.real, a.imag - b.imag});
}
Complex multiplyComplex(Complex a, Complex b) {
    return checked({a.real*b.real-a.imag*b.imag,
                    a.real*b.imag+a.imag*b.real});
}
Complex divideComplex(Complex a, Complex b) {
    if (b.real == 0 && b.imag == 0)
        throw runtime_error("division by zero");
    // 按分母较大的分量缩放，避免直接计算 c*c+d*d。
    if (abs(b.real) >= abs(b.imag)) {
        double t=b.imag/b.real, den=1+t*t;
        return checked({(a.real/b.real+(a.imag/b.real)*t)/den,
                        (a.imag/b.real-(a.real/b.real)*t)/den});
    }
    double t=b.real/b.imag, den=1+t*t;
    return checked({((a.real/b.imag)*t+a.imag/b.imag)/den,
                    ((a.imag/b.imag)*t-a.real/b.imag)/den});
}
string formatComplex(Complex z) {
    double r=z.real==0?0:z.real, i=z.imag==0?0:z.imag;
    ostringstream out; out << setprecision(12);
    if (i==0) out << r;
    else {
        if (r!=0) out << r << (i>=0?"+":"");
        if (i==-1) out << "-";
        else if (i!=1) out << i;
        out << "i";
    }
    return out.str();
}
void printComplex(Complex z) { cout << formatComplex(z); }

// 递归下降：表达式、项、因子分别处理加减、乘除和括号。
class Parser {
    string s; size_t pos=0;
    void blank(){while(pos<s.size() &&
        isspace(static_cast<unsigned char>(s[pos]))) ++pos;}
    bool take(char c){blank(); if(pos<s.size()&&s[pos]==c){
        ++pos;return true;} return false;}
    Complex expr(){
        Complex v=term();
        for(;;){
            if(take('+')) v=addComplex(v,term());
            else if(take('-')) v=subtractComplex(v,term());
            else return v;
        }
    }
    Complex term(){
        Complex v=factor();
        for(;;){
            if(take('*')) v=multiplyComplex(v,factor());
            else if(take('/')) v=divideComplex(v,factor());
            else return v;
        }
    }
    Complex factor(){
        if(take('+')) return factor();
        if(take('-')) return subtractComplex(Complex{},factor());
        if(take('(')){
            Complex v=expr();
            if(!take(')')) throw runtime_error("missing )");
            return v;
        }
        if(take('i')) return {0,1};
        blank();
        if(pos>=s.size() ||
           (!isdigit(static_cast<unsigned char>(s[pos]))
             &&s[pos]!='.'))
            throw runtime_error("number expected");
        char* end=nullptr; errno=0;
        const char* begin=s.c_str()+pos;
        double v=strtod(begin,&end);
        if(end==begin || errno==ERANGE || !isfinite(v))
            throw runtime_error("invalid numeric range");
        pos+=static_cast<size_t>(end-begin);
        if(take('i')) return {0,v};
        return {v,0};
    }
public:
    explicit Parser(string text):s(move(text)){}
    Complex run(){
        if(s.size()>1024) throw runtime_error("expression too long");
        Complex v=expr(); blank();
        if(pos!=s.size()) throw runtime_error("unexpected character");
        if(!isfinite(v.real)||!isfinite(v.imag))
            throw runtime_error("numeric overflow");
        return v;
    }
};


Complex calculate(const string& expression) {
    return Parser(expression).run();
}
