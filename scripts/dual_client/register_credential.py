"""テスト用アカウントのパスワードを、Windowsの資格情報マネージャー（GCW_TEST_<名前>）へ登録する（設計書8.10）。
ユーザーが自分で打つ。パスワードは画面に出さず（入力は非表示）、ファイル・ログにも書かない。
usage: python -I register_credential.py A|B|C
"""
import ctypes
import getpass
import pathlib
import sys
from ctypes import wintypes

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from launch_account import ACCOUNTS, Credential  # noqa: E402

# RobloxのユーザーID → ログインに使うユーザー名（公開情報）
USERNAMES = {"A": "orionn1214", "B": "mojkoone", "C": "mmmmojr"}


def write_credential(target, username, password):
    api = ctypes.WinDLL("advapi32", use_last_error=True)
    api.CredWriteW.argtypes = [ctypes.POINTER(Credential), wintypes.DWORD]
    blob = password.encode("utf-16-le")
    buffer = (ctypes.c_ubyte * len(blob)).from_buffer_copy(blob)
    cred = Credential()
    cred.Type = 1  # CRED_TYPE_GENERIC
    cred.TargetName = target
    cred.CredentialBlobSize = len(blob)
    cred.CredentialBlob = ctypes.cast(buffer, ctypes.POINTER(ctypes.c_ubyte))
    cred.Persist = 2  # CRED_PERSIST_LOCAL_MACHINE（このPCのこのユーザーだけ）
    cred.UserName = username
    ok = api.CredWriteW(ctypes.byref(cred), 0)
    ctypes.memset(buffer, 0, len(blob))
    if not ok:
        raise RuntimeError(f"CredWriteW failed ({ctypes.get_last_error()})")


def main():
    label = sys.argv[1].upper()
    if label not in ACCOUNTS:
        print("usage: python -I register_credential.py A|B|C")
        return 1
    target = "GCW_TEST_" + label
    username = USERNAMES[label]
    print(f"テスト{label}（Robloxのユーザー名 {username}・UserId {ACCOUNTS[label]}）のパスワードを {target} に登録します。")
    print("入力した文字は表示されません。打ち終わったらEnterを押してください。")
    for _ in range(3):
        first = getpass.getpass("パスワード: ")
        second = getpass.getpass("確認のため、もう一度: ")
        if first and first == second:
            write_credential(target, username, first)
            first = second = None
            print(f"{target} に登録しました。この窓はEnterで閉じます。")
            input()
            return 0
        print("2回の入力が一致しないか、空でした。もう一度入れてください。")
    print("登録しませんでした。この窓はEnterで閉じます。")
    input()
    return 2


if __name__ == "__main__":
    sys.exit(main())
