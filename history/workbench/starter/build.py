from pathlib import Path
import hashlib,hmac,secrets,subprocess,sys,win32crypt,zipfile,shutil,os
from cryptography.hazmat.primitives.ciphers import Cipher,algorithms,modes
from cryptography.hazmat.primitives.padding import PKCS7

root=Path(__file__).resolve().parent
os.chdir(root)
sys.path.insert(0,str(root.parent/'2026-12-14-Magpie实验室隧道'))
from lab_budgets import keys
slots=dict(keys())
assert set(slots)==set("ABC")
compiler=Path(os.environ['WINDIR'])/'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
common=[str(compiler),'/nologo','/optimize+','/codepage:65001','/r:System.Net.Http.dll','/r:System.Security.dll','/r:System.Web.Extensions.dll','/r:Microsoft.CSharp.dll']
def name(slot):
    return 'Magpie通用版' if slot=='Manual' else f'密钥{slot}（额度100刀）'

def build(slot):
    payload=bytes(64)
    if slot!='Manual':
        private=Path('仅本人')/(slot+'.dpapi')
        if not private.exists():
            password=''.join(secrets.choice('ABCDEFGHJKLMNPQRSTUVWXYZ23456789') for index in range(16)).encode()
            private.write_bytes(win32crypt.CryptProtectData(password,None,None,None,None,1))
        password=win32crypt.CryptUnprotectData(private.read_bytes(),None,None,None,1)[1]
        salt,iv=secrets.token_bytes(16),secrets.token_bytes(16)
        material=hashlib.pbkdf2_hmac('sha256',password,salt,180000,64)
        cipher=Cipher(algorithms.AES(material[:32]),modes.CBC(iv)).encryptor()
        pad=PKCS7(128).padder()
        payload=salt+iv+cipher.update(pad.update(slots[slot])+pad.finalize())+cipher.finalize()
        payload+=hmac.digest(material[32:],payload,'sha256')
    Path('test/slot').write_text(slot)
    Path('test/payload').write_bytes(payload)
    target=Path('单独启动器')/(name(slot)+'.exe')
    resources=['/resource:test/slot,slot','/resource:test/payload,payload']+['/resource:Lab/'+item+','+item for item in ('config.toml','models.yml','no-retry.yml')]
    subprocess.run(common+['/target:winexe','/out:'+str(target),'Launcher.cs','Guard.cs']+resources,check=True)
    assert all(secret not in target.read_bytes() for secret in slots.values())
    print('compiled',slot,flush=True)

if __name__=='__main__':
    if 'zip' not in sys.argv:
        for slot in ['Manual','A','B','C']:build(slot)
        subprocess.run(common+['/out:test/verify.exe','Verify.cs'],check=True)
    else:
        base=Path('test/common.zip')
        with zipfile.ZipFile(base,'w',zipfile.ZIP_DEFLATED,compresslevel=2) as archive:
            for item in [Path('Lab/omp.exe'),*Path('Lab/codex').rglob('*')]:
                if item.is_file():archive.write(item,'程序文件/'+item.relative_to('Lab').as_posix())
        for slot in ['A','B','C','Manual']:
            target=Path('分发包')/(name(slot)+'.zip')
            shutil.copyfile(base,target)
            with zipfile.ZipFile(target,'a') as archive:
                exe=Path('单独启动器')/(name(slot)+'.exe')
                archive.write(exe,exe.name)
                intro='分发人给你的激活码' if slot!='Manual' else '你的 Magpie 密钥'
                text=f'1. 在 Windows 10/11 64 位电脑上，右键压缩包，选择“全部解压”，放到 .\\Magpie 或桌面新文件夹。\r\n2. 打开解压后的文件夹，双击“{exe.name}”，首次输入{intro}。\r\n3. 选工作文件夹、客户端和权限，点“检测并启动”。保留启动窗口即可。\r\n\r\n完全访问允许直接执行命令和删除文件。只处理允许外发的内容。报错后先检查网络和额度，别反复启动。'
                archive.writestr('先读我.txt',text.encode('utf-8-sig'))
            with zipfile.ZipFile(target) as archive:
                assert archive.testzip() is None
                assert sorted(item for item in archive.namelist() if '/' not in item)==sorted(['先读我.txt',exe.name])
            print(slot,target.stat().st_size,flush=True)
