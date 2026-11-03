"""2つのクライアントの窓を画面に収まるよう左右に並べる（前面にはしない）。usage: python place_windows.py <pidA> <pidB>"""
import ctypes
import sys
import time
from ctypes import wintypes

u = ctypes.WinDLL("user32")
u.SetProcessDPIAware()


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


work = wintypes.RECT()
u.SystemParametersInfoW(0x0030, 0, ctypes.byref(work), 0)  # 作業領域（タスクバーを除く）
half = (work.right - work.left) // 2
for i, pid in enumerate(int(v) for v in sys.argv[1:3]):
    # SWP_NOZORDER | SWP_NOACTIVATE：重なり順と前面は変えない
    hwnd = window(pid)
    if not u.SetWindowPos(hwnd, 0, work.left + i * half, work.top, half, work.bottom - work.top, 0x0004 | 0x0010):
        raise SystemExit("window placement failed")
    time.sleep(0.2)
    # クライアントの最小幅が画面の半分より広い場合は重ね、画面外へは出さない。
    actual = wintypes.RECT()
    u.GetWindowRect(hwnd, ctypes.byref(actual))
    x = max(work.left, min(actual.left, work.right - (actual.right - actual.left)))
    y = max(work.top, min(actual.top, work.bottom - (actual.bottom - actual.top)))
    u.SetWindowPos(hwnd, 0, x, y, 0, 0, 0x0001 | 0x0004 | 0x0010)
print("placed", half, work.bottom - work.top)
