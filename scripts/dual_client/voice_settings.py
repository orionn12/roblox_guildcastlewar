"""体験（Universe）とアカウントのボイスチャットの設定を読むだけ（変更しない）。PC-06でマイクが開かない原因の確認用。
usage: python -I voice_settings.py A|B
パスワード・Cookieは表示も保存もしない。
"""
import sys
import time

from playwright.sync_api import sync_playwright

from launch_account import ACCOUNTS, read_credential

UNIVERSE = 10770123749
URLS = [
    "https://voice.roblox.com/v1/settings",
    f"https://voice.roblox.com/v1/settings/universe/{UNIVERSE}",
    f"https://develop.roblox.com/v1/universes/{UNIVERSE}/configuration",
    f"https://develop.roblox.com/v2/universes/{UNIVERSE}/configuration",
]


def main():
    label = sys.argv[1]
    with sync_playwright() as p:
        browser = p.chromium.launch(channel="chrome", headless=True)
        context = browser.new_context()
        page = context.new_page()
        page.goto("https://www.roblox.com/login", wait_until="domcontentloaded", timeout=60000)
        username, password = read_credential("GCW_TEST_" + label)
        page.locator("#login-username").fill(username)
        page.locator("#login-password").fill(password)
        password = None
        page.locator("#login-button").click()
        for _ in range(40):  # 2分で本人確認できなければ止める（人間確認・2段階認証は自動で進めない）
            time.sleep(3)
            r = context.request.get("https://users.roblox.com/v1/users/authenticated", timeout=10000)
            if r.status == 200 and r.json().get("id") == ACCOUNTS[label]:
                break
        else:
            print(f"{label}: LOGIN NOT VERIFIED")
            browser.close()
            return 2
        for url in sys.argv[2:] or URLS:  # 読み取りのURLを渡せば、それだけを読む（例：プレイスの公開履歴）
            r = context.request.get(url, timeout=15000)
            body = r.text()
            print(url, r.status, body[:1500])
        browser.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
