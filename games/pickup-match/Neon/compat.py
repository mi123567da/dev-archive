from pathlib import Path
import json
from playwright.sync_api import sync_playwright,expect
root=Path(__file__).resolve().parent
before=root.parent/'取件码消消乐-优化版.html'
after=root.parent/'取件码消消乐-Neon版.html'
backup=root/'playwright'/'previous-release.json'
with sync_playwright() as p:
    browser=p.chromium.launch(channel='chrome')
    context=browser.new_context(offline=True,viewport={'width':390,'height':844},is_mobile=True,has_touch=True,color_scheme='light',reduced_motion='reduce')
    page=context.new_page()
    page.set_default_timeout(4200)
    page.goto(before.as_uri())
    page.click('#openAdd')
    page.fill('#paste','【京东】请凭 6-9-0128 取件，地址：东门驿站。\n【顺丰】取件码 426521，已送达西门快递柜。')
    page.click('#addGo')
    page.locator('.grab').first.click()
    expect(page.locator('#doneN')).to_have_text('1')
    page.click('#settingsBtn')
    with page.expect_download() as d:
        page.click('#exportBtn')
    d.value.save_as(backup)
    items=json.loads(backup.read_text(encoding='utf8'))['items']
    assert len(items)==2 and sum(i['done'] for i in items)==1
    print('Previous release exported 1 pending, 1 collected using mock data.')
    if after.is_file():
        target=browser.new_page(offline=True,viewport={'width':390,'height':844},reduced_motion='reduce',color_scheme='light')
        target.set_default_timeout(4500)
        target.goto(after.as_uri())
        target.click('#settingsBtn')
        target.set_input_files('#fJSON',backup)
        expect(target.locator('#ask')).to_be_visible()
        target.click('#addGo')
        target.reload()
        actual=target.evaluate("JSON.parse(localStorage.getItem('qjm-xxl:v2')).items")
        assert items==actual
        expect(target.locator('.code')).to_have_text('426521')
        target.click('#doneTab')
        expect(target.locator('.code')).to_have_text('6-9-0128')
        print('PASS Previous release backup imported exactly with both statuses intact on reload.')
    browser.close()
