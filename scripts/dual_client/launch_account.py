"""テストA/Bを隔離ブラウザで本人確認し、その本人として公式PC版Robloxを非公開ロビーへ起動する。
パスワード・Cookie・認証チケットは表示も保存もしない（メモリの中だけ）。
usage: python -I launch_account.py A|B [placeId]
前面を奪わないよう、ブラウザは画面に出さず（headless）、クライアントが前面に出たらすぐ元の窓へ前面を戻す。
"""
import ctypes
import os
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
        browser = p.chromium.launch(channel="chrome", headless=os.environ.get("GCW_SHOW_BROWSER") != "1")  # 確認画面をユーザーが入力するときだけ画面に出す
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
    # 前面にしない起動（SW_SHOWNOACTIVATE）はクライアントが応答なしになったので使わない。
    # 11/4：管理者権限のまま起動するとクライアントがマイクを開かず、ボイスが送れなかった（PC-06）。通常の権限で起動する
    proc = launch_unelevated(url)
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


class _Launched:
    def __init__(self, pid):
        self.pid = pid


def _elevated():
    k32, adv = ctypes.WinDLL("kernel32"), ctypes.WinDLL("advapi32")
    k32.GetCurrentProcess.restype = wintypes.HANDLE
    adv.OpenProcessToken.argtypes = [wintypes.HANDLE, wintypes.DWORD, ctypes.POINTER(wintypes.HANDLE)]
    adv.GetTokenInformation.argtypes = [wintypes.HANDLE, ctypes.c_int, ctypes.c_void_p, wintypes.DWORD, ctypes.POINTER(wintypes.DWORD)]
    token, value, size = wintypes.HANDLE(), wintypes.DWORD(), wintypes.DWORD()
    adv.OpenProcessToken(k32.GetCurrentProcess(), 0x0008, ctypes.byref(token))
    adv.GetTokenInformation(token, 20, ctypes.byref(value), 4, ctypes.byref(size))  # TokenElevation
    k32.CloseHandle.argtypes = [wintypes.HANDLE]
    k32.CloseHandle(token)
    return bool(value.value)


def _player_pids():
    out = subprocess.run(["tasklist", "/FI", "IMAGENAME eq RobloxPlayerBeta.exe", "/FO", "CSV", "/NH"],
                         capture_output=True, text=True).stdout
    return {int(row.split('","')[1]) for row in out.splitlines() if row.startswith('"RobloxPlayerBeta')}


def _shell_execute_as_desktop_user(file, args, directory):
    """エクスプローラー（通常の権限）のデスクトップに ShellExecute を頼む。起動したプロセスは通常の権限になる。"""
    import comtypes
    import comtypes.client
    from comtypes import COMMETHOD, GUID, HRESULT, IUnknown

    class IShellView(IUnknown):
        _iid_ = GUID("{000214E3-0000-0000-C000-000000000046}")
        _methods_ = [COMMETHOD([], HRESULT, n) for n in (
            "GetWindow", "ContextSensitiveHelp", "TranslateAccelerator", "EnableModeless", "UIActivate", "Refresh",
            "CreateViewWindow", "DestroyViewWindow", "GetCurrentInfo", "AddPropertySheetPages", "SaveViewState", "SelectItem")] + [
            COMMETHOD([], HRESULT, "GetItemObject", (["in"], ctypes.c_uint), (["in"], ctypes.POINTER(GUID)),
                      (["out"], ctypes.POINTER(ctypes.POINTER(comtypes.automation.IDispatch))))]

    class IShellBrowser(IUnknown):
        _iid_ = GUID("{000214E2-0000-0000-C000-000000000046}")
        _methods_ = [COMMETHOD([], HRESULT, n) for n in (
            "GetWindow", "ContextSensitiveHelp", "InsertMenusSB", "SetMenuSB", "RemoveMenusSB", "SetStatusTextSB",
            "EnableModelessSB", "TranslateAcceleratorSB", "BrowseObject", "GetViewStateStream", "GetControlWindow",
            "SendControlMsg")] + [
            COMMETHOD([], HRESULT, "QueryActiveShellView", (["out"], ctypes.POINTER(ctypes.POINTER(IShellView))))]

    class IServiceProvider(IUnknown):
        _iid_ = GUID("{6D5140C1-7436-11CE-8034-00AA006009FA}")
        _methods_ = [COMMETHOD([], HRESULT, "QueryService", (["in"], ctypes.POINTER(GUID)), (["in"], ctypes.POINTER(GUID)),
                               (["out"], ctypes.POINTER(ctypes.c_void_p)))]

    comtypes.CoInitialize()
    windows = comtypes.client.CreateObject(GUID("{9BA05972-F6A8-11CF-A442-00A0C90A8F39}"), dynamic=True)
    from comtypes.automation import VARIANT, IDispatch
    shdocvw = comtypes.client.GetModule("shdocvw.dll")
    typed = windows._comobj.QueryInterface(shdocvw.IShellWindows)
    loc, root = VARIANT(0), VARIANT()
    result = typed.FindWindowSW(loc, root, 8, 1)
    disp = result[-1] if isinstance(result, tuple) else result  # CSIDL_DESKTOP(0)・SWC_DESKTOP(8)・SWFO_NEEDDISPATCH(1)
    provider = disp.QueryInterface(IServiceProvider)
    sid = GUID("{4C96BE40-915C-11CF-99D3-00AA004AE837}")  # SID_STopLevelBrowser
    browser = ctypes.cast(provider.QueryService(ctypes.byref(sid), ctypes.byref(IShellBrowser._iid_)), ctypes.POINTER(IShellBrowser))
    view = browser.QueryActiveShellView()
    folder = view.GetItemObject(0, ctypes.byref(IDispatch._iid_))  # SVGIO_BACKGROUND
    app = comtypes.client.dynamic.Dispatch(folder).Application
    app.ShellExecute(file, args, directory, "open", 1)


def launch_unelevated(url):
    """通常の権限でクライアントを起動する。管理者で動いているとき（Antigravityを管理者で動かしている場合）は、
    ログインしている人の通常の権限で動いているエクスプローラーに起動を頼む。
    11/4：管理者のまま起動するとクライアントがマイクを開かず、ボイスを送れなかった（PC-06）。
    （親プロセスの付け替えは初期化に失敗、CreateProcessWithTokenWは起動文字列が1024文字まで、
    explorer.exe にリンクを渡すと長いリンクが切れて認証403になった）"""
    if not _elevated():
        return subprocess.Popen([PLAYER, url], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    before = _player_pids()
    _shell_execute_as_desktop_user(PLAYER, subprocess.list2cmdline([url]), os.path.dirname(PLAYER))
    for _ in range(120):
        time.sleep(0.25)
        new = _player_pids() - before
        if new:
            return _Launched(min(new))
    raise RuntimeError("client did not start")

if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as e:
        print("failed (details suppressed):", type(e).__name__, flush=True)
        sys.exit(1)
