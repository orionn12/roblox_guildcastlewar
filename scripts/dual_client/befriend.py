"""テストAとテストBをフレンドにする（設計書 14.4 D-8 のユーザー決定 11/3。招待と合流のテストのため）。
AからBへ申請し、Bが承認する。パスワード・Cookieは表示も保存もしない。
usage: python -I befriend.py
"""
import pathlib
import sys
import time

from playwright.sync_api import sync_playwright

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))  # -I でも同じフォルダの道具を読む
from launch_account import ACCOUNTS, read_credential  # noqa: E402


def login(browser, label):
    context = browser.new_context()
    page = context.new_page()
    page.goto("https://www.roblox.com/login", wait_until="domcontentloaded", timeout=90000)
    username, password = read_credential("GCW_TEST_" + label)
    page.locator("#login-username").fill(username)
    page.locator("#login-password").fill(password)
    password = None
    page.locator("#login-button").click()
    for _ in range(100):
        time.sleep(3)
        try:
            r = context.request.get("https://users.roblox.com/v1/users/authenticated", timeout=10000)
            if r.status == 200 and r.json().get("id") == ACCOUNTS[label]:
                print(f"{label}: login verified", flush=True)
                return context
        except Exception:
            pass
    raise SystemExit(f"{label}: login not verified")


def post(context, url):
    headers = {"Referer": "https://www.roblox.com/", "Origin": "https://www.roblox.com", "Content-Type": "application/json"}
    r = context.request.post(url, headers=headers, data="{}")
    token = r.headers.get("x-csrf-token")
    if r.status == 403 and token:
        headers["x-csrf-token"] = token
        r = context.request.post(url, headers=headers, data="{}")
    challenged = bool(r.headers.get("rblx-challenge-type"))
    return r.status, challenged, r.text()[:200]


def status(context, me, other):
    r = context.request.get(f"https://friends.roblox.com/v1/users/{me}/friends/statuses?userIds={other}")
    try:
        return r.json()["data"][0]["status"]
    except Exception:
        return f"unknown({r.status})"


def main():
    a, b = ACCOUNTS["A"], ACCOUNTS["B"]
    with sync_playwright() as p:
        browser = p.chromium.launch(channel="chrome", headless=False)
        ca = login(browser, "A")
        cb = login(browser, "B")
        print("before:", status(ca, a, b), flush=True)
        if status(ca, a, b) != "Friends":
            print("A->B request:", post(ca, f"https://friends.roblox.com/v1/users/{b}/request-friendship"), flush=True)
            time.sleep(2)
            print("B accepts:", post(cb, f"https://friends.roblox.com/v1/users/{a}/accept-friend-request"), flush=True)
            time.sleep(2)
        result = status(ca, a, b)
        print("after:", result, flush=True)
        browser.close()
    return 0 if result == "Friends" else 2


if __name__ == "__main__":
    sys.exit(main())
