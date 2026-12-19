import json
from pathlib import Path
D=Path(__file__).resolve().parent
db=json.loads((D/'推演数据.json').read_text(encoding='utf-8'))
old=json.loads((D/'08原图.json').read_text(encoding='utf-8'))
db['loc']={k:[r['x'],r['y']] for k,r in old['rooms'].items()}
db['info']=dict(zip(db['names'],'认清回家的莲门|沿萤火练第一次跨越|借泉眼登高找朝阳|出莲门去东峰取弓|借新弓牵环过涧|记住归魂后的上行井口|借盘根绕回山脚|认清炉底返路|出门找公冶衡救人|听钟判断炉庭方位|过朱纹往西找母亲|在水中辨认母亲的倒影|出莲门接回母亲残魂|支路拾愿，归魂后回流萤栈|乘风练连续上升|过桥辨认峰顶落点|出莲门到山顶挥斧|入青萝潭，向东寻弓|取弓解开通往炉庭的路|双梁撑牢后再取铁楔，三锤后试劈|握斧再下幽冥|从忘川渡向西寻声|接回残魂，循井回中央古道|带娘登顶|在峰顶站稳，重击劈山'.split('|')))
assert len(db['info'])==25
db['alt']=dict(sun='先出莲门取弓。崖下保留穿云涧的牵环支路。',coal='盘根并入谷底，沿根脊可返回青萝潭。',pool='主路劈纹向西，右侧静湾保留沉星愿灯。',U='持斧穿幽门，归途可走滑索回炉庭。',E='取弓后搭弓索直抵西峰。',M='登顶救母，井口另通古道上层。',W='救人、撑梁、三锤再试劈。出炉沿滑索下山。')
(D/'循灯归来.html').write_text((D/'行旅.html.in').read_text(encoding='utf-8').replace('__DATA__',json.dumps(db,ensure_ascii=False,separators=(',',':'))),encoding='utf-8')
