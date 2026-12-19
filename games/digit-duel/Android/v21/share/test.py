import json,zipfile
from playwright.sync_api import sync_playwright
with sync_playwright() as p:
 b=p.chromium.launch();origin='http://localhost';old=json.dumps(dict(version=1,games=[dict(id='old',rounds=[],phase='end',outcome='abandoned')]))
 for case in ['continue','stop','giveup','player']:
  html=zipfile.ZipFile('DigitDuel-Share-2.2.apk').read('assets/index.html');assert not __import__('re').search(rb'[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}', html)
  ctx=b.new_context(viewport={'width':360,'height':728} if case=='stop' else {'width':1280,'height':800},storage_state={'cookies':[],'origins':[{'origin':origin,'localStorage':[{'name':'digit-duel.v1','value':old}]}]});page=ctx.new_page();page.set_default_timeout(4000);page.route('**/*',lambda r:r.fulfill(body=html,content_type='text/html; charset=utf-8'));page.goto(origin);page.on('pageerror',lambda e:print(e));click=page.click
  if case!='stop':page.fill('#startupSecret','0123')
  click('#startPlaying');click('#openRecords');click('#tabHistory2');assert page.locator('#history article').count()==0;click('#closeDrawer');assert page.evaluate('localStorage.getItem("digit-duel.v1")')==old
  secret=page.evaluate('g.computerSecret');miss=(secret+1)%10000
  def guess(n):
   for digit in '%04d'%n:click('[data-k="'+digit+'"]')
   click('#submitGuess')
  if case=='player':guess(secret)
  else:
   guess(miss)
   if case=='stop':click('[data-feedback="4"]')
   page.wait_for_selector('#winChoice');assert 'computerAnswer' not in page.evaluate('safeGame(g)');assert not page.is_visible('#ending');page.reload();page.wait_for_selector('#winChoice')
   if case=='stop':click('#finishNow')
   else:
    click('#playOn');guess(miss);page.reload();page.wait_for_selector('#giveUp');assert 'computerAnswer' not in page.evaluate('safeGame(g)');assert page.evaluate('g.rounds.length')==2
    if case=='continue':guess(secret)
    else:click('#giveUp');click('#askYes')
  page.wait_for_selector('#ending');data=page.evaluate('safeGame(g)');print(case,page.inner_text('#finalCounts'),data['outcome']);assert data['playerGuesses']==dict(player=1,continue_=3,stop=1,giveup=2)[case+'_' if case=='continue' else case];assert data['computerGuesses']==int(case!='player');assert data['outcome']==('player' if case=='player' else 'computer');assert data['playerSolved']==(case in ['player','continue']);click('#endClose');click('#openRecords');click('#tabHistory2');assert str(data['playerGuesses'])+' 次' in page.inner_text('#history');ctx.close()
 b.close()
