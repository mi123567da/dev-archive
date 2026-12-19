"""User-operated temporary family preview, always closed by default."""
import os, re, sys, queue, subprocess, threading, time, shutil
from pathlib import Path
from tkinter import Tk, Label, Button, Entry, messagebox, PhotoImage
import qrcode, httpx
from io import BytesIO
root=Path(__file__).resolve().parent
os.chdir(root)
public=root/'private/public-host'
pidfile=root/'private/share-pid'
def start():
    win=Tk()
    win.withdraw()
    if '--confirmed' not in sys.argv and not messagebox.askyesno('小栖 · 外网验收','是否允许临时开放家人登录与聊天？\n\n登录和对话将由 Cloudflare 转发。任何拿到链接的人均可申请，只有你批准的账号可以聊天。站长入口仍仅限本机。\n\n最多开放 60 分钟，关闭此窗口可提前结束。请勿发送敏感信息。',default='no'):return
    exe=shutil.which('cloudflared.exe')
    if not exe or public.exists() and public.stat().st_mtime>time.time()-3600:
        messagebox.showerror('未启动','请检查 cloudflared，或先关闭之前的临时入口。');return
    check=subprocess.run(['pwsh','-NoProfile','-File','start.ps1','-Headless'],creationflags=subprocess.CREATE_NO_WINDOW)
    if check.returncode:messagebox.showerror('未启动','请检查站点服务。');return
    win.title('小栖 · 仅供异地验收')
    win.geometry('575x485')
    win.deiconify()
    title=Label(win,text='正在建立临时入口…',font=('Microsoft YaHei UI',14))
    title.pack(pady=18)
    entry=Entry(win,width=67,justify='center',state='readonly')
    entry.pack()
    img=Label(win)
    img.pack(pady=10)
    btn=Button(win,text='复制家人网址',state='disabled',command=lambda:(win.clipboard_clear(),win.clipboard_append(entry.get())))
    btn.pack()
    Label(win,text='不要分享站长入口。窗口关闭或到期后，外网访问将停止。').pack(pady=8)
    cmd=[exe,'tunnel','--no-autoupdate','--url','http://127.0.0.1:18747']
    status=root/'private/preview-status'
    status.write_text('',encoding='utf8')
    env=os.environ.copy()
    env.update(NO_PROXY="127.0.0.1,localhost",TUNNEL_TRANSPORT_PROTOCOL="http2")
    if '--system-proxy' in sys.argv:
        env.update(HTTPS_PROXY="http://127.0.0.1:7892",HTTP_PROXY="http://127.0.0.1:7892")
    proc=subprocess.Popen(cmd,env=env,stdin=subprocess.DEVNULL,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,creationflags=subprocess.CREATE_NO_WINDOW)
    pidfile.write_text(str(proc.pid))
    results=queue.Queue()
    deadline=int(time.time()+3600)
    def worker():
        for raw in proc.stdout:
            if not any(v in raw.lower() for v in (b'credentials',b'secret',b'token',b'cert.pem',b'settings:',b'password')):
                clean=re.sub(r'https?://[^ ]+|[A-Za-z0-9_-]{28,}', '[...]', raw.decode('utf8','replace'))
                with (root/'private/preview-status').open('a',encoding='utf8') as log:log.write(clean[:320]+'\n')
            m=re.search(rb'https://([a-z0-9-]+\.trycloudflare\.com)\b',raw)
            if not m:continue
            host=m.group(1).decode()
            if host=='api.trycloudflare.com':continue
            results.put(('host',host))
            for i in range(12):
                if proc.poll() is not None:return
                time.sleep(2)
                try:
                    check=httpx.get('https://'+host+'/logo.svg',timeout=5,proxy=env.get('HTTPS_PROXY'))
                    if check.status_code==200 and check.content==(root/'web/logo.svg').read_bytes():
                        results.put(('verified',host))
                        for event in proc.stdout:
                            if b"Registered tunnel connection" in event: (root/"private/preview-status").write_text("connected")
                        return
                except httpx.HTTPError:pass
            results.put(('error','未能通过外网回测，入口已停止。'))
            return
    opened=time.time()
    def poll():
        if proc.poll() is not None or time.time()>=deadline or not entry.get() and time.time()-opened>120:
            if not entry.get() and '--confirmed' not in sys.argv:
                msg='Cloudflare 暂时限流，请稍后重试。' if 'status 429' in status.read_text(encoding='utf8') else '连接不可用，请检查网络。'
                messagebox.showerror('启动失败',msg)
            win.destroy();return
        while not results.empty():
            kind,value=results.get_nowait()
            if kind=='error':
                if '--confirmed' not in sys.argv:messagebox.showerror('未通过验收',value)
                win.destroy();return
            if kind=='host':
                public.write_text(f'{value} {deadline}')
                title.config(text='正在核对外网连接…')
            elif kind=='verified':
                link='https://'+value+'/'
                entry.config(state='normal');entry.insert(0,link);entry.config(state='readonly')
                buf=BytesIO()
                qrcode.make(link,box_size=5,border=3).save(buf,format='PNG')
                img.image=PhotoImage(data=buf.getvalue())
                img.config(image=img.image)
                btn.config(state='normal')
        if entry.get():title.config(text='家人扫码登录 · '+time.strftime('%H:%M',time.localtime(deadline))+' 到期')
        win.after(500,poll)
    try:
        threading.Thread(target=worker,daemon=True).start()
        Button(win,text='关闭外网入口',command=win.destroy).pack()
        win.after(200,poll)
        win.mainloop()
    finally:
        public.unlink(missing_ok=True)
        if proc.poll() is None:proc.terminate()
        pidfile.unlink(missing_ok=True)
if __name__=='__main__':start()
