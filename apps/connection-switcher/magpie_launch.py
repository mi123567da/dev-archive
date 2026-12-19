"""Interactive Magpie shortcut. Reuse the AI route without changing Windows proxy settings."""
import ctypes
import sys

import switcher as net


def open_window():
    # Honor a later rollback of NetSwitch. Never re-enable it after removal.
    if net.read_reg(net.RUN, 'NetSwitch') != net.BOOT:
        return net.spawn(net.MAGPIE)
    if not net.ready():
        net.start_router()
    if not net.ready() or not net.owns_listener(net.CORE, net.AI_PORT):
        raise net.Problem("AI 专口未就绪，或由其他程序占用。请在网络切换台点「修复入口」。")
    route = net.request('/proxies/Work')['now']
    if route not in net.LABELS or route == 'DIRECT':
        raise net.Problem("请在网络切换台选择一条可用的 AI 线路。")
    net.ensure_upstream(route)
    if net.listening(3425) and not net.owns_listener(net.MAGPIE, 3425):
        raise net.Problem("Magpie 的 3425 端口正由其他程序使用。请先检查端口归属。")
    # Keep the normal foreground launch. Only the child inherits these variables.
    return net.spawn(net.MAGPIE, [], net.work_env())


def main():
    mutex = net.win32event.CreateMutex(None, False, 'Local\\NetSwitch-User-1215')
    try:
        state = net.win32event.WaitForSingleObject(mutex, 15000)
        if state not in (0, 128):
            raise net.Problem("网络切换台还在切换线路，请稍后再打开 Magpie。")
        try:
            open_window()
        finally:
            net.win32event.ReleaseMutex(mutex)
    except Exception as exc:
        msg = str(exc) if isinstance(exc, net.Problem) else "未能打开 Magpie。请检查网络切换台及程序路径。"
        ctypes.windll.user32.MessageBoxW(None, msg, "Magpie", 0x30)
        return 1
    finally:
        net.win32api.CloseHandle(mutex)
    return 0


if __name__ == '__main__':
    sys.exit(main())
