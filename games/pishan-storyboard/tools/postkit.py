from resources import *
import soundfile as sf, numpy as np
from pathlib import Path
Q=WD/'精修';T=WD/'门槛'
def cw(name,options):
 text='''@echo off
setlocal
chcp 65001 >nul
pushd "%~dp0"
python -I -B -X utf8 "接片.py" '''+options+'''
set "result=%errorlevel%"
if not "%result%"=="0" echo 请先查看上面的提示。Python、FFmpeg 和 FFprobe 均需已安装。
if "%result%"=="0" echo 操作完成。
popd
if /i not "%~1"=="--no-pause" pause
exit /b %result%
'''
 (ROOT/(name+'.cmd')).write_text(text,encoding='utf8')
def stage_audio():
 chk=json.loads((SST/'核查/声源核对-精修.json').read_text(encoding='utf8'))
 assert chk['all_subtitles_identical']and chk['samples_per_channel']==44352000
 for k,h in chk['tracks'].items():
  q=Q/'分轨'/(k+'.wav')
  assert checksum(q)==h
  cp(q,Z/'分轨'/q.name)
  assert checksum(Z/'分轨'/q.name)==h
 total=0
 for s in STORY['chapters']:
  k=f"{s['ch']:02d}";n=k+'.wav'
  inp=(WD/'听辨/备选/wav' if s['ch']in [6,14] else WD/'人声/wav')/n
  if s['ch']in [6,14]:assert checksum(inp)==checksum(Q/'工程/选用干声'/n)
  data=sf.info(inp);assert data.channels==1 and data.samplerate==48000 and data.frames==s['dur']*48000
  total+=data.frames
  cp(inp,Z/'章首干声'/n)
 assert total==44352000
 for k in ['分轨实测.csv','回读重组.csv','对白推子.csv']:cp(Q/'验收'/k,Z/'记录'/k)
 for k in ['全片.wav','无对白.wav','全片.srt']:assert checksum(Q/k)==checksum(Z/k)
 for k in ['劈山·门里有灯.mid','随曲署名.txt','片尾短署名.txt']:cp(OUT/'声音'/k,Z/k)
 print('matched all audio',total)
def package_commands():
 cp(WD/'接片.py',ROOT/'接片.py')
 for s,t in [('01 检查新素材','--check'),('02 接入新镜头',''),('03 试接两道门','--flow'),('04 只试第十九章','--flow --chapter 19')]:
  cw(s,t)
 txt(Z/'从零秒对齐.txt','''《劈山》混音

全片.wav 已经含对白、配乐和效果。替换画面时，接片程序用的就是这份声音。
剪辑软件若从“无字幕版.mp4”导入画面，请先把视频自带的声音静音，再选用下列一组。

直接用全片.wav。48 kHz，24 位 PCM，双声道。924 秒，00:00.000 放下。
要配自己的声音，用无对白.wav。录音中的呼吸、风、灶火和门内两声咳嗽留在背景里。请另录台词。
要分别调音量，在“分轨”里同时拖入四个 32 位浮点 WAV，均为 48 kHz 双声道。全部从零秒开始，保持立体声与 0 dB 增益，关闭自动响度匹配。单独静音对白，就能听到没有对白和对白混响的背景。动作轨里有咳声，配乐轨按剧情留白。
这三组任选一组，避免重复叠放。分轨相加会有浮点舍入差异。对照 24 位母带，实测最大偏差不超过两个量化单位。

“章首干声”存放按各章零秒对齐的 19 份单声道合成对白。需要替换或调对白时，先在制作/story.json 中查该章 start，再把对应 WAV 放在这个起点。干声不含后续空间效果，不能原样代替整片对白分轨。第 06 章与第 14 章已包含最后两处字头调整。第 17 章没有对白，干声仍保留完整 64 秒。
原声时间在制作/台词.json 中。字幕会适当延长，方便阅读，字幕起止不等于每句声音的实际起止。
独立乐曲的 MIDI 记录音符，播放效果取决于自己的音色。完整的影片用配乐在分轨/配乐.wav。

合成对白、古琴单音和环境录音的来源详见声音署名.txt、录音来源.csv。对外使用请一并保留授权和署名。''')
 txt(VIS/'怎么重画.txt','''《劈山》绘制源稿

用当前文件夹作为命令行的工作位置。仅需逐帧 SVG 时，在已有 Python 3.10 或更新版本的环境里执行
python -B -X utf8 导出画格.py 1706

会新建 1706-SVG，连续导出 96 张可编辑的矢量画。默认不覆盖已有目录。另指定一个新目录的写法如下
python -B -X utf8 导出画格.py 0205 --output 第一次门影
每幅画按每秒 12 格的原始曝光中心取样。要交 24 帧视频，让每格停两帧。

要重绘 MP4，需要 Node.js、npm、FFmpeg 与 FFprobe。初次装依赖需联网，已有 npm 缓存也可以离线安装。依赖版本在 .runtime 下的 package-lock.json 中。
npm.cmd ci --prefix .runtime --ignore-scripts --no-fund --no-audit
python -B -X utf8 render.py 0205 1706 1903 --cpu -j 2

结果在 rushes 内，片名为镜号加动作名。需要接片时只复制 MP4 到上一级的“新镜头”，并改成四位镜号。重复运行会跳过已有成片，重算建议指定新目录，如 -o 第二版。省略镜号会画全片，耗时较长。程序读写当前工程与指定文件夹。
另一套 SVG 光栅化器可用 --resvg，抗锯齿效果略有不同。默认用 Skia，CPU 编码用 libx264。

剧本结构在 film.txt，board.py 按行生成此目录自己的 story.json。原始副本为 19 章、126 镜、924 秒。修改前保留备份。执行 python -B -X utf8 board.py 会更新本目录的绘制时间表。绘画逻辑根据 act 字段切换布景与表演。
ink.py 定义画幅与时钟，actors.py 定义人物，world.py、objects.py 定义景物和道具，doors.py 负责门的机位，其他段落从 scenes.py 进入。render.py 按镜绘制，skia.js 或 shoot.js 将每幅 SVG 转为像素。
上一级接片程序使用独立的“制作/story.json”、20 份字幕和整片混音。修改镜长或对白后需要另外重排相应的声音与字幕。只替换画面并保留原时长，可以直接沿用本套接片程序。''')
def short_files():
 assert (T/'verified.json').is_file()
 meta=json.loads((T/'verified.json').read_text(encoding='utf8'));assert meta['sha256']==checksum(T/'门槛.mp4') and meta['frames']==5760 and len(meta['compare'])==34 and len(meta['captions'])==25
 assert all(e[1]==0 and e[2]>.99 for e in meta['align'])and max(t[1]for t in meta['compare'])<5
 cp(T/'门槛.mp4',OUT/'门槛.mp4')
 cp(T/'门槛.srt',OUT/'声音/门槛.srt')
 cp(T/'门槛·剪辑表.tsv',OUT/'剧本与提示词/门槛·剪辑表.tsv')
 for k in ['门槛·剪辑表.tsv','门槛.srt','门槛.wav','title.png','text.ass','cue.json','meta.txt']:cp(T/k,ROOT/'四分钟短片'/k)
 txt(ROOT/'四分钟短片'/'短片说明.txt','''《门槛》独立短片，全长 04:00，画面从长片无字幕版选出 34 镜。
剪辑表按 24 帧时间线填写。出点不含当前画格。可按入点、使用秒数从无字幕版切下对应画面，依次首尾相接。
音频另有单独的连续混音。全片从 0 秒对齐，保留已经处理好的环境过渡与结尾的停顿。请静音原片自带声音。
门槛.srt 与 text.ass 二选一。片名图 title.png 放在 1920×1080 画面的左上角偏移 (154,270) 处。第 1.68 秒淡入，历时 1.02 秒。第 5.24 秒淡出，历时 1.05 秒。尾画从第 238.33 秒淡至黑色，历时 1.55 秒。章点参考 meta.txt。
接片.py 用于 15 分 24 秒长片，短片重剪时请用这里的表。''')
if __name__=='__main__':
 import sys
 if 'sources'in sys.argv:stage_audio();package_commands()
 if 'short'in sys.argv:short_files()

