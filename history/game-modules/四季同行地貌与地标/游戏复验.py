"""Run the actual game client against the bundled, memory-only service."""
from 本机取证 import *
from time import monotonic
def until(page,condition,limit=25):
    end=monotonic()+limit
    while monotonic()<end:
        if page.evaluate(condition):return
        page.wait_for_timeout(60)
    raise AssertionError(condition)
def run():
    target=LOG/'S17/原客户端'
    target.mkdir(exist_ok=True)
    shots=[]
    with local() as (base,p,errors):
        p.set_default_timeout(18000)
        p.goto(base,wait_until='domcontentloaded')
        p.locator('[data-mode="solo"]').click()
        p.locator('[data-preset="standard"]').click()
        until(p,'globalThis.seasonsPerformance?.snapshot().branch')
        p.locator('#practice-btn:enabled').click()
        p.locator('#game-screen').wait_for(state='visible')
        until(p,'globalThis.seasonsPerformance.snapshot().terrain?.builds>0')
        print(p.locator('#stage-hud').inner_text(),p.locator('#run-clock').inner_text(),flush=True)
        for w,h in [(1280,720),(1024,600),(1600,900)]:
            p.set_viewport_size({'width':w,'height':h})
            p.locator('#game-menu-btn').click()
            p.locator('#rest-controls-btn').click()
            for quality in ['full','performance']:
                if quality=='performance':
                    p.locator('#game-menu-btn').click()
                    p.locator('#rest-controls-btn').click()
                p.locator('#quality-mode').select_option(quality)
                p.locator('button.primary-button[data-close="controls-modal"]').click()
                p.locator('#resume-run:enabled').click()
                p.locator('#game-menu-modal').wait_for(state='hidden')
                prev=p.evaluate('seasonsPerformance.snapshot().frames')
                until(p,f"seasonsPerformance.snapshot().quality==='{quality}' && seasonsPerformance.snapshot().frames>=Math.min(300,{prev}+3)")
                p.screenshot(path=str(target/f'{w}-{quality}.png'))
                stats=p.evaluate('seasonsPerformance.snapshot()')
                assert stats['branch'] and stats['terrain']['builds']>0
                print(w,h,quality,stats['terrain'],flush=True)
                shots.append(dict(width=w,height=h,quality=quality,terrain=stats['terrain'],branch=stats['branch'],resumed=True))
        p.set_viewport_size({'width':1280,'height':720})
        # Real keyboard events with the default pair. Only the independent walk page controls the encounter.
        if '中央营地' in p.locator('#stage-hud').inner_text():
            p.keyboard.down('w')
            try:until(p,"!document.getElementById('stage-hud').innerText.includes('中央营地')",10)
            finally:p.keyboard.up('w')
        p.screenshot(path=str(target/'离营.png'))
        p.keyboard.down('d')
        try:
            past=p.evaluate('seasonsPerformance.snapshot().terrain.builds')
            until(p,f"seasonsPerformance.snapshot().terrain.builds>{past} || !document.getElementById('stage-hud').innerText.includes('春')",6)
        finally:p.keyboard.up('d')
        p.screenshot(path=str(target/'向东.png'))
        p.locator('#game-menu-btn').click()
        p.locator('#game-menu-modal').wait_for(state='visible')
        assert not errors,errors
        save(target/'回归.json',dict(views=shots,mode='solo with AI',hud=p.locator('#stage-hud').inner_text(),clock=p.locator('#run-clock').inner_text(),errors=errors))
        print('PASS real client',flush=True)
if __name__=='__main__':run()

