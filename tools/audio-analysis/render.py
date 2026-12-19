import os
import sys
import runpy
import shutil, time
from pathlib import Path
from types import SimpleNamespace

import FreeSimpleGUI as sg
import sounddevice as sd
import soundfile as sf
import numpy as np

work = Path(__file__).resolve().parent
root = Path("./RVC/RVC-Realtime-New")
os.chdir(root)
sys.path.insert(0, str(root))

import json
name=sys.argv[1]
sys.argv=['realtime_gui.py']
os.environ['RVC_CUDA_GRAPH']='1'
source,rate=sf.read(next((root/'logs').glob('*233944_312656_原声.wav')),dtype='float32')
source=np.repeat(source[:,None],2,axis=1)
output=work
config=work/(name+'.json')
sd.OutputStream = lambda **kwargs: sys.exit('monitor disabled for test')
sd.Stream = lambda **kwargs: SimpleNamespace(active=True, start=lambda: None, abort=lambda: None,
                                            close=lambda: None, latency=(0.003, 0.003))
read = sg.Window.read
sequence = None


def render(gui, name):
    count = gui.block_frame
    audio = source
    samples = np.pad(audio, ((0, rate - len(audio) % count + count * 3), (0, 0)))
    result = []
    elapsed = []
    for offset in range(0, len(samples) - count + 1, count):
        buffer = np.empty((count, 2), dtype="float32")
        tick=time.perf_counter()
        gui.audio_callback(samples[offset:offset+count].copy(), buffer, count, None, None)
        result.append(buffer[:, 0].copy())
        elapsed.append((time.perf_counter()-tick)*1000)
    signal = np.concatenate(result)
    print("CALLBACK",name,len(elapsed),np.percentile(elapsed[5:],[50,95,99,100]),flush=True)
    assert np.isfinite(signal).all() and abs(signal).max() > 0.001
    np.savetxt(output / (name+".ms"), elapsed)
    sf.write(output / (name+".wav"), signal[:len(audio)+rate//2], rate, subtype="PCM_24")
    print("RENDER", name, gui.gui_config.pitch, gui.gui_config.postfx_preset, gui.postfx.last_status,
          np.max(abs(signal)), np.mean(signal**2)**0.5, flush=True)


def simulate(window, *args, **kwargs):
    global sequence
    frame = sys._getframe(1)
    gui = frame.f_locals["self"]
    frame.f_globals["realtime_config_path"] = config

    window.TKroot.withdraw()
    if gui.stream is not None:
        print('PARAMS',gui.gui_config.__dict__,gui.dynamic_curve_mode,gui.sing_mix_enabled,flush=True)
        render(gui,name)
        gui.stop_stream()
        return sg.WINDOW_CLOSED,{}
    event,values=read(window,timeout=10)
    assert not values["monitor"]
    return 'start_vc',values
sg.Window.read=simulate
p=root/'realtime_gui.py'
code=p.read_text(encoding='utf-8-sig').replace('realtime_config_path = os.path.join(now_dir, "configs", "config.json")','realtime_config_path = '+repr(str(config)))
exec(compile(code,str(p),'exec'),{'__name__':'__main__','__file__':str(p)})
