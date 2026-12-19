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
trials=sys.argv[1].split(','); name=trials[0]
sys.argv=['realtime_gui.py']
os.environ['RVC_CUDA_GRAPH']='1'
source,rate=sf.read(next((root/'logs').glob('*231923_893710_原声.wav')),dtype='float32')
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
    before = []
    original_process=gui.dynamic_curve.process
    def capture(x):
        before.append(x.copy())
        return original_process(x)
    gui.dynamic_curve.process=capture
    for offset in range(0, len(samples) - count + 1, count):
        buffer = np.empty((count, 2), dtype="float32")
        tick=time.perf_counter()
        gui.audio_callback(samples[offset:offset+count].copy(), buffer, count, None, None)
        result.append(buffer[:, 0].copy())
        elapsed.append((time.perf_counter()-tick)*1000)
    signal = np.concatenate(result)
    assert len(before)==len(result)
    np.save(output / (name+".npy"), np.concatenate(before))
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
        import torch
        from fix import speech_pitch
        global source
        rv=gui.rvc
        default=rv.get_f0_rmvpe
        first=source.copy()
        other=sf.read(next((root/'logs').glob('*232337_308724_原声.wav')),dtype='float32')[0]
        for item in trials:
            torch.manual_seed(834)
            source=np.repeat(other[:,None],2,axis=1) if item.endswith('_m') else first
            flags=item.split('_')
            if 'live' not in flags:
                gui.gui_config.rms_mix_rate=.10 if 'env' in flags else .22
                gui.gui_config.threhold=-48 if 'gate' in flags else -52
                traced=[]
                def get_pitch(audio,key):
                    f0=rv.model_rmvpe.infer_from_audio(audio,thred=.03)
                    prev=f0.copy()
                    if 'base' in flags:
                        uv=f0==0
                        if np.any(~uv):
                            f0[uv]=np.interp(np.where(uv)[0],np.where(~uv)[0],f0[~uv])
                    else:
                        f0=speech_pitch(f0,'smooth' in flags)
                    traced.append(np.stack((prev,f0)))
                    return rv.get_f0_post(f0*pow(2,key/12))
                rv.get_f0_rmvpe=get_pitch
            else:
                rv.get_f0_rmvpe=default
            for attr in ('input_wav','input_wav_res','sola_buffer'):
                getattr(gui,attr).zero_()
            rv.cache_pitch.zero_();rv.cache_pitchf.zero_()
            callback=gui.dynamic_curve.process
            render(gui,item)
            gui.dynamic_curve.process=callback
            if 'live' not in flags: np.save(work/(item+'.pitch.npy'),np.array(traced))
        gui.stop_stream()
        return sg.WINDOW_CLOSED,{}
    if sequence is not None:
        raise RuntimeError("test launch failed")
    sequence=True
    gui.validate_pair=lambda pair:None
    gui.set_devices=lambda a,b:None
    gui.get_device_channels=lambda:2
    gui.get_device_samplerate=lambda:48000
    event,values=read(window,timeout=10)
    print('simulation only, no device I/O',flush=True)
    assert not values["monitor"]
    return 'start_vc',values
sg.Window.read=simulate
sg.popup_error=lambda *a,**k:sys.exit(str(a))
p=root/'realtime_gui.py'
code=p.read_text(encoding='utf-8-sig').replace('realtime_config_path = os.path.join(now_dir, "configs", "config.json")','realtime_config_path = '+repr(str(config)))
exec(compile(code,str(p),'exec'),{'__name__':'__main__','__file__':str(p)})
