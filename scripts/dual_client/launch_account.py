"""テストA/Bを隔離ブラウザで本人確認し、その本人として公式PC版Robloxを非公開ロビーへ起動する。
パスワード・Cookie・認証チケットは表示も保存もしない（メモリの中だけ）。
usage: python -I launch_account.py A|B [placeId]
前面を奪わないよう、ブラウザは画面に出さず（headless）、クライアントが前面に出たらすぐ元の窓へ前面を戻す。
"""
import ctypes
import subprocess
import sys
import time
import urllib.parse
import uuid
from ctypes import wintypes

from playwright.sync_api import sync_playwright

ACCOUNTS = {"A": 9704392268, "B": 3898935579}
LOBBY = 121335238701774
PLAYER = r"C:\Users\orion\AppData\Local\Roblox\Versions\version-5a21b87bbc2641cf\RobloxPlayerBeta.exe"


class Credential(ctypes.Structure):
    _fields_ = [("Flags", wintypes.DWORD), ("Type", wintypes.DWORD), ("TargetName", wintypes.LPWSTR),
                ("Comment", wintypes.LPWSTR), ("LastWritten", wintypes.FILETIME),
                ("CredentialBlobSize", wintypes.DWORD), ("CredentialBlob", ctypes.POINTER(ctypes.c_ubyte)),
                ("Persist", wintypes.DWORD), ("AttributeCount", wintypes.DWORD), ("Attributes", ctypes.c_void_p),
                ("TargetAlias", wintypes.LPWSTR), ("UserName", wintypes.LPWSTR)]


def read_credential(target):
    api = ctypes.WinDLL("advapi32", use_last_error=True)
    api.CredReadW.argtypes = [wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD, ctypes.POINTER(ctypes.POINTER(Credential))]
    api.CredFree.argtypes = [ctypes.c_void_p]
    ptr = ctypes.POINTER(Credential)()
    if not api.CredReadW(target, 1, 0, ctypes.byref(ptr)):
        raise RuntimeError("credential unavailable")
    try:
        return ptr.contents.UserName, ctypes.string_at(ptr.contents.CredentialBlob, ptr.contents.CredentialBlobSize).decode("utf-16-le")
    finally:
        api.CredFree(ptr)


def main():
    label = sys.argv[1]
    place = int(sys.argv[2]) if len(sys.argv) > 2 else LOBBY
    expected = ACCOUNTS[label]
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
        ok = False
        for attempt in range(200):
            time.sleep(3)
            try:
                r = context.request.get("https://users.roblox.com/v1/users/authenticated", timeout=10000)
                if r.status == 200 and r.json().get("id") == expected:
                    ok = True
                    break
            except Exception:
                pass
            if attempt in (5, 20, 60):
                print(f"{label}: waiting for login (verification may be shown in the browser)", flush=True)
        if not ok:
            print(f"{label}: LOGIN NOT VERIFIED", flush=True)
            browser.close()
            return 2
        print(f"{label}: login verified (user id matched)", flush=True)
        # 公式サイトの「プレイ」と同じ手順で、1回限りの認証チケットを受け取る
        headers = {"Referer": "https://www.roblox.com/", "Origin": "https://www.roblox.com"}
        r = context.request.post("https://auth.roblox.com/v1/authentication-ticket", headers=headers, data="{}")
        token = r.headers.get("x-csrf-token")
        if token:
            headers["x-csrf-token"] = token
            r = context.request.post("https://auth.roblox.com/v1/authentication-ticket", headers=headers, data="{}")
        ticket = r.headers.get("rbx-authentication-ticket")
        browser.close()
    if not ticket:
        print(f"{label}: ticket not issued (HTTP {r.status})", flush=True)
        return 3
    tracker = str(int(time.time() * 1000) % 10**12)
    launcher = ("https://assetgame.roblox.com/game/PlaceLauncher.ashx?request=RequestGame"
                f"&browserTrackerId={tracker}&placeId={place}&isPlayTogetherGame=false"
                f"&joinAttemptId={uuid.uuid4()}&joinAttemptOrigin=PlayButton")
    url = ("roblox-player:1+launchmode:play+gameinfo:" + ticket + f"+launchtime:{int(time.time() * 1000)}"
           + "+placelauncherurl:" + urllib.parse.quote(launcher, safe="")
           + f"+browsertrackerid:{tracker}+robloxLocale:ja_jp+gameLocale:ja_jp+channel:+LaunchExp:InApp")
    ticket = None
    user = ctypes.WinDLL("user32")
    user.GetForegroundWindow.restype = wintypes.HWND
    previous = user.GetForegroundWindow()
    proc = subprocess.Popen([PLAYER, url], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)  # 前面にしない起動（SW_SHOWNOACTIVATE）はクライアントが応答なしになったので使わない
    url = None
    # クライアントは起動中に何度か自分を前面にする。前面になるたびに、すぐ元の窓（エージェントの画面）へ
    # 前面を戻し、クライアントの窓を一番後ろへ下げる（隠しはしない）。入室するまでの約90秒見張る。
    returned = 0
    for _ in range(360):
        time.sleep(0.25)
        fg = user.GetForegroundWindow()
        pid = wintypes.DWORD()
        user.GetWindowThreadProcessId(fg, ctypes.byref(pid))
        if pid.value == proc.pid and previous and fg != previous:
            user.SetWindowPos(fg, 1, 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0010)  # HWND_BOTTOM・大きさと位置は変えない・前面にしない
            user.keybd_event(0x12, 0, 0, 0)
            user.keybd_event(0x12, 0, 2, 0)
            user.SetForegroundWindow(previous)
            returned += 1
    print(f"{label}: returned the foreground {returned} time(s)", flush=True)
    print(f"{label}: client launched pid={proc.pid} place={place}", flush=True)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as e:
        print("failed (details suppressed):", type(e).__name__, flush=True)
        sys.exit(1)
