"""体験（Universe）とアカウントのボイスチャットの設定を読むだけ（変更しない）。PC-06でマイクが開かない原因の確認用。
usage: python -I voice_settings.py A|B
パスワードは表示も保存もしない。ログイン状態は launch_account.py と同じ A/B 専用のプロフィールを使う。
"""
import sys

from playwright.sync_api import sync_playwright

from launch_account import open_session

UNIVERSE = 10789224653
URLS = [
    "https://voice.roblox.com/v1/settings",
    f"https://voice.roblox.com/v1/settings/universe/{UNIVERSE}",
    f"https://develop.roblox.com/v1/universes/{UNIVERSE}/configuration",
    f"https://develop.roblox.com/v2/universes/{UNIVERSE}/configuration",
]


def main():
    label = sys.argv[1]
    with sync_playwright() as p:
        context, _ = open_session(p, label)  # 残してあるログイン状態を使う（なければ画面に出してログイン）
        if not context:
            return 2
        browser = context
        for url in sys.argv[2:] or URLS:  # 読み取りのURLを渡せば、それだけを読む（例：プレイスの公開履歴）
            r = context.request.get(url, timeout=15000)
            body = r.text()
            print(url, r.status, body[:1500])
        browser.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
