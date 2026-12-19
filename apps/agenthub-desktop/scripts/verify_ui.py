from pathlib import Path
from playwright.sync_api import sync_playwright


project = Path(__file__).resolve().parent.parent
screenshot = project / "artifacts" / "agenthub-ui.png"
chat_screenshot = project / "artifacts" / "agenthub-unified-window.png"
screenshot.parent.mkdir(exist_ok=True)

with sync_playwright() as playwright:
    browser = playwright.chromium.launch(headless=True)
    page = browser.new_page(viewport={"width": 1440, "height": 900})
    console_errors = []
    page.on("console", lambda message: console_errors.append(message.text) if message.type == "error" else None)

    page.goto("http://127.0.0.1:5173", wait_until="domcontentloaded", timeout=15000)
    page.wait_for_load_state("networkidle")
    page.locator(".chat-header h1", has_text="Codex").wait_for()
    page.get_by_test_id("unified-app-window").wait_for()
    page.get_by_test_id("ai-switcher").wait_for()
    page.get_by_test_id("conversation-list").wait_for()

    page.locator(".ai-buttons button[title='UFO']").click()
    page.locator(".chat-header h1", has_text="UFO").wait_for()

    page.locator(".ai-buttons button[title='Codex']").click()
    page.get_by_placeholder("发送给 Codex…").fill("验证模拟消息")
    page.get_by_role("button", name="发送").click()
    page.locator(".messages").get_by_text("验证模拟消息", exact=True).wait_for()
    page.locator(".messages").get_by_text("界面状态已更新，没有连接任何真实 Agent。", exact=True).wait_for(timeout=5000)
    page.get_by_role("button", name="收起会话栏").click()
    assert page.get_by_test_id("conversation-list").count() == 0
    page.get_by_role("button", name="展开会话栏").click()
    page.get_by_test_id("conversation-list").wait_for()
    page.screenshot(path=str(chat_screenshot), full_page=True)

    page.locator(".ai-switcher-bottom button[title='设置']").click()
    page.get_by_role("heading", name="界面设置").wait_for()
    page.get_by_role("button", name="浅色").click()
    assert "theme-light" in page.locator(".app-shell").get_attribute("class")

    page.screenshot(path=str(screenshot), full_page=True)
    assert not console_errors, f"Browser console errors: {console_errors}"

    print(f"UI verification passed; unified screenshot: {chat_screenshot}")
    browser.close()
