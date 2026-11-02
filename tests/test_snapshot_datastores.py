import contextlib
from datetime import datetime, timedelta, timezone
import importlib.util
import io
import json
from pathlib import Path
import unittest
from unittest.mock import patch
import urllib.error

spec = importlib.util.spec_from_file_location(
    "snapshot_client", Path(__file__).resolve().parents[1] / "scripts" / "snapshot_datastores.py")
client = importlib.util.module_from_spec(spec)
spec.loader.exec_module(client)


class Response(io.BytesIO):
    status = 200


class FakeOpener:
    def __init__(self, data=None, error=None):
        self.data, self.error, self.requests = data, error, []

    def open(self, request, timeout):
        self.requests.append(request)
        assert timeout == 30
        if self.error:
            raise self.error
        return Response(json.dumps(self.data).encode())


class SnapshotTests(unittest.TestCase):
    def setUp(self):
        self.now = datetime.now(timezone.utc)
        self.data = {"newSnapshotTaken": True, "latestSnapshotTime": self.now.isoformat()}

    def test_fixed_target_and_empty_request_body(self):
        opener = FakeOpener(self.data)
        result = client.take_snapshot("fixture-not-real-key", self.now - timedelta(seconds=2), opener)
        request = opener.requests[0]
        self.assertEqual(request.full_url, client.ENDPOINT)
        self.assertEqual(request.get_method(), "POST")
        self.assertEqual(request.data, b"{}")
        self.assertEqual(request.get_header("X-api-key"), "fixture-not-real-key")
        self.assertTrue(result["meetsRequiredTime"])
        self.assertNotIn("fixture-not-real-key", json.dumps(result))

    def test_daily_noop_does_not_claim_a_new_backup(self):
        self.data["newSnapshotTaken"] = False
        self.data["latestSnapshotTime"] = (self.now - timedelta(hours=2)).isoformat()
        result = client.take_snapshot("fixture", self.now, FakeOpener(self.data))
        self.assertFalse(result["newSnapshotTaken"])
        self.assertFalse(result["meetsRequiredTime"])

    def test_no_request_or_credential_read_by_default(self):
        with patch.object(client, "read_api_key", side_effect=AssertionError("must not read")), contextlib.redirect_stdout(io.StringIO()) as output:
            self.assertEqual(client.main([]), 0)
        self.assertFalse(json.loads(output.getvalue())["requestSent"])

    def test_http_errors_do_not_echo_headers_or_bodies(self):
        error = urllib.error.HTTPError(client.ENDPOINT, 403, "fixture-sensitive", None, None)
        with self.assertRaisesRegex(client.SnapshotError, "HTTP 403") as raised:
            client.take_snapshot("fixture-sensitive", self.now, FakeOpener(error=error))
        self.assertNotIn("fixture-sensitive", str(raised.exception))

    def test_missing_invalid_and_future_timestamps(self):
        for timestamp in [None, "not-a-time", "2026-11-02T00:00:00", (self.now + timedelta(days=1)).isoformat()]:
            with self.subTest(timestamp=timestamp), self.assertRaises(client.SnapshotError):
                client.take_snapshot("fixture", self.now, FakeOpener({"latestSnapshotTime": timestamp}))

    def test_redirect_is_not_followed(self):
        handler = client.NoRedirect()
        self.assertIsNone(handler.redirect_request(None, None, 302, "redirect", {}, "https://example.invalid"))

    def test_stale_snapshot_returns_nonzero(self):
        with patch.object(client, "read_api_key", return_value="fixture"), patch.object(
                client, "take_snapshot", return_value={"meetsRequiredTime": False}), contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(client.main(["--request"]), 3)


if __name__ == "__main__":
    unittest.main()
