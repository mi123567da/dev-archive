import hashlib
import json
import os
from pathlib import Path
import winreg
import win32crypt

ROOT = Path(__file__).resolve().parent
BACKUP = ROOT / '备份-修改前'
WORK = Path(os.environ['LOCALAPPDATA']) / 'NetSwitch'
APP = Path(os.environ['APPDATA'])
FL = APP / 'com.follow/clash'
XX = APP / 'xxyun/XxYun'
FL_EXE = Path('./FlClash/FlClash.exe')
XX_EXE = Path('./xxyun/XxYun/XxYun.exe')
CORE = Path('./Clash Verge/verge-mihomo.exe')
MAGPIE = WORK.parent / 'Programs/magpie/magpie.exe'
RUN = r'Software\Microsoft\Windows\CurrentVersion\Run'
INET = r'Software\Microsoft\Windows\CurrentVersion\Internet Settings'
RUN_KEYS = ['XxYun', 'magpie', 'NetSwitch']
INET_KEYS = ['ProxyEnable', 'ProxyServer', 'ProxyOverride', 'AutoConfigURL']
NAMES = ['shared_preferences.json', 'database.sqlite', 'config.yaml', 'cache.db']
FOLDERS = {'FlClash': FL, 'XxYun': XX}


def read_reg(key, name):
    with winreg.OpenKey(winreg.HKEY_CURRENT_USER, key) as handle:
        try:
            return winreg.QueryValueEx(handle, name)[0]
        except FileNotFoundError:
            return None


def write_reg(key, name, value):
    with winreg.OpenKey(winreg.HKEY_CURRENT_USER, key, 0, winreg.KEY_SET_VALUE) as handle:
        if value is None:
            try:
                winreg.DeleteValue(handle, name)
            except FileNotFoundError:
                pass
        else:
            kind = winreg.REG_DWORD if isinstance(value, int) else winreg.REG_SZ
            winreg.SetValueEx(handle, name, 0, kind, value)


def put(file, content):
    temporary = file.with_suffix(file.suffix + '.switching')
    with temporary.open('wb') as stream:
        stream.write(content)
        stream.flush()
        os.fsync(stream.fileno())
    os.replace(temporary, file)


def encode(data):
    return json.dumps(data, ensure_ascii=False, indent=2).encode()


def protect(content):
    return win32crypt.CryptProtectData(content, 'Network switch', None, None, None, 1)


def decrypt(file):
    return win32crypt.CryptUnprotectData(file.read_bytes(), None, None, None, 1)[1]


def snapshot():
    manifest = BACKUP / 'SHA256.json'
    if manifest.exists():
        raise RuntimeError('快照已存在')
    files = {}
    for app, folder in FOLDERS.items():
        for name in NAMES:
            source = folder / name
            if source.is_file():
                files[app + '-' + name] = source.read_bytes()
    state = {key: {name: read_reg(key, name) for name in keys}
             for key, keys in [(RUN, RUN_KEYS), (INET, INET_KEYS)]}
    files['registry'] = encode(state)
    hashes = {}
    for name, content in files.items():
        target = BACKUP / (name + '.dpapi')
        with target.open('xb') as stream:
            stream.write(protect(content))
        hashes[name] = hashlib.sha256(content).hexdigest()
    put(manifest, encode(hashes))


def verified():
    hashes = json.loads((BACKUP / 'SHA256.json').read_bytes())
    result = {}
    for name, digest in hashes.items():
        content = decrypt(BACKUP / (name + '.dpapi'))
        if hashlib.sha256(content).hexdigest() != digest:
            raise RuntimeError('备份校验不通过')
        result[name] = content
    return result


if __name__ == '__main__':
    if not (BACKUP / 'SHA256.json').exists():
        snapshot()
    print('DPAPI + SHA256 verified', len(verified()))
