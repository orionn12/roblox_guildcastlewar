"""更新による子孫PIDの切替と、他アプリを巻き込まない境界を検査する。"""
import os
import pathlib
import sys
import unittest

if os.name == 'nt':
    sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / 'scripts' / 'dual_client'))
    from launch_account import owned_players


@unittest.skipUnless(os.name == 'nt', 'Windowsの実機起動用処理')
class OwnedPlayersTests(unittest.TestCase):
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
