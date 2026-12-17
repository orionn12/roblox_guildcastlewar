"""強化鯖の撮影と比較。作業の正本は環境変数で指定し、未保存のローカルStudioだけを操作する。"""

import argparse
import base64
import json
import os
import queue
import re
import shutil
import subprocess
import sys
import threading
import time
from datetime import datetime, timedelta, timezone
from hashlib import sha256
from html import escape
from io import BytesIO
from pathlib import Path

from PIL import Image, ImageStat

ROOT = Path(__file__).resolve().parents[1]
TOOLS = Path(os.environ.get("RBXTOOLS") or Path.home() / ".local" / "rbxtools")
TARGET = (10789224653, 91670071180397, 118299079026180)
SCENES = {
    "shrine": "象徴の間",
    "canal": "橋と水路",
    "water": "噴水",
    "hall": "大広間",
    "gate": "出撃の大門",
    "private": "個人の部屋",
    "guild": "ギルドの部屋",
}
DEVICES = {"PC": "hd_720", "スマホ": "samsung_galaxy_a06"}
TITLE = "Guild Castle War V2 - Development"


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT, text=True, encoding="utf-8").strip()


def preflight():
    if git("branch", "--show-current") != "v2":
        raise RuntimeError("v2 専用")
    path = Path(os.environ["GCW_DESIGN_DOCUMENT"])
    if any(p.is_file() for p in (path.parent / "設計書編集案").iterdir()):
        raise RuntimeError("先に編集案を反映")
    design = path.read_text(encoding="utf-8-sig")
    if TITLE not in design or "### 9.1 V2" not in design:
        raise RuntimeError("対象を確認")
    config = (ROOT / "src/shared/Config.luau").read_text(encoding="utf-8")
    for name, value in zip(("UniverseId", "LobbyPlaceId", "BattlePlaceId"), TARGET):
        if not re.search(rf"^Config\.{name} = {value}\s*$", config, re.MULTILINE) or str(value) not in design:
            raise RuntimeError(f"設計書・組み立てのV2 {name} を確認")
    if "Config.PaidGachaEnabled = false" not in config or re.search(r"productId\s*=\s*[1-9]", config):
        raise RuntimeError("V2では商品を無効にする")
    jobs = re.findall(r"^\| (469|47[0-5]) \| (.+?) \| 強化鯖 \| (.+?) \|", design, re.MULTILINE)
    if len(jobs) != 7:
        raise RuntimeError("作業ボードを確認")
    next_task = next((j for j in jobs if not j[2].startswith("反映済み")), None)
    print("次の作業", next_task, flush=True)
    return (
        path.parent / "サンプル画像" / ("V2進捗_" + datetime.now(timezone(timedelta(hours=9))).strftime("%Y%m%d"))
    )


class Studio:
    def __init__(self, file_name=None, *, place_id=None):
        if place_id is not None and (place_id not in TARGET[1:] or file_name is not None):
            raise RuntimeError("V2以外は操作不可")
        versions = Path(os.environ["LOCALAPPDATA"]) / "Roblox/Versions"
        exe = max(versions.glob("version-*/StudioMCP.exe"), key=lambda f: f.stat().st_mtime)
        self.p = subprocess.Popen(
            [str(exe)],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            encoding="utf-8",
            creationflags=subprocess.CREATE_NO_WINDOW,
        )
        self.responses = queue.Queue()
        self.counter = 0
        self.sid = None
        threading.Thread(target=self.listen, daemon=True).start()
        self.call(
            "initialize",
            {
                "protocolVersion": "2024-11-05",
                "clientInfo": {"name": "V2 Review", "version": "1"},
                "capabilities": {},
            },
        )
        self.send({"method": "notifications/initialized"})
        studios = json.loads(self.tool("list_roblox_studios"))["studios"]
        if place_id is None:
            matches = [
                s
                for s in studios
                if s.get("file") == file_name and not s.get("persistedToCloud") and s["mode"] == "Edit"
            ]
        else:
            matches = [
                s
                for s in studios
                if s.get("placeId") == place_id
                and s.get("universeId") == TARGET[0]
                and s.get("persistedToCloud")
                and s["mode"] == "Edit"
            ]
        if len(matches) != 1:
            self.close()
            raise RuntimeError(f"確認対象のStudioを1つ開く {place_id or file_name}")
        chosen = matches[0]
        self.sid = chosen["id"]
        self.file_name = file_name

    def listen(self):
        for line in self.p.stdout:
            try:
                self.responses.put(json.loads(line))
            except ValueError:
                continue

    def send(self, body):
        self.p.stdin.write(json.dumps({"jsonrpc": "2.0", **body}) + "\n")
        self.p.stdin.flush()

    def call(self, method, args):
        self.counter += 1
        self.send({"id": self.counter, "method": method, "params": args})
        while True:
            result = self.responses.get(timeout=50)
            if result.get("id") == self.counter:
                if "error" in result:
                    raise RuntimeError(str(result["error"])[:400])
                return result["result"]

    def tool(self, name, **args):
        if self.sid:
            args["studio_id"] = self.sid
        result = self.call("tools/call", {"name": name, "arguments": args})
        if result.get("isError"):
            raise RuntimeError(str(result["content"])[:360])
        if name == "screen_capture":
            return next(c["data"] for c in result["content"] if c["type"] == "image")
        return "\n".join(c.get("text", "") for c in result["content"])

    def lua(self, code):
        if not self.file_name:
            raise RuntimeError("撮影操作はローカル専用")
        check = f'assert(game.GameId==0 and game.PlaceId==0 and game.Name=="{self.file_name}","ローカル専用")\n'
        Luau = 'local svc=game:GetService("StudioDeviceSimulatorService")\n'
        out = self.tool("execute_luau", datamodel_type="Edit", code=check + Luau + code)
        if "error" in out.lower() or "stack begin" in out.lower():
            raise RuntimeError(out[:400])
        return out

    def close(self):
        self.p.stdin.close()
        try:
            self.p.wait(timeout=3)
        except subprocess.TimeoutExpired:
            self.p.terminate()


SETUP = """
local target={hall=Vector3.new(0,0,32),gate=Vector3.new(0,4,-207),private=Vector3.new(0,2,-23),guild=Vector3.new(0,2,-23)}
local s=game:GetService("ServerScriptService")
local root
if scene=="shrine" or scene=="canal" or scene=="water" then
    if workspace:FindFirstChild("Lobby") then workspace.Lobby:Destroy() end
    local m=require(game.ReplicatedStorage.Shared.MapGen).generate(42)
    local k=workspace:FindFirstChild("Castle")
    if not k then
        local built=require(s.Battle.MapBuilder).build(m)
        k=built.folder
        local art=require(s.Common.MedievalArt)
        local mark=require(game.ReplicatedStorage.Shared.Progression).MarkSymbols[1]
        for _,banner in built.banners do
            art.setBanner(banner,{name="城塞兵団",symbolIcon=mark.icon,color=Color3.fromRGB(36,110,147)})
        end
    end
    root=k
    target.shrine=k.Props.Keepheart.Position+Vector3.new(0,-4,8)
    local z=-math.floor(m.height/2)*40
    local nearest=math.huge
    for _,v in k.HighGrounds:GetChildren() do
        if v.Name=="CanalBridge" and math.abs(v.Position.X)<nearest then
            nearest=math.abs(v.Position.X)
            target.canal=Vector3.new(v.Position.X,0,z)
        end
    end
    local spring=k:FindFirstChild("FountainCollider",true)
    if spring then target.water=Vector3.new(spring.Position.X,1,spring.Position.Z) end
else
    if workspace:FindFirstChild("Castle") then workspace.Castle:Destroy() end
    local lobby=require(s.LobbyPreview.LobbyWorld)
    if scene=="hall" or scene=="gate" then
        root=workspace:FindFirstChild("Lobby")
        if not root or root:GetAttribute("RoomKind") then root=lobby.build() end
    else
        root=lobby.buildRoom({kind=scene})
        if scene=="guild" then
            lobby.setRoomRecord({wins=0,captures=0})
            local strings=require(game.ReplicatedStorage.Shared.Strings)
            local text=require(game.ReplicatedStorage.Shared.WorldText)
            for _,label in root.GuildRecordBoard:GetDescendants() do
                local key=label:GetAttribute("LocKey")
                if key and label:IsA("TextLabel") and strings[key] then
                    local args=text.decode(label:GetAttribute("LocArgs"))
                    label.Text=strings[key].ja:gsub("{n}",tostring(args.n or 0))
                end
            end
        end
    end
end
assert(target[scene],"対象なし")
local cam=workspace.CurrentCamera
cam.FieldOfView=50
cam.Focus=CFrame.new(target[scene])
cam.CFrame=CFrame.lookAt(target[scene]+Vector3.new(0,41.6,24),target[scene])
task.wait(.32)
local parts,solid=0,0
for _,v in root:GetDescendants() do
    if v:IsA("BasePart") then parts+=1 if v.CanCollide then solid+=1 end end
end
return string.format("OK %s %s %s parts=%d colliders=%d",scene,tostring(cam.ViewportSize),tostring(target[scene]),parts,solid)
"""


def lighting(scene, phase):
    file = ("battle" if scene in ("shrine", "canal", "water") else "lobby") + ".project.json"
    baseline = os.environ.get("GCW_V2_BASE", "HEAD")
    raw = git("show", baseline + ":" + file) if phase == "前" else (ROOT / file).read_text(encoding="utf-8")
    values = json.loads(raw)["tree"]["Lighting"]["$properties"]
    return "\n".join(
        f"game.Lighting.{k}={float(values[k])}" for k in ("ClockTime", "Brightness", "ExposureCompensation")
    )


def sample_scene(studio, phase, scene, mode, info):
    # Studioの描画統計。機種の実際のフレームレートではない。
    raw = studio.lua("""
local st=game:GetService("Stats")
local points={}
for n=1,12 do
    task.wait(0.09)
    local ok,values=pcall(function()
        return {st.SceneDrawcallCount, st.SceneTriangleCount, st.RenderCPUFrameTime, st.RenderGPUFrameTime}
    end)
    if not ok then return "unavailable" end
    table.insert(points,values)
end
return game:GetService("HttpService"):JSONEncode(points)
""")
    if raw == "unavailable":
        print("描画統計を取得できません", flush=True)
        return
    samples = json.loads(raw)
    path = ROOT / "build" / "v2_stats"
    path.mkdir(parents=True, exist_ok=True)
    data = {"description": info, "draw_tri_cpu_gpu": samples}
    (path / f"{phase}_{scene}_{mode}.json").write_text(json.dumps(data), encoding="utf-8")


def capture(folder, phase, scenes, measure=False, stats_only=False):
    folder.mkdir(parents=True, exist_ok=True)
    studio = Studio("V2Base.rbxl" if phase == "前" else "V2Scene.rbxl")
    try:
        state = studio.lua('return svc:GetDeviceAsync() .. " " .. tostring(settings().Rendering.EditQualityLevel)')
        print("初期状態", state, flush=True)
        if not state.startswith("default "):
            raise RuntimeError("撮影用Studioを現在のデバイスで開く")
        for scene in scenes:
            for mode, device in DEVICES.items():
                info = studio.lua(f'''local device="{device}"
assert(table.find(svc:GetDeviceListAsync(),device))
local info=svc:GetDeviceInfoAsync(device)
print("ui-test: switching")
svc:SetDeviceAsync(device)
task.wait(.45)
local scene="{scene}"
{lighting(scene, phase)}
{SETUP}''')
                if not info.startswith("OK "):
                    raise RuntimeError(info[:360])
                print(phase, mode, info, flush=True)
                if measure or stats_only:
                    sample_scene(studio, phase, scene, mode, info)
                if stats_only:
                    continue
                notices = studio.tool("get_console_output").split("ui-test: switching")[-1]
                if "memory-mode" in notices or "RAM" in notices:
                    print("メモリ設定を確認", flush=True)
                time.sleep(1.0)
                try:
                    data = studio.tool("screen_capture", datamodel_type="Edit", capture_id=f"V2_{scene}_{device}")
                except RuntimeError as failure:
                    if "did not complete" not in str(failure):
                        raise
                    time.sleep(3)
                    data = studio.tool(
                        "screen_capture", datamodel_type="Edit", capture_id=f"V2_{scene}_{device}_retry"
                    )
                image = Image.open(BytesIO(base64.b64decode(data))).convert("RGB")
                if image.width <= image.height or max(ImageStat.Stat(image).stddev) < 6:
                    raise RuntimeError("撮影失敗")
                image.thumbnail((1280, 720))
                image.save(folder / f"{phase}_{scene}_{mode}.jpg", quality=93)
    finally:
        try:
            if "state" in locals() and state.startswith("default "):
                now = studio.lua(
                    'svc:StopSimulationAsync() task.wait(.3) return svc:GetDeviceAsync() .. " " .. tostring(settings().Rendering.EditQualityLevel)'
                )
                if now != state:
                    raise RuntimeError("端末の復元を確認 " + now)
        finally:
            studio.close()


def compare(folder, pdf=False):
    template = (ROOT / "scripts/v2_gallery.html").read_text(encoding="utf-8")
    day = datetime.strptime(folder.name[-8:], "%Y%m%d").strftime("%Y.%m.%d")
    links, scenes, live = [], [], []

    def photo(file, caption, alt, extra="", style=""):
        if not file.is_file():
            raise FileNotFoundError(file)
        return (
            f'<figure class="{style}"><figcaption>{escape(caption)}<b>{extra}</b></figcaption>'
            f'<a href="{file.name}"><img src="{file.name}" alt="{escape(alt)}"></a></figure>'
        )

    for index, (scene, label) in enumerate(SCENES.items(), 1):
        links.append(f'<a href="#{scene}">{label}</a>')
        rows = [f'<section id="{scene}"><h2>{label}<span>V2　 /　 {index:02d}　・　{day}</span></h2>']
        for kind, device in (("PC", "PC　HD 720"), ("スマホ", "横向きスマホ　Galaxy A06")):
            rows.append(f'<h3>{device}</h3><div class="grid">')
            for prefix, caption, extra in [("前", "変更前", "BEFORE"), ("後", "光の庭城", "V2")]:
                path = folder / f"{prefix}_{scene}_{kind}.jpg"
                rows.append(photo(path, caption, f"{label}　{kind}　{caption}", extra))
            rows.append("</div>")
        scenes.append("".join(rows) + "</section>")
    for mode, caption in (
        ("スマホ", "練習試合・スマホ寸法（観戦用にカメラ移動）"),
        ("PC", "練習試合・PCの結晶と兵士（上部を抜粋）"),
    ):
        path = folder / f"試合_{mode}.png"
        if path.exists():
            live.append(photo(path, caption, caption, style="live"))
    for key, content in dict(date=[day], nav=links, scenes=scenes, live=live).items():
        template = template.replace("{{" + key + "}}", "".join(content))
    html = folder / "比較一覧.html"
    html.write_text(template, encoding="utf-8")
    print(len(scenes) * len(DEVICES), "比較")
    if pdf:
        # スマホからドライブのプレビューだけで見られるようにする。個人のブラウザとは別の一時プロファイル。
        from playwright.sync_api import sync_playwright

        with sync_playwright() as play:
            browser = play.chromium.launch(channel="chrome", headless=True)
            try:
                page = browser.new_page()
                page.goto(html.resolve().as_uri())
                if not page.evaluate("Array.from(document.images).every(i => i.complete && i.naturalWidth > 0)"):
                    raise RuntimeError("比較画像を読み込めません")
                page.emulate_media(media="print")
                page.evaluate("document.fonts.ready")
                page.evaluate("document.querySelectorAll('a').forEach(a=>a.removeAttribute('href'))")
                page.pdf(path=str(folder / "比較一覧.pdf"), print_background=True, prefer_css_page_size=True)
            finally:
                browser.close()


def expected(label):
    text = subprocess.check_output(
        [str(TOOLS / "lune.exe"), "run", "scripts/v2_sources.luau", label], cwd=ROOT, text=True
    )
    digest, count = text.split()
    if not re.fullmatch(r"[0-9a-f]{64}", digest) or int(count) < 1:
        raise RuntimeError("ソース集計失敗")
    return digest, int(count)


AUDIT = """
local encode=game:GetService("EncodingService")
local function digest(str)
    local raw=encode:ComputeStringHash(str,Enum.HashAlgorithm.Sha256)
    return (raw:gsub(".",function(c) return string.format("%02x",string.byte(c)) end))
end
local lines={}
for _,name in {"ReplicatedFirst","ReplicatedStorage","ServerScriptService","ServerStorage","StarterGui","StarterPack","StarterPlayer","Workspace","Lighting","SoundService","TextChatService"} do
    for _,obj in game:GetService(name):GetDescendants() do
        if obj:IsA("LuaSourceContainer") then
            local mode=if obj:IsA("BaseScript") then tostring(obj.Disabled) else "-"
            table.insert(lines,obj:GetFullName().."|"..obj.ClassName.."|"..mode.."|"..digest(obj.Source))
        end
    end
end
table.sort(lines)
return digest(table.concat(lines,"\\n")).." "..#lines.." "..game.PlaceVersion
"""


def verify(label, local_file=None):
    place = TARGET[1 if label == "Lobby" else 2]
    digest, count = expected(label)
    if local_file:
        studio = Studio(local_file)
        check = "assert(game.GameId==0 and game.PlaceId==0)"
    else:
        studio = Studio(place_id=place)
        check = f"assert(game.GameId=={TARGET[0]} and game.PlaceId=={place} and game.PlaceVersion>0)"
    try:
        actual = studio.tool("execute_luau", datamodel_type="Edit", code=check + "\n" + AUDIT).split()
        if len(actual) != 3 or actual[:2] != [digest, str(count)]:
            raise RuntimeError(f"組み立てとStudioが異なる {label} {count} {digest} {str(actual)[:230]}")
        print(label, local_file or place, "v" + actual[2], count, "件一致", digest)
    finally:
        studio.close()


def backup():
    if git("status", "--porcelain"):
        raise RuntimeError("控えの前に変更内容を確認してv2にコミット")
    stamp = datetime.now(timezone(timedelta(hours=9))).strftime("%Y%m%d_%H%M%S")
    directory = (
        ROOT.parent / "backup" / "roblox_guildcastlewar" / (stamp + "_v2_" + git("rev-parse", "--short", "HEAD"))
    )
    directory.mkdir(parents=True, exist_ok=False)
    git("archive", "--format=zip", "--output=" + str(directory / "source.zip"), "HEAD")
    print("控え", directory, flush=True)
    return directory


REPORT = ROOT / "build/v2_checks.log"
RETEST = ROOT / "build/v2retest.log"


def read_report(file):
    raw = file.read_bytes()
    return raw.decode("utf-16" if raw.startswith(b"\xff\xfe") else "utf-8-sig")


def check():
    cmd = [
        "powershell",
        "-NoProfile",
        "-ExecutionPolicy",
        "Bypass",
        "-Command",
        "[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)\n& ./scripts/check.ps1 -KeepGoing",
    ]
    REPORT.parent.mkdir(parents=True, exist_ok=True)
    with REPORT.open("wb") as out:
        subprocess.run(
            cmd,
            cwd=ROOT,
            stdout=out,
            stderr=subprocess.STDOUT,
            check=True,
            env={**os.environ, "PYTHONUTF8": "1", "PYTHONUNBUFFERED": "1"},
        )


def retest_list():
    # 全体検査の途中停止、製品の変更、共通テスト環境の変更は全体をやり直す。
    # 単独テストだけの修正なら元の失敗記録を残し、該当する組と静的検査・ビルドを再実行する。
    from run_checks import read_checklist, static_groups

    report = read_report(REPORT)
    groups = static_groups(True) + read_checklist()
    total = sum(map(len, groups))
    # 組の途中で失敗すると、その組の残りは未実施。全組の終了と実行した件数を別々に照合し、
    # 未実施分は失敗した組を先頭からやり直して補う。途中停止・他の組の欠落は許可しない。
    progress = re.findall(rf"^\[(\d+)/{total}\s", report, re.MULTILINE)
    if len(progress) != len(groups):
        raise RuntimeError("全体検査が未完了")
    failed = set(re.findall(r"秒 失敗 (tests/[^\s]+\.luau)", report))
    if report.count("秒 失敗 ") != len(failed):
        raise RuntimeError("独立テスト以外に失敗あり。全体検査が必要")
    footer = f"== 失敗 {len(failed)} 件（" if failed else "All checks passed.（全体"
    if footer not in report:
        raise RuntimeError("全体検査の結果が不完全")
    logdir = ROOT / "build/v2_checks"
    log_failed = set()
    ran = 0
    for index, group in enumerate(groups):
        log = (logdir / f"{index:03d}.log").read_text(encoding="utf-8")
        commands = [line for line in log.splitlines() if line.startswith("$ ")]
        plan = ["$ " + step.tool + " " + " ".join(step.args) for step in group]
        if not commands or commands != plan[: len(commands)]:
            raise RuntimeError(f"検査の記録と実行順が一致しません {index}")
        ran += len(commands)
        if "[exit " in log:
            log_failed.add(group[0].args[1])
        elif len(commands) != len(plan):
            raise RuntimeError(f"検査の記録が不完全 {index}")
    if ran != int(progress[-1]) or log_failed != failed:
        raise RuntimeError("検査件数または失敗箇所が記録と不一致")
    # Windows は作り直したファイルにも以前の作成時刻を使う場合がある。
    # 最初の静的検査の完了時刻と、今回報告した所要秒数から開始時刻を取る。
    duration = re.search(r"\]\s+([\d.]+)秒 OK  selene ", report)
    if not duration:
        raise RuntimeError("静的検査の記録がありません")
    started = (logdir / "000.log").stat().st_mtime - float(duration.group(1)) - 0.1
    tests = {g[0].args[1] for g in read_checklist()}
    inputs = [p for root in ("src", "assets", "tests") for p in (ROOT / root).rglob("*") if p.is_file()]
    inputs.extend(ROOT.glob("*.project.json"))
    for path in inputs:
        if path.stat().st_mtime > started:
            name = path.relative_to(ROOT).as_posix()
            if name not in tests:
                raise RuntimeError(f"全体検査後に変更あり {name}")
            failed.add(name)
    return sorted(failed)


def retest():
    names = retest_list()
    if not names:
        print("追加の再検査は不要")
        return
    print("再検査", names, flush=True)
    with RETEST.open("wb") as out:
        subprocess.run(
            [sys.executable, "-u", "scripts/run_checks.py", "--only", *names],
            cwd=ROOT,
            stdout=out,
            stderr=subprocess.STDOUT,
            check=True,
        )
    print(read_report(RETEST).splitlines()[-1])


def gate(folder, scores):
    if scores is None or any(not 0 <= n <= cap for n, cap in zip(scores, [11] * 5 + [15] * 3)):
        raise RuntimeError("光影 色 質感 奥行き 華やかさ 統一感 導線 小画面の自己採点を入力")
    if sum(scores) < 90 or sum(scores[:5]) < 47:
        raise RuntimeError("再調整後に再撮影")
    for name in SCENES:
        for device in DEVICES:
            for when in ("前", "後"):
                with Image.open(folder / f"{when}_{name}_{device}.jpg") as im:
                    im.verify()
    logs = [REPORT]
    missing = retest_list()
    if missing:
        from run_checks import read_checklist, static_groups

        logs.append(RETEST)
        result = read_report(RETEST)
        repeated = static_groups(True) + [g for g in read_checklist() if g[0].args[1] in missing]
        steps = sum(map(len, repeated))
        if (
            RETEST.stat().st_mtime < REPORT.stat().st_mtime
            or "All checks passed." not in result
            or "秒 失敗 " in result
            or not re.search(rf"^\[{steps}/{steps}\s", result, re.MULTILINE)
            or any("秒 OK  " + g[-1].label + "  " not in result for g in repeated)
        ):
            raise RuntimeError("再検査が未完了")
    files = [ROOT / "build" / (label + ".rbxl") for label in ("Lobby", "Battle")]
    inputs = [f for root in ("src", "assets", "tests") for f in (ROOT / root).rglob("*") if f.is_file()]
    inputs.extend(ROOT.glob("*.project.json"))
    if max(f.stat().st_mtime for f in inputs) > min(f.stat().st_mtime for f in files):
        raise RuntimeError("組み立て後に変更あり。再検査")
    data = {label: expected(label) for label in ("Lobby", "Battle")}
    directory = backup()
    for path in [*files, *logs]:
        shutil.copy2(path, directory / path.name)
    summary = {
        "commit": git("rev-parse", "HEAD"),
        "target": TARGET,
        "score": scores,
        "sources": data,
        "files": {f.name: sha256(f.read_bytes()).hexdigest() for f in files},
    }
    (directory / "gate.json").write_text(json.dumps(summary, indent=2), encoding="utf-8")
    print("V2反映候補", sum(scores), summary)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "action", choices=["next", "before", "after", "compare", "backup", "check", "retest", "gate", "verify"]
    )
    parser.add_argument("--scores", type=int, nargs=8)
    parser.add_argument("--pdf", action="store_true")
    parser.add_argument("--measure", action="store_true")
    parser.add_argument("--stats-only", action="store_true")
    parser.add_argument("scenes", nargs="*")
    options = parser.parse_args()
    out = preflight()
    if options.action in ("before", "after"):
        scenes = options.scenes or list(SCENES)
        if not all(s in SCENES for s in scenes):
            parser.error("不明な場面")
        capture(out, "前" if options.action == "before" else "後", scenes, options.measure, options.stats_only)
    elif options.action == "compare":
        compare(out, pdf=options.pdf)
    elif options.action == "backup":
        backup()
    elif options.action == "check":
        check()
    elif options.action == "retest":
        retest()
    elif options.action == "gate":
        gate(out, options.scores)
    elif options.action == "verify":
        if not options.scenes or any(n not in ("Lobby", "Battle") for n in options.scenes):
            parser.error("verify Lobby または verify Battle")
        for label in options.scenes:
            verify(label)
