"""テストA/B/Cの「非公開の体験に入れるか」と、持ち主（A）との関係を読むだけ（何も変えない）。D-12の調査用。
保存済みのログイン状態だけを使う。使えないときはログインし直さずに止める（人間確認を起こさないため）。
usage: python -I playability_status.py A B C
"""
import json
import pathlib
import sys
import time

from playwright.sync_api import sync_playwright

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from launch_account import ACCOUNTS, PROFILE_ROOT, _signed_in_id, _start_chrome  # noqa: E402

UNIVERSE = 10770123749
OWNER = ACCOUNTS["A"]


def show(context, url):
    try:
        r = context.request.get(url, timeout=20000)
        body = r.text()
        try:
            body = json.dumps(json.loads(body), ensure_ascii=False)
        except Exception:
            pass
        print(f"  {r.status} {url}\n    {body[:900]}", flush=True)
    except Exception as e:
        print(f"  error {url}: {type(e).__name__}", flush=True)


def main():
    with sync_playwright() as p:
        for label in sys.argv[1:]:
            uid = ACCOUNTS[label]
            context = _start_chrome(p, str(pathlib.Path(PROFILE_ROOT) / label), True)
            try:
                if _signed_in_id(context) != uid:
                    print(f"{label}: saved session not usable; stopped without logging in", flush=True)
                    continue
                print(f"{label} ({uid}): signed in with the saved session", flush=True)
                show(context, f"https://games.roblox.com/v1/games/multiget-playability-status?universeIds={UNIVERSE}")
                show(context, "https://users.roblox.com/v1/users/authenticated/age-bracket")
                show(context, "https://apis.roblox.com/user-settings-api/v1/account-insights/age-group")
                if uid != OWNER:
                    show(context, f"https://friends.roblox.com/v1/users/{uid}/friends/statuses?userIds={OWNER}")
                else:
                    others = ",".join(str(v) for k, v in ACCOUNTS.items() if v != OWNER)
                    show(context, f"https://friends.roblox.com/v1/users/{uid}/friends/statuses?userIds={others}")
                    show(context, f"https://friends.roblox.com/v1/users/{uid}/friends/count")
                    show(context, "https://friends.roblox.com/v1/my/friends/trusted-friends")
                    show(context, f"https://friends.roblox.com/v1/users/{uid}/trusted-friends")
            finally:
                context.close()
                time.sleep(2)


if __name__ == "__main__":
    main()
