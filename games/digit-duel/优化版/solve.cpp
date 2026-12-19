#include <algorithm>
#include <array>
#include <cmath>
#include <iostream>
#include <sstream>
#include <map>
#include <vector>
using namespace std;
using Set=vector<int>;
constexpr int N=10000, exact=13;
unsigned char hit[N][N];
int digits[N][4], lowerCost[N+1];
double terms[N+1];
struct Plan { int cost=10000000, guess=-1, pass=-1; };
map<Set,Plan> plans;
map<Set,Set> choices;
// Digits absent at a position are interchangeable for all subsequent tests.
Set probes(const Set &c){
    Set opts={0};
    for(int i=0;i<4;i++){
        bool seen[10]={}; for(int x:c)seen[digits[x][i]]=true;
        Set next;
        for(int p:opts){bool absent=false;for(int d=0;d<10;d++){
            if(!seen[d]){if(absent)continue;absent=true;}
            next.push_back(10*p+d);
        }}
        opts.swap(next);
    }
    return opts;
}
array<Set,4> split(const Set &c,int g){
    array<Set,4> children;
    for(int x:c)if(x!=g)children[hit[g][x]].push_back(x);
    return children;
}
int passId,used[4][10];
map<Set,int> old;
double freshWeight,balance;
int solve(const Set &c){
    const int n=c.size();if(n<2)return n;
    auto &best=plans[c];
    if(best.pass==passId || (n<=exact && best.guess>=0))return best.cost;
    best.pass=passId;
    auto tryGuess=[&](int g){
        if(n>exact)choices[c].push_back(g);
        auto groups=split(c,g);int bound=n;
        for(auto &a:groups){if(a.size()==c.size())return;bound+=lowerCost[a.size()];}
        if(n<=exact && bound>=best.cost)return;
        for(int i=0;i<4;i++)used[i][digits[g][i]]++;
        for(auto &a:groups){
            bound+=solve(a)-lowerCost[a.size()];
            if(n<=exact && bound>=best.cost)break;
        }
        for(int i=0;i<4;i++)used[i][digits[g][i]]--;
        if(bound<best.cost)best={bound,g,passId};
    };
    if(n==N)tryGuess(123);
    else if(n<=exact){
        for(int g:c){tryGuess(g);if(best.cost==lowerCost[n])break;}
        if(best.cost>lowerCost[n])for(int g:probes(c)){
            int b[5]={};for(int x:c)++b[hit[g][x]];
            if(b[4])continue;
            int lb=n;for(int i=0;i<4;i++)lb+=lowerCost[b[i]];
            if(lb<best.cost)tryGuess(g);
            if(best.cost==lowerCost[n])break;
        }
    }else{
        if(passId==1){tryGuess(old.at(c));return best.cost;}
        double score=1e100;int choice=-1;
        for(int g:probes(c)){
            int b[5]={};for(int x:c)++b[hit[g][x]];
            double s=0;for(int i=0;i<4;i++)s+=terms[b[i]];
            for(int i=0;i<4;i++){
                if(!used[i][digits[g][i]])s-=freshWeight*n;
                s+=balance*b[i]*b[i]/n;
            }
            if(*max_element(b,b+4)==n)continue;
            if(s<score-1e-9){score=s;choice=g;}
        }
        tryGuess(choice);
    }
    return best.cost;
}
// Recombine lower-cost subtrees encountered by any pass.
void emit(const Set &c,string key){
    if(c.empty())return;
    int g=c.size()==1?c.front():plans.at(c).guess;
    cout<<key<<' '<<g<<'\n';
    auto groups=split(c,g);for(int i=0;i<4;i++)emit(groups[i],key+char('0'+i));
}
int main(){
    Set all;
    for(int x=0;x<N;x++){
        all.push_back(x);int y=x;for(int i=3;i>=0;i--){digits[x][i]=y%10;y/=10;}
    }
    for(int g:all)for(int x:all)for(int i=0;i<4;i++)hit[g][x]+=digits[g][i]==digits[x][i];
    // At most one immediate win and four non-winning children per guess.
    int layer=1,capacity=1;for(int i=1;i<=N;i++){
        if(i>capacity){capacity=capacity*4+1;layer++;}
        lowerCost[i]=lowerCost[i-1]+layer;
    }
    istream &input=cin;string line;getline(input,line);
    map<string,Set> subsets;map<string,int> guesses;
    for(int x:all){
        getline(input,line);istringstream row(line.substr(line.rfind(',')+1));
        string key;int g;
        while(row>>g){subsets[key].push_back(x);guesses[key]=g;key+=char('0'+hit[g][x]);}
    }
    for(auto &p:subsets)if(p.second.size()>exact)old[p.second]=guesses.at(p.first);
    for(auto params:vector<array<double,3>>{{0,0,0},{1.5,0,0},{4,0,0},{20,0,0},{2,.02,0},{2,.06,0},{2,.12,0},{2,.2,0},{2,.4,0},{2,.08,0},{2,.09,0},{2,.10,0},{2,.11,0},{2,.13,0},{2,.14,0},{2,.15,0},{2,.16,0},{0,.12,0},{12,.12,0},{40,.12,0},{2,.09,-.6},{2,.16,.8},{2,.19,2}}){
        freshWeight=params[1];balance=params[2];
        ++passId;for(int i=1;i<=N;i++)terms[i]=i*log2(i)+params[0]*i;
        cerr<<"pass "<<passId<<" cost "<<solve(all)<<'\n';
    }
    // Re-evaluate explored actions bottom up with final child costs.
    vector<const Set*> states;for(auto &p:choices)states.push_back(&p.first);
    sort(states.begin(),states.end(),[](auto a,auto b){return a->size()<b->size();});
    for(auto ptr:states){
        auto &best=plans.at(*ptr);
        for(int g:choices.at(*ptr)){
            int cost=ptr->size();
            for(auto &a:split(*ptr,g))cost+=a.size()<2?int(a.size()):plans.at(a).cost;
            if(cost<best.cost)best={cost,g,passId};
        }
    }
    emit(all,"r");
}
