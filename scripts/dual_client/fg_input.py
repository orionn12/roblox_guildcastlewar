"""指定したクライアントの窓を一瞬だけ前面にして入力し、元の窓へ前面を戻す。
入力の1つごとに、前面の窓が対象かを確かめ、違えばそこで止める（ほかの窓へ入力しない）。
usage: python fg_input.py <pid> <操作>...  操作：click:x,y（窓全体の画像の座標） key:VK（16進可） text:文字列 wait:秒 grab:出力.png（前面の間に実際の画面を撮る）"""
import ctypes
import sys
import time
from ctypes import wintypes

u = ctypes.WinDLL("user32", use_last_error=True)
u.SetProcessDPIAware()
u.GetForegroundWindow.restype = wintypes.HWND
u.WindowFromPoint.argtypes = [wintypes.POINT]
u.WindowFromPoint.restype = wintypes.HWND
u.GetWindowThreadProcessId.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.DWORD)]
u.GetWindowRect.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.RECT)]
u.GetClientRect.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.RECT)]
u.SetForegroundWindow.argtypes = [wintypes.HWND]
u.SetWindowPos.argtypes = [wintypes.HWND, wintypes.HWND, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int, wintypes.UINT]
u.GetWindowLongW.argtypes = [wintypes.HWND, ctypes.c_int]
u.GetWindowTextW.argtypes = [wintypes.HWND, wintypes.LPWSTR, ctypes.c_int]
u.IsWindowVisible.argtypes = [wintypes.HWND]
u.IsIconic.argtypes = [wintypes.HWND]
u.ShowWindow.argtypes = [wintypes.HWND, ctypes.c_int]


class MOUSEINPUT(ctypes.Structure):
    _fields_ = [("dx", wintypes.LONG), ("dy", wintypes.LONG), ("mouseData", wintypes.DWORD),
                ("dwFlags", wintypes.DWORD), ("time", wintypes.DWORD), ("dwExtraInfo", ctypes.c_size_t)]


class KEYBDINPUT(ctypes.Structure):
    _fields_ = [("wVk", wintypes.WORD), ("wScan", wintypes.WORD), ("dwFlags", wintypes.DWORD),
                ("time", wintypes.DWORD), ("dwExtraInfo", ctypes.c_size_t)]


class _U(ctypes.Union):
    _fields_ = [("mi", MOUSEINPUT), ("ki", KEYBDINPUT), ("pad", ctypes.c_byte * 32)]


class INPUT(ctypes.Structure):
    _fields_ = [("type", wintypes.DWORD), ("u", _U)]


def send(*inputs):
    arr = (INPUT * len(inputs))(*inputs)
    u.SendInput(len(inputs), arr, ctypes.sizeof(INPUT))


def kb(vk=0, scan=0, flags=0):
    i = INPUT(1)
    i.u.ki = KEYBDINPUT(vk, scan, flags, 0, 0)
    return i


def mouse(flags, dx=0, dy=0):
    i = INPUT(0)
    i.u.mi = MOUSEINPUT(dx, dy, 0, flags, 0, 0)
    return i


def window(pid):
    found = []

    @ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    def enum(hwnd, _):
        p = wintypes.DWORD()
        u.GetWindowThreadProcessId(hwnd, ctypes.byref(p))
        if p.value == pid and u.IsWindowVisible(hwnd):
            r = wintypes.RECT()
            u.GetClientRect(hwnd, ctypes.byref(r))
            found.append((hwnd, r.right * r.bottom))
        return True

    u.EnumWindows(enum, 0)
    return max(found, key=lambda x: x[1])[0]


def owner(hwnd):
    p = wintypes.DWORD()
    u.GetWindowThreadProcessId(hwnd, ctypes.byref(p))
    return p.value


def guard(hwnd):
    # クライアントは前面になると同じプロセスの別の窓を前面にすることがあるので、プロセスで比べる
    if owner(u.GetForegroundWindow()) != owner(hwnd):
        raise SystemExit("STOP: 前面の窓が対象ではないので入力をやめた")


def bring(hwnd):
    # Altを押して離すと、ほかのアプリからでも前面にできる（Windowsの決まり）
    alt_scan = u.MapVirtualKeyW(0x12, 0)
    send(kb(0x12, alt_scan, 0x0008), kb(0x12, alt_scan, 0x0008 | 0x0002))
    if u.IsIconic(hwnd):
        u.ShowWindow(hwnd, 9)  # 最小化のときだけ戻す（大きさを変えると座標がずれる）
    u.SetForegroundWindow(hwnd)
    for _ in range(20):
        if owner(u.GetForegroundWindow()) == owner(hwnd):
            return
        time.sleep(0.05)
    raise SystemExit("STOP: 対象の窓を前面にできなかった")


def main():
    pid = int(sys.argv[1])
    hwnd = window(pid)
    previous = u.GetForegroundWindow()
    # 前回の入力先だけが論理上の前面に残っていても、終了時はエージェントの画面へ戻す。
    agents = []

    @ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    def find_agent(candidate, _):
        if u.IsWindowVisible(candidate):
            title = ctypes.create_unicode_buffer(512)
            u.GetWindowTextW(candidate, title, len(title))
            if "Antigravity" in title.value:
                agents.append(candidate)
        return True

    u.EnumWindows(find_agent, 0)
    if agents:
        previous = agents[0]
    was_topmost = bool(u.GetWindowLongW(hwnd, -20) & 0x00000008)
    try:
        # 非アクティブの最前面ウィンドウが覆っている場合も、入力中だけ対象を見える位置へ置く。
        if not u.SetWindowPos(hwnd, -1, 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0010):
            raise SystemExit("STOP: target window could not be raised")
        bring(hwnd)
        time.sleep(0.3)
        for op in sys.argv[2:]:
            kind, _, arg = op.partition(":")
            if kind == "wait":
                time.sleep(float(arg))
                continue
            guard(hwnd)
            if kind == "grab":
                # 前面にある間に、実際に画面に出ている絵を撮る（裏の窓の撮影は古い絵のことがあるため）
                from PIL import ImageGrab

                r = wintypes.RECT()
                u.GetWindowRect(hwnd, ctypes.byref(r))
                ctypes.WinDLL("dwmapi").DwmFlush()
                center = wintypes.POINT((r.left + r.right) // 2, (r.top + r.bottom) // 2)
                if owner(u.WindowFromPoint(center)) != pid:
                    raise SystemExit("STOP: target window is covered; no evidence image saved")
                captured = ImageGrab.grab((r.left, r.top, r.right, r.bottom))
                # 撮影中に前面が変わった場合、別アプリの画像を検査の証拠として保存しない。
                guard(hwnd)
                captured.save(arg)
                continue
            if kind == "click":
                x, y = (int(v) for v in arg.split(","))
                r = wintypes.RECT()
                u.GetWindowRect(hwnd, ctypes.byref(r))
                sx, sy = r.left + x, r.top + y
                w, h = u.GetSystemMetrics(0), u.GetSystemMetrics(1)
                ax, ay = int(sx * 65535 / (w - 1)), int(sy * 65535 / (h - 1))
                send(mouse(0x8001, ax, ay))  # 移動（絶対座標）
                time.sleep(0.15)
                pt = wintypes.POINT()
                u.GetCursorPos(ctypes.byref(pt))
                print(f"cursor at {pt.x},{pt.y} (target {sx},{sy})", flush=True)
                guard(hwnd)
                # Robloxはカーソルが動いたことを見てから押した場所を決めるので、少し動かしてから押す
                for dx in (2, 0):
                    send(mouse(0x8001, ax + dx * 34, ay))
                    time.sleep(0.08)
                if owner(u.WindowFromPoint(wintypes.POINT(sx, sy))) != pid:
                    raise SystemExit("STOP: click position is covered by another application")
                send(mouse(0x8003, ax, ay))  # 位置つきで押す
                time.sleep(0.1)
                send(mouse(0x8005, ax, ay))  # 位置つきで離す
                time.sleep(0.3)
            elif kind == "drag":
                x1, y1, x2, y2 = (int(v) for v in arg.split(","))
                r = wintypes.RECT()
                u.GetWindowRect(hwnd, ctypes.byref(r))
                w, h = u.GetSystemMetrics(0), u.GetSystemMetrics(1)
                for x, y in ((x1, y1), (x2, y2)):
                    if owner(u.WindowFromPoint(wintypes.POINT(r.left + x, r.top + y))) != pid:
                        raise SystemExit("STOP: drag position is covered by another application")
                def move(x, y, flags=0x8001):
                    send(mouse(flags, int((r.left + x) * 65535 / (w - 1)), int((r.top + y) * 65535 / (h - 1))))
                move(x1, y1)
                time.sleep(0.1)
                for dx in (2, 0):
                    move(x1 + dx, y1)
                    time.sleep(0.08)
                try:
                    move(x1, y1, 0x8003)
                    time.sleep(0.2)  # Let a busy client acquire the scrollbar before moving.
                    for step in range(1, 16):
                        guard(hwnd)
                        move(x1 + (x2 - x1) * step / 15, y1 + (y2 - y1) * step / 15)
                        time.sleep(0.04)
                finally:
                    move(x2, y2, 0x8005)
                time.sleep(0.3)
            elif kind == "scroll":
                x, y, notches = (int(v) for v in arg.split(","))
                r = wintypes.RECT()
                u.GetWindowRect(hwnd, ctypes.byref(r))
                w, h = u.GetSystemMetrics(0), u.GetSystemMetrics(1)
                for dx in (0, 2, 0):
                    send(mouse(0x8001, int((r.left + x + dx) * 65535 / (w - 1)), int((r.top + y) * 65535 / (h - 1))))
                    time.sleep(0.06)
                guard(hwnd)
                if owner(u.WindowFromPoint(wintypes.POINT(r.left + x, r.top + y))) != pid:
                    raise SystemExit("STOP: scroll position is covered by another application")
                wheel = mouse(0x0800)
                wheel.u.mi.mouseData = (120 * notches) & 0xFFFFFFFF
                send(wheel)
                time.sleep(0.3)
            elif kind == "key":
                # Robloxはキーを走査コードで読むので、仮想キーと走査コードの両方を入れる
                vk = int(arg, 0)
                scan = u.MapVirtualKeyW(vk, 0)
                send(kb(vk, scan, 0x0008))
                time.sleep(0.06)
                send(kb(vk, scan, 0x0008 | 0x0002))
                time.sleep(0.25)
            elif kind == "hotkey":
                keys = [int(v, 0) for v in arg.split(",")]
                held = []
                try:
                    for vk in keys:
                        guard(hwnd)
                        send(kb(vk, u.MapVirtualKeyW(vk, 0), 0x0008))
                        held.append(vk)
                    time.sleep(0.06)
                finally:
                    for vk in reversed(held):
                        send(kb(vk, u.MapVirtualKeyW(vk, 0), 0x0008 | 0x0002))
                time.sleep(0.25)
            elif kind == "hold":
                raw_vk, seconds = arg.split(",")
                vk = int(raw_vk, 0)
                duration = float(seconds)
                if not 0 < duration <= 10:
                    raise SystemExit("hold duration must be in (0, 10]")
                scan = u.MapVirtualKeyW(vk, 0)
                send(kb(vk, scan, 0x0008))
                try:
                    end = time.monotonic() + duration
                    while time.monotonic() < end:
                        guard(hwnd)
                        time.sleep(0.05)
                finally:
                    send(kb(vk, scan, 0x0008 | 0x0002))
                time.sleep(0.25)
            elif kind == "text":
                for ch in arg:
                    guard(hwnd)
                    send(kb(0, ord(ch), 4), kb(0, ord(ch), 6))  # KEYEVENTF_UNICODE
                    time.sleep(0.04)
                time.sleep(0.2)
        print("done", flush=True)
    finally:
        # 入力が終わったら、クライアントの窓を一番後ろへ下げ（隠しはしない）、元の窓（エージェントの画面）を前面に戻す
        if not was_topmost:
            u.SetWindowPos(hwnd, -2, 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0010)
        u.SetWindowPos(hwnd, 1, 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0010)  # HWND_BOTTOM・大きさと位置は変えない・前面にしない
        if previous and previous != hwnd:
            alt_scan = u.MapVirtualKeyW(0x12, 0)
            send(kb(0x12, alt_scan, 0x0008), kb(0x12, alt_scan, 0x0008 | 0x0002))
            u.SetForegroundWindow(previous)


main()
