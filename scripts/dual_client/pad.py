"""仮想コントローラー（ViGEmBus・Xbox 360形式）を常駐させ、命令ファイルの指示どおりに操作する。
クライアントの起動中に新しくつなぐとクライアントが固まったので（11/3）、クライアントより先に起動しておく。
命令ファイル（1行ずつ）：stick x y 秒（-1〜1）／ button A|B|X|Y|START|BACK|LB|RB|UP|DOWN|LEFT|RIGHT 回数／ quit
usage: python pad.py <vgamepadのフォルダ> <命令ファイル>
"""
import pathlib
import sys
import time

sys.path.insert(0, sys.argv[1])
import vgamepad as vg  # noqa: E402

BUTTONS = {
    "A": vg.XUSB_BUTTON.XUSB_GAMEPAD_A, "B": vg.XUSB_BUTTON.XUSB_GAMEPAD_B,
    "X": vg.XUSB_BUTTON.XUSB_GAMEPAD_X, "Y": vg.XUSB_BUTTON.XUSB_GAMEPAD_Y,
    "START": vg.XUSB_BUTTON.XUSB_GAMEPAD_START, "BACK": vg.XUSB_BUTTON.XUSB_GAMEPAD_BACK,
    "LB": vg.XUSB_BUTTON.XUSB_GAMEPAD_LEFT_SHOULDER, "RB": vg.XUSB_BUTTON.XUSB_GAMEPAD_RIGHT_SHOULDER,
    "UP": vg.XUSB_BUTTON.XUSB_GAMEPAD_DPAD_UP, "DOWN": vg.XUSB_BUTTON.XUSB_GAMEPAD_DPAD_DOWN,
    "LEFT": vg.XUSB_BUTTON.XUSB_GAMEPAD_DPAD_LEFT, "RIGHT": vg.XUSB_BUTTON.XUSB_GAMEPAD_DPAD_RIGHT,
}
commands = pathlib.Path(sys.argv[2])
pad = vg.VX360Gamepad()
print("pad connected", flush=True)
done = 0
while True:
    time.sleep(0.2)
    lines = commands.read_text(encoding="utf-8").splitlines() if commands.exists() else []
    for line in lines[done:]:
        done += 1
        parts = line.split()
        if not parts:
            continue
        if parts[0] == "quit":
            raise SystemExit(0)
        if parts[0] == "stick":
            pad.left_joystick_float(float(parts[1]), float(parts[2]))
            pad.update()
            time.sleep(float(parts[3]))
            pad.reset()
            pad.update()
        elif parts[0] == "button":
            for _ in range(int(parts[2]) if len(parts) > 2 else 1):
                pad.press_button(button=BUTTONS[parts[1]])
                pad.update()
                time.sleep(0.12)
                pad.release_button(button=BUTTONS[parts[1]])
                pad.update()
                time.sleep(0.3)
        print("did", line, flush=True)
