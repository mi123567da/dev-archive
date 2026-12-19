from pathlib import Path
import argparse
import hashlib
import json
import os
import shutil
import subprocess
import sys
import time

base = Path(__file__).resolve().parent
parser = argparse.ArgumentParser(description='莲灯古道四镜：离线复拍')
parser.add_argument('exe',nargs='?',type=Path,help='最终劈山.exe 的路径')
parser.add_argument('--check',action='store_true',help='仅校验依赖、脚本和镜表')
parser.add_argument('--dry',action='store_true',help='仅做四镜无画面预跑')
parser.add_argument('--other-build',action='store_true',help='允许复拍非原始哈希的游戏包')
args = parser.parse_args()
expected = '9ebece5473c8d6c21a448481287abe77be994fb6fd0cd0d325261a929e107703'

def sha(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream,'sha256').hexdigest()

def require(condition,message):
    if not condition:
        raise SystemExit(message)

def execute(argv,**options):
    return subprocess.run(argv,cwd=base,check=True,creationflags=subprocess.CREATE_NO_WINDOW,**options)

files = json.loads((base/'sha256.json').read_text('utf8'))
for name,value in files.items():
    require(sha(base/name)==value,'文件损坏或版本不匹配：'+name)
portable = (base/'bin').is_dir()
if portable:
    os.environ['PATH'] = os.pathsep.join([str(base/'bin'),str(base/'runtime'),str(Path(os.environ['SystemRoot'])/'System32'),os.environ['SystemRoot']])
engine = base/'bin/godot.exe' if portable else Path(os.getenv('GODOT_EXE','godot.exe'))
require(engine.is_file(),'请提供 GODOT_EXE 指向 Godot 4.7.2。')
require(sys.version_info>=(3,11),'需要 Python 3.11 或更高版本。')
for setting in ('APPDATA','LOCALAPPDATA','HOME','USERPROFILE','TEMP','TMP','XDG_CONFIG_HOME','XDG_DATA_HOME','XDG_CACHE_HOME'):
    folder = base/'local'/setting
    folder.mkdir(parents=True,exist_ok=True)
    os.environ[setting] = str(folder)
tools = [('ffmpeg',['-version']),('ffprobe',['-version'])]
for program,flags in tools:
    binary = shutil.which(program)
    require(binary is not None,'缺少 '+program)
    if portable:
        require(Path(binary).resolve().parent==base/'bin','外部依赖：'+binary)
    result=execute([binary,*flags],stdout=subprocess.PIPE,stderr=subprocess.STDOUT)
    print(result.stdout.decode('utf8','replace').splitlines()[0],flush=True)
for source in ('shoot.py','finish.py'):
    compile((base/source).read_text('utf8'),source,'exec')
require(list(json.loads((base/'shots.json').read_text('utf8')))==['fern','falls','fire','bridge'],'镜表顺序不一致。')
print('文件校验通过：',len(files),'；Python',sys.version.split()[0],';',str(engine),flush=True)
if args.check:
    sys.exit(0)
require(args.exe is not None,'请将劈山.exe 拖到 reshoot.cmd 上，或在命令后传入路径。')
game=args.exe.resolve(strict=True)
require(game.is_file() and game.suffix.lower()=='.exe','请选择游戏 EXE。')
actual=sha(game)
require(actual==expected or args.other_build,'非指定终包：'+actual+'。如确需另拍其他版本，请手动指定 --other-build。')
require(shutil.disk_usage(base).free >= (256*1024**2 if args.dry else 6*1024**3),'空间不足，请在有 6 GB 可用空间的磁盘复拍。')
name='take-'+time.strftime('%Y%m%d-%H%M%S')
common=[sys.executable,'-I','-B','-X','utf8',str(base/'shoot.py'),'--exe',str(game),'--godot',str(engine)]
execute([*common,'--out',name+'-dry','--mode','dry'])
if not args.dry:
    execute([*common,'--out',name,'--mode','movie','--reference',name+'-dry'])
    print('复拍完成：',base/name/'莲灯古道-四镜实拍.mp4')
