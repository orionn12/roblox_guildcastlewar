"""テストA/B/C専用のブラウザで本人確認し、その本人として公式PC版Robloxを非公開ロビーへ起動する。
ログイン状態は A/B/C 専用のプロフィール（%LOCALAPPDATA%\\GCW_TestBrowser\\A・B・C）に残し、次からはログインし直さない。
パスワード・認証チケットは表示も保存もしない（メモリの中だけ）。
usage: python -I launch_account.py A|B|C [placeId]
ログイン状態が使えるときはブラウザを画面に出さない（headless）。ログインし直すときだけ画面に出す。
クライアントが前面に出たらすぐ元の窓へ前面を戻す。
"""
import ctypes
import os
import subprocess
import sys
import time
import urllib.parse
import uuid
import winreg
import psutil
from ctypes import wintypes

from playwright.sync_api import sync_playwright

ACCOUNTS = {"A": 9704392268, "B": 3898935579, "C": 3844597244}
LOBBY = 121335238701774
PLAYER = ""  # mainで公式インストーラーの現行登録先を取得する。


def installed_player():
    """公式インストーラーが登録した現行版を使う。旧版からの更新でPID/消音監視が外れるのを避ける。"""
    for hive in (winreg.HKEY_CURRENT_USER, winreg.HKEY_LOCAL_MACHINE):
        try:
            with winreg.OpenKey(hive, r"Software\Classes\roblox-player\shell\open\command") as key:
                command, _ = winreg.QueryValueEx(key, None)
        except FileNotFoundError:
            continue
        if not isinstance(command, str) or not command.startswith('"'):
            continue
        path = command.split('"', 2)[1]
        roots = [os.path.join(os.environ.get(env, ""), "Roblox", "Versions")
                 for env in ("LOCALAPPDATA", "ProgramFiles") if os.environ.get(env)]
        if (os.path.basename(path).lower() == "robloxplayerbeta.exe" and os.path.isfile(path)
                and any(os.path.commonpath([os.path.abspath(path), root]).lower() == root.lower() for root in roots)):
            return path
    raise RuntimeError("official installed Roblox player unavailable")


def owned_players(processes, owned, started):
    """自分の起動元と、その後に作られた子孫だけ。ほかのゲームの窓は対象にしない。"""
    added = True
    while added:
        added = False
        for info in processes:
            if ((info.get('create_time') or 0) >= started and info.get('ppid') in owned
                    and info.get('pid') not in owned):
                owned.add(info['pid'])
                added = True
    return {info['pid'] for info in processes
            if info.get('pid') in owned and (info.get('create_time') or 0) >= started
            and (info.get('name') or '').lower() == 'robloxplayerbeta.exe'}


def handoff_player(processes, owned, started, before):
    """11/13 Claude：更新後のクライアントがエクスプローラーから起動し直され、子孫として追えないことがあった
    （起動失敗と表示され、消音もされなかった）。自分の起動したクライアントが全部いなくなったときだけ、
    起動前になかった新しいクライアントが1つだけあれば引き継ぐ。2つ以上なら、どれか分からないので引き継がない。"""
    candidates = [info['pid'] for info in processes
                  if (info.get('name') or '').lower() == 'robloxplayerbeta.exe'
                  and (info.get('create_time') or 0) >= started
                  and info.get('pid') not in before and info.get('pid') not in owned]
    if len(candidates) != 1:
        return None
    owned.add(candidates[0])
    return candidates[0]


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


# A/B/C専用のブラウザのプロフィール（ログイン状態を残す場所）。このPCのユーザーフォルダの中で、Git・設計書の外。
# 11/4：毎回空のブラウザでログインし直していたため、Robloxに自動操作と疑われ「人間であることを確認」（proofofwork）が
# 繰り返し出た。ログイン状態を残し、次からはログインし直さない。
PROFILE_ROOT = os.path.join(os.environ.get("LOCALAPPDATA", os.path.expanduser("~")), "GCW_TestBrowser")


def _signed_in_id(context):
    try:
        r = context.request.get("https://users.roblox.com/v1/users/authenticated", timeout=15000)
        return r.json().get("id") if r.status == 200 else None
    except Exception:
        return None


CHROME = r"C:\Program Files\Google\Chrome\Application\chrome.exe"


class _Session:
    """普通に起動したChromeに外から（DevToolsの接続で）つないだもの。自動操作の印（navigator.webdriver 等）が付かない。
    11/4：Playwrightで起動したChromeは自動操作と判定され、人が長押ししても人間確認が通らなかった。"""

    def __init__(self, browser, context):
        self._browser, self._context = browser, context

    @property
    def request(self):
        return self._context.request

    @property
    def pages(self):
        return self._context.pages

    def new_page(self):
        return self._context.new_page()

    def close(self):
        try:
            self._browser.new_browser_cdp_session().send("Browser.close")  # Chromeそのものを閉じる
        except Exception:
            pass
        try:
            self._browser.close()
        except Exception:
            pass


def _start_chrome(p, profile, headless):
    import json
    import socket
    import urllib.request
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        port = s.getsockname()[1]
    args = [f"--user-data-dir={profile}", f"--remote-debugging-port={port}", "--remote-debugging-address=127.0.0.1",
            "--no-first-run", "--no-default-browser-check", "--hide-crash-restore-bubble"]
    if headless:
        args.append("--headless=new")
    args.append("about:blank")
    if _elevated():  # 管理者のときは通常の権限で起動する（管理者のChromeは --no-sandbox の警告が出る）
        _shell_execute_as_desktop_user(CHROME, subprocess.list2cmdline(args), os.path.dirname(CHROME))
    else:
        subprocess.Popen([CHROME, *args], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    for _ in range(120):
        try:
            with urllib.request.urlopen(f"http://127.0.0.1:{port}/json/version", timeout=2) as r:
                json.load(r)
            break
        except Exception:
            time.sleep(0.25)
    else:
        raise RuntimeError("chrome did not open the DevTools port")
    browser = p.chromium.connect_over_cdp(f"http://127.0.0.1:{port}")
    return _Session(browser, browser.contexts[0])


def open_session(p, label, headless=True):
    """テストA/B/Cとしてログインしたブラウザ（session, page）を返す。できなければ (None, None)。
    残してあるログイン状態が使えればそのまま使う（画面に出さない）。使えないときだけ、画面に出してログインする。
    ユーザー名とパスワードはこちらで入れる（表示しない）。長押しの人間確認が出たら、自動では進めず、窓を出したまま待つ。"""
    expected = ACCOUNTS[label]
    profile = os.path.join(PROFILE_ROOT, label)
    os.makedirs(profile, exist_ok=True)
    context = _start_chrome(p, profile, headless)
    if _signed_in_id(context) == expected:
        print(f"{label}: signed in with the saved session (no new login)", flush=True)
        return context, (context.pages[0] if context.pages else context.new_page())
    context.close()
    time.sleep(2)  # 同じプロフィールを開き直す前に、前のChromeが閉じるのを待つ
    # ログインし直す：確認画面が出たときに見えるよう、画面に出す
    context = _start_chrome(p, profile, False)
    page = context.pages[0] if context.pages else context.new_page()
    page.goto("https://www.roblox.com/login", wait_until="domcontentloaded", timeout=90000)
    username, password = read_credential("GCW_TEST_" + label)
    page.locator("#login-username").fill(username, timeout=60000)
    page.locator("#login-password").fill(password, timeout=60000)
    password = None

    def note_challenge(response):  # Robloxが求めた確認の種類だけを表示する（秘密は出さない）
        if "auth.roblox.com" in response.url and "login" in response.url:
            kind = response.headers.get("rblx-challenge-type")
            print(f"{label}: login response HTTP {response.status} challenge={kind or 'none'}", flush=True)

    page.on("response", note_challenge)
    page.locator("#login-button").click()
    for attempt in range(200):  # 約10分。確認画面の入力を待つ
        time.sleep(3)
        if _signed_in_id(context) == expected:
            print(f"{label}: login verified (user id matched); the session is kept for next time", flush=True)
            return context, page
        if attempt in (5, 20, 60, 120):
            print(f"{label}: waiting for login (verification may be shown in the browser window)", flush=True)
    print(f"{label}: LOGIN NOT VERIFIED", flush=True)
    context.close()
    return None, None


def main():
    global PLAYER
    PLAYER = installed_player()
    args = [arg for arg in sys.argv[1:] if arg not in {"--quiet", "--audio-test"}]
    label = args[0]
    place = int(args[1]) if len(args) > 1 else LOBBY
    with sync_playwright() as p:
        context, page = open_session(p, label)
        if not context:
            return 2
        browser = context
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
    started = time.time() - 1
    before = _player_pids()
    proc = launch_unelevated(url)
    url = None
    owned, monitored = {proc.pid}, set()
    actual_pid = proc.pid

    def quiet_player(pid):
        # 通常の開発検査は常に消音する。実音声検査を明示した場合だけ音を有効にする。
        if "--audio-test" in sys.argv or pid in monitored:
            return
        helper = os.path.join(os.path.dirname(__file__), "quiet_client.py")
        quiet = subprocess.Popen([sys.executable, helper, str(pid)],
                                 stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                 creationflags=0x08000000)
        monitored.add(pid)
        print(f"{label}: quiet monitor pid={quiet.pid} (this client only)", flush=True)
    quiet_player(proc.pid)
    # クライアントは起動中に何度か自分を前面にする。前面になるたびに、すぐ元の窓（エージェントの画面）へ
    # 前面を戻し、クライアントの窓を一番後ろへ下げる（隠しはしない）。入室するまでの約90秒見張る。
    returned = 0
    watch_until = time.monotonic() + 90
    while time.monotonic() < watch_until:
        time.sleep(0.25)
        processes = [entry.info for entry in psutil.process_iter(['pid', 'ppid', 'name', 'create_time'])]
        players = owned_players(processes, owned, started)
        if not players:
            handed = handoff_player(processes, owned, started, before)
            if handed:
                print(f"{label}: updated client relaunched outside the launcher; took over pid={handed}", flush=True)
                players = {handed}
        for candidate in players:
            quiet_player(candidate)
        if players:
            actual_pid = max(players, key=lambda pid: next(info['create_time'] for info in processes if info['pid'] == pid))
        fg = user.GetForegroundWindow()
        pid = wintypes.DWORD()
        user.GetWindowThreadProcessId(fg, ctypes.byref(pid))
        if pid.value in players and previous and fg != previous:
            user.SetWindowPos(fg, 1, 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0010)  # HWND_BOTTOM・大きさと位置は変えない・前面にしない
            user.keybd_event(0x12, 0, 0, 0)
            user.keybd_event(0x12, 0, 2, 0)
            user.SetForegroundWindow(previous)
            returned += 1
    print(f"{label}: returned the foreground {returned} time(s)", flush=True)
    processes = [entry.info for entry in psutil.process_iter(['pid', 'ppid', 'name', 'create_time'])]
    players = owned_players(processes, owned, started)
    if not players:
        handed = handoff_player(processes, owned, started, before)
        players = {handed} if handed else set()
        if handed:
            quiet_player(handed)
    if not players:
        print(f"{label}: client exited during startup; no live owned player (launch failed)", flush=True)
        return 4
    actual_pid = max(players, key=lambda pid: next(info['create_time'] for info in processes if info['pid'] == pid))
    print(f"{label}: client launched pid={actual_pid} place={place}", flush=True)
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
        import traceback
        # 秘密を出さないよう、例外の文は出さず、止まったコードの行だけを出す
        where = [f"{f.name}:{f.lineno}" for f in traceback.extract_tb(e.__traceback__) if f.filename.endswith("launch_account.py")]
        print("failed (details suppressed):", type(e).__name__, "at", " > ".join(where), flush=True)
        sys.exit(1)
