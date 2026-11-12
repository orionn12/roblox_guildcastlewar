"""更新による子孫PIDの切替と、他アプリを巻き込まない境界を検査する。"""
import os
import pathlib
import sys
import unittest
from contextlib import ExitStack, redirect_stdout
from io import StringIO
from types import SimpleNamespace
from unittest.mock import MagicMock, patch

if os.name == 'nt':
    sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / 'scripts' / 'dual_client'))
    from launch_account import owned_players
    import launch_account


@unittest.skipUnless(os.name == 'nt', 'Windowsの実機起動用処理')
class OwnedPlayersTests(unittest.TestCase):
    before = ()

    def launch_with_process_snapshots(self, snapshots, poll_seconds=0):
        context = MagicMock()
        context.request.post.return_value.headers = {'rbx-authentication-ticket': 'fake-test-ticket'}
        user = MagicMock()
        user.GetForegroundWindow.return_value = 0
        output = StringIO()
        elapsed = [0.0]
        rows = iter(snapshots)
        def sleep(seconds):
            elapsed[0] += seconds
        def processes(*args):
            elapsed[0] += poll_seconds
            return next(rows)
        with ExitStack() as stack:
            stack.enter_context(patch.object(launch_account, 'installed_player', return_value='fake-player.exe'))
            stack.enter_context(patch.object(launch_account, 'sync_playwright'))
            stack.enter_context(patch.object(launch_account, 'open_session', return_value=(context, None)))
            stack.enter_context(patch.object(launch_account, 'launch_unelevated', return_value=SimpleNamespace(pid=10)))
            stack.enter_context(patch.object(launch_account, '_player_pids', return_value=set(self.before)))
            quiet = stack.enter_context(patch.object(launch_account.subprocess, 'Popen', return_value=SimpleNamespace(pid=999)))
            stack.enter_context(patch.object(launch_account.ctypes, 'WinDLL', return_value=user))
            stack.enter_context(patch.object(launch_account.time, 'sleep', side_effect=sleep))
            stack.enter_context(patch.object(launch_account.time, 'monotonic', side_effect=lambda: elapsed[0]))
            stack.enter_context(patch.object(launch_account.time, 'time', return_value=100))
            stack.enter_context(patch.object(launch_account.psutil, 'process_iter', side_effect=processes))
            stack.enter_context(patch.object(sys, 'argv', ['launch_account.py', 'B']))
            stack.enter_context(redirect_stdout(output))
            result = launch_account.main()
        self.quiet_calls = quiet.call_args_list
        self.elapsed = elapsed[0]
        return result, output.getvalue()

    def test_expensive_process_polling_does_not_extend_the_startup_window(self):
        live = [SimpleNamespace(info={'pid': 10, 'ppid': 1, 'name': 'RobloxPlayerBeta.exe', 'create_time': 100})]
        result, output = self.launch_with_process_snapshots([live] * 400, poll_seconds=1)
        self.assertEqual(result, 0)
        self.assertIn('client launched pid=10', output)
        self.assertLessEqual(self.elapsed, 91.25, '90 second observation plus one final process snapshot')
        self.assertNotIn('fake-test-ticket', output)

    def test_crashed_client_must_not_report_success_or_stale_pid(self):
        transient = [SimpleNamespace(info={'pid': 10, 'ppid': 1, 'name': 'RobloxPlayerBeta.exe', 'create_time': 100})]
        result, output = self.launch_with_process_snapshots([transient] * 360 + [[]])
        self.assertEqual(result, 4)
        self.assertNotIn('client launched pid=', output)
        self.assertIn('launch failed', output)
        self.assertNotIn('fake-test-ticket', output)

    def test_live_updated_descendant_is_reported_at_completion(self):
        descendant = [SimpleNamespace(info={'pid': 20, 'ppid': 10, 'name': 'RobloxPlayerBeta.exe', 'create_time': 101})]
        result, output = self.launch_with_process_snapshots([descendant] * 361)
        self.assertEqual(result, 0)
        self.assertIn('client launched pid=20', output)
        self.assertEqual([call.args[0][-1] for call in self.quiet_calls], ['10', '20'], '起動直後と更新後の実PIDを既定で消音する')
        self.assertNotIn('fake-test-ticket', output)

    def test_update_relaunched_by_explorer_is_taken_over_and_muted(self):
        # 11/13 Claude：A実機で、更新後のクライアントの親がエクスプローラーになり「起動失敗」と出て消音されなかった
        first = [SimpleNamespace(info={'pid': 10, 'ppid': 1, 'name': 'RobloxPlayerBeta.exe', 'create_time': 100})]
        relaunched = [SimpleNamespace(info={'pid': 77, 'ppid': 2424, 'name': 'RobloxPlayerBeta.exe', 'create_time': 105})]
        self.before = (55,)
        try:
            result, output = self.launch_with_process_snapshots([first] * 20 + [relaunched] * 341)
        finally:
            self.before = ()
        self.assertEqual(result, 0)
        self.assertIn('client launched pid=77', output)
        self.assertEqual([call.args[0][-1] for call in self.quiet_calls], ['10', '77'], '起動し直された実クライアントも消音する')

    def test_ambiguous_or_preexisting_clients_are_not_taken_over(self):
        relaunched = [
            SimpleNamespace(info={'pid': 77, 'ppid': 2424, 'name': 'RobloxPlayerBeta.exe', 'create_time': 105}),
            SimpleNamespace(info={'pid': 78, 'ppid': 2424, 'name': 'RobloxPlayerBeta.exe', 'create_time': 106}),
        ]
        result, output = self.launch_with_process_snapshots([relaunched] * 361)
        self.assertEqual(result, 4, '新しいクライアントが2つあればどちらか分からないので引き継がない')
        self.assertEqual([call.args[0][-1] for call in self.quiet_calls], ['10'])
        owned = {10}
        rows = [{'pid': 55, 'ppid': 2424, 'name': 'RobloxPlayerBeta.exe', 'create_time': 105}]
        self.assertIsNone(launch_account.handoff_player(rows, owned, 100, {55}), '起動前からあったクライアントは引き継がない')
        rows = [{'pid': 56, 'ppid': 2424, 'name': 'RobloxPlayerBeta.exe', 'create_time': 90}]
        self.assertIsNone(launch_account.handoff_player(rows, owned, 100, set()), '起動より前に作られたものは引き継がない')

    def test_installer_descendant_and_unrelated_client(self):
        owned = {10}
        rows = [
            {'pid': 30, 'ppid': 20, 'name': 'RobloxPlayerBeta.exe', 'create_time': 103},
            {'pid': 99, 'ppid': 1, 'name': 'RobloxPlayerBeta.exe', 'create_time': 104},
            {'pid': 20, 'ppid': 10, 'name': 'RobloxPlayerInstaller.exe', 'create_time': 102},
        ]
        self.assertEqual(owned_players(rows, owned, 100), {30})
        self.assertNotIn(99, owned)
        self.assertEqual(owned_players(rows[:1], owned, 100), {30})

    def test_old_process_and_non_player_are_excluded(self):
        owned = {10}
        rows = [
            {'pid': 20, 'ppid': 10, 'name': 'RobloxPlayerBeta.exe', 'create_time': 90},
            {'pid': 30, 'ppid': 10, 'name': 'RobloxCrashHandler.exe', 'create_time': 102},
            {'pid': 40, 'ppid': 20, 'name': 'RobloxPlayerBeta.exe', 'create_time': 103},
            {'pid': 50, 'ppid': 10, 'name': 'RobloxPlayerBeta.exe', 'create_time': None},
        ]
        self.assertEqual(owned_players(rows, owned, 100), set())
        self.assertNotIn(20, owned)


if __name__ == '__main__':
    unittest.main()
