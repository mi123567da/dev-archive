from pathlib import Path
import argparse
from render import frame,SHOTS
p=argparse.ArgumentParser(description="将一镜按原拍摄频率导出 SVG 序列")
p.add_argument("shot",help="四位镜号，例如 1706")
p.add_argument("--output",help="新目录名",default="")
a=p.parse_args()
s=next((x for x in SHOTS if x["id"]==a.shot),None)
if not s:p.error("没有这个镜号。")
out=Path(a.output or (a.shot+"-SVG"))
out.mkdir(exist_ok=False,parents=True)
for i in range(s["dur"]*12):
 (out/(str(i).zfill(4)+".svg")).write_text(frame(s,(i+.5)/12),encoding="utf8")
print("写入",out,s["dur"]*12,"幅")
