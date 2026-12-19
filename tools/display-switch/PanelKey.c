#define WIN32_LEAN_AND_MEAN
#include <windows.h>

// Only Win+Shift+F23 is consumed. No disk, allocation, CLR or display calls here.
static HANDLE triggered;
static LONG source;
static BOOL held;
static DWORD last;
static HHOOK hook;
static BOOL down(int key) { return (GetAsyncKeyState(key) & 0x8000) != 0; }
static LRESULT CALLBACK shortcut(int code, WPARAM msg, LPARAM param) {
    if(code == HC_ACTION) {
        const KBDLLHOOKSTRUCT *k = (const KBDLLHOOKSTRUCT *)param;
        if(k->vkCode == VK_F23) {
            if(held) {
                last=k->time;
                if(k->flags & LLKHF_UP) {
                    held=FALSE;
                    InterlockedExchange(&source, (k->flags & LLKHF_INJECTED) ? 2 : 1);
                    SetEvent(triggered);
                }
                return 1;
            }
            if(!(k->flags & LLKHF_UP) && (down(VK_LWIN)||down(VK_RWIN)) &&
                    down(VK_SHIFT) && !down(VK_CONTROL) && !down(VK_MENU)) {
                held=TRUE;
                last=k->time;
                return 1;
            }
        }
    }
    return CallNextHookEx(NULL,code,msg,param);
}
static BOOL arm(void) {
    HHOOK old=hook;
    HHOOK fresh=SetWindowsHookExW(WH_KEYBOARD_LL,shortcut,GetModuleHandleW(NULL),0);
    if(!fresh) return FALSE;
    hook=fresh;
    if(old) UnhookWindowsHookEx(old);
    return TRUE;
}
__declspec(dllexport) int WINAPI WaitShortcut(void) {
    if(WaitForSingleObject(triggered,INFINITE)!=WAIT_OBJECT_0) return 0;
    return InterlockedCompareExchange(&source,0,0);
}
__declspec(dllexport) int WINAPI SetupShortcut(void) {
    triggered=CreateEventW(NULL,FALSE,FALSE,NULL);
    return triggered!=NULL;
}
__declspec(dllexport) int WINAPI RunShortcut(void) {
    MSG m;
    SetThreadPriority(GetCurrentThread(),THREAD_PRIORITY_ABOVE_NORMAL);
    UINT_PTR timer=SetTimer(NULL,0,2500,NULL);
    if(!timer || !arm()) return 0;
    while(GetMessageW(&m,NULL,0,0)>0) {
        if(m.message==WM_TIMER && m.wParam==timer) {
            // Windows may silently drop a slow hook. Renew on the same thread.
            if(held && GetTickCount()-last>2000 && !down(VK_LWIN) && !down(VK_RWIN)) held=FALSE;
            arm();
        } else {
            TranslateMessage(&m);
            DispatchMessageW(&m);
        }
    }
    KillTimer(NULL,timer);
    UnhookWindowsHookEx(hook);
    return 1;
}
