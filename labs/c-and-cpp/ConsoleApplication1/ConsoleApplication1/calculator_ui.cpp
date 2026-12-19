#include "complex.h"
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <string>
#include <exception>
using namespace std;
#ifdef _WIN32
HWND editBox;
LRESULT CALLBACK windowProc(HWND w,UINT msg,WPARAM wp,LPARAM lp){
    if(msg==WM_CREATE){
        editBox=CreateWindowA("EDIT","(1+2i)*(3-4i)",
            WS_CHILD|WS_VISIBLE|WS_BORDER|ES_AUTOHSCROLL,
            15,15,350,35,w,(HMENU)100,nullptr,nullptr);
        SendMessageA(editBox,EM_SETLIMITTEXT,1024,0);
        const char* keys[]={"7","8","9","/","(",
            "4","5","6","*",")","1","2","3","-","i",
            "0",".","C","+","="};
        for(int k=0;k<20;++k)
            CreateWindowA("BUTTON",keys[k],WS_CHILD|WS_VISIBLE,
                15+(k%5)*70,65+(k/5)*45,65,38,w,
                (HMENU)(INT_PTR)(200+k),nullptr,nullptr);
        return 0;
    }
    if(msg==WM_COMMAND && LOWORD(wp)>=200 && LOWORD(wp)<220){
        int k=LOWORD(wp)-200; char buf[2048]{};
        GetWindowTextA(editBox,buf,sizeof(buf));
        string s=buf;
        const char* keys[]={"7","8","9","/","(",
            "4","5","6","*",")","1","2","3","-","i",
            "0",".","C","+","="};
        if(k==17) s.clear();
        else if(k==19){
            try{s=formatComplex(calculate(s));}
            catch(const exception& e){
                MessageBoxA(w,e.what(),"Input error",MB_OK);
                return 0;
            }
        } else s+=keys[k];
        SetWindowTextA(editBox,s.c_str()); return 0;
    }
    if(msg==WM_DESTROY){PostQuitMessage(0);return 0;}
    return DefWindowProcA(w,msg,wp,lp);
}
int desktopCalculator(){
    HINSTANCE h=GetModuleHandleA(nullptr);
    WNDCLASSA wc{}; wc.lpfnWndProc=windowProc;
    wc.hInstance=h; wc.lpszClassName="ComplexCalculator";
    wc.hCursor=LoadCursor(nullptr,IDC_ARROW);
    wc.hbrBackground=(HBRUSH)(COLOR_WINDOW+1);
    RegisterClassA(&wc);
    HWND w=CreateWindowA(wc.lpszClassName,"Complex Calculator",
        WS_OVERLAPPEDWINDOW,200,150,400,315,
        nullptr,nullptr,h,nullptr);
    if(!w) return 1;
    ShowWindow(w,SW_SHOW); MSG msg{};
    while(GetMessage(&msg,nullptr,0,0)>0){
        TranslateMessage(&msg);DispatchMessage(&msg);}
    return 0;
}
#endif
