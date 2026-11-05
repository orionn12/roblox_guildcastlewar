"""指定したテスト用Roblox/Studioの音声セッションだけを、終了まで消音する。"""
import argparse
import time

import psutil
from pycaw.pycaw import AudioSession, AudioUtilities, IAudioSessionControl2


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("pid", type=int)
    args = parser.parse_args()
    process = psutil.Process(args.pid)
    if process.name().lower() not in {"robloxplayerbeta.exe", "robloxstudiobeta.exe"}:
        raise SystemExit("test Roblox/Studio process required")
    started = process.create_time()
    while process.is_running() and process.create_time() == started:
        for device in AudioUtilities.GetAllDevices(data_flow=0, device_state=1):
            enumerator = device.AudioSessionManager.GetSessionEnumerator()
            for index in range(enumerator.GetCount()):
                control = enumerator.GetSession(index).QueryInterface(IAudioSessionControl2)
                session = AudioSession(control)
                if session.ProcessId == args.pid:
                    session.SimpleAudioVolume.SetMute(1, None)
        time.sleep(0.2)


if __name__ == "__main__":
    try:
        main()
    except (psutil.NoSuchProcess, psutil.ZombieProcess):
        pass
