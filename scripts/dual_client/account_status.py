"""テストA/Bのフレンド関係と、音声チャットを使える状態かを読むだけ（何も変えない）。
usage: python -I account_status.py
"""
import pathlib
import sys

from playwright.sync_api import sync_playwright

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from befriend import login, status  # noqa: E402
from launch_account import ACCOUNTS  # noqa: E402

KEYS = ("isVoiceEnabled", "isUserOptIn", "isUserEligible", "isBanned", "canVerifyAgeForVoice", "isVerifiedForVoice")

with sync_playwright() as p:
    browser = p.chromium.launch(channel="chrome", headless=False)
    contexts = {label: login(browser, label) for label in ("A", "B")}
    print("friends:", status(contexts["A"], ACCOUNTS["A"], ACCOUNTS["B"]), flush=True)
    for label, context in contexts.items():
        r = context.request.get("https://voice.roblox.com/v1/settings")
        try:
            data = r.json()
            print(label, "voice:", {k: data.get(k) for k in KEYS}, flush=True)
        except Exception:
            print(label, "voice: unknown", r.status, flush=True)
    browser.close()
