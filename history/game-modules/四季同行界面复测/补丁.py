from pathlib import Path as P
import difflib
diff=''
for file in ['hud.js','app.js','ui.css']:
 p='source/app/public/'+file
 a,b=[(P(x)/p).read_bytes().decode('utf8').splitlines(keepends=True) for x in ['备份-修改前','副本']]
 diff+=''.join(difflib.unified_diff(a,b,'a/'+p,'b/'+p))
(P('补丁')/'S05-S09.patch').write_bytes(diff.encode())
