"""Explicitly requested, scoped Roblox snapshot; never reads profile values."""
import argparse
import ctypes
from ctypes import wintypes
from datetime import datetime, timedelta, timezone
import json
import os
import urllib.error
import urllib.request

UNIVERSE_ID = 10770123749
ENDPOINT = f"https://apis.roblox.com/cloud/v2/universes/{UNIVERSE_ID}/data-stores:snapshot"
CREDENTIAL_TARGET = "GCW_SNAPSHOT_KEY"
SCOPE = "universe-datastores.control:snapshot"


class SnapshotError(Exception):
    pass


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None  # Never forward the credential to a redirect destination.


def utc_time(value):
    try:
        result = datetime.fromisoformat(value.replace("Z", "+00:00"))
        if result.tzinfo is None:
            raise ValueError()
        return result.astimezone(timezone.utc)
    except (ValueError, TypeError, AttributeError):
        raise SnapshotError("Invalid snapshot timestamp") from None


def read_api_key():
    if os.name != "nt":
        raise SnapshotError("Windows Credential Manager is required")

    class Credential(ctypes.Structure):
        _fields_ = [
            ("Flags", wintypes.DWORD), ("Type", wintypes.DWORD),
            ("TargetName", wintypes.LPWSTR), ("Comment", wintypes.LPWSTR),
            ("LastWritten", wintypes.FILETIME), ("CredentialBlobSize", wintypes.DWORD),
            ("CredentialBlob", ctypes.POINTER(ctypes.c_ubyte)), ("Persist", wintypes.DWORD),
            ("AttributeCount", wintypes.DWORD), ("Attributes", ctypes.c_void_p),
            ("TargetAlias", wintypes.LPWSTR), ("UserName", wintypes.LPWSTR),
        ]

    api = ctypes.WinDLL("advapi32", use_last_error=True)
    ptr = ctypes.POINTER(Credential)()
    api.CredReadW.argtypes = [wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD,
                             ctypes.POINTER(ctypes.POINTER(Credential))]
    api.CredFree.argtypes = [ctypes.c_void_p]
    if not api.CredReadW(CREDENTIAL_TARGET, 1, 0, ctypes.byref(ptr)):
        raise SnapshotError("Snapshot credential is not registered")
    try:
        size = ptr.contents.CredentialBlobSize
        if not 0 < size <= 65536 or size % 2:
            raise SnapshotError("Invalid snapshot credential")
        try:
            value = ctypes.string_at(ptr.contents.CredentialBlob, size).decode("utf-16-le")
        except UnicodeError:
            raise SnapshotError("Invalid snapshot credential") from None
        if not value or "\r" in value or "\n" in value:
            raise SnapshotError("Invalid snapshot credential")
        return value
    finally:
        api.CredFree(ptr)


def take_snapshot(api_key, not_before, opener=None):
    request = urllib.request.Request(
        ENDPOINT, data=b"{}", method="POST",
        headers={"x-api-key": api_key, "Content-Type": "application/json"},
    )
    client = opener or urllib.request.build_opener(NoRedirect())
    try:
        with client.open(request, timeout=30) as response:
            if response.status != 200:
                raise SnapshotError(f"Snapshot request returned HTTP {response.status}")
            raw = response.read(65537)
        if len(raw) > 65536:
            raise SnapshotError("Invalid snapshot response")
        data = json.loads(raw)
        if not isinstance(data, dict) or not isinstance(data.get("newSnapshotTaken", False), bool):
            raise SnapshotError("Invalid snapshot response")
        latest = utc_time(data.get("latestSnapshotTime"))
        if latest > datetime.now(timezone.utc) + timedelta(minutes=5):
            raise SnapshotError("Snapshot timestamp is unexpectedly in the future")
        # One snapshot per UTC day: a successful no-op can still be too old.
        fresh = latest >= not_before
        return {"universeId": UNIVERSE_ID,
                "newSnapshotTaken": data.get("newSnapshotTaken", False),
                "latestSnapshotTime": latest.isoformat(), "meetsRequiredTime": fresh}
    except urllib.error.HTTPError as error:
        raise SnapshotError(f"Snapshot request returned HTTP {error.code}") from None
    except (urllib.error.URLError, TimeoutError, OSError):
        raise SnapshotError("Snapshot network request failed") from None
    except (ValueError, UnicodeError):
        raise SnapshotError("Invalid snapshot response") from None


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--request", action="store_true")
    parser.add_argument("--not-before", help="Required UTC snapshot boundary, ISO 8601")
    args = parser.parse_args(argv)
    if not args.request:
        print(json.dumps({"requestSent": False, "universeId": UNIVERSE_ID,
                          "requiredScope": SCOPE, "credentialTarget": CREDENTIAL_TARGET}))
        return 0
    try:
        boundary = utc_time(args.not_before) if args.not_before else datetime.now(timezone.utc) - timedelta(seconds=5)
        key = read_api_key()
        try:
            result = take_snapshot(key, boundary)
        finally:
            key = None
        print(json.dumps(result))
        return 0 if result["meetsRequiredTime"] else 3
    except SnapshotError as error:
        print(str(error))  # Controlled messages only; never print request/response bodies.
        return 2
    except Exception:
        print("Snapshot could not complete; sensitive diagnostic details suppressed")
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
