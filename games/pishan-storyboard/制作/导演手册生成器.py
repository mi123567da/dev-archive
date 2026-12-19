# -*- coding: utf-8 -*-
"""《劈山》离线导演手册。仅需 Python 3 标准库。
python -B -X utf8 build.py 数据.json 导演手册.html
"""
import argparse
import json
import math
import os
import tempfile
from pathlib import Path


def build(source, output):
    source, output = Path(source), Path(output)
    if source.resolve() == output.resolve() or output.resolve() == Path(__file__).resolve():
        raise ValueError("请选择独立的 HTML 输出文件")
    data = json.loads(source.read_text(encoding="utf-8-sig"))
    shots = data.get("shots")
    if not shots:
        raise ValueError("shots 为空，无法生成分镜索引")
    ids = set()
    for shot in shots:
        sid = str(shot["id"])
        if not sid.isascii() or not sid.isdigit() or sid in ids:
            raise ValueError(f"镜号应唯一且全为数字，需检查 {sid!r}")
        ids.add(sid)
        if (shot["tier"] not in ("A", "B", "C") or not math.isfinite(shot["dur"])
                or shot["dur"] <= 0 or not math.isfinite(shot["start"]) or shot["start"] < 0):
            raise ValueError(f"请核对镜头 {sid} 的档位、开始时间和时长")
    # Keep prompts verbatim, including newlines and literal HTML, without closing the script tag.
    payload = json.dumps(data, ensure_ascii=False, separators=(",", ":"), allow_nan=False)
    payload = payload.replace("&", r"\u0026").replace("<", r"\u003c").replace(">", r"\u003e")
    content = TEMPLATE.replace("%%STORY%%", payload, 1)
    output.parent.mkdir(parents=True, exist_ok=True)
    tmp = None
    try:
        with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", newline="\n",
                                         dir=output.parent, prefix=".manual-", delete=False) as f:
            tmp = Path(f.name)
            f.write(content)
        os.replace(tmp, output)
    finally:
        if tmp and tmp.exists():
            tmp.unlink()
    return len(shots)


TEMPLATE = r'''<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<meta name="color-scheme" content="light">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src file: data: 'self'; media-src file: 'self'; connect-src 'none'; base-uri 'none'; form-action 'none'">
<title>劈山 · 导演手册</title>
<style>
:root{
  --paper:#f8f6ef;--pure:#fffdf8;--wash:#eeeae0;--veil:#f1eee5;--line:#dad7cb;--rule:#c9c5b5;
  --ink:#192f30;--deep:#0c2021;--jade:#315957;--muted:#5e6b67;--minor:#71776e;
  --red:#a33725;--seal:#b53e27;--brick:#832c1c;--blush:#f2e5dc;--gold:#8a642d;--sun:#e7cc97;
  --snow:#fffbef;--night:#0c1718;--blackout:rgba(8,20,21,.84);--shade:rgba(15,39,39,.15);
  --body:"HarmonyOS Sans SC","Noto Sans SC","PingFang SC","Microsoft YaHei",sans-serif;
  --song:"Source Han Serif SC","Noto Serif SC","Songti SC","STSong","SimSun",serif;
  --num:"Cambria","Georgia","Times New Roman",var(--song);--side:clamp(244px,20vw,314px);
  --gap:clamp(20px,2.2vw,42px);--pad:clamp(24px,4vw,84px);--nav:62px;--safe:env(safe-area-inset-bottom,0px);
}
*{box-sizing:border-box}
html{background:var(--paper);color:var(--ink);scroll-padding-top:calc(var(--nav) + 12px);font-size:16px}
body{margin:0;font:15px/1.68 var(--body);-webkit-font-smoothing:antialiased}
body:has(dialog[open]){overflow:hidden}
button,a,summary,select{touch-action:manipulation;-webkit-tap-highlight-color:transparent}
button,a,summary{transition:background-color .16s,color .16s,border-color .16s}
a{color:inherit;text-decoration:none}
button,input,select,textarea{font:inherit;color:inherit;border:0;background:none;border-radius:0;padding:0}
button,select,summary{cursor:pointer}
button{display:inline-flex;align-items:center;justify-content:center;gap:.5em;line-height:1.3}
button:disabled{opacity:.4;cursor:default}
[hidden]{display:none!important}
:focus-visible{outline:3px solid var(--gold);outline-offset:3px}
input::placeholder{color:var(--minor);opacity:1}
h1,h2,h3,p,ol,ul,figure,dt,dd,dl{margin:0}
h1,h2,h3{font-family:var(--song);line-height:1.35}
ol,ul{list-style:none;padding:0}
img,video{display:block;max-width:100%}
svg.ico{width:1.2em;height:1.2em;fill:none;stroke:currentColor;stroke-width:1.65;stroke-linecap:round;stroke-linejoin:round;flex:none;vertical-align:-.2em}
.num,time{font-family:var(--num);font-variant-numeric:tabular-nums lining-nums;letter-spacing:.025em}
.sr{position:absolute;width:1px;height:1px;clip-path:inset(50%);white-space:nowrap;overflow:hidden}
.skip:focus{z-index:10;left:10px;top:10px;clip-path:none;width:auto;height:auto;background:var(--pure);padding:8px}
.wrap{width:min(100% - 2 * var(--pad),1700px);margin:auto}
.btn{min-height:40px;display:inline-flex;align-items:center;justify-content:center;gap:8px;padding:0 16px;border:1px solid var(--rule);border-radius:3px;white-space:nowrap;font-size:14px;font-weight:500}
.btn:hover:not(:disabled){background:var(--wash);border-color:var(--muted)}
.primary{color:var(--snow);background:var(--red);border-color:var(--red)}
.primary:hover:not(:disabled){color:var(--snow);border-color:var(--brick);background:var(--brick)}
.textbtn,.small{display:inline-flex;align-items:center;justify-content:center;gap:6px;min-height:34px;color:var(--jade);font-size:14px;white-space:nowrap}
.textbtn:hover,.small:hover{color:var(--red)}
.small{font-size:13px}
.iconbtn{width:38px;min-height:38px;flex:none;display:inline-flex;align-items:center;justify-content:center;font-size:17px;border-radius:3px}
.iconbtn:hover:not(:disabled){color:var(--red);background:var(--wash)}
.mobile{display:none}
.cover{height:clamp(280px,24.5vw,410px);background:var(--deep);isolation:isolate;position:relative;overflow:hidden;color:var(--snow)}
.coverArt{position:absolute;inset:0;max-width:1760px;margin:auto;z-index:-1}
.coverArt img{width:69%;height:100%;object-fit:cover;object-position:50% 2%}
.coverArt:after{content:"";position:absolute;inset:0;background:linear-gradient(90deg,transparent 41%,rgba(12,32,33,.03) 49%,rgba(12,32,33,.64) 60%,var(--deep) 69%),linear-gradient(0deg,rgba(9,22,22,.36),transparent 19%)}
.veins{position:absolute;width:50%;max-height:104%;bottom:0;right:0;z-index:-1;opacity:.22;pointer-events:none;color:var(--sun)}
.coverBody{display:flex;flex-flow:column;justify-content:center;align-items:center;height:100%;width:41%;margin-left:auto;margin-right:max(0px,(100vw - 1760px) / 2)}
h1{display:flex;align-items:center;gap:12px;justify-content:center;width:100%}
#inkTitle{width:clamp(210px,18vw,310px);height:auto;overflow:visible;color:var(--snow)}
#fallbackName{font-size:64px;letter-spacing:.16em}
.cinnabar{width:38px;height:41px;display:grid;align-content:center;place-items:center;font-family:var(--song);font-size:15px;line-height:1.11;letter-spacing:.08em;color:var(--snow);background:var(--seal);border-radius:3px 5px 3px 4px;box-shadow:inset 0 0 0 2px var(--seal),inset 0 0 0 3px #e59b76;transform:rotate(2deg);margin:6% 0 0 -3px;padding-left:1px}
.running{display:flex;align-items:center;gap:16px;margin:clamp(10px,1vw,20px) 0 clamp(15px,1.35vw,28px);font-size:14px;letter-spacing:.1em;color:var(--sun);white-space:nowrap}
.running b{font:normal 18px var(--num);font-variant-numeric:lining-nums}
.running span+span:before{content:"";display:inline-block;width:3px;height:3px;background:currentColor;vertical-align:middle;transform:rotate(45deg);margin-right:16px;opacity:.72}
.coverActions{display:flex;align-items:center;gap:14px}
.coverActions .btn{min-height:44px;padding:0 clamp(20px,2vw,38px);font-size:15px;letter-spacing:.08em;border-color:#9fa290}
.coverActions .watch{color:var(--deep);background:var(--sun);border-color:var(--sun)}
.coverActions .watch:hover:not(:disabled){color:var(--deep);background:var(--snow);border-color:var(--snow)}
.coverActions .openTrials:hover:not(:disabled){background:rgba(255,250,242,.12);border-color:var(--snow)}
.cover :focus-visible,.dark :focus-visible{outline-color:var(--sun)}
@media(min-width:1761px){.coverArt:before{content:"";position:absolute;inset:0 auto 0 0;width:12%;background:linear-gradient(90deg,var(--deep),transparent)}}
.mast{position:sticky;z-index:4;top:0;background:var(--pure);border-bottom:1px solid var(--line)}
.bar,.cuts,.tools,.home{display:flex;align-items:center}
.bar{height:calc(var(--nav) - 1px);gap:var(--gap)}
.home{width:var(--side);font:700 20px var(--song);letter-spacing:.12em;gap:11px;flex:none}
.home svg{width:37px;height:33px;color:var(--red)}
.cuts{gap:clamp(20px,2.4vw,46px);white-space:nowrap;height:100%}
.cuts button,.tools button{height:100%;position:relative;font-size:14px;letter-spacing:.03em}
.cuts .ico{font-size:17px;color:var(--gold)}
.cuts button:hover,.cuts button[aria-current=true],.tools button:hover,.home:hover{color:var(--red)}
.cuts button[aria-current=true]:after{content:"";position:absolute;bottom:-1px;width:100%;height:2px;left:0;background:var(--red)}
.cuts .compare{color:var(--red)}
.cuts .compare .ico{color:inherit}
.tools{margin-left:auto;height:100%;gap:22px}
.tools .ico{width:18px;height:18px}
.desk{display:grid;grid-template-columns:var(--side) minmax(0,1fr);gap:var(--gap);align-items:start;padding:26px 0 56px;scroll-margin-top:0}
#rail{position:sticky;top:calc(var(--nav) + 16px);display:flex;flex-direction:column;height:calc(100vh - var(--nav) - 34px);height:calc(100dvh - var(--nav) - 34px);min-height:392px;max-height:1020px;padding-right:clamp(15px,1.55vw,28px);border-right:1px solid var(--line);min-width:0}
.filter{display:flex;flex-direction:column;gap:10px}
.search,.selectBox{display:flex;align-items:center;gap:9px;border:1px solid var(--rule);padding:0 11px;min-height:40px;border-radius:3px;background:var(--pure);position:relative;font-size:14px}
.search:focus-within,.selectBox:focus-within{border-color:var(--jade);box-shadow:0 0 0 2px var(--shade)}
.search input,.selectBox select{width:100%;min-width:0;outline:none;appearance:none;padding:7px 0}
.search>.ico,.selectBox>.ico{color:var(--muted)}
.search input::-webkit-search-cancel-button{display:none}
.search button{width:26px;height:30px}
.search kbd{font:14px var(--num);padding:0 6px;color:var(--minor);border:1px solid var(--line);border-radius:3px}
.selectBox select{cursor:pointer;text-overflow:ellipsis;padding-right:22px}
.selectBox>.ico{position:absolute;right:10px;pointer-events:none}
.filterLine{display:flex;align-items:baseline;justify-content:space-between;color:var(--muted);font-size:13px;margin-top:2px}
.filterLine button{font-size:13px;color:var(--red);min-height:24px}
.filterLine button:disabled{visibility:hidden}
.tiers{display:grid;grid-template-columns:.82fr 1fr 1fr 1fr;border-radius:3px;border:1px solid var(--line);overflow:hidden;margin-bottom:15px}
.tiers button{flex-direction:column;gap:3px;align-items:center;font-size:12px;line-height:1.5;padding:6px 0;color:var(--muted)}
.tiers button+button{border-left:1px solid var(--line)}
.tiers b{font-weight:500;font-size:12px;white-space:nowrap}
.tiers em,.rank{font:700 15px var(--num);font-style:normal;line-height:1.2}
.tiers time{font-size:13px}
.tiers button:hover{background:var(--wash)}
.tiers button[aria-pressed=true]{background:var(--ink);color:var(--snow)}
.A{color:var(--red)}.B{color:var(--gold)}.C{color:var(--muted)}
.tiers [aria-pressed=true] em{color:var(--sun)}
#shotList{overflow:auto;overscroll-behavior:contain;scrollbar-color:var(--rule) transparent;scrollbar-width:thin;flex:1;min-height:0;border-top:1px solid var(--line)}
.groupLine{position:sticky;top:0;z-index:1;display:flex;gap:10px;align-items:center;background:var(--veil);color:var(--jade);width:100%;padding:8px 10px;font-size:13px;text-align:left;line-height:1.55}
.groupLine b{font-weight:600}
.row{display:grid;grid-template-columns:38px 1fr auto 15px;gap:7px;align-items:center;padding:0 10px;min-height:42px;text-align:left;width:100%;border-bottom:1px solid var(--wash);color:var(--ink);font-size:14px;position:relative}
.row:hover{background:var(--wash)}
.row .num{color:var(--muted);font-size:14px}
.row .ttl{min-width:0;text-overflow:ellipsis;overflow:hidden;white-space:nowrap}
.row .dur{font:14px var(--num);font-variant-numeric:lining-nums;color:var(--muted)}
.row .rank{text-align:right;font-size:14px}
.row[aria-current=true]{background:var(--blush);color:var(--brick);box-shadow:inset 3px 0 var(--red)}
.row[aria-current=true] .num{color:var(--red);font-weight:bold}
.row[aria-current=true] .ttl{font-weight:600}
.row:focus-visible{outline-offset:-3px}
.note{font-size:13px;color:var(--muted)}
#none{padding:60px 16px;text-align:center}
#none p{margin-bottom:16px}
#sheet{min-width:0}
.shotHead,.headRight,.meta,.capLine,.playback,.panelHead,.imageBar,.toolsRow{display:flex;align-items:center}
.shotHead{justify-content:space-between;gap:14px;padding-bottom:18px;border-bottom:1px solid var(--rule)}
.headRight{gap:12px}
.meta{align-items:baseline;gap:14px;flex-wrap:wrap;row-gap:0}
.meta .code{color:var(--red);font-size:26px;letter-spacing:.05em}
.meta h2{font-size:clamp(25px,2vw,36px);letter-spacing:.05em}
.duration{font-size:13px;color:var(--muted);white-space:nowrap}
.duration time{font-size:16px}
.capLine{gap:9px;color:var(--muted);font-size:13px;line-height:1.45;margin-bottom:5px;flex-wrap:wrap}
.capLine .num{font-size:15px}
.capLine button{min-height:24px;font-size:13px;color:var(--jade);border-left:1px solid var(--rule);padding-left:10px}
.capLine button:hover{color:var(--red)}
.steps{display:flex;align-items:center;gap:2px}
.steps button{border:1px solid var(--line);border-radius:2px}
.steps button:focus-visible{outline-offset:0}
.panes{display:grid;grid-template-columns:minmax(0,1.4fr) minmax(290px,1fr);gap:clamp(24px,2.4vw,44px);margin-top:13px}
.panelHead,.imageBar{justify-content:space-between;gap:10px;min-height:43px;margin-bottom:11px}
.tabs{display:flex;align-items:stretch;gap:22px}
.tabs button{position:relative;min-height:41px;white-space:nowrap;color:var(--muted);font-size:15px}
.tabs button:hover,.tabs button[aria-pressed=true]{color:var(--red)}
.tabs button[aria-pressed=true]{font-weight:600}
.tabs button[aria-pressed=true]:after{content:"";position:absolute;bottom:0;left:0;right:0;height:2px;background:currentColor}
.tabs .num{font-size:16px}
.stage{background:var(--night);position:relative;overflow:hidden;width:100%;aspect-ratio:16/9;display:grid;place-items:center;isolation:isolate;color:var(--snow)}
.stage img{position:absolute;inset:0;width:100%;height:100%;object-fit:contain}
.stage img:not([src]){visibility:hidden}
.stage button.zoom{position:absolute;right:9px;bottom:9px;cursor:zoom-in}
#mainImg{cursor:zoom-in}
.zoom .ico{margin:0;width:34px;height:34px;background:rgba(10,21,20,.63);border-radius:2px;padding:7px}
.zoom:hover .ico{background:var(--blackout)}
.stage button:focus-visible{outline-offset:-4px;outline-color:var(--sun)}
.placeholder{font-size:14px;color:var(--sun);text-align:center;padding:0 12px;z-index:-1}
.imageBar{margin:5px 0 6px;min-height:35px}
.imageBar strong{font-size:14px;font-weight:500;overflow-wrap:anywhere}
.imageBar .num{font-size:14px;color:var(--muted);margin-right:10px}
.strip{display:flex;align-items:flex-start;gap:12px;margin:3px 0 14px}
.thumb{display:flex;flex-direction:column;gap:4px;min-width:0;max-width:145px;align-items:flex-start;justify-content:flex-start;font-size:12px;color:var(--muted);flex:0 1 25%}
.thumb img{width:100%;height:100%;object-fit:contain;background:var(--ink);display:block}
.thumb .mini{width:100%;aspect-ratio:16/9;display:block;position:relative;background:var(--ink);overflow:hidden}
.thumb .mini:after{content:"";position:absolute;inset:0;border:1px solid transparent;pointer-events:none}
.thumb[aria-pressed=true] .mini:after{border:2px solid var(--red);box-shadow:inset 0 0 0 1px var(--paper)}
.thumb[aria-pressed=true],.thumb:hover{color:var(--red)}
.thumb .desc{text-overflow:ellipsis;overflow:hidden;white-space:nowrap;display:block;width:100%;text-align:left;line-height:1.5}
.refnote{color:var(--muted);line-height:1.75;font-size:14px;margin-top:7px}
.refnote b{color:var(--jade);font-weight:600;margin-right:8px}
.clipRow{display:flex;flex-wrap:wrap;align-items:center;gap:0 12px;border-top:1px solid var(--line);font-size:12px;color:var(--muted);margin-top:13px;padding-top:7px}
.clipRow a{min-height:40px}.clipRow small{font-size:12px;margin-right:auto}.clipRow a:hover{text-decoration:underline;text-underline-offset:4px}
.panelHead h3,.script h3{font-size:18px;letter-spacing:.075em}
.subhead{display:flex;align-items:center;gap:9px}
.subhead:before{content:"";width:3px;height:16px;background:var(--red);border-radius:1px}
.beats{display:flex;flex-direction:column;gap:13px;margin:0 0 19px;padding:0}
.beats li{display:grid;grid-template-columns:25px 1fr;align-items:start;gap:12px;position:relative}
.beats li:not(:last-child):after{content:"";position:absolute;left:12px;width:1px;height:calc(100% - 11px);top:25px;background:var(--rule)}
.beats b{font:600 14px/24px var(--song);text-align:center;border:1px solid var(--rule);border-radius:50%;width:25px;height:25px;color:var(--gold)}
.notes>div{display:grid;grid-template-columns:42px minmax(0,1fr);padding:10px 0;gap:9px;border-top:1px solid var(--line)}
.notes dt{font:600 15px/1.72 var(--song);letter-spacing:.08em;color:var(--jade)}
.speech{display:flex;flex-wrap:wrap;gap:0 7px}
.speech+.speech{margin-top:5px}
.speech span{font-size:13px;color:var(--red);white-space:nowrap;line-height:1.9}
.speech p{flex:1;min-width:min(100%,130px)}
.speech time{color:var(--muted);font-size:13px}
.sfx{font-size:13px;color:var(--muted);margin-top:3px}
.sfx span{white-space:nowrap;margin-right:14px}
.cost{border-top:1px solid var(--line);margin-top:6px;padding:14px 0}
.cost .rank{font-size:18px;margin-right:3px}
.cost b{font-weight:600}
.cost p{font-size:14px;margin-top:3px;color:var(--muted)}
.fold{border-top:1px solid var(--rule);margin:20px 0 0}
.fold summary{display:flex;align-items:center;gap:10px;min-height:58px;font:600 17px var(--song)}
summary::-webkit-details-marker{display:none}
.fold summary:hover{color:var(--red)}
.fold summary .ico{margin-left:auto}
.fold[open] summary .ico{transform:rotate(180deg)}
.fold summary small{font:13px var(--body);color:var(--muted)}
#prompt{white-space:pre-wrap;overflow-wrap:anywhere;line-height:1.9;max-width:90ch;user-select:text}
.footActions{display:flex;justify-content:flex-end;margin-top:12px}
.chapterNote{padding:13px 0;display:flex;gap:12px;align-items:baseline;border-top:1px solid var(--line);font-size:14px;color:var(--muted)}
.chapterNote b{color:var(--gold);font-weight:600;flex:none}
.chapterNote p{flex:1}

dialog{border:0;padding:0;color:var(--ink);background:var(--paper);max-width:calc(100% - 36px);width:min(580px,94vw);max-height:90vh;max-height:90dvh;overflow:auto;overscroll-behavior:contain;border-radius:5px;box-shadow:0 14px 70px var(--blackout)}
dialog::backdrop{background:var(--blackout)}
.modalHead{display:flex;align-items:center;justify-content:space-between;gap:13px;padding:14px 22px;border-bottom:1px solid var(--line)}
.modalHead h2{font:600 19px/1.45 var(--song);letter-spacing:.05em;overflow-wrap:anywhere}
.modalBody{padding:16px 23px 24px}
.fileList a,.fileList button{display:flex;text-align:left;justify-content:flex-start;gap:12px;padding:13px 4px;align-items:center;width:100%;overflow-wrap:anywhere;border-bottom:1px solid var(--line);line-height:1.6}
.fileList :is(a,button):hover{color:var(--red)}
.fileList .ico:last-child{margin-left:auto}
#manualText{width:100%;height:230px;max-height:48vh;padding:12px;line-height:1.65;font-size:16px;background:var(--pure);border:1px solid var(--rule);margin-top:10px}
.dark{background:var(--night);color:var(--snow);--line:#384544;--wash:#233534;--red:var(--sun);--muted:#c1c9bd;--jade:var(--sun);--gold:var(--sun);--rule:#617371}
.dark .btn:hover{color:var(--sun)}
#solo{width:min(1080px,96vw);max-height:96dvh}
#soloVideo{display:block;width:100%;background:#04090d;aspect-ratio:16/9;max-height:calc(96dvh - 171px)}
#soloFoot{display:flex;gap:9px 22px;font-size:13px;align-items:center;justify-content:space-between;padding:14px 20px;flex-wrap:wrap}
#soloFoot input{accent-color:var(--sun);vertical-align:middle}
#soloFoot label{cursor:pointer}#soloHint{color:var(--muted);line-height:1.5}
@media(max-height:410px){#soloVideo{max-height:calc(96dvh - 95px)}#soloHint{display:none}#soloFoot{padding:5px 12px}}
#cinema{width:min(1100px,96vw);max-height:96vh;max-height:96dvh}
#movie{width:100%;background:#000;max-height:calc(94vh - 165px);max-height:calc(94dvh - 165px);min-height:min(160px,36vh);aspect-ratio:16/9}
.playback{padding:12px 21px;justify-content:space-between;gap:8px 20px;flex-wrap:wrap}
.dark select{background:var(--night);color:var(--snow);font-size:14px;max-width:100%;padding:7px 8px;border:1px solid var(--rule);border-radius:3px}
.playback select{max-width:min(95%,48vw)}
.playback .small{font-size:14px}
#failed{padding:25px 20px;text-align:center}
#failed a{text-decoration:underline;color:var(--sun)}
#gallery{width:100vw;max-width:none;height:100vh;height:100dvh;max-height:none;border-radius:0}
#gallery[open]{display:grid;grid-template-rows:auto minmax(0,1fr) auto auto}
#saveHelp{text-align:center;color:var(--sun);font-size:14px;line-height:1.6;padding:8px 10px 0}
#saveHelp b{font:16px var(--num);letter-spacing:.04em;margin-right:16px}
#canvas{position:relative;overflow:auto;text-align:center;display:flex;align-items:safe center;justify-content:safe center;min-height:0}
#large{width:100%;height:100%;object-fit:contain;cursor:zoom-in}
#canvas.enlarged #large{cursor:zoom-out;max-width:none;width:auto;height:auto;min-width:120%;flex:none}
.toolsRow{gap:10px;justify-content:center;flex-wrap:wrap;padding:12px 16px calc(12px + var(--safe))}
.toolsRow span{font-size:16px}
.toolsRow .btn{margin-left:20px}
#compareBox{width:min(1320px,96vw);max-height:94vh;max-height:94dvh}
#compareBox .modalHead{border:0;padding-bottom:0}
.compareBar{display:flex;align-items:center;justify-content:space-between;gap:8px;margin:0 24px 12px;flex-wrap:wrap}
.compareBar .tabs{gap:26px}
.duet{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:18px;padding:0 24px 22px}
.duet h3{display:flex;align-items:center;gap:10px;font-size:19px;margin:10px 0 7px}
.duet h3 .num{font-size:18px;color:var(--red)}
.duet p{font-size:14px;color:var(--muted)}
.duet .rowCmd{display:flex;align-items:center;justify-content:space-between;gap:7px;flex-wrap:wrap;margin-top:6px}
.duet .stage{cursor:zoom-in}
#toast{position:fixed;z-index:10;bottom:calc(29px + var(--safe));left:50%;transform:translateX(-50%);width:max-content;max-width:90vw;padding:10px 22px;background:var(--ink);border-radius:3px;box-shadow:0 2px 12px var(--shade);color:var(--snow);font-size:14px;pointer-events:none}
#drawer{height:100vh;height:100dvh;max-height:none;margin:0 auto 0 0;max-width:100%;width:min(420px,100vw);border-radius:0}
#drawer[open]{display:flex;flex-direction:column}
#drawer #rail{position:static;min-height:0;max-height:none;height:auto;flex:1;padding:12px 18px calc(12px + var(--safe));border:0}
#drawer .modalHead{padding:8px 16px}
@media(max-width:1280px){
  :root{--pad:3vw;--gap:22px}
  .headRight{gap:8px}.headRight .btn{padding:0 12px}.meta{gap:10px;row-gap:0}
  .panes{gap:22px;grid-template-columns:minmax(0,1.32fr) minmax(267px,1fr)}
  .cuts{gap:22px}.tools{gap:14px}
  .wrap .home{font-size:19px}
  .tabs{gap:16px}.tabs button{font-size:14px}
  .notes>div{grid-template-columns:38px minmax(0,1fr);gap:6px}
}
@media(max-width:1130px){
  :root{--side:230px;--gap:18px;--pad:2.5vw}
  .meta .duration{flex-basis:100%;margin-top:4px}
  .cuts{gap:18px}.cuts button{letter-spacing:0}.cuts .ico{font-size:15px}
  .btn{gap:6px}.panes{gap:18px}
  .panes .script{font-size:14px}
  .beats li{gap:9px}
  .home{width:auto;margin-right:auto}
  #rail{padding-right:13px}.row{padding:0 7px;gap:5px;grid-template-columns:35px 1fr auto 12px}
  .coverBody{width:43%}
}
@media(max-width:1040px){
  :root{--gap:22px;--side:246px}
  .panes{grid-template-columns:minmax(0,1fr);gap:15px}
  .panes .script{font-size:15px}
  .script .panelHead{border-top:1px solid var(--line);margin:0 0 10px;padding-top:10px}
  .headRight{display:grid;grid-template-columns:1fr auto}
  .headRight .steps{grid-column:2;grid-row:1}.headRight .fromHere{grid-column:1;grid-row:1}
  .headRight .copy{grid-column:1/-1}
  .shotHead{padding-bottom:14px}
  .cuts .prefix{display:none}
  .desk{padding-top:18px}
  .capLine{gap:6px}
  .coverArt img{width:76%}
  .coverActions .btn{padding:0 15px}
  .cover{height:262px}
  .imageBar{margin-top:8px}
  .thumb{max-width:125px}
}
@media(max-width:840px){
  :root{--pad:clamp(16px,4.1vw,30px);--nav:52px}
  .mobile{display:flex}
  .desktop{display:none!important}
  .desk{display:block;padding:17px 0 calc(90px + var(--safe))}
  .coverBody{width:46%}
  .bar{gap:12px;justify-content:space-between}
  .tools{gap:12px}
  .cuts{justify-content:space-between;flex:1;gap:8px}
  .tools button,.cuts button{font-size:14px}
  .cuts .ico{font-size:14px}
  .cover{height:234px}
  #inkTitle{width:180px}
  .running{font-size:13px}
  .coverActions{gap:10px}
  .coverActions .btn{font-size:14px;min-height:40px}
  .meta .duration{flex-basis:auto;margin:0}
  .headRight{display:flex}
  .meta .code{font-size:23px}
  .dock{position:fixed;bottom:0;left:0;width:100%;background:var(--pure);padding:9px var(--pad) calc(9px + var(--safe));border-top:1px solid var(--line);align-items:center;gap:8px;justify-content:space-between;z-index:5;box-shadow:0 -2px 10px rgba(8,28,28,.045)}
  .dock .btn{min-height:44px}
  .dock .num{font-size:17px;user-select:none;min-width:40px;text-align:center}
  .dock .steps{flex:1;display:flex;justify-content:center;gap:7px}
  .dock .steps button{height:44px;width:43px;border:0}
  .dock .iconbtn .ico{width:24px;height:24px}
  .dock .copy{min-width:min(39%,240px)}
  .dock .choose{padding:0 15px;color:var(--ink)}
  #toast{bottom:calc(74px + var(--safe))}
  #rail{display:none}#drawer #rail{display:flex}
  .filter{gap:10px}.search input,.selectBox select,.dark select{font-size:16px}
  .filter .search,.filter .selectBox{min-height:44px}
  .tiers b,.tiers time,.row .num,.groupLine{font-size:14px}
  .row{font-size:16px;min-height:47px;gap:12px;padding:0 13px}
  .row .rank,.row .dur{font-size:16px}
  .filterLine button{font-size:14px}
  #shotList{overscroll-behavior:auto}
  .tabs button,.textbtn{min-height:42px}
  .chapterNote{display:block}
  .chapterNote b{display:block;margin-bottom:2px}
  .duet{gap:12px;padding:0 16px 16px}
  .compareBar{margin:0 16px 12px}
  .modalHead{padding:10px 16px}
  .modalHead h2{font-size:17px}
}
@media(max-width:650px){
  .cover{height:clamp(190px,48vw,228px)}
  .coverBody{width:52%;justify-content:center;margin-right:0}
  .coverArt img{width:86%;object-position:24% 20%}
  .coverArt:after{background:linear-gradient(90deg,transparent 30%,rgba(12,32,33,.18) 39%,rgba(12,32,33,.82) 60%,var(--deep) 86%),linear-gradient(0deg,rgba(9,22,22,.35),transparent 18%)}
  .veins{width:63%}
  .running{gap:9px;margin:9px 0 14px;letter-spacing:.04em;font-size:12px}
  .running b{font-size:16px}.running span+span:before{margin-right:9px}
  .coverActions .btn{padding:0 10px;font-size:13px;letter-spacing:.02em}
  .coverActions{gap:8px}
  .coverActions .openTrials svg{display:none}
  #inkTitle{width:clamp(123px,32vw,171px)}
  .cinnabar{width:28px;height:31px;font-size:11px}
  h1{gap:9px}
  .cuts .ico,.tools button .wide{display:none}
  .tools button{min-width:25px}.tools .ico{width:19px;height:19px}
  .bar{gap:14px}
  .cuts button{font-size:14px}
  .capLine{font-size:12px;gap:8px;margin-bottom:4px}
  .capLine button{font-size:12px;min-height:30px}
  .meta h2{font-size:23px;letter-spacing:.02em}
  .meta .duration{flex-basis:100%;font-size:13px;margin-top:3px}
  .meta .code{font-size:21px}
  .headRight .fromHere{padding:0 10px;font-size:13px}
  .shotHead{gap:5px;padding-bottom:11px;position:relative;display:block}
  .shotHead>div:first-child{width:100%}
  .headRight{position:absolute;right:0;bottom:13px}
  .meta{padding-right:105px}
  .meta h2{max-width:100%;overflow-wrap:anywhere}
  .desk{padding-top:10px}
  .panes{margin-top:6px;gap:12px}
  .panelHead{margin-bottom:7px}
  .thumb .desc{font-size:12px}.strip{gap:9px;margin-bottom:10px}
  .beats{gap:12px}
  .notes>div{gap:9px}
  .duet{grid-template-columns:1fr;gap:16px}
  .duet h3{font-size:17px;margin:7px 0 1px}
  .duet h3 .num{font-size:16px}
  .duet .stage{max-height:27vh}
  .duet .rowCmd{margin-top:1px}
  .duet .rowCmd button{min-height:35px}
  .duet p{font-size:13px}
  .compareBar{gap:3px}
  .compareBar .note{font-size:12px}
  .compareBar .tabs{gap:26px}
  #compareBox,#cinema{max-width:100%;width:100vw;border-radius:0}
  .playback{padding:10px 15px;flex-direction:column;align-items:stretch}
  .playback select{max-width:100%;width:100%}
  .toolsRow{gap:5px;padding-inline:8px}
  .toolsRow .btn{margin-left:0;padding:0 10px}
  .dock{gap:4px}
  .dock .steps{gap:0}
  .dock .btn{padding-inline:11px}
  .dock .copy{min-width:0;flex:1;max-width:39%}
  .dock .steps button{width:39px}
  .toolsRow .iconbtn{width:36px}
  .fold summary{font-size:16px}
}
@media(max-width:388px){
  :root{--pad:12px}
  .coverBody{width:54%}
  .coverActions .btn{padding:0 8px}
  .coverActions{gap:6px}
  .cuts button{font-size:13px}
  .bar{gap:10px}.tools{gap:5px}
  .tabs{gap:13px}
  .dock .btn{font-size:13px;padding-inline:8px;gap:5px}
  .dock .steps button{width:34px}
  .dock .num{min-width:34px;font-size:16px}
  .headRight .fromHere{padding:0 8px}.meta h2{font-size:21px}
  .panelHead .small,.imageBar .small{font-size:13px}
  .toolsRow .btn{padding:0 7px;font-size:13px}
  .toolsRow .iconbtn{width:30px}
  .capLine{gap:4px}.capLine button{padding-left:5px}
  .running{letter-spacing:0;gap:6px}.running span+span:before{margin-right:6px}
}
@media(max-height:540px){
  .cover{height:190px}.running{margin:6px 0 10px}
  #inkTitle{width:min(150px,33vw)}
  #rail{position:static;height:510px}
  .filter .tiers{margin-bottom:6px}
  #drawer .filter{display:grid;grid-template-columns:1fr 1fr}
  #drawer .tiers{grid-column:1/-1;grid-row:3}
  #drawer .filterLine{grid-column:1/-1}
  #drawer .tiers button{flex-direction:row;gap:3px}
  #drawer .filter{gap:5px}
  #movie{max-height:calc(100dvh - 126px);min-height:0}
  #cinema{max-height:100dvh}
  .playback{padding:6px 12px;flex-direction:row;flex-wrap:nowrap}
  .playback select{max-width:50%;font-size:14px}
}
@media(prefers-reduced-motion:reduce){*{transition:none!important}}
</style>
</head>
<body>
<a class="sr skip" href="#desk">跳至分镜</a>
<svg aria-hidden="true" style="position:absolute;width:0;height:0;overflow:hidden" xmlns="http://www.w3.org/2000/svg">
  <symbol id="i-play" viewBox="0 0 24 24"><path d="M6 4 20 12 6 20Z" fill="currentColor"/></symbol>
  <symbol id="i-film" viewBox="0 0 24 24"><rect x="3" y="7" width="18" height="14" rx="1"/><path d="M7 7l4-4m2 4 4-4M3 7V2h18v5M10 11v6l5-3Z"/></symbol>
  <symbol id="i-copy" viewBox="0 0 24 24"><rect x="8" y="8" width="13" height="13" rx="1.5"/><path d="M15 5V3H4L3 4v11h2"/></symbol>
  <symbol id="i-door" viewBox="0 0 24 24"><path d="M2 20h20M5 20V5m14 15V5M2 5h20M4 2h16M8 20V8h8v12M12 8v12m-2-6v1m4-1v1"/></symbol>
  <symbol id="i-axe" viewBox="0 0 24 24"><path d="M3 21 15 5l2 1L5 22ZM12 7l-2-1 3-4c2 4 5 6 9 6 0 4-2 7-5 8-1-3-2-5-4-6"/></symbol>
  <symbol id="i-split" viewBox="0 0 24 24"><path d="M9 4H3v16h6M15 4h6v16h-6M12 2v20M5.5 12H9m6 0h3.5"/></symbol>
  <symbol id="i-folder" viewBox="0 0 24 24"><path d="M2 19V5c0-1 .5-1.5 1.5-1.5H9l2.5 3H20q2 0 2 2V19q0 1.5-1.5 1.5h-17Q2 20.5 2 19ZM2 10h20"/></symbol>
  <symbol id="i-search" viewBox="0 0 24 24"><circle cx="10" cy="10" r="7"/><path d="m15.5 15.5 6 6"/></symbol>
  <symbol id="i-close" viewBox="0 0 24 24"><path d="m5 5 14 14M5 19 19 5"/></symbol>
  <symbol id="i-left" viewBox="0 0 24 24"><path d="M15 5 8 12l7 7"/></symbol>
  <symbol id="i-right" viewBox="0 0 24 24"><path d="m9 5 7 7-7 7"/></symbol>
  <symbol id="i-down" viewBox="0 0 24 24"><path d="m5 9 7 7 7-7"/></symbol>
  <symbol id="i-save" viewBox="0 0 24 24"><path d="M12 3v12m-5-5 5 5 5-5M3 15v5h18v-5"/></symbol>
  <symbol id="i-zoom" viewBox="0 0 24 24"><path d="M3 9V3h6m6 0h6v6M3 15v6h6m6 0h6v-6"/></symbol>
  <symbol id="i-list" viewBox="0 0 24 24"><path d="M8 5h13M8 12h13M8 19h13M3 5h1m-1 7h1m-1 7h1"/></symbol>
  <symbol id="i-ext" viewBox="0 0 24 24"><path d="M10 5H4v15h15v-6M12 12l9-9m-7 0h7v7"/></symbol>
</svg>
<header id="top" class="cover">
  <div class="coverArt"><img id="coverImage" loading="eager" fetchpriority="high" alt=""></div>
  <svg class="veins" viewBox="0 0 750 320" fill="none" stroke="currentColor" stroke-width=".7" aria-hidden="true">
    <defs><path id="ridge" d="M70 340Q186 312 210 304C275 292 282 315 346 279S432 249 482 217 539 222 557 191 608 105 684 85Q725 74 800 4"/></defs>
    <use href="#ridge"/><use href="#ridge" x="6" y="5"/><use href="#ridge" x="13" y="8"/><use href="#ridge" x="25" y="10"/><use href="#ridge" x="29" y="12"/><use href="#ridge" x="35" y="16"/><use href="#ridge" x="50" y="20"/><use href="#ridge" x="65" y="24"/><use href="#ridge" x="87" y="24"/><use href="#ridge" x="93" y="26"/><use href="#ridge" x="112" y="18"/><use href="#ridge" x="132" y="26"/>
  </svg>
  <div class="coverBody">
    <h1><span id="bookName" class="sr">劈山</span>
      <svg id="inkTitle" aria-hidden="true" viewBox="0 0 312 152" fill="currentColor">
        <defs>
          <filter id="dry" x="-8%" y="-10%" width="116%" height="125%" color-interpolation-filters="sRGB">
            <feTurbulence type="fractalNoise" baseFrequency=".28 .75" numOctaves="3" seed="42" result="rough"/>
            <feDisplacementMap in="SourceGraphic" in2="rough" scale="3.3" xChannelSelector="R" yChannelSelector="G"/>
          </filter>
        </defs>
        <g filter="url(#dry)" transform="translate(2 5) rotate(-6 142 75)">
          <path d="M36 14Q48 16 71 10L82 8Q88 8 94 15L84 25Q82 33 77 34L71 31 49 35Q41 61 8 72L22 61Q39 46 40 23ZM51 22 50 29 73 24 75 17Z" fill-rule="evenodd"/>
          <path d="M47 41Q55 42 74 36L85 41 79 53 80 56Q77 59 59 60L53 66Q49 64 49 55ZM58 47 59 54 70 51 72 44Z" fill-rule="evenodd"/>
          <path d="M107 0Q127 3 124 14L119 17Q112 14 107 0ZM87 22Q108 23 137 16L151 18 145 23Q99 30 94 28ZM97 29Q111 31 110 41L104 42ZM124 25 135 28 129 35 116 43Q123 31 124 25Z"/>
          <path d="M80 45Q104 43 148 36L158 39 156 42Q101 48 89 52ZM91 58Q115 55 137 50L148 54 144 57Q109 60 99 65Z"/>
          <path d="M109 42Q118 39 123 44L118 75 115 78 112 70 113 56Z"/>
          <path d="M17 81Q63 80 119 71L133 69Q144 71 147 80L139 87Q132 113 119 132L107 141 101 140 80 116 101 123Q112 124 125 81 73 86 35 94L19 89 12 82Z"/>
          <path d="M67 83Q84 85 88 92L76 107Q44 136 0 140L29 130 18 132Q65 111 67 83Z"/>
          <path d="M34 95Q61 88 80 87M93 122 107 129Q125 113 130 94M25 136 48 127M41 47 32 56" fill="none" stroke="currentColor" stroke-width="1.7"/>
          <path d="M214 9Q233 11 241 22L237 44Q234 65 228 111L216 111 219 52 218 21Z"/>
          <path d="M170 52Q184 54 189 65L182 104 226 99 274 97 276 106Q227 106 185 119L173 126Q162 121 162 109 170 103 172 70Z"/>
          <path d="M273 42Q287 44 295 57L292 68 289 102Q288 121 279 128L274 119Q270 109 274 76L274 55Z"/>
          <path d="M215 34 213 87 211 101M167 73 162 100M296 69 295 90M238 109 268 108M200 119 223 113" fill="none" stroke="currentColor" stroke-width="1.6"/>
        </g>
      </svg>
      <span hidden id="fallbackName" aria-hidden="true"></span><span class="cinnabar">导演<br>手册</span>
    </h1>
    <p id="stats" class="running"></p>
    <div class="coverActions">
      <button class="btn watch" id="watch" data-icon="play">观看成片</button>
      <button class="btn openTrials" data-icon="film" hidden>看试拍</button>
    </div>
  </div>
</header>
<nav class="mast" aria-label="关键场次与资料">
  <div class="wrap bar">
    <a class="home desktop" href="#top" aria-label="回到片头">
      <svg viewBox="0 0 44 36" fill="currentColor" aria-hidden="true"><path d="M2 29Q12 20 18 3L23 12 12 26 19 22 24 31 12 31ZM21 21 28 6 42 30 31 29 28 20 26 31 23 26 27 15Z"/><path d="M1 32Q17 30 43 33L20 34Z"/></svg>
      分镜台
    </a>
    <div class="cuts">
      <button data-pin="retreat" data-icon="door"><span><span class="prefix">门戏一 · </span>父拦子</span></button>
      <button data-pin="block" data-icon="door"><span><span class="prefix">门戏二 · </span>父拦杨戬</span></button>
      <button data-pin="strike" data-icon="axe">第二斧</button>
      <button class="compare" id="compare" data-icon="split">门戏对照</button>
    </div>
    <div class="tools">
      <button id="openFiles" data-icon="folder" aria-label="资料与播放"><span class="wide">资料</span></button>
    </div>
  </div>
</nav>
<main id="desk" tabindex="-1" class="wrap desk">
  <aside id="rail" aria-label="分镜索引">
    <div class="filter">
      <label class="search" data-icon="search"><input id="q" type="search" placeholder="镜号、人物、关键词" aria-label="查找镜号、人物或关键词" autocomplete="off" spellcheck="false" enterkeyhint="search"><kbd class="desktop" id="shortcut">/</kbd><button id="clearQ" data-icon="close" aria-label="清空搜索" hidden></button></label>
      <label class="selectBox"><select id="chapter" aria-label="按章节筛选"></select><svg class="ico" aria-hidden="true"><use href="#i-down"/></svg></label>
      <div class="filterLine"><span>付费优先级　<span id="count" aria-live="polite"></span></span><button id="reset" disabled>重置</button></div>
      <div id="tiers" class="tiers" role="group" aria-label="全片各档总时长，点击筛选"></div>
    </div>
    <div id="shotList" aria-label="镜头列表"></div>
  </aside>
  <section id="workspace">
    <div hidden id="none"><p>没有符合条件的镜头</p><button class="btn" id="resetAll">显示全部镜头</button></div>
    <article id="sheet" aria-labelledby="shotName">
      <div class="shotHead">
        <div>
          <div class="capLine"><span id="chapterName"></span><button id="playChapter" data-icon="play">看本章</button></div>
          <div class="meta" aria-live="polite"><span class="num code" id="code"></span><h2 id="shotName"></h2><span class="duration" id="timing"></span></div>
        </div>
        <div class="headRight">
          <div class="steps desktop"><button class="iconbtn prev" aria-label="上一镜" title="上一镜（←）" data-icon="left"></button><button class="iconbtn next" aria-label="下一镜" title="下一镜（→）" data-icon="right"></button></div>
          <button class="btn fromHere" data-icon="play">从此镜看</button>
          <button class="btn primary copy desktop" data-icon="copy">复制提示词</button>
        </div>
      </div>
      <div class="panes">
        <div class="visual">
          <div class="panelHead">
            <div class="tabs" role="group" aria-label="画面类型"><button id="photoTab">照片参考 <span class="num" id="photoCount"></span></button><button id="svgTab">矢量构图</button></div>
            <a class="small" id="save" data-icon="save" download><span>保存原图</span></a>
          </div>
          <figure>
            <div class="stage"><span class="placeholder" id="unavailable"></span><img id="mainImg" alt=""><button class="zoom" id="enlarge" data-icon="zoom" aria-label="查看大图"></button></div>
            <figcaption class="imageBar"><strong id="refTitle"></strong><button id="full" class="small" data-icon="zoom">查看大图</button></figcaption>
          </figure>
          <div id="strip" class="strip" role="group" aria-label="本镜参考图与构图"></div>
          <div class="refnote" id="refnote"></div>
          <div class="clipRow"><a class="small" id="clipView" data-icon="play" target="_blank" rel="noopener" aria-haspopup="dialog">看这一镜</a><small id="clipDesc">带声音 · 无字幕</small><a class="small" id="clipGet" data-icon="ext" target="_blank" rel="noopener">打开 MP4</a></div>
        </div>
        <section class="script" aria-label="镜头调度">
          <div class="panelHead"><h3 class="subhead">三拍调度</h3><span id="tierLabel"></span></div>
          <ol id="beats" class="beats"></ol>
          <dl class="notes">
            <div><dt>机位</dt><dd id="lens"></dd></div>
            <div><dt>对白</dt><dd id="lines"></dd></div>
            <div><dt>声音</dt><dd><span id="sound"></span><div class="sfx" id="sfx"></div></dd></div>
          </dl>
          <div class="cost" id="cost"><b>花费建议</b><p id="why"></p></div>
        </section>
      </div>
      <details class="fold" id="promptBox">
        <summary>完整中文提示词 <small id="promptLen"></small><svg class="ico" aria-hidden="true"><use href="#i-down"/></svg></summary>
        <div id="prompt"></div><div class="footActions"><button class="btn primary copy" data-icon="copy">复制提示词</button></div>
      </details>
      <div class="chapterNote" id="chapterNote"><b>本章意图</b><p id="theme"></p><button class="textbtn" id="again" data-icon="play">播放本章</button></div>
    </article>
  </section>
</main>
<div class="mobile dock" aria-label="选镜与复制">
  <button id="choose" class="btn choose" data-icon="list">选镜</button>
  <div class="steps"><button class="iconbtn prev" aria-label="上一镜" data-icon="left"></button><span class="num" id="mobileId"></span><button class="iconbtn next" aria-label="下一镜" data-icon="right"></button></div>
  <button class="btn primary copy" data-icon="copy">复制提示词</button>
</div>
<dialog id="drawer" aria-labelledby="drawerTitle">
  <div class="modalHead"><h2 id="drawerTitle">分镜索引</h2><button class="iconbtn close" data-icon="close" aria-label="关闭索引"></button></div>
</dialog>
<dialog id="library" aria-labelledby="libraryTitle">
  <div class="modalHead"><h2 id="libraryTitle">资料与播放</h2><button class="iconbtn close" data-icon="close" aria-label="关闭资料"></button></div>
  <div class="modalBody"><div class="fileList" id="fileList"></div></div>
</dialog>
<dialog id="compareBox" aria-labelledby="compareTitle">
  <div class="modalHead"><h2 id="compareTitle">同一扇门</h2><button class="iconbtn close" data-icon="close" aria-label="关闭对照"></button></div>
  <div class="compareBar">
    <div class="tabs" role="group" aria-label="门戏画面对照">
      <button data-pair="0">首帧</button><button data-pair="1">尾帧</button><button data-pair="2">矢量构图</button>
    </div>
    <span class="note">35 mm　室内正轴　机高 1.27 米</span>
  </div>
  <div class="duet" id="duet"></div>
</dialog>
<dialog id="gallery" class="dark" aria-labelledby="largeTitle">
  <div class="modalHead"><h2 id="largeTitle"></h2><button class="iconbtn close" data-icon="close" aria-label="关闭大图"></button></div>
  <div id="canvas"><img alt="" id="large"><p id="largeMsg" hidden></p></div>
  <p id="saveHelp" hidden></p>
  <div class="toolsRow">
    <button class="iconbtn" id="beforeImage" aria-label="上一张" data-icon="left"></button>
    <span class="num" id="picCount"></span>
    <button class="iconbtn" id="afterImage" aria-label="下一张" data-icon="right"></button>
    <button class="btn" id="magnify">放大</button>
    <a class="btn" id="saveLarge" data-icon="ext" rel="noopener" target="_blank">打开原图</a>
  </div>
</dialog>
<dialog class="dark" id="cinema" aria-labelledby="screenTitle">
  <div class="modalHead"><h2 id="screenTitle"></h2><button class="iconbtn close" data-icon="close" aria-label="关闭播放"></button></div>
  <video id="movie" controls playsinline preload="none" aria-label="视频播放器"></video>
  <div id="failed" hidden>未能播放，请检查本地视频或浏览器格式支持。<br><a id="external" target="_blank" rel="noopener">直接打开视频</a></div>
  <div class="playback"><select id="source" aria-label="切换成片、分章或试拍"></select><button id="locate" class="small" data-icon="list"><span>查看当前镜头</span></button></div>
</dialog>
<dialog class="dark" id="solo" aria-labelledby="soloTitle">
  <div class="modalHead"><h2 id="soloTitle"></h2><button class="iconbtn close" data-icon="close" aria-label="关闭单镜"></button></div>
  <video id="soloVideo" playsinline controls preload="none" aria-label="单镜动态分镜"></video>
  <div id="soloFoot"><span id="soloPath"></span><label><input type="checkbox" id="soloLoop"> 循环看动作</label><span id="soloHint">右键视频可另存，也可按镜号取文件。</span></div>
</dialog>
<dialog id="manual" aria-labelledby="copyTitle">
  <div class="modalHead"><h2 id="copyTitle">手动复制提示词</h2><button class="iconbtn close" data-icon="close" aria-label="关闭手动复制"></button></div>
  <div class="modalBody"><p>浏览器未允许自动复制。全文已选中，可按 Ctrl+C、⌘C 或长按复制。</p><textarea id="manualText" aria-label="本镜完整提示词" readonly></textarea><button class="textbtn" id="selectText">重新全选</button></div>
</dialog>
<div id="toast" role="status" hidden></div>
<noscript>请在允许本地 JavaScript 的浏览器打开本手册。</noscript>
<script id="story" type="application/json">%%STORY%%</script>
<script>
'use strict';
const $ = id => document.getElementById(id);
const all = (sel, root=document) => Array.from(root.querySelectorAll(sel));
const el = (tag, cls='', text) => {
  const node = document.createElement(tag);
  if (cls) node.className = cls;
  if (text != null) node.textContent = text;
  return node;
};
function icon(name) {
  const svg = document.createElementNS('http://www.w3.org/2000/svg','svg');
  const use = document.createElementNS(svg.namespaceURI,'use');
  svg.setAttribute('class','ico'); svg.setAttribute('aria-hidden','true');
  use.setAttribute('href','#i-'+name); svg.append(use);
  return svg;
}
function button(cls, label, action, glyph) {
  const b = el('button',cls,label);
  if (glyph) b.prepend(icon(glyph));
  b.onclick=action;
  return b;
}
const set = (id,text) => { $(id).textContent = text || ''; };
const flag = (element, value) => element.setAttribute('aria-pressed',String(!!value));
const pad = n => String(n).padStart(2,'0');
const tidy = n => String(Math.round(n*1000)/1000);
function stamp(t) {
  t = Math.max(0,Math.round(t*1000)/1000);
  const hh=Math.floor(t/3600), mm=Math.floor(t/60)%60, ss=Math.floor(t)%60;
  const tail = t % 1 ? tidy(t%1).slice(1) : '';
  return (hh ? pad(hh)+':' : '')+pad(mm)+':'+pad(ss)+tail;
}
const data = JSON.parse($('story').textContent);
const title = data.title || '劈山';
const shots = data.shots.slice().sort((a,b)=>a.start-b.start);
const byId = new Map(shots.map(s=>[String(s.id),s]));
const book = new Map((data.chapters || []).map(c=>[String(c.ch),c]));
for (const s of shots) if (!book.has(String(s.ch))) book.set(String(s.ch),{ch:s.ch,title:s.chapter,start:s.start});
const chapters = [...book.values()].sort((a,b)=>a.start-b.start);
const total = Math.max(...shots.map(s=>s.start+s.dur));
const rankNames = {A:'最值得',B:'有余量',C:'可省'};
const pins = {};
for (const [act,id] of Object.entries({retreat:'0205',block:'1903',strike:'1706'})) {
  pins[act] = shots.find(s=>s.act===act) || byId.get(id);
}
const isDoor = s => !!s && [pins.retreat,pins.block].includes(s);
const chFor = s => book.get(String(s.ch));
const chName = c => '第 '+pad(c.ch)+' 章　'+c.title;
const refName = key => data.refnames?.[key] || key;
const seconds = list => list.reduce((a,s)=>a+s.dur,0);
function safePath(raw) {
  if (typeof raw !== 'string') return '';
  const path = raw.trim().replace(/\\/g,'/');
  if (!path || path[0]==='/' || /[:\u0000-\u001f]/.test(path)) return '';
  try {
    const url = new URL(path,location.href);
    if (url.protocol!==location.protocol || url.host!==location.host) return '';
    return path;
  } catch {return '';}
}
const local = arr => (Array.isArray(arr) ? arr : []).filter(a=>a && safePath(a.url)).map(a=>({title:String(a.title || a.url),url:safePath(a.url)}));
const trials = local(data.flow);
const links = local(data.links);
const mobile = matchMedia('(max-width:840px)');
let shown = shots, tier = '', current = byId.get(location.hash.slice(1)) || shots[0];
let assets=[], pick=0, lastPhoto=0, toastTimer;
const rail=$('rail'), drawer=$('drawer'), list=$('shotList'), query=$('q');
const sources = [{title:'成片 · '+title,url:'劈山.mp4',type:'film',start:0}];
for (const c of chapters) sources.push({title:chName(c),url:'分章/'+pad(c.ch)+'.mp4',type:'chapter',start:c.start,ch:c.ch});
for (const t of trials) sources.push({...t,type:'trial',title:'试拍 · '+t.title});
const trialIndex = chapters.length+1;
const sfxNames = {chop:'劈柴',swing:'破风',wood:'木撞',bell:'莲灯铃',water:'涌水',drip:'水滴',step:'脚步',creak:'木门',knock:'敲门',hit:'闷撞',rumble:'地动',split:'山裂',crack:'碎石',chain:'铁链',metal:'金铁顿地',sword:'兵刃交锋',hammer:'打铁',bow:'箭响',paper:'翻纸',cloth:'衣料',rope:'绳索',scrape:'刮擦',flame:'入火',gong:'远锣',bowl:'碗触木',plate:'推盘',wind:'风声',cough:'咳嗽'};
function notify(message) {
  clearTimeout(toastTimer);set('toast',message);
  $('toast').hidden=false;
  toastTimer=setTimeout(()=>$('toast').hidden=true,2200);
}
function dismiss(dialog) {
  if (dialog.open) dialog.close();
}
function open(dialog) {
  if (!dialog.open) dialog.showModal();
  dialog.scrollTop=0;
}
function topOfDesk() {
  const y = $('desk').getBoundingClientRect().top + scrollY - document.querySelector('.mast').offsetHeight;
  window.scrollTo(0,y);
}
function updateLocation(s) {
  if (!s || location.hash==='#'+s.id) return;
  try {history.replaceState(null,'','#'+s.id);} catch {}
}
function setCover() {
  document.title=title+' · 导演手册';
  set('bookName',title);
  if (title!=='劈山') {
    $('inkTitle').style.display='none';$('fallbackName').hidden=false;
    set('fallbackName',title);
  }
  const opts = [...new Set(['STRIKE','GATE',shots[0].refs?.[0]].filter(Boolean))];
  const cover=$('coverImage');
  function tryImage(){
    const key=opts.shift();
    if (key) cover.src='参考图/'+encodeURIComponent(key)+'.png';
    else cover.hidden=true;
  }
  cover.onerror=tryImage;tryImage();
  for (const [value,label] of [[chapters.length,' 章'],[shots.length,' 镜'],[stamp(total),'']]) {
    const span=el('span');span.append(el('b','',value),label);$('stats').append(span);
  }
  $('watch').onclick=()=>play(0);
  for (const b of all('.openTrials')) {
    b.hidden=!trials.length;
    b.onclick=()=>play(trialIndex);
  }
  for (const b of all('[data-pin]')) {
    const s=pins[b.dataset.pin];
    if (!s) {b.hidden=true;continue;}
    b.title=s.id+'　'+s.name+'　'+stamp(s.start);
    b.onclick=()=>jump(s);
  }
  $('compare').hidden=!(pins.retreat && pins.block);
  $('compare').onclick=()=>{showPair(1);open($('compareBox'));};
  for (const b of all('[data-pair]')) b.onclick=()=>showPair(+b.dataset.pair);
  $('openFiles').onclick=()=>open($('library'));
}

// The same list is moved into a modal drawer on narrow screens.
const normalize = text=>String(text??'').normalize('NFKC').toLowerCase().trim();
const searchable = shots.map(s=>normalize([
  s.id,s.name,s.chapter,chFor(s).tag,s.lens,...s.beats,s.sound,
  ...(s.lines||[]).flatMap(l=>[l.role,l.text]),
  ...(s.refs||[]).flatMap(r=>[r,refName(r)]),s.why,s.refnote
].join(' ')));
const promptText=shots.map(s=>normalize(s.prompt));
function filterIndex(selectFirst=false) {
  const q=normalize(query.value), chapter=$('chapter').value;
  const exact = q.match(/^(\d{1,2})[-.\/](\d\d?)$/);
  const tokens = exact ? [pad(exact[1])+pad(exact[2])] : q.split(/\s+/);
  if (/^\d{3}$/.test(q) && byId.has('0'+q)) tokens[0]='0'+q;
  // A four-digit number is a shot ID, even when another shot refers to it in a note.
  const matches = (s,i,includePrompt) => (!chapter || chapter===String(s.ch)) && (!tier || s.tier===tier)
    && tokens.every(t=>/^\d{4}$/.test(t) ? String(s.id)===t : searchable[i].includes(t)||(includePrompt&&promptText[i].includes(t)));
  shown=shots.filter((s,i)=>matches(s,i,false));
  if (!shown.length && q) shown=shots.filter((s,i)=>matches(s,i,true));
  $('shortcut').hidden=!!query.value;$('clearQ').hidden=!query.value;
  $('reset').disabled=!(tier||chapter||query.value);
  set('count',shown.length+' 镜');
  for (const b of all('[data-tier]')) flag(b,b.dataset.tier===tier);
  const content=document.createDocumentFragment();
  let last, section;
  for (const s of shown) {
    if (last!==s.ch) {
      last=s.ch;
      const head=el('div','groupLine');
      head.append(el('span','num',pad(s.ch)),el('b','',chFor(s).title));
      section=el('section');section.append(head);content.append(section);
    }
    const row=button('row','',()=>choose(s,true));row.dataset.id=s.id;
    row.setAttribute('aria-label',s.id+' '+s.name+'，'+s.dur+' 秒，'+s.tier+' 档');
    row.title=s.name+'　'+stamp(s.start);
    row.append(el('span','num',s.id),el('span','ttl',s.name),el('span','dur',s.dur+'″'),el('span','rank '+s.tier,s.tier));
    section.append(row);
  }
  if (!shown.length) content.append(button('textbtn','没有匹配的镜头，清除筛选',()=>reset()));
  list.replaceChildren(content);
  list.scrollTop=0;
  const item=(!selectFirst && shown.includes(current)) ? current : shown[0];
  choose(item);
  if (selectFirst && item) updateLocation(item);
}
function reset(target) {
  query.value='';$('chapter').value='';tier='';
  if (target) current=target;
  filterIndex(!target);
}
function revealRow() {
  const row=list.querySelector('[aria-current=true]');
  if (!row || !list.clientHeight) return;
  const bounds=list.getBoundingClientRect(), pos=row.getBoundingClientRect();
  const header=list.querySelector('.groupLine')?.offsetHeight || 0;
  if (pos.top < bounds.top+header || pos.bottom>bounds.bottom) {
    const group=row.parentElement.getBoundingClientRect();
    const headroom=pos.bottom-group.top;
    list.scrollTop+=(headroom<=bounds.height*.83 ? group.top : pos.top-Math.max(header+2,(bounds.height-pos.height)*.42))-bounds.top-1;
  }
}
function choose(shot, navigate=false) {
  if (navigate) dismiss(drawer);
  const hadVector = assets[pick]?.vector;
  current=shot;
  $('none').hidden=!!current;$('sheet').hidden=!current;
  const idx=shown.indexOf(current);
  for (const b of all('.prev')) b.disabled=idx<1;
  for (const b of all('.next')) b.disabled=idx<0||idx>=shown.length-1;
  for (const b of all('.copy')) b.disabled=!current?.prompt;
  for (const b of all('[data-pin]')) b.setAttribute('aria-current',String(!!current && pins[b.dataset.pin]===current));
  set('mobileId',current?.id||'—');
  if (!current) return;
  const active=list.querySelector('[aria-current=true]');
  if (active) active.removeAttribute('aria-current');
  list.querySelector('[data-id="'+shot.id+'"]')?.setAttribute('aria-current','true');
  revealRow();
  renderShot(shot);
  loadStrip(shot,!!hadVector);
  if (navigate) {
    topOfDesk();
    updateLocation(shot);
  }
}
function jump(shot) {
  if (!shot) return;
  dismiss(drawer);
  reset(shot);
  if (assets[0] && !assets[0].vector) showAsset(0);
  updateLocation(shot);
  topOfDesk();
}
function step(by) {
  const s=shown[shown.indexOf(current)+by];
  if (s) choose(s,true);
}
function initIndex() {
  $('chapter').add(new Option('全部章节　'+chapters.length+' 章',''));
  for (const c of chapters) $('chapter').add(new Option(chName(c),c.ch));
  for (const k of ['','A','B','C']) {
    const part=k?shots.filter(s=>s.tier===k):shots;
    const label=k?k+' '+rankNames[k]:'全部';
    const b=button('','',()=>{tier= tier===k ? '' : k;filterIndex(true);});
    b.dataset.tier=k;
    const head=el('b');
    if (k) head.append(el('em',k,k),' '+rankNames[k]);
    else head.append('全部');
    b.title=label+' · 全片 '+part.length+' 镜 · '+tidy(seconds(part))+' 秒';
    b.setAttribute('aria-label',b.title);
    b.append(head,el('time','',stamp(seconds(part))));
    $('tiers').append(b);
  }
  $('chapter').onchange=()=>filterIndex(true);
  query.oninput=e=>{if (!e.isComposing) filterIndex(true);};
  query.oncompositionend=()=>filterIndex(true);
  query.onkeydown=e=>{
    if (e.isComposing) return;
    if (e.key==='Enter' && shown.length) {query.blur();choose(shown[0],true);}
    if (e.key==='Escape' && query.value) {e.preventDefault();$('clearQ').click();}
  };
  $('clearQ').onclick=()=>{query.value='';filterIndex();query.focus();};
  $('reset').onclick=$('resetAll').onclick=()=>reset();
  for (const b of all('.next')) b.onclick=()=>step(1);
  for (const b of all('.prev')) b.onclick=()=>step(-1);
  $('choose').onclick=()=>{
    drawer.append(rail);open(drawer);revealRow();
  };
  drawer.addEventListener('close',()=>{if(!drawer.open){$('desk').prepend(rail);revealRow();}});
  mobile.addEventListener('change',()=>{if (!mobile.matches) dismiss(drawer);requestAnimationFrame(revealRow);});
  window.addEventListener('hashchange',()=>{
    const s=byId.get(location.hash.slice(1));
    if (s) jump(s);
  });
  filterIndex();
  if (byId.has(location.hash.slice(1))) requestAnimationFrame(topOfDesk);
}
function renderShot(s) {
  const c=chFor(s);
  set('chapterName',chName(c));set('code',s.id);set('shotName',s.name);
  $('clipView').href=$('clipGet').href='单镜/'+s.id+'.mp4';
  set('clipDesc',tidy(s.dur)+' 秒 · 有声无字');
  $('clipView').onclick=e=>{
    if(e.ctrlKey||e.metaKey||e.shiftKey||e.altKey)return;
    e.preventDefault();
    const v=$('soloVideo');set('soloTitle',s.id+'　'+s.name);set('soloPath','单镜/'+s.id+'.mp4');
    v.src='单镜/'+s.id+'.mp4';v.loop=$('soloLoop').checked;open($('solo'));v.play().catch(()=>{});
  };
  $('clipView').setAttribute('aria-label','单独看 '+s.id+' '+s.name+' 的动态分镜');
  $('clipGet').setAttribute('aria-label','在新页打开 '+s.id+' '+s.name+' 的 MP4 文件');
  $('timing').replaceChildren(el('time','',stamp(s.start)+' – '+stamp(s.start+s.dur)),'　'+tidy(s.dur)+' 秒');
  $('tierLabel').className=s.tier;
  $('tierLabel').replaceChildren(el('b','rank',s.tier),' '+rankNames[s.tier]);
  $('beats').replaceChildren(...s.beats.map((text,i)=>{
    const li=el('li');li.append(el('b','',['前','中','后'][i]),el('span','',text));return li;
  }));
  set('lens',s.lens);set('sound',s.sound);set('why',s.why);
  $('cost').hidden=!s.why;
  $('lines').replaceChildren(...(s.lines||[]).map(line=>{
    const role=el('span','',line.role+' ');
    role.append(el('time','','+'+tidy(line.at)+'″'));
    const row=el('div','speech');row.append(role,el('p','',line.text));return row;
  }));
  if (!s.lines?.length) $('lines').append(el('span','note','无对白'));
  $('sfx').replaceChildren(...(s.sfx||'').trim().split(/\s+/).filter(Boolean).map(token=>{
    const [effect,at]=token.split('@');
    return el('span','',(sfxNames[effect]||effect)+' +'+tidy(Number(at))+'″');
  }));
  $('refnote').hidden=!s.refnote;
  $('refnote').replaceChildren(el('b','','用图'),s.refnote||'');
  set('prompt',s.prompt);set('promptLen',s.prompt?Array.from(s.prompt).length+' 字':'尚未提供');
  $('promptBox').hidden=!s.prompt;
  set('theme',c.theme);$('chapterNote').hidden=!c.theme;
  $('playChapter').onclick=$('again').onclick=()=>play(chapters.indexOf(c)+1);
  document.querySelector('.fromHere').onclick=()=>play(0,s.start);
}
function refsFor(s) {
  const refs = s.refs || [];
  return refs.map((key,i)=>{
    const file=encodeURIComponent(key);
    const label=isDoor(s) && i<2 ? (i ? '尾帧' : '首帧') : '图 '+(i+1);
    return {name:refName(key),role:label,src:'参考图/'+file+'.png',preview:'预览/'+file+'.jpg',file:key+'.png'};
  }).concat({name:s.id+' · '+s.name,role:'矢量构图',src:'构图/'+s.id+'.svg',preview:'构图/'+s.id+'.jpg',file:s.id+'.svg',vector:true});
}
function bindSave(link,item) {
  link.href=item.src;link.title=item.file;link.hidden=false;
  if (link.id==='saveLarge') {
    link.textContent=item.vector?'打开 SVG':'打开原图';
    link.prepend(icon('ext'));
  } else {
    link.download=item.file;
    // Local file origins are opaque in Chromium. Preserve the original and the user's place.
    link.onclick=event=>{
      if (location.protocol!=='file:' || event.ctrlKey || event.metaKey || event.shiftKey) return;
      event.preventDefault();enlarge(assets,pick,true);
    };
  }
}
function picture(img,item,preview=false,onMissing=()=>{}) {
  img.hidden=false;img.alt=item.role+' · '+item.name;
  img.onerror=()=>{
    if (preview) {
      preview=false;img.src=item.src;
    } else {
      img.onerror=null;img.hidden=true;img.removeAttribute('src');onMissing();
    }
  };
  img.src=preview?item.preview:item.src;
}
function loadStrip(s,vector) {
  assets=refsFor(s);lastPhoto=0;
  set('photoCount',String(assets.length-1));$('photoTab').disabled=assets.length===1;
  $('strip').replaceChildren(...assets.map((item,i)=>{
    const b=button('thumb','',()=>showAsset(i));
    const mini=el('span','mini'),thumb=el('img');
    thumb.alt='';thumb.decoding='async';
    picture(thumb,item,true);
    mini.append(thumb);
    const desc=item.vector ? '构图' : (isDoor(s)?item.role+' · ':'')+item.name;
    b.title=item.role+' · '+item.name;
    b.setAttribute('aria-label',b.title);
    b.append(mini,el('span','desc',desc));
    return b;
  }));
  showAsset(vector?assets.length-1:0);
}
function showAsset(i) {
  const item=assets[i]; if (!item) return;
  pick=i;if (!item.vector) lastPhoto=i;
  flag($('photoTab'),!item.vector);flag($('svgTab'),!!item.vector);
  all('.thumb',$('strip')).forEach((node,n)=>flag(node,i===n));
  set('unavailable','');
  $('save').querySelector('span').textContent=item.vector?'保存 SVG':'保存原图';
  bindSave($('save'),item);
  $('enlarge').disabled=false;$('full').hidden=false;
  $('refTitle').replaceChildren(el('span','num',item.role),item.name);
  picture($('mainImg'),item,false,()=>{
    set('unavailable','未找到 '+item.src);$('save').hidden=true;$('full').hidden=true;$('enlarge').disabled=true;
  });
}
let gallery=[], viewing=0, syncMain=false;
function enlarge(items,index,sync=false) {
  gallery=items;syncMain=sync;view(index);open($('gallery'));
}
function zoom(yes) {
  $('canvas').classList.toggle('enlarged',yes);
  set('magnify',yes?'适应':'放大');
  if (yes) {
    const panel=$('canvas');
    panel.scrollTop=(panel.scrollHeight-panel.clientHeight)/2;
    panel.scrollLeft=(panel.scrollWidth-panel.clientWidth)/2;
  }
}
function view(i) {
  viewing=(i+gallery.length)%gallery.length;
  const item=gallery[viewing];zoom(false);
  set('largeTitle',item.role+'　'+item.name);
  set('picCount',pad(viewing+1)+' / '+pad(gallery.length));
  bindSave($('saveLarge'),item);
  $('saveHelp').hidden=location.protocol!=='file:';
  $('saveHelp').replaceChildren(el('b','',item.file),item.vector?'打开 SVG 后可按 Ctrl+S 或 ⌘S 保存':'右键图片另存为，手机长按图片保存');
  $('largeMsg').hidden=true;$('magnify').hidden=false;
  picture($('large'),item,false,()=>{
    set('largeMsg','未找到 '+item.src);$('largeMsg').hidden=false;
    $('saveHelp').hidden=$('saveLarge').hidden=$('magnify').hidden=true;
  });
  if (syncMain && pick!==viewing) showAsset(viewing);
}
function showPair(which) {
  for (const b of all('[data-pair]')) flag(b,+b.dataset.pair===which);
  const doors=[pins.retreat,pins.block];
  const pair=doors.map((s,i)=>{
    const items=refsFor(s), item=items[which===2 ? items.length-1 : Math.min(which,Math.max(items.length-2,0))];
    return {...item,name:(i?'父拦杨戬':'父拦子')+' · '+item.name};
  });
  $('duet').replaceChildren(...doors.map((s,i)=>{
    const panel=el('section'), art=button('stage','',()=>enlarge(pair,i));
    const img=el('img');
    picture(img,pair[i],false,()=>art.append(el('span','placeholder','未找到 '+pair[i].src)));
    art.append(img);
    const head=el('h3');head.append(el('span','num',s.id),s.name);
    const ctx=el('p','',which===2 ? s.lens : s.beats[which===0?0:2]);
    const cmds=el('div','rowCmd');
    cmds.append(button('textbtn','定位 '+s.id,()=>{dismiss($('compareBox'));jump(s);showAsset(which===2?assets.length-1:which);},'list'),
      button('textbtn','从 '+stamp(s.start)+' 看',()=>play(0,s.start),'play'));
    panel.append(art,head,ctx,cmds);return panel;
  }));
}
function initGallery() {
  $('photoTab').onclick=()=>showAsset(lastPhoto);
  $('svgTab').onclick=()=>showAsset(assets.length-1);
  $('mainImg').onclick=$('enlarge').onclick=$('full').onclick=()=>enlarge(assets,pick,true);
  $('magnify').onclick=$('large').onclick=()=>zoom(!$('canvas').classList.contains('enlarged'));
  $('beforeImage').onclick=()=>view(viewing-1);$('afterImage').onclick=()=>view(viewing+1);
  $('gallery').onclose=()=>{$('large').onerror=null;$('large').removeAttribute('src');gallery=[];};
}
// All video modes use one player. Chapter time is local, the shot index is global.
const movie=$('movie'), screenBox=$('cinema');
let playing, liveShot, session=0;
function activeShot() {
  if (!playing || !['film','chapter'].includes(playing.type)) return null;
  const t=playing.start+movie.currentTime;
  let found=null;
  for (const s of shots) {
    if (s.start>t) break;
    if (playing.type==='film'||s.ch===playing.ch) found=s;
  }
  return found;
}
function followTime() {
  const now=activeShot();
  if (now===liveShot) return;
  liveShot=now;
  $('locate').hidden=!now;
  if (now) $('locate').querySelector('span').textContent='查看 '+now.id+' · '+now.name;
}
function play(i,at=0) {
  const entry=sources[i];if(!entry) return;
  const id=++session;
  movie.pause();playing=entry;liveShot=null;
  $('source').value=String(i);$('failed').hidden=true;$('locate').hidden=true;
  set('screenTitle',entry.title);
  $('external').href=entry.url+(at?'#t='+at:'');
  movie.hidden=false;
  open(screenBox);
  movie.onloadedmetadata=()=>{
    if (id!==session) return;
    if (at>0 && Math.abs(movie.currentTime-at)>.04) movie.currentTime=at;
    followTime();
  };
  movie.onerror=()=>{
    if (id!==session || !movie.error) return;
    $('failed').hidden=false;movie.hidden=true;$('locate').hidden=true;
  };
  movie.src=entry.url;
  if (at) {try {movie.currentTime=at;} catch { /* loadedmetadata retries on older browsers. */ }}
  movie.play().catch(()=>{ /* Browser may require a second tap on its native controls. */ });
}
function initVideo() {
  $('soloLoop').onchange=()=>$('soloVideo').loop=$('soloLoop').checked;
  $('solo').addEventListener('close',()=>{const v=$('soloVideo');v.pause();v.removeAttribute('src');v.load();});
  const groupNames={film:'成片',chapter:'分章',trial:'试拍',extra:'其他视频'};
  for (const file of links) if (/\.(mp4|mov|m4v|webm|ogv)(?:$|[?#])/i.test(file.url) && !sources.some(s=>s.url===file.url))
    sources.push({...file,type:'extra'});
  for (const [type,label] of Object.entries(groupNames)) {
    const group=el('optgroup');group.label=label;
    sources.forEach((s,i)=>{if(s.type===type) group.append(new Option(s.title,i));});
    if (group.children.length) $('source').append(group);
  }
  const files=$('fileList');
  const videoLink=(label,i)=>button('',label,()=>{dismiss($('library'));play(i);},'film');
  files.append(videoLink('观看成片 · '+stamp(total),0));
  trials.forEach((t,i)=>files.append(videoLink('试拍 · '+t.title,trialIndex+i)));
  for (const file of links) {
    const n=sources.findIndex(s=>s.url===file.url);
    if (n>=0) files.append(videoLink(file.title,n));
    else {
      const a=el('a');
      a.href=file.url;a.target='_blank';a.rel='noopener';
      a.append(icon('folder'),el('span','',file.title),icon('ext'));files.append(a);
    }
  }
  $('source').onchange=()=>play(+$('source').value);
  movie.ontimeupdate=movie.onseeked=followTime;
  $('locate').onclick=()=>{
    const s=activeShot();if(!s)return;
    dismiss(screenBox);dismiss($('compareBox'));jump(s);
  };
  screenBox.addEventListener('close',()=>{
    if (screenBox.open) return;
    ++session;playing=null;movie.onloadedmetadata=movie.onerror=null;
    movie.pause();movie.removeAttribute('src');movie.load();
  });
}
function copySelection(raw) {
  const tmp=el('textarea'),focus=document.activeElement;
  tmp.value=raw;tmp.readOnly=true;
  tmp.style.cssText='position:fixed;top:0;left:0;opacity:0;pointer-events:none;font-size:16px';
  document.body.append(tmp);
  try {
    tmp.focus({preventScroll:true});tmp.select();tmp.setSelectionRange(0,raw.length);
    return document.execCommand('copy');
  } catch {return false;}
  finally {tmp.remove();focus?.focus({preventScroll:true});}
}
async function copyPrompt() {
  const s=current;if (!s?.prompt) return;
  let copied=false;
  try {await navigator.clipboard.writeText(s.prompt);copied=true;}
  catch {copied=copySelection(s.prompt);}
  if (copied) notify(s.id+' · 已复制完整提示词');
  else {
    $('manualText').value=s.prompt;
    set('copyTitle',s.id+' · 手动复制提示词');
    open($('manual'));selectText();
  }
}
function selectText() {
  const t=$('manualText');t.focus();t.select();t.setSelectionRange(0,t.value.length);
}
function initControls() {
  for (const node of all('[data-icon]')) node.prepend(icon(node.dataset.icon));
  for (const b of all('.close')) b.onclick=()=>dismiss(b.closest('dialog'));
  for (const dlg of all('dialog')) {
    dlg.addEventListener('click',e=>{
      if(e.target!==dlg)return;
      const r=dlg.getBoundingClientRect();
      if (e.clientX<r.left || e.clientX>r.right || e.clientY<r.top || e.clientY>r.bottom) dismiss(dlg);
    });
  }
  for (const b of all('.copy')) b.onclick=copyPrompt;
  $('selectText').onclick=selectText;
  document.addEventListener('keydown',e=>{
    if (e.isComposing || e.ctrlKey || e.metaKey || e.altKey || e.shiftKey) return;
    const n=e.key==='ArrowLeft'?-1:e.key==='ArrowRight'?1:0;
    if ($('gallery').open && n) {e.preventDefault();view(viewing+n);return;}
    if (document.querySelector('dialog[open]') || /^(INPUT|TEXTAREA|SELECT|VIDEO)$/.test(e.target.tagName)) return;
    if (n && current) {e.preventDefault();step(n);}
    if (e.key==='/') {
      e.preventDefault();if(mobile.matches)$('choose').click();
      query.focus();query.select();
    }
  });
}
initControls();setCover();initGallery();initVideo();initIndex();
</script>
</body>
</html>
'''


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="生成可从本地双击打开的《劈山》导演手册")
    parser.add_argument("data", type=Path, help="分镜数据 JSON")
    parser.add_argument("html", type=Path, help="导演手册 HTML 的输出路径")
    args = parser.parse_args()
    count = build(args.data, args.html)
    print(f"{count} 镜 · {args.html}")

