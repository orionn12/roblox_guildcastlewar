"""1台で実音声を確かめる道具（PC-06）。追加のインストールは要らない（comtypes と numpy を使う）。

  devices                         … 音声の機器と、いまの既定の機器を表示する
  save-defaults <file>            … いまの既定の録音・再生の機器を保存する（あとで restore-defaults で戻す）
  set-capture <機器ID>            … 既定の録音機器（3つの役割すべて）を変える
  restore-defaults <file>         … save-defaults で保存した既定の機器へ戻す
  play <wav> <機器ID>             … wav をその再生機器だけに流す（例：VB-CABLE の CABLE Input）
  capture <pid> <秒> <out.wav>    … そのプロセスが出した音だけを録る（Windows のプロセス単位のループバック）
  capture-device <機器ID> <秒> <out.wav> … 録音機器（例：CABLE Output）に入っている音を録る（マイクに届いているかの確認）
  capture-output <機器ID> <秒> <out.wav> … 再生機器（例：スピーカー）から出ている音全体を録る
  app-input <pid> <機器ID|reset>  … 音量ミキサーの「アプリごとの入力機器」を設定する／reset で既定に戻す（テスト後に必ず戻す）
  level <機器ID>                  … 機器の音量と消音かどうかを読む（変更しない）
  mute <機器ID> on|off          … 機器の消音を切り替える（テスト中の音を部屋に出さない。テスト後は必ず off）
  sessions <機器ID> [秒]      … その機器を使っているプロセスと音の大きさ（例：Robloxがマイクを開いているか）
  signal <out.wav> [loud]         … 試験の声（話す→黙る を4回）を作る。区切りは out.wav.json に書く。loud で大きめ（実機の判定はこちら）
  analyze <signal.json> <録音.wav> … 録音に試験の声が入っているかを判定し、強さを出す

機器ID・音声には秘密は入っていない。既定の機器は、テストのあと必ず restore-defaults で戻す。
"""
import ctypes
import json
import subprocess
import sys
import threading
import time
import wave
from ctypes import HRESULT, POINTER, byref, c_int, c_uint32, c_uint64, c_ulonglong, c_void_p, c_wchar_p, wintypes

sys.coinit_flags = 0  # COMをマルチスレッドで使う（ループバックの完了通知は別のスレッドから来る）
import comtypes  # noqa: E402
from comtypes import COMMETHOD, GUID, IUnknown  # noqa: E402

import numpy as np  # noqa: E402

sys.stdout.reconfigure(encoding="utf-8")
CLSCTX_ALL = 23
eRender, eCapture = 0, 1
ROLES = (0, 1, 2)  # eConsole, eMultimedia, eCommunications
RATE = 48000


class WAVEFORMATEX(ctypes.Structure):
    _pack_ = 1
    _fields_ = [("wFormatTag", wintypes.WORD), ("nChannels", wintypes.WORD), ("nSamplesPerSec", wintypes.DWORD),
                ("nAvgBytesPerSec", wintypes.DWORD), ("nBlockAlign", wintypes.WORD), ("wBitsPerSample", wintypes.WORD),
                ("cbSize", wintypes.WORD)]


def pcm16(channels):
    return WAVEFORMATEX(1, channels, RATE, RATE * 2 * channels, 2 * channels, 16, 0)


class PROPVARIANT(ctypes.Structure):
    _fields_ = [("vt", wintypes.USHORT), ("r1", wintypes.USHORT), ("r2", wintypes.USHORT), ("r3", wintypes.USHORT),
                ("p1", c_void_p), ("p2", c_void_p)]


class PROPERTYKEY(ctypes.Structure):
    _fields_ = [("fmtid", GUID), ("pid", wintypes.DWORD)]


class IPropertyStore(IUnknown):
    _iid_ = GUID("{886d8eeb-8cf2-4446-8d02-cdba1dbdcf99}")
    _methods_ = [
        COMMETHOD([], HRESULT, "GetCount", (["out"], POINTER(wintypes.DWORD))),
        COMMETHOD([], HRESULT, "GetAt", (["in"], wintypes.DWORD), (["out"], POINTER(PROPERTYKEY))),
        COMMETHOD([], HRESULT, "GetValue", (["in"], POINTER(PROPERTYKEY)), (["in"], POINTER(PROPVARIANT))),
    ]


class IMMDevice(IUnknown):
    _iid_ = GUID("{D666063F-1587-4E43-81F1-B948E807363F}")
    _methods_ = [
        COMMETHOD([], HRESULT, "Activate", (["in"], POINTER(GUID)), (["in"], wintypes.DWORD), (["in"], c_void_p),
                  (["out"], POINTER(c_void_p))),
        COMMETHOD([], HRESULT, "OpenPropertyStore", (["in"], wintypes.DWORD), (["out"], POINTER(POINTER(IPropertyStore)))),
        COMMETHOD([], HRESULT, "GetId", (["out"], POINTER(c_wchar_p))),
        COMMETHOD([], HRESULT, "GetState", (["out"], POINTER(wintypes.DWORD))),
    ]


class IMMDeviceCollection(IUnknown):
    _iid_ = GUID("{0BD7A1BE-7A1A-44DB-8397-CC5392387B5E}")
    _methods_ = [
        COMMETHOD([], HRESULT, "GetCount", (["out"], POINTER(c_uint32))),
        COMMETHOD([], HRESULT, "Item", (["in"], c_uint32), (["out"], POINTER(POINTER(IMMDevice)))),
    ]


class IMMDeviceEnumerator(IUnknown):
    _iid_ = GUID("{A95664D2-9614-4F35-A746-DE8DB63617E6}")
    _methods_ = [
        COMMETHOD([], HRESULT, "EnumAudioEndpoints", (["in"], c_int), (["in"], wintypes.DWORD),
                  (["out"], POINTER(POINTER(IMMDeviceCollection)))),
        COMMETHOD([], HRESULT, "GetDefaultAudioEndpoint", (["in"], c_int), (["in"], c_int), (["out"], POINTER(POINTER(IMMDevice)))),
        COMMETHOD([], HRESULT, "GetDevice", (["in"], c_wchar_p), (["out"], POINTER(POINTER(IMMDevice)))),
    ]


class IAudioClient(IUnknown):
    _iid_ = GUID("{1CB9AD4C-DBFA-4c32-B178-C2F568A703B2}")
    _methods_ = [
        COMMETHOD([], HRESULT, "Initialize", (["in"], c_int), (["in"], wintypes.DWORD), (["in"], ctypes.c_longlong),
                  (["in"], ctypes.c_longlong), (["in"], POINTER(WAVEFORMATEX)), (["in"], c_void_p)),
        COMMETHOD([], HRESULT, "GetBufferSize", (["out"], POINTER(c_uint32))),
        COMMETHOD([], HRESULT, "GetStreamLatency", (["out"], POINTER(ctypes.c_longlong))),
        COMMETHOD([], HRESULT, "GetCurrentPadding", (["out"], POINTER(c_uint32))),
        COMMETHOD([], HRESULT, "IsFormatSupported", (["in"], c_int), (["in"], c_void_p), (["in"], c_void_p)),
        COMMETHOD([], HRESULT, "GetMixFormat", (["out"], POINTER(c_void_p))),
        COMMETHOD([], HRESULT, "GetDevicePeriod", (["in"], c_void_p), (["in"], c_void_p)),
        COMMETHOD([], HRESULT, "Start"),
        COMMETHOD([], HRESULT, "Stop"),
        COMMETHOD([], HRESULT, "Reset"),
        COMMETHOD([], HRESULT, "SetEventHandle", (["in"], wintypes.HANDLE)),
        COMMETHOD([], HRESULT, "GetService", (["in"], POINTER(GUID)), (["out"], POINTER(c_void_p))),
    ]


class IAudioRenderClient(IUnknown):
    _iid_ = GUID("{F294ACFC-3146-4483-A7BF-ADDCA7C260E2}")
    _methods_ = [
        COMMETHOD([], HRESULT, "GetBuffer", (["in"], c_uint32), (["out"], POINTER(c_void_p))),
        COMMETHOD([], HRESULT, "ReleaseBuffer", (["in"], c_uint32), (["in"], wintypes.DWORD)),
    ]


class IAudioCaptureClient(IUnknown):
    _iid_ = GUID("{C8ADBD64-E71E-48a0-A4DE-185C395CD317}")
    _methods_ = [
        COMMETHOD([], HRESULT, "GetBuffer", (["out"], POINTER(c_void_p)), (["out"], POINTER(c_uint32)),
                  (["out"], POINTER(wintypes.DWORD)), (["out"], POINTER(c_uint64)), (["out"], POINTER(c_uint64))),
        COMMETHOD([], HRESULT, "ReleaseBuffer", (["in"], c_uint32)),
        COMMETHOD([], HRESULT, "GetNextPacketSize", (["out"], POINTER(c_uint32))),
    ]


class IPolicyConfig(IUnknown):
    # Windowsの「既定の機器にする」で使われる非公開のインターフェース。SetDefaultEndpoint だけを使う
    _iid_ = GUID("{f8679f50-850a-41cf-9c72-430f290290c8}")
    _methods_ = [COMMETHOD([], HRESULT, name) for name in (
        "GetMixFormat", "GetDeviceFormat", "ResetDeviceFormat", "SetDeviceFormat", "GetProcessingPeriod",
        "SetProcessingPeriod", "GetShareMode", "SetShareMode", "GetPropertyValue", "SetPropertyValue")] + [
        COMMETHOD([], HRESULT, "SetDefaultEndpoint", (["in"], c_wchar_p), (["in"], c_int)),
    ]


class IActivateAudioInterfaceAsyncOperation(IUnknown):
    _iid_ = GUID("{72A22D78-CDE4-431D-B8CC-843A71199B6D}")
    _methods_ = [
        COMMETHOD([], HRESULT, "GetActivateResult", (["out"], POINTER(HRESULT)), (["out"], POINTER(POINTER(IUnknown)))),
    ]


class IActivateAudioInterfaceCompletionHandler(IUnknown):
    _iid_ = GUID("{41D949AB-9862-444A-80F6-C261334DA5EB}")
    _methods_ = [
        COMMETHOD([], HRESULT, "ActivateCompleted", (["in"], POINTER(IActivateAudioInterfaceAsyncOperation))),
    ]


class IAgileObject(IUnknown):
    _iid_ = GUID("{94ea2b94-e9cc-49e0-c0ff-ee64ca8f5b90}")
    _methods_ = []


class IAudioSessionControl2(IUnknown):
    _iid_ = GUID("{bfb7ff88-7239-4fc9-8fa2-07c950be9c6d}")
    _methods_ = [COMMETHOD([], HRESULT, "GetState", (["out"], POINTER(c_int)))] + [
        COMMETHOD([], HRESULT, name) for name in (
            "GetDisplayName", "SetDisplayName", "GetIconPath", "SetIconPath", "GetGroupingParam", "SetGroupingParam",
            "RegisterAudioSessionNotification", "UnregisterAudioSessionNotification", "GetSessionIdentifier",
            "GetSessionInstanceIdentifier")] + [
        COMMETHOD([], HRESULT, "GetProcessId", (["out"], POINTER(wintypes.DWORD))),
    ]


class IAudioSessionEnumerator(IUnknown):
    _iid_ = GUID("{E2F5BB11-0570-40CA-ACDD-3AA01277DEE8}")
    _methods_ = [
        COMMETHOD([], HRESULT, "GetCount", (["out"], POINTER(c_int))),
        COMMETHOD([], HRESULT, "GetSession", (["in"], c_int), (["out"], POINTER(POINTER(IAudioSessionControl2)))),
    ]


class IAudioSessionManager2(IUnknown):
    _iid_ = GUID("{77AA99A0-1BD6-484F-8BC7-2C654C9A9B6F}")
    _methods_ = [COMMETHOD([], HRESULT, name) for name in ("GetAudioSessionControl", "GetSimpleAudioVolume")] + [
        COMMETHOD([], HRESULT, "GetSessionEnumerator", (["out"], POINTER(POINTER(IAudioSessionEnumerator)))),
    ]


class IAudioMeterInformation(IUnknown):
    _iid_ = GUID("{C02216F6-8C67-4B5B-9D00-D008E73E0064}")
    _methods_ = [COMMETHOD([], HRESULT, "GetPeakValue", (["out"], POINTER(ctypes.c_float)))]


def cmd_sessions(device_id, seconds=3.0):
    # その機器を使っているプロセスと、その音の大きさ（最大値）を表示する。録音機器なら「誰がマイクを開いているか」が分かる
    device = enumerator().GetDevice(device_id)
    manager = ctypes.cast(device.Activate(byref(IAudioSessionManager2._iid_), CLSCTX_ALL, None), POINTER(IAudioSessionManager2))
    sessions = manager.GetSessionEnumerator()
    rows = []
    for i in range(sessions.GetCount()):
        control = sessions.GetSession(i)
        try:
            meter = control.QueryInterface(IAudioMeterInformation)
        except comtypes.COMError:
            meter = None
        rows.append((control.GetProcessId(), control.GetState(), meter))
    peaks = {i: 0.0 for i in range(len(rows))}
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        for i, (_, _, meter) in enumerate(rows):
            if meter:
                peaks[i] = max(peaks[i], meter.GetPeakValue())
        time.sleep(0.05)
    for i, (pid, state, _) in enumerate(rows):
        print(f"pid {pid}\tstate {['inactive', 'active', 'expired'][state] if 0 <= state < 3 else state}\tpeak {peaks[i]:.3f}")


def app_device(pid, flow, device_id):
    """Windowsの音量ミキサーの「アプリごとの入力・出力機器」を設定する（device_id が None なら既定に戻す）。
    設定はそのアプリ（exe）に残るので、テストが終わったら必ず None で戻す。"""
    combase = ctypes.WinDLL("combase")
    combase.WindowsCreateString.argtypes = [c_wchar_p, c_uint32, POINTER(c_void_p)]
    combase.RoGetActivationFactory.argtypes = [c_void_p, POINTER(GUID), POINTER(c_void_p)]
    name = "Windows.Media.Internal.AudioPolicyConfig"
    hname = c_void_p()
    combase.WindowsCreateString(name, len(name), byref(hname))
    factory = c_void_p()
    iid = GUID("{ab3d4648-e242-459f-b02f-541c70306324}")  # IAudioPolicyConfigFactory（Windows 10 21H2以降）
    hr = combase.RoGetActivationFactory(hname, byref(iid), byref(factory))
    if hr != 0:
        raise SystemExit(f"AudioPolicyConfig unavailable hr={hr & 0xFFFFFFFF:#x}")
    vtable = ctypes.cast(ctypes.cast(factory, POINTER(c_void_p))[0], POINTER(c_void_p))
    setter = ctypes.WINFUNCTYPE(HRESULT, c_void_p, wintypes.DWORD, c_int, c_int, c_void_p)(vtable[25])
    hdev = c_void_p()
    if device_id:
        interface = "{2eef81be-33fa-4800-9670-1cd474972c3f}" if flow == eCapture else "{e6327cad-dcec-4949-ae8a-991e976a79d2}"
        full = f"\\\\?\\SWD#MMDEVAPI#{device_id}#{interface}"
        combase.WindowsCreateString(full, len(full), byref(hdev))
    for role in (0, 1):  # eConsole・eMultimedia（音量ミキサーと同じ）
        setter(factory, pid, flow, role, hdev)


class IAudioEndpointVolume(IUnknown):
    _iid_ = GUID("{5CDF2C82-841E-4546-9722-0CF74078229A}")
    _methods_ = [COMMETHOD([], HRESULT, n) for n in (
        "RegisterControlChangeNotify", "UnregisterControlChangeNotify", "GetChannelCount", "SetMasterVolumeLevel",
        "SetMasterVolumeLevelScalar", "GetMasterVolumeLevel")] + [
        COMMETHOD([], HRESULT, "GetMasterVolumeLevelScalar", (["out"], POINTER(ctypes.c_float)))] + [
        COMMETHOD([], HRESULT, n) for n in (
            "SetChannelVolumeLevel", "SetChannelVolumeLevelScalar", "GetChannelVolumeLevel", "GetChannelVolumeLevelScalar")] + [
        COMMETHOD([], HRESULT, "SetMute", (["in"], wintypes.BOOL), (["in"], POINTER(GUID))),
        COMMETHOD([], HRESULT, "GetMute", (["out"], POINTER(wintypes.BOOL)))]


def cmd_level(device_id):
    # 機器の音量（0〜1）と消音かどうかを読む（変更しない）
    device = enumerator().GetDevice(device_id)
    volume = ctypes.cast(device.Activate(byref(IAudioEndpointVolume._iid_), CLSCTX_ALL, None), POINTER(IAudioEndpointVolume))
    print(f"{name_of(device)}\tstate {device.GetState()}\tvolume {volume.GetMasterVolumeLevelScalar():.2f}\tmuted {bool(volume.GetMute())}")


def enumerator():
    return comtypes.CoCreateInstance(GUID("{BCDE0395-E52F-467C-8E3D-C4579291692E}"), IMMDeviceEnumerator, CLSCTX_ALL)


def name_of(device):
    store = device.OpenPropertyStore(0)
    key = PROPERTYKEY(GUID("{a45c254e-df1c-4efd-8020-67d146a850e0}"), 14)
    value = PROPVARIANT()
    store.GetValue(byref(key), byref(value))
    return ctypes.wstring_at(value.p1) if value.vt == 31 and value.p1 else "?"


def defaults():
    e = enumerator()
    result = {}
    for flow, label in ((eRender, "render"), (eCapture, "capture")):
        for role in ROLES:
            try:
                result[f"{label}{role}"] = e.GetDefaultAudioEndpoint(flow, role).GetId()
            except comtypes.COMError:
                result[f"{label}{role}"] = None
    return result


def set_default(device_id, roles=ROLES):
    policy = comtypes.CoCreateInstance(GUID("{870af99c-171d-4f9e-af0d-e63df40c2bc9}"), IPolicyConfig, CLSCTX_ALL)
    for role in roles:
        policy.SetDefaultEndpoint(device_id, role)


def cmd_devices():
    e = enumerator()
    now = defaults()
    for flow, label in ((eRender, "再生"), (eCapture, "録音")):
        devices = e.EnumAudioEndpoints(flow, 1)
        for i in range(devices.GetCount()):
            d = devices.Item(i)
            did = d.GetId()
            marks = [k for k, v in now.items() if v == did]
            print(f"{label}\t{name_of(d)}\t{did}\t{' '.join(marks)}")


def render(wav_path, device_id):
    with wave.open(wav_path, "rb") as w:
        assert w.getsampwidth() == 2 and w.getframerate() == RATE, "48kHz・16bitのwavだけ"
        channels = w.getnchannels()
        data = w.readframes(w.getnframes())
    device = enumerator().GetDevice(device_id)
    client = ctypes.cast(device.Activate(byref(IAudioClient._iid_), CLSCTX_ALL, None), POINTER(IAudioClient))
    fmt = pcm16(channels)
    client.Initialize(0, 0x80000000 | 0x08000000, 2_000_000, 0, byref(fmt), None)  # 自動で機器の形式へ変換
    size = client.GetBufferSize()
    renderer = ctypes.cast(client.GetService(byref(IAudioRenderClient._iid_)), POINTER(IAudioRenderClient))
    frame = fmt.nBlockAlign
    total, done = len(data) // frame, 0
    client.Start()
    while done < total:
        free = size - client.GetCurrentPadding()
        n = min(free, total - done)
        if n > 0:
            buf = renderer.GetBuffer(n)
            ctypes.memmove(buf, data[done * frame:(done + n) * frame], n * frame)
            renderer.ReleaseBuffer(n, 0)
            done += n
        time.sleep(0.01)
    while client.GetCurrentPadding() > 0:
        time.sleep(0.02)
    client.Stop()


class Completion(comtypes.COMObject):
    _com_interfaces_ = [IActivateAudioInterfaceCompletionHandler, IAgileObject]

    def __init__(self):
        super().__init__()
        self.done = threading.Event()

    def ActivateCompleted(self, operation):
        self.done.set()
        return 0


def record(client, seconds, out_path, label):
    fmt = pcm16(2)
    event = ctypes.windll.kernel32.CreateEventW(None, False, False, None)
    client.SetEventHandle(event)
    grabber = ctypes.cast(client.GetService(byref(IAudioCaptureClient._iid_)), POINTER(IAudioCaptureClient))
    chunks, frames_needed, got = [], int(seconds * RATE), 0
    client.Start()
    started = time.monotonic()
    while got < frames_needed and time.monotonic() - started < seconds + 5:
        ctypes.windll.kernel32.WaitForSingleObject(event, 200)
        while grabber.GetNextPacketSize():
            buf, n, flags, _, _ = grabber.GetBuffer()
            chunks.append(b"\0" * (n * fmt.nBlockAlign) if flags & 0x2 or not buf else ctypes.string_at(buf, n * fmt.nBlockAlign))
            grabber.ReleaseBuffer(n)
            got += n
    client.Stop()
    with wave.open(out_path, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(chunks))
    print(f"captured {got / RATE:.1f}s from {label} -> {out_path}")


def capture_device(device_id, seconds, out_path, loopback=False):
    # 録音機器（例：CABLE Output）にいま入っている音、または再生機器（loopback）から出ている音全体を録る
    device = enumerator().GetDevice(device_id)
    client = ctypes.cast(device.Activate(byref(IAudioClient._iid_), CLSCTX_ALL, None), POINTER(IAudioClient))
    fmt = pcm16(2)
    client.Initialize(0, (0x00020000 if loopback else 0) | 0x00040000 | 0x80000000 | 0x08000000, 2_000_000, 0, byref(fmt), None)
    record(client, seconds, out_path, device_id)


def capture(pid, seconds, out_path):
    class LOOPBACK(ctypes.Structure):
        _fields_ = [("ActivationType", c_int), ("TargetProcessId", wintypes.DWORD), ("ProcessLoopbackMode", c_int)]

    params = LOOPBACK(1, pid, 0)  # 1＝プロセスのループバック、0＝そのプロセスと子プロセスの音を含める
    prop = PROPVARIANT()
    prop.vt = 65  # VT_BLOB
    prop.p1 = ctypes.sizeof(params)
    prop.p2 = ctypes.cast(byref(params), c_void_p)
    handler = Completion()
    operation = POINTER(IActivateAudioInterfaceAsyncOperation)()
    activate = ctypes.WinDLL("Mmdevapi").ActivateAudioInterfaceAsync
    activate.argtypes = [c_wchar_p, POINTER(GUID), POINTER(PROPVARIANT), c_void_p, POINTER(POINTER(IActivateAudioInterfaceAsyncOperation))]
    activate.restype = HRESULT
    sink = handler.QueryInterface(IActivateAudioInterfaceCompletionHandler)
    activate("VAD\\Process_Loopback", byref(IAudioClient._iid_), byref(prop), sink, byref(operation))
    if not handler.done.wait(10):
        raise SystemExit("プロセスのループバックを開けなかった（時間切れ）")
    hr, unknown = operation.GetActivateResult()
    if hr != 0:
        raise SystemExit(f"プロセスのループバックを開けなかった hr={hr & 0xFFFFFFFF:#x}")
    client = unknown.QueryInterface(IAudioClient)
    fmt = pcm16(2)
    client.Initialize(0, 0x00020000 | 0x00040000 | 0x80000000, 2_000_000, 0, byref(fmt), None)
    record(client, seconds, out_path, f"pid {pid}")


def cmd_signal(out_path, loud=False):
    # 話す（約3秒）→黙る（4秒）を4回。Robloxの雑音除去で消えないよう、機械音ではなく合成の声にする
    speech = out_path + ".speech.wav"
    ps = (
        "Add-Type -AssemblyName System.Speech; $s = New-Object System.Speech.Synthesis.SpeechSynthesizer; "
        "$f = New-Object System.Speech.AudioFormat.SpeechAudioFormatInfo 48000, ([System.Speech.AudioFormat.AudioBitsPerSample]::Sixteen), ([System.Speech.AudioFormat.AudioChannel]::Mono); "
        f"$s.SetOutputToWaveFile('{speech}', $f); $s.Rate = 1; "
        "$s.Speak('テストです。音声の確認をしています。いち、に、さん。'); $s.Dispose()"
    )
    subprocess.run(["powershell", "-NoProfile", "-Command", ps], check=True)
    with wave.open(speech, "rb") as w:
        voice = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype(np.float32)
    voice = voice[: 3 * RATE]
    voice *= 0.7 * 32767 / max(1.0, float(np.abs(voice).max()))
    if loud:
        # 11/4：Robloxの声の処理で弱まり判定が不安定だったため、約4倍に上げて頭打ちを丸める（平均の大きさが約3倍）
        x = voice / 32767
        voice = (np.tanh(x * 4) / np.tanh(4 * 0.7) * 0.95 * 32767).astype(np.float32)
    silence = np.zeros(4 * RATE, dtype=np.float32)
    parts, spans, at = [silence[: RATE]], [], 1.0
    for _ in range(4):
        spans.append([at, at + len(voice) / RATE])
        parts += [voice, silence]
        at += (len(voice) + len(silence)) / RATE
    signal = np.concatenate(parts).astype(np.int16)
    with wave.open(out_path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(signal.tobytes())
    with open(out_path + ".json", "w", encoding="utf-8") as f:
        json.dump({"seconds": len(signal) / RATE, "speech": spans}, f)
    print(f"signal {len(signal) / RATE:.1f}s, speech spans {spans}")


def band_envelope(samples, hop=0.05):
    # 声の帯域（300〜3400Hz）の強さを50ミリ秒ごとに出す
    n = int(hop * RATE)
    frames = len(samples) // n
    window = np.hanning(n)
    freqs = np.fft.rfftfreq(n, 1 / RATE)
    band = (freqs >= 300) & (freqs <= 3400)
    out = np.zeros(frames)
    for i in range(frames):
        spec = np.abs(np.fft.rfft(samples[i * n:(i + 1) * n] * window))
        out[i] = np.sqrt(np.mean(spec[band] ** 2))
    return out


def bands(samples, hop=0.05, count=32):
    # 50ミリ秒ごとに、声の帯域を32本に分けた強さ（対数）。音楽が鳴っていても、声の形が一致するかを比べられる
    n = int(hop * RATE)
    frames = len(samples) // n
    window = np.hanning(n)
    freqs = np.fft.rfftfreq(n, 1 / RATE)
    edges = np.geomspace(300, 3400, count + 1)
    out = np.zeros((frames, count))
    for i in range(frames):
        spec = np.abs(np.fft.rfft(samples[i * n:(i + 1) * n] * window)) ** 2
        for b in range(count):
            sel = (freqs >= edges[b]) & (freqs < edges[b + 1])
            out[i, b] = np.log10(spec[sel].sum() + 1e-9)
    return out


def load_mono(path):
    with wave.open(path, "rb") as w:
        raw = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype(np.float32)
        return raw.reshape(-1, w.getnchannels()).mean(axis=1) / 32768.0


def spectral_match(signal_wav, recording_wav, play_offset, hop=0.05):
    src, rec = bands(load_mono(signal_wav), hop), bands(load_mono(recording_wav), hop)
    energy = src.mean(axis=1)
    speech = np.where(energy > np.percentile(energy, 60))[0]  # 声が出ているフレームだけで比べる
    src_c = src - src.mean(axis=1, keepdims=True)
    rec_c = rec - rec.mean(axis=0, keepdims=True)  # 帯域ごとの平均（音楽などの定常の音）を引く
    rec_c = rec_c - rec_c.mean(axis=1, keepdims=True)
    base = int(play_offset / hop)
    scores = []
    for lag in range(0, int(6 / hop)):
        idx = speech + base + lag
        ok = idx < len(rec_c)
        a, b = src_c[speech[ok]], rec_c[idx[ok]]
        num = (a * b).sum(axis=1)
        den = np.sqrt((a * a).sum(axis=1) * (b * b).sum(axis=1)) + 1e-9
        scores.append(float(np.mean(num / den)) if ok.any() else 0.0)
    scores = np.array(scores)
    best = int(scores.argmax())
    others = np.delete(scores, range(max(0, best - 4), min(len(scores), best + 5)))
    z = (scores[best] - np.median(others)) / (others.std() + 1e-9)
    return {"match": round(float(scores[best]), 3), "match_z": round(float(z), 1), "match_delay_s": round(best * hop, 2)}


def cmd_analyze(signal_json, recording, play_offset=0.0):
    info = json.load(open(signal_json, encoding="utf-8"))
    raw = load_mono(recording) * 32768.0
    hop = 0.05
    env = band_envelope(raw / 32768.0, hop)
    # 声の途中の息つぎで途切れないよう、0.4秒の幅で最大をとり、デシベルで比べる
    width = int(0.4 / hop)
    env = np.array([env[max(0, i - width // 2):i + width // 2 + 1].max() for i in range(len(env))])
    env = 20 * np.log10(np.maximum(env, 1e-6))
    expected = np.zeros(len(env))
    for start, end in info["speech"]:
        expected[int((start + play_offset) / hop):int((end + play_offset) / hop)] = 1
    best = (-1.0, 0)
    for lag in range(0, int(6 / hop)):  # 声が届くまでの遅れ（再生の起動＋通信。0〜6秒）を探す
        shifted = np.roll(expected, lag)
        shifted[:lag] = 0
        if shifted.std() == 0 or env.std() == 0:
            continue
        corr = float(np.corrcoef(shifted, env)[0, 1])
        if corr > best[0]:
            best = (corr, lag)
    corr, lag = best
    shifted = np.roll(expected, lag)
    shifted[:lag] = 0
    on, off = env[shifted == 1], env[shifted == 0]
    on_db = float(np.median(on)) if len(on) else -120.0
    off_db = float(np.median(off)) if len(off) else -120.0
    match = spectral_match(signal_json[: -len(".json")], recording, play_offset, hop)
    # 声の形が、ほかの遅れのときより飛び抜けて一致する（z≥6）なら「届いた」。音楽が鳴っていても判定できる
    heard = (corr >= 0.5 and on_db - off_db >= 6) or match["match_z"] >= 6
    result = {"heard": bool(heard), "correlation": round(corr, 3), "delay_s": round(lag * hop, 2),
              "speech_db": round(on_db, 1), "silence_db": round(off_db, 1), "difference_db": round(on_db - off_db, 1), **match}
    print(json.dumps(result, ensure_ascii=False))
    return result


def cmd_mute(device_id, on):
    # 機器の消音を切り替える（11/4：テスト中の音を部屋に出さないため。テスト後は必ず元に戻す）
    device = enumerator().GetDevice(device_id)
    volume = ctypes.cast(device.Activate(byref(IAudioEndpointVolume._iid_), CLSCTX_ALL, None), POINTER(IAudioEndpointVolume))
    volume.SetMute(on, None)
    print(f"{name_of(device)}	muted {bool(volume.GetMute())}")


def main():
    cmd, args = sys.argv[1], sys.argv[2:]
    if cmd == "devices":
        cmd_devices()
    elif cmd == "save-defaults":
        json.dump(defaults(), open(args[0], "w", encoding="utf-8"), indent=1)
        print("saved", args[0])
    elif cmd == "set-capture":
        set_default(args[0])
        print("capture default ->", args[0])
    elif cmd == "restore-defaults":
        saved = json.load(open(args[0], encoding="utf-8"))
        for key, did in saved.items():
            if did:
                set_default(did, (int(key[-1]),))
        print("restored", json.dumps(defaults() == saved))
    elif cmd == "play":
        render(args[0], args[1])
        print("played", args[0])
    elif cmd == "capture":
        capture(int(args[0]), float(args[1]), args[2])
    elif cmd == "capture-device":
        capture_device(args[0], float(args[1]), args[2])
    elif cmd == "app-input":
        app_device(int(args[0]), eCapture, None if args[1] == "reset" else args[1])
        print("app input", args[0], "->", args[1])
    elif cmd == "mute":
        cmd_mute(args[0], args[1] == "on")
    elif cmd == "level":
        cmd_level(args[0])
    elif cmd == "sessions":
        cmd_sessions(args[0], float(args[1]) if len(args) > 1 else 3.0)
    elif cmd == "capture-output":
        capture_device(args[0], float(args[1]), args[2], loopback=True)
    elif cmd == "signal":
        cmd_signal(args[0], len(args) > 1 and args[1] == "loud")
    elif cmd == "analyze":
        cmd_analyze(args[0], args[1], float(args[2]) if len(args) > 2 else 0.0)
    else:
        raise SystemExit(__doc__)


main()
