"""V2 artwork evidence. A review belongs to one exact set of screenshots."""
from hashlib import sha256

from PIL import Image

ROBLOX = "https://progameguides.com/roblox/the-hunt-mega-edition-world-zero-event-guide/"
CONSOLE = "https://finji.co/games/tunic/"


def reference_files(scene):
    interior = scene in ("shrine", "guild", "private")
    return (
        "比較資料/WorldZero_" + ("2" if scene in ("water", "canal", "shrine") else "1") + ".jpg",
        "比較資料/TUNIC_" + ("1" if interior else "2") + ".png",
    )


def image_pairs(folder, scenes, devices):
    for key, label in scenes.items():
        for device in devices:
            yield (label, device), (
                f"後_{key}_{device}.jpg", f"前_{key}_{device}.jpg", *reference_files(key)
            )
    for device in devices:
        yield ("兵士密集", device), (
            f"兵士密集_{device}.jpg", f"後_canal_{device}.jpg", *reference_files("canal")
        )


def digest(folder, records):
    result = sha256()
    hashes = {}
    for _, files in records:
        for name in files:
            if name in hashes:
                continue
            path = folder / name
            with Image.open(path) as im:
                if im.width < 600 or im.width <= im.height:
                    raise RuntimeError("比較画像の寸法が不足 " + name)
                im.verify()
            data = sha256(path.read_bytes()).digest()
            if data in hashes.values():
                raise RuntimeError("同一画像の流用 " + name)
            result.update(name.encode("utf-8"))
            result.update(data)
            hashes[name] = data
    return result.hexdigest()[:16]


def read_review(design, digest_id, records, strict=True):
    start, end = f"<!-- V2比較 {digest_id} -->", "<!-- V2比較終了 -->"
    block = design.partition(start)[2].partition(end)
    expected = {row for row, _ in records}
    rows = {}
    if design.count(start) == 1 and block[1]:
        for line in block[0].splitlines():
            if not line.startswith("|"):
                continue
            fields = [c.strip() for c in line.strip("|").split("|")]
            key = tuple(fields[:2])
            if key not in expected:
                continue
            if len(fields) != 5 or key in rows or fields[2] not in ("未確認", "要修正", "指摘なし"):
                raise RuntimeError("比較欄の形式を確認 " + line)
            rows[key] = tuple(fields[2:])
    for key in expected - set(rows):
        rows[key] = ("未確認", "", "")
    pending = [key for key, (state, note, issues) in rows.items() if state == "未確認" or not note or not issues]
    open_points = [key for key, (state, _, issues) in rows.items() if state == "要修正" or issues not in ("なし", "")]
    if strict and (pending or open_points):
        raise RuntimeError(f"設計書の比較 {digest_id}　未確認 {len(pending)} 枠　見劣りあり {len(open_points)} 枠")
    return rows


def report_stamp(revision, reviews, pdf):
    """Invalidate an old printout when either the review or its pages change."""
    fingerprint = sha256(revision.encode("ascii"))
    for key, values in sorted(reviews.items()):
        for value in (*key, *values):
            fingerprint.update(b"\0" + value.encode("utf-8"))
    fingerprint.update(sha256(pdf.read_bytes()).digest())
    return f"<!-- V2 PDF {fingerprint.hexdigest()} -->"


def verify_art(folder, scenes, devices, design):
    records = list(image_pairs(folder, scenes, devices))
    revision = digest(folder, records)
    reviews = read_review(design, revision, records)
    html = (folder / "比較一覧.html").read_text(encoding="utf-8")
    pdf = folder / "比較一覧.pdf"
    if revision not in html or not pdf.is_file() or pdf.stat().st_size == 0 or report_stamp(revision, reviews, pdf) not in html:
        raise RuntimeError("比較一覧を作り直してください")
    return revision
