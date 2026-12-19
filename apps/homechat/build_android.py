import subprocess, pathlib, os, secrets, zipfile, struct, win32crypt

P=pathlib.Path
os.chdir(P(__file__).resolve().parent)
sdk=P(os.environ['ANDROID_HOME'])
tools=sdk/'build-tools/36.0.0'
android=sdk/'platforms/android-35/android.jar'
for d in ('build/classes','build/dex','android/res/drawable','private','dist'):P(d).mkdir(exist_ok=True,parents=True)
subprocess.run(['ffmpeg','-loglevel','error','-y','-i','web/mark.png','-vf','scale=256:256:flags=lanczos','-frames:v','1','android/res/drawable/icon.png'],check=True)
png=P('android/res/drawable/icon.png').read_bytes()
P('build/home.ico').write_bytes(struct.pack('<HHHBBBBHHII',0,1,1,0,0,0,0,1,32,len(png),22)+png)
def run(*a):subprocess.run([str(x) for x in a],check=True)
run(tools/'aapt2.exe','compile','--dir','android/res','-o','build/res.zip')
run(tools/'aapt2.exe','link','-o','build/base.apk','-I',android,'--manifest','android/AndroidManifest.xml','build/res.zip')
run('javac','-encoding','UTF-8','--release','11','-cp',android,'-d','build/classes','android/Home.java')
run('java','-Xmx512m','-cp',tools/'lib/d8.jar','com.android.tools.r8.D8','--lib',android,'--min-api','26','--output','build/dex',*P('build/classes').rglob('*.class'))
with zipfile.ZipFile('build/base.apk','a') as z:z.write('build/dex/classes.dex','classes.dex')
run(tools/'zipalign.exe','-f','4','build/base.apk','build/aligned.apk')
store=P('private/sign.p12')
pwd=P('private/sign.dpapi')
if not store.exists():
    raw=secrets.token_urlsafe(32)
    pwd.write_bytes(win32crypt.CryptProtectData(raw.encode(),'Xiaoqi signing',None,None,None,1))
    os.environ['HOME_SIGN']=raw
    run('keytool','-genkeypair','-alias','xiaoqi','-keystore',store,'-storepass:env','HOME_SIGN','-keyalg','RSA','-keysize','3072','-validity','9500','-dname','CN=Xiaoqi Family')
os.environ['HOME_SIGN']=win32crypt.CryptUnprotectData(pwd.read_bytes(),None,None,None,1)[1].decode()
sign=['java','-jar',tools/'lib/apksigner.jar']
run(*sign,'sign','--ks',store,'--ks-pass','env:HOME_SIGN','--v4-signing-enabled','false','--out','dist/Xiaoqi.apk','build/aligned.apk')
run(*sign,'verify','--verbose','dist/Xiaoqi.apk')
