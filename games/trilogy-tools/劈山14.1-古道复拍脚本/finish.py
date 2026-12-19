from pathlib import Path
import csv
import hashlib
import json
import math
import subprocess
import sys

base = Path(__file__).resolve().parent
root = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else base
assert root.is_relative_to(base)
movie = root/'莲灯古道-四镜实拍.mp4'
sheet = root/'四镜抽帧.png'
rate = 60

def read(path):
    return json.loads(path.read_text(encoding='utf8'))

def digest(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()

def rows(path):
    with path.open(encoding='utf8', newline='') as stream:
        return list(csv.DictReader(stream))

def ffmpeg(*args):
    subprocess.run(['ffmpeg','-nostdin','-v','error','-xerror','-y',*args],cwd=root,check=True)

def verify_take(room, capture):
    folder = root/room
    spec = read(folder/'shot.json')
    result = read(folder/'result.json')
    ticks = spec['ticks']
    assert capture['exit'] == 0 and result == capture['result'] and not result['fault']
    assert spec['room'] == room == result['room'] and result['ticks'] == ticks == capture['ticks']
    assert all(capture['replay_check'].values()) and capture['replay_check']['trace.csv']
    assert result['start_floor'] >= 0 and result['end_floor'] >= 0
    for filename, expected in capture['files'].items():
        assert digest(folder/filename) == expected, (room, filename)
    recording = folder/'frames.rgb'
    assert recording.stat().st_size == ticks*spec['width']*spec['height']*3
    keys = rows(folder/'keys.csv')
    assert keys[0]['key'] == 'Enter'
    held = set()
    for event in keys:
        key = event['key']
        if event['down'] == 'true':
            assert key not in held
            held.add(key)
        else:
            assert event['down'] == 'false'
            held.remove(key)
    assert not held
    path = rows(folder/'trace.csv')
    assert len(path) == ticks
    longest = 0
    doors = []
    for index, current in enumerate(path):
        assert int(current['frame']) == index+1
        assert current['action'] != 'rescue' and current['pose'] != 'hurt'
        if not index:
            continue
        previous = path[index-1]
        assert int(current['tick']) == int(previous['tick'])+1
        if current['room'] != previous['room']:
            assert current['action'] == 'door' and 0 < float(current['warp']) <= .20 and float(previous['warp']) > 0
            doors.append([index+1,previous['room'],current['room']])
            continue
        distance = math.dist([float(current[axis]) for axis in ('x','y')],[float(previous[axis]) for axis in ('x','y')])
        assert distance < 26, (room,index,distance)
        longest = max(longest,distance)
    assert doors == result['doors']
    return spec, {'keys':len(keys),'longest_step':round(longest,3),'doors':doors,'frames':ticks,'replay':True}

def compose(manifest):
    inputs,filters,selected,parts,details = [],[],[],[],{}
    total = 0
    for index,room in enumerate(manifest['order']):
        spec,audit = verify_take(room,manifest['captures'][room])
        inputs.extend(['-f','rawvideo','-pixel_format','rgb24','-video_size',f"{spec['width']}x{spec['height']}",'-framerate',str(rate),'-i',str(root/room/'frames.rgb')])
        crop = f"crop=1280:720:x='{spec['crop']}':y=128," if 'crop' in spec else ''
        filters.append(f'[{index}:v]{crop}setsar=1[shot{index}]')
        selected.extend([total+frame-1 for frame in spec['preview']])
        details[room] = dict(audit,first=total+1,last=total+spec['ticks'])
        view = '原像素近景' if crop else '完整视口'
        parts.append(f"|{total/rate:.3f}–{(total+spec['ticks'])/rate:.3f}|{total+1}–{total+spec['ticks']}|{spec['label']}|{view}|{audit['longest_step']}|")
        total += spec['ticks']
    assert len(parts) == 4 and 18*rate <= total <= 25*rate
    stream = encode(inputs,filters,total,selected,movie,sheet)
    verification = {'movie_sha256':digest(movie),'exe_sha256':manifest['exe_sha256'],'shots':details,'stream':stream,'full_decode':'pass','sheet_frames':[item+1 for item in selected]}
    (root/'verification.json').write_text(json.dumps(verification,indent=2,ensure_ascii=False),encoding='utf8')
    report = [
        '# 莲灯古道 · 四镜实拍','',
        f'{movie.name}　｜　1280×720　60 fps　H.264 / yuv420p　{total} 帧，{total/rate:.3f} 秒　单视频轨，无音频、无后加文字。',
        '','|秒|成片帧（从 1 起）|操作|取景|最大单步（同室，像素）|','|---|---|---|---|---:|',*parts,'',
        '使用 Godot 4.7.2 的 --main-pack 加载给定 EXE 内嵌项目，并非直接双击 EXE。每镜独立非激活桌面、临时用户目录与可继续的进度档；在标题按回车恢复，随后只向游戏投递 InputEventKey 按下和松开事件，不控制系统键鼠。每镜独立起点，不作连续通关宣称。',
        '青萝潭、鹊羽桥用游戏内 G 键隐藏引路，1920×1080 原画中裁出 1280×720；桥段平移取景。其余镜头保留 1280×720 原视口与游戏自带 HUD。镜间硬切，镜内不跳帧、不改速、不改角色或世界状态。鸣泉崖过门是游戏自己的转场。',
        '','## 复验','',
        '同一 EXE 的无画面预跑与实录逐镜核对：初档、镜头配置、按键、逐帧轨迹与事件结果的 SHA-256 全部一致。四镜起止均落地，逐帧物理步连续，无救援或受伤，无残留按键。ffprobe 核对帧数、时长、分辨率、编码和轨道，FFmpeg 已全片解码。四镜抽帧.png 每行对应一镜，取样帧见 verification.json。',
        '',f"EXE：{manifest['exe']}",'',f"EXE SHA-256：{manifest['exe_sha256']}",'',f"MP4 SHA-256：{verification['movie_sha256']}",'',
        '## 复拍','',
        '在脚本所在目录用 PowerShell 运行，输出目录名需未使用。需要 Python 3.11+、Godot 4.7.2，以及 PATH 中的 ffmpeg 和 ffprobe。按需追加 --godot 指定引擎。保留约 6 GB 临时空间。',
        '',"    $pack = '"+manifest['exe'].replace("'","''")+"'",
        '    python -I -B -X utf8 shoot.py --exe $pack --mode dry --out dry2',
        '    python -I -B -X utf8 shoot.py --exe $pack --mode movie --reference dry2 --out movie2',
        '','shots.json：每个操作块的数字表示保持的物理帧，R 为空格，- 表示松开全部。每镜 start.json 是初档，keys.csv 为按键边沿，trace.csv 为脚底轨迹，result.json 为事件和终点；run.json 为运行参数和逐项对照。']
    (root/'分段与复验.md').write_text('\n'.join(report)+'\n',encoding='utf8')
    print('VERIFIED',movie,stream,flush=True)

def encode(inputs,filters,total,selected,output,preview):
    count = len(filters)
    joined = ''.join(f'[shot{index}]' for index in range(count))
    filters.append(f'{joined}concat=n={count}:v=1:a=0,scale=out_color_matrix=bt709:out_range=tv:flags=lanczos,format=yuv420p[out]')
    ffmpeg(*inputs,'-filter_complex_threads','2','-filter_complex',';'.join(filters),'-map','[out]','-an','-sn','-dn','-map_metadata','-1','-c:v','libx264','-crf','15','-preset','medium','-threads','4','-fps_mode','passthrough','-video_track_timescale','60000','-colorspace','bt709','-color_primaries','bt709','-color_trc','bt709','-movflags','+faststart',str(output))
    stream_data = json.loads(subprocess.check_output(['ffprobe','-v','error','-count_frames','-show_entries','stream=index,codec_type,codec_name,width,height,nb_read_frames,duration,r_frame_rate,avg_frame_rate,pix_fmt,color_space','-of','json',str(output)]))
    stream, = stream_data['streams']
    assert stream['codec_type'] == 'video' and stream['codec_name'] == 'h264' and stream['pix_fmt'] == 'yuv420p'
    assert (stream['width'],stream['height']) == (1280,720)
    assert stream['r_frame_rate'] == stream['avg_frame_rate'] == '60/1' and int(stream['nb_read_frames']) == total
    assert abs(float(stream['duration'])-total/rate) < .001
    ffmpeg('-i',str(output),'-f','null','-')
    selection = '+'.join(f'eq(n,{frame})' for frame in selected)
    ffmpeg('-i',str(output),'-vf',f"select='{selection}',scale=400:225:flags=lanczos,tile=4x{count}",'-frames:v','1','-update','1',str(preview))
    assert preview.stat().st_size > 1024
    return stream

if __name__ == '__main__':
    manifest = read(root/'run.json')
    assert manifest['mode'] == 'movie' and not manifest['errors']
    assert manifest['exe_sha256_after'] == manifest['exe_sha256']
    compose(manifest)
