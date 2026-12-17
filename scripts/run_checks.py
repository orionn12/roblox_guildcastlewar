"""検査の実行（check.ps1 と check.sh から呼ぶ）。

11/30 ユーザー：全体検査が長いので、小さな変更ではいちいち全体検査をしない。
- 全体検査：tests/checklist.txt のすべて＋lint・整形・型・下見・ビルド。同じテストのファイルの行は順に続けて、
  別のファイルどうしは並べて同時に実行する（--jobs）。
- 簡易検査（--quick）：lint・整形・型・ビルドと tests/run.luau に加え、変えたファイルに関係するテストだけ
  （変えたテストのファイル、変えたモジュールの名前が出てくるテスト）。印 slow の通しの検査は飛ばす。
終わりに時間のかかった検査を表示し、build/check_timings.tsv に書く。
"""

from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
import time
from concurrent.futures import FIRST_COMPLETED, Future, ThreadPoolExecutor, wait
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TOOLS = Path(os.environ.get("RBXTOOLS") or Path.home() / ".local" / "rbxtools")
EXE = ".exe" if os.name == "nt" else ""
LOGS = ROOT / "build" / ("v2_checks" if "--keep-going" in sys.argv else "check_logs")


class Step:
    def __init__(self, tool: str, args: list[str], label: str, tags: set[str] | None = None):
        self.tool, self.args, self.label, self.tags = tool, args, label, tags or set()


def tool(name: str) -> str:
    return str(TOOLS / f"{name}{EXE}")


def read_checklist() -> list[list[Step]]:
    """同じテストのファイルの行を1つの組（順に実行）にまとめる。組の順は一覧に最初に出た順。"""
    groups: dict[str, list[Step]] = {}
    for raw in (ROOT / "tests" / "checklist.txt").read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        body, _, tagText = line.partition("|")
        words = body.split()
        tags = set(tagText.split())
        groups.setdefault(words[0], []).append(Step("lune", ["run", *words], " ".join(words), tags))
    return list(groups.values())


def static_groups(previews: bool) -> list[list[Step]]:
    definitions = "--definitions=" + str(TOOLS / "globalTypes.d.luau")
    battleDirs = ["src/shared", "src/server/common", "src/server/battle", "src/client/battle", "src/client/common", "src/loading"]
    groups = [
        [Step("selene", ["src", "tests"], "selene")],
        [Step("stylua", ["--check", "src", "tests", "scripts"], "stylua")],
        [
            Step("rojo", ["sourcemap", "battle.project.json", "-o", "sourcemap.json"], "sourcemap battle"),
            Step("rojo", ["sourcemap", "lobby.project.json", "-o", "sourcemap.lobby.json"], "sourcemap lobby"),
            Step("luau-lsp", ["analyze", "--sourcemap=sourcemap.json", definitions, "--platform=roblox", *battleDirs], "型 battle"),
            Step(
                "luau-lsp",
                ["analyze", "--sourcemap=sourcemap.lobby.json", definitions, "--platform=roblox", "src/server/lobby", "src/client/lobby"],
                "型 lobby",
            ),
        ],
        [Step("rojo", ["build", "lobby.project.json", "-o", "build/Lobby.rbxl"], "build Lobby")],
        [Step("rojo", ["build", "battle.project.json", "-o", "build/Battle.rbxl"], "build Battle")],
    ]
    if previews:
        groups.append([Step("lune", ["run", "scripts/build_castle_preview.luau", seed], f"castle preview {seed}") for seed in ("1", "42", "777", "2024", "99999")])
        groups.append([Step("lune", ["run", "scripts/build_lobby_preview.luau"], "lobby preview")])
    return groups


def changed_files(since: str | None) -> list[str]:
    def git(*args: str) -> list[str]:
        out = subprocess.run(["git", *args], cwd=ROOT, capture_output=True, text=True, encoding="utf-8", check=True).stdout
        return [line.strip() for line in out.splitlines() if line.strip()]

    files = set(git("diff", "--name-only", since or "HEAD"))
    files.update(git("ls-files", "--others", "--exclude-standard"))
    return sorted(files)


def quick_groups(all_groups: list[list[Step]], since: str | None) -> tuple[list[list[Step]], list[str], bool]:
    changed = changed_files(since)
    modules = {Path(f).stem for f in changed if f.startswith("src/") and f.endswith(".luau")}
    changedTests = {f for f in changed if f.startswith("tests/")}
    chosen: list[list[Step]] = []
    for group in all_groups:
        script = group[0].args[1]
        if script == "tests/run.luau" or script in changedTests:
            chosen.append(group)
            continue
        if any("slow" in s.tags for s in group) or not modules:
            continue
        # 一覧の印にモジュールの名前を書いたテスト（中に名前が出てこなくても、そのモジュールを確かめるもの）も選ぶ
        tagged = set().union(*(s.tags for s in group))
        text = (ROOT / script).read_text(encoding="utf-8")
        if modules & tagged or any(re.search(rf"\b{re.escape(m)}\b", text) for m in modules):
            chosen.append(group)
    previews = any(f.startswith("src/shared/Map") or f.startswith("scripts/build_") for f in changed)
    return chosen, changed, previews


def run_group(index: int, group: list[Step]) -> tuple[bool, list[tuple[str, float]], str, Path]:
    log = LOGS / f"{index:03d}.log"
    timings: list[tuple[str, float]] = []
    last = ""
    with log.open("w", encoding="utf-8", errors="replace") as out:
        for step in group:
            started = time.monotonic()
            out.write(f"$ {step.tool} {' '.join(step.args)}\n")
            out.flush()
            result = subprocess.run([tool(step.tool), *step.args], cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            text = result.stdout.decode("utf-8", errors="replace")
            out.write(text)
            timings.append((step.label, time.monotonic() - started))
            lines = [l for l in text.splitlines() if l.strip()]
            last = lines[-1] if lines else ""
            if result.returncode != 0:
                out.write(f"\n[exit {result.returncode}]\n")
                return False, timings, step.label + "\n" + "\n".join(lines[-15:]), log
    return True, timings, last, log


def main() -> int:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")  # type: ignore[attr-defined]
    parser = argparse.ArgumentParser()
    parser.add_argument("--quick", action="store_true", help="変えたところに関係する検査だけ")
    parser.add_argument("--since", help="簡易検査で、この版からの変更を対象にする（既定：まだコミットしていない変更）")
    parser.add_argument("--jobs", type=int, default=max(1, min(6, (os.cpu_count() or 4) - 2)))
    parser.add_argument("--only", nargs="*", help="名前にこの文字を含むテストの組だけ（調べるとき用）")
    parser.add_argument("--keep-going", action="store_true", help="失敗後も独立した組の検査を続行する。失敗は最後にまとめて返す")
    opts = parser.parse_args()
    LOGS.mkdir(parents=True, exist_ok=True)
    for old in LOGS.glob("*.log"):
        old.unlink()
    all_groups = read_checklist()
    if opts.quick:
        tests, changed, previews = quick_groups(all_groups, opts.since)
        print(f"== 簡易検査：変えたファイル {len(changed)} 個 → テスト {len(tests)} 組（全 {len(all_groups)} 組）")
        for f in changed:
            print(f"   {f}")
    else:
        tests, previews = all_groups, True
        print(f"== 全体検査：テスト {len(tests)} 組")
    if opts.only:
        tests = [g for g in tests if any(o in g[0].label for o in opts.only)]
    groups = static_groups(previews) + tests
    total = sum(len(g) for g in groups)
    print(f"== {len(groups)} 組・{total} 件を {opts.jobs} 本ずつ同時に実行")
    started = time.monotonic()
    timings: list[tuple[str, float]] = []
    done = 0
    failed: list[str] = []
    with ThreadPoolExecutor(max_workers=opts.jobs) as pool:
        pending: dict[Future, int] = {}
        queue = list(enumerate(groups))
        if opts.keep_going and not opts.only:
            # 長い通しの組を早めに始める。組の中の順序と記録の番号は保つ。
            queue.sort(key=lambda pair: 0 if pair[1][0].tool != "lune" else 1 if any("slow" in step.tags for step in pair[1]) else 2)
        while queue or pending:
            while queue and len(pending) < opts.jobs and (opts.keep_going or not failed):
                index, group = queue.pop(0)
                pending[pool.submit(run_group, index, group)] = index
            if not pending:
                break
            finished, _ = wait(pending, return_when=FIRST_COMPLETED)
            for future in finished:
                pending.pop(future)
                ok, steps, message, log = future.result()
                timings.extend(steps)
                done += len(steps)
                seconds = sum(t for _, t in steps)
                elapsed = time.monotonic() - started
                if ok:
                    print(f"[{done}/{total} {elapsed / 60:5.1f}分] {seconds:6.1f}秒 OK  {steps[-1][0]}  {message[:100]}")
                else:
                    failed.append(message)
                    print(f"[{done}/{total} {elapsed / 60:5.1f}分] {seconds:6.1f}秒 失敗 {message}\n   記録：{log}")
            sys.stdout.flush()
    elapsed = time.monotonic() - started
    timings.sort(key=lambda item: -item[1])
    (ROOT / "build" / ("v2_timings.tsv" if opts.keep_going else "check_timings.tsv")).write_text("".join(f"{t:.1f}\t{n}\n" for n, t in timings), encoding="utf-8")
    print("== 時間のかかった検査（上位15）")
    for name, t in timings[:15]:
        print(f"   {t:7.1f}秒  {name}")
    if failed:
        print(f"== 失敗 {len(failed)} 件（{elapsed / 60:.1f}分）。上の「失敗」と記録を見てください。")
        return 1
    print(f"All checks passed.（{'簡易' if opts.quick else '全体'}・{elapsed / 60:.1f}分）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
