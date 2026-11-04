"""テストAとテストBをフレンドにする（設計書 14.4 D-8 のユーザー決定 11/3。招待と合流のテストのため）。
AからBへ申請し、Bが承認する。パスワードは表示も保存もしない。ログイン状態は launch_account.py と同じ A/B 専用のプロフィールを使う。
usage: python -I befriend.py
"""
import pathlib
import sys
import time

from playwright.sync_api import sync_playwright

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))  # -I でも同じフォルダの道具を読む
from launch_account import ACCOUNTS, open_session  # noqa: E402


def login(p, label):
    context, _ = open_session(p, label)  # 残してあるログイン状態を使う（なければ画面に出してログイン）
    if not context:
        raise SystemExit(f"{label}: login not verified")
    return context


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
        ca = login(p, "A")
        cb = login(p, "B")
        print("before:", status(ca, a, b), flush=True)
        if status(ca, a, b) != "Friends":
            print("A->B request:", post(ca, f"https://friends.roblox.com/v1/users/{b}/request-friendship"), flush=True)
            time.sleep(2)
            print("B accepts:", post(cb, f"https://friends.roblox.com/v1/users/{a}/accept-friend-request"), flush=True)
            time.sleep(2)
        result = status(ca, a, b)
        print("after:", result, flush=True)
        ca.close()
        cb.close()
    return 0 if result == "Friends" else 2


if __name__ == "__main__":
    sys.exit(main())
