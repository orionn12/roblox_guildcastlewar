"""公式PC版Robloxを1台で2つ同時に動かすための常駐プログラム（設計書 8.10「1台で2人同時に動かすテスト」）。

公式PC版は起動時に名前つきの印を2つ作り（ROBLOX_singletonMutex と ROBLOX_singletonEvent）、
2つ目を起動すると1つ目を閉じる。クライアントより先に、同じ名前を「別の種類」で作っておくと、
クライアントは印を作れず（ログに "Cannot create event to secure single process"）、1つ目を閉じなくなる。
クライアントの中身・通信・認証には触れない。止めるまで動き続ける（作業の終わりに必ず止める）。
usage: python -I hold_singleton.py
"""
import ctypes
import time
from ctypes import wintypes

k = ctypes.WinDLL("kernel32", use_last_error=True)
k.CreateMutexW.restype = wintypes.HANDLE
k.CreateEventW.restype = wintypes.HANDLE
handles = [
    k.CreateEventW(None, True, False, "ROBLOX_singletonMutex"),
    k.CreateMutexW(None, False, "ROBLOX_singletonEvent"),
]
if not all(handles):
    # クライアントがすでに動いていると、その印が先にあるので作れない
    raise SystemExit("先にRobloxのクライアントをすべて閉じてから起動してください")
print("holding: Roblox clients started from now on can run side by side", flush=True)
while True:
    time.sleep(60)
