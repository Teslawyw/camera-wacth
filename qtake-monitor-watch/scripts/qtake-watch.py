#!/usr/bin/env python3
"""Low-token watcher for QTAKE Monitor card time.

The expensive part (screen capture and OCR) runs locally.  The process prints
nothing on a normal poll and exits only when a requested card threshold is
crossed or when capture has failed for too long, so a DSH background job wakes
the agent only when there is something to report.
"""
from __future__ import annotations

import argparse
import fcntl
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from datetime import datetime
from pathlib import Path


SKILL_DIR = Path(__file__).resolve().parent.parent
CAPTURE = SKILL_DIR / "bin" / "qtake-capture"
OCR = SKILL_DIR / "bin" / "qtake-ocr"
DEFAULT_RUNTIME = Path.home() / ".dsh" / "storages" / "qtake-monitor-watch"

SPACE_RE = re.compile(r"\s+")
STORAGE_RE = re.compile(
    r"存储卡\s*[:：]?\s*([0-9OolI]{1,2})\s*[:：.,]\s*([0-9OolI]{2})\s*h?",
    re.IGNORECASE,
)
CARD_FALLBACK_RE = re.compile(
    r"(?<![0-9])([0-9OolI]{1,2})\s*[:：.,]\s*([0-9OolI]{2})\s*h\b",
    re.IGNORECASE,
)
# Small windows starve OCR of pixels: the colon can disappear ("040h" == 0:40h).
CARD_COMPACT_RE = re.compile(
    r"(?<![0-9OolI])([0-9OolI])\s*([0-9OolI]{2})\s*h\b",
    re.IGNORECASE,
)
# In the narrow window OCR can also drop the trailing h ("在佬上040").
# Anchor the digits to the 储/卡/上 context of the storage field.
CARD_CONTEXT_RE = re.compile(
    r"[上卡储佬供站]\s*[:：]?\s*([0-9OolI]{1,2})\s*[:：.,]?\s*([0-9OolI]{2})(?![0-9OolI])",
    re.IGNORECASE,
)
CAMERA_ID_RE = re.compile(
    r"(?<![A-Za-z0-9])([A-D])[\s_]*([0-9OolI]{3,4})(?![A-Za-z0-9])",
    re.IGNORECASE,
)
# Narrow-window OCR can glue the roll and the clip together ("B00410006").
ROLL_CLIP_COMPACT_RE = re.compile(
    r"(?<![A-Za-z0-9])([A-D])[\s_]*([0-9OolI]{4})[\s_]*"
    r"(?:([A-D])[\s_]*)?[（(]?([0-9OolI]{3,4})(?![A-Za-z0-9])",
    re.IGNORECASE,
)
TIMECODE_RE = re.compile(r"(?<![0-9])([0-9OolI]{2}[:：][0-9OolI]{2}[:：][0-9OolI]{2}[:；;][0-9OolI]{2})(?![0-9])")
# Narrow-window OCR can turn a colon into a letter ("01:07A19:21"); keep
# the four HH MM SS FF groups instead of discarding the timecode.
TIMECODE_LOOSE_RE = re.compile(r"(?<!\d)(\d{2})\D{1,3}(\d{2})\D{1,3}(\d{2})\D{1,3}(\d{2})(?!\d)")
POWER_RE = re.compile(r"(?:电池|电源)\s*[:：]?\s*([0-9OolI]{1,3}[.,][0-9OolI])\s*[VvMm]")
FPS_RE = re.compile(r"帧率\s*([0-9OolI]{2,3}(?:[.,][0-9OolI]+)?)")
FPS_LABEL_RE = re.compile(r"率\s*([0-9OolI]{2,6}(?:[.,][0-9OolI]{1,3})?)")
# In a narrow window Vision sometimes drops the 帧率 label ("限單24.000");
# the 3-decimal FPS value itself is still distinctive.
FPS_VALUE_RE = re.compile(r"(?<![0-9:.,])([0-9OolI]{1,3}[.,][0-9OolI]{3})(?![0-9:.,])")

DIGIT_MAP = str.maketrans({"O": "0", "o": "0", "Q": "0", "I": "1", "l": "1", "|": "1"})


def clean_digits(value: str) -> str:
    return value.translate(DIGIT_MAP)


def now_iso() -> str:
    return datetime.now().astimezone().isoformat(timespec="seconds")


def compact_timestamp() -> str:
    return datetime.now().strftime("%Y%m%d-%H%M%S")


def run_json(command: list[str], timeout: float = 20.0) -> tuple[object | None, str | None]:
    try:
        proc = subprocess.run(
            command,
            capture_output=True,
            text=True,
            timeout=timeout,
            check=False,
        )
    except Exception as exc:  # noqa: BLE001 - report the failure to the caller
        return None, f"{type(exc).__name__}: {exc}"
    if proc.returncode != 0:
        detail = (proc.stderr or proc.stdout or "").strip()
        return None, f"exit {proc.returncode}: {detail[-500:]}"
    try:
        return json.loads(proc.stdout), None
    except Exception as exc:  # noqa: BLE001
        return None, f"invalid JSON: {exc}; output={proc.stdout[:300]!r}"


def group_lines(observations: list[dict]) -> list[dict]:
    """Group Vision text boxes into visual lines, top-to-bottom."""
    rows: list[dict] = []
    ordered = sorted(
        observations,
        key=lambda o: -(float(o.get("y", 0)) + float(o.get("h", 0)) / 2),
    )
    for observation in ordered:
        center = float(observation.get("y", 0)) + float(observation.get("h", 0)) / 2
        height = float(observation.get("h", 0.01))
        target = None
        for row in rows:
            if abs(center - row["center"]) <= max(0.013, height * 0.8):
                target = row
                break
        if target is None:
            rows.append({"center": center, "items": [observation]})
        else:
            target["items"].append(observation)
            target["center"] = sum(
                float(o.get("y", 0)) + float(o.get("h", 0)) / 2 for o in target["items"]
            ) / len(target["items"])
    return rows


def side_observations(items: list[dict], left: bool) -> list[dict]:
    selected = []
    for observation in items:
        center_x = float(observation.get("x", 0)) + float(observation.get("w", 0)) / 2
        if (center_x < 0.5) == left:
            selected.append(observation)
    selected.sort(key=lambda o: float(o.get("x", 0)))
    return selected


def side_text(items: list[dict], left: bool) -> str:
    selected = side_observations(items, left)
    return SPACE_RE.sub(" ", " ".join(str(o.get("text", "")) for o in selected)).strip()


def row_segments(items: list[dict], gap: float = 0.075) -> list[list[dict]]:
    """Split one OCR row at wide horizontal gaps, not at a fixed x=0.5.

    A 2x2 QUAD window has two camera OSDs per row with a large blank gap
    between them.  A narrow/portrait window stacks the four panes in one
    column, so its single camera line spans almost the full row and must not
    be split.  Splitting on the gap itself supports either shape.
    """
    ordered = sorted(items, key=lambda o: float(o.get("x", 0)))
    if not ordered:
        return []
    segments: list[list[dict]] = [[ordered[0]]]
    for previous, current in zip(ordered, ordered[1:]):
        gap_width = float(current.get("x", 0)) - (
            float(previous.get("x", 0)) + float(previous.get("w", 0))
        )
        if gap_width >= gap:
            segments.append([current])
        else:
            segments[-1].append(current)
    return segments


def segment_side(items: list[dict]) -> str | None:
    """Return the pane side for a column, or None for a full-width stacked row."""
    left = min(float(o.get("x", 0)) for o in items)
    right = max(float(o.get("x", 0)) + float(o.get("w", 0)) for o in items)
    if right - left > 0.55:
        return None
    return "left" if (left + right) / 2 < 0.5 else "right"


def normalize_fps(token: str) -> str | None:
    raw = clean_digits(token).replace(",", ".")
    if "." not in raw:
        if len(raw) == 5:
            raw = raw[:2] + "." + raw[2:]
        elif len(raw) == 2:
            raw += ".000"
        else:
            return None
    try:
        value = float(raw)
    except ValueError:
        return None
    if not (1.0 <= value <= 240.0):
        return None
    return f"{value:.3f}"


def assign_fps(cameras: dict[str, dict], observations: list[dict]) -> None:
    """Associate each pane's top-row 帧率 label with its camera row."""
    for observation in observations:
        text = str(observation.get("text", ""))
        match = FPS_LABEL_RE.search(text)
        if match is None:
            match = FPS_VALUE_RE.search(text)
        if match is None:
            continue
        value = normalize_fps(match.group(1))
        if value is None:
            continue
        center_x = float(observation.get("x", 0)) + float(observation.get("w", 0)) / 2
        fps_y = float(observation.get("y", 0)) + float(observation.get("h", 0)) / 2
        side = "left" if center_x < 0.5 else "right"
        candidates = [
            rec
            for rec in cameras.values()
            if (rec.get("status_side") in (None, side))
            and rec.get("status_y") is not None
            and 0.05 < fps_y - float(rec["status_y"]) < 0.65
        ]
        if not candidates:
            continue
        rec = max(candidates, key=lambda item: float(item["status_y"]))
        rec["fps"] = value
        rec["fps_y"] = fps_y


def format_signature(observations: list[dict]) -> tuple[str, str] | None:
    """Read the 摄影机 format block: e.g. 4.6K / RAW / K445."""
    tokens: list[str] = []
    for observation in observations:
        text = str(observation.get("text", ""))
        for piece in re.split(r"\s+", text.strip()):
            token = piece.strip(".,;:()[]{}<>").replace(",", ".").upper()
            if not token or any("\u4e00" <= ch <= "\u9fff" for ch in token):
                continue
            if not any(ch.isalpha() for ch in token):
                continue
            if not re.fullmatch(r"[A-Z0-9.+:/_\-]{2,20}", token):
                continue
            tokens.append(token)
    if not tokens:
        return None
    unique = list(dict.fromkeys(tokens))
    return " ".join(unique), " ".join(sorted(set(unique)))


def assign_formats(cameras: dict[str, dict], image_path: str | None, capture: dict | None) -> None:
    """OCR the small 摄影机 format block for each camera using sips crops."""
    if not image_path or not capture:
        return
    width = int(capture.get("pixel_width") or 0)
    height = int(capture.get("pixel_height") or 0)
    if width <= 0 or height <= 0:
        return

    # If one pane's FPS label was not OCR'd, borrow the row's FPS y-position
    # from a sibling pane in the same row so its format block can still be found.
    for record in cameras.values():
        if record.get("fps_y") is not None or record.get("status_y") is None:
            continue
        peers = [
            other.get("fps_y")
            for other in cameras.values()
            if other is not record
            and other.get("fps_y") is not None
            and other.get("status_y") is not None
            and abs(float(other["status_y"]) - float(record["status_y"])) < 0.04
        ]
        if peers:
            record["fps_y"] = sum(float(item) for item in peers) / len(peers)

    with tempfile.TemporaryDirectory(prefix="qtake-formats-") as temp_dir:
        temp_root = Path(temp_dir)
        for channel, record in cameras.items():
            status_y = record.get("status_y")
            fps_y = record.get("fps_y")
            if status_y is None or fps_y is None:
                continue
            diff = float(fps_y) - float(status_y)
            if diff < 0.10:
                continue
            low = float(status_y) + 0.35 * diff
            high = float(status_y) + 0.75 * diff
            y_top = max(0.0, min(1.0, 1.0 - high))
            crop_height_norm = max(0.02, min(1.0 - y_top, 0.40 * diff))
            x0 = 0.0 if record.get("status_side") in (None, "left") else 0.5
            x0 = max(0.0, min(1.0 - 0.16, x0))
            crop_width_norm = 0.16

            crop_y = int(round(y_top * height))
            crop_x = int(round(x0 * width))
            crop_h = max(1, int(round(crop_height_norm * height)))
            crop_w = max(1, int(round(crop_width_norm * width)))
            crop_h = min(crop_h, height - crop_y)
            crop_w = min(crop_w, width - crop_x)
            if crop_h < 2 or crop_w < 2:
                continue

            crop_path = temp_root / f"{channel}-crop.png"
            scaled_path = temp_root / f"{channel}-scaled.png"
            try:
                cropped = subprocess.run(
                    [
                        "/usr/bin/sips",
                        "-c", str(crop_h), str(crop_w),
                        "--cropOffset", str(crop_y), str(crop_x),
                        image_path,
                        "--out", str(crop_path),
                    ],
                    capture_output=True,
                    timeout=8,
                    check=False,
                )
                if cropped.returncode != 0:
                    continue
                resized = subprocess.run(
                    [
                        "/usr/bin/sips",
                        "-z", str(crop_h * 6), str(crop_w * 6),
                        str(crop_path),
                        "--out", str(scaled_path),
                    ],
                    capture_output=True,
                    timeout=8,
                    check=False,
                )
                if resized.returncode != 0:
                    continue
                format_obs, error = run_json([str(OCR), str(scaled_path)])
                if error or not isinstance(format_obs, list):
                    continue
                signature = format_signature(format_obs)
                if signature:
                    record["format"], record["format_key"] = signature
            except Exception:
                continue


def parse_side(
    text: str,
    status_y: float | None = None,
    status_side: str | None = None,
) -> dict | None:
    if not text:
        return None
    match = STORAGE_RE.search(text)
    fallback = False
    if match is None:
        match = CARD_FALLBACK_RE.search(text)
        fallback = True
    if match is None:
        match = CARD_COMPACT_RE.search(text)
        fallback = True
    if match is None:
        match = CARD_CONTEXT_RE.search(text)
        fallback = True
    if match is None:
        return None
    # "0440" is an OCR duplication of "0:40", not 04:40.  Without an
    # explicit separator only a one-digit hour is accepted.
    if (
        match.re is CARD_CONTEXT_RE
        and not re.search(r"[:：.,]", match.group(0))
        and len(clean_digits(match.group(1))) > 1
    ):
        return None
    normalized_text = text.translate(DIGIT_MAP)
    hours = int(clean_digits(match.group(1)))
    minutes = int(clean_digits(match.group(2)))
    if minutes >= 60 or hours > 24:
        return None

    identifiers = []
    for found in CAMERA_ID_RE.finditer(text):
        identifiers.append(
            {
                "camera": found.group(1).upper(),
                "digits": clean_digits(found.group(2)),
                "label": found.group(1).upper() + clean_digits(found.group(2)),
            }
        )

    if len(identifiers) < 2:
        glued = ROLL_CLIP_COMPACT_RE.search(text)
        if glued is not None:
            identifiers = [
                {
                    "camera": glued.group(1).upper(),
                    "digits": clean_digits(glued.group(2)),
                    "label": glued.group(1).upper() + clean_digits(glued.group(2)),
                },
                {
                    "camera": (glued.group(3) or "C").upper(),
                    "digits": clean_digits(glued.group(4)),
                    "label": (glued.group(3) or "C").upper() + clean_digits(glued.group(4)),
                },
            ]

    # A live QTAKE camera line carries a camera/roll id and usually a clip
    # id.  A lone 3-digit id is usually a clip ("C025") and must not be
    # mistaken for a roll; accept a single identifier only when it has the
    # 4-digit roll form, or when the glued roll+clip form matched above.
    if not identifiers:
        return None
    if len(identifiers) == 1 and len(identifiers[0]["digits"]) < 4:
        return None
    roll = identifiers[0]
    camera = roll["camera"]
    clip = identifiers[1]["label"] if len(identifiers) > 1 else None

    status = None
    for token in ("待机", "录制", "记录", "REC", "STANDBY", "PLAY"):
        if token.lower() in text.lower():
            status = token
            break

    timecode_match = TIMECODE_RE.search(text.translate(DIGIT_MAP))
    timecode = timecode_match.group(1) if timecode_match else None
    if timecode is None:
        loose = TIMECODE_LOOSE_RE.search(text.translate(DIGIT_MAP))
        if loose is not None:
            hh, mm, ss, ff = (int(part) for part in loose.groups())
            if hh < 24 and mm < 60 and ss < 60 and ff < 60:
                timecode = f"{loose.group(1)}:{loose.group(2)}:{loose.group(3)}:{loose.group(4)}"

    power_match = POWER_RE.search(normalized_text)
    power = power_match.group(1).replace(",", ".") if power_match else None

    return {
        "camera": camera,
        "roll_camera": roll["camera"] if roll else None,
        "roll": roll["label"] if roll else None,
        "clip": clip,
        "status": status,
        "remaining": f"{hours}:{minutes:02d}",
        "remaining_min": hours * 60 + minutes,
        "remaining_source": "fallback" if fallback else "label",
        "timecode": timecode,
        "power_v": power,
        "status_y": status_y,
        "status_side": status_side,
        "timecode_color": None,
        "timecode_label_color": None,
    }


def parse_observations(observations: list[dict]) -> tuple[dict, dict]:
    rows = group_lines(observations)
    cameras: dict[str, dict] = {}
    lines: dict[str, str] = {}

    def add_parsed(items: list[dict], row: dict, side: str | None) -> None:
        items = sorted(items, key=lambda o: float(o.get("x", 0)))
        text = SPACE_RE.sub(
            " ", " ".join(str(o.get("text", "")) for o in items)
        ).strip()
        if not text:
            return
        parsed = parse_side(
            text,
            status_y=float(row["center"]),
            status_side=side,
        )
        if parsed is None or parsed["camera"] in cameras:
            return
        for observation in items:
            label = str(observation.get("text", ""))
            if TIMECODE_RE.search(label.translate(DIGIT_MAP)) and observation.get("ink"):
                parsed["timecode_color"] = observation["ink"]
            if observation.get("label_ink"):
                parsed["timecode_label_color"] = observation["label_ink"]
        cameras[parsed["camera"]] = parsed
        lines[parsed["camera"]] = text

    for row in rows:
        items = row["items"]

        # Geometry-independent primary pass: split only where there is a real
        # wide gap.  This covers both the 2x2 QUAD and the tall 1-column QUAD.
        for segment in row_segments(items):
            add_parsed(segment, row, segment_side(segment))

        # Legacy centered-column pass, kept as a fallback for layouts where
        # OCR boxes leave no clean horizontal gap.
        for left in (True, False):
            selected = side_observations(items, left)
            if not selected or len(selected) == len(items):
                continue
            add_parsed(selected, row, "left" if left else "right")

        # Last-resort whole-row pass for a single-pane row without a clear
        # gap (the stacked layout naturally reaches this too).
        if len(items) > 1:
            add_parsed(items, row, None)

    assign_fps(cameras, observations)
    annotate_timecode_consensus(cameras)

    frame_rate = None
    for observation in observations:
        match = FPS_RE.search(str(observation.get("text", "")))
        if match:
            frame_rate = clean_digits(match.group(1)).replace(",", ".")
            break
    if frame_rate is None:
        for observation in observations:
            match = FPS_VALUE_RE.search(str(observation.get("text", "")))
            if match:
                frame_rate = clean_digits(match.group(1)).replace(",", ".")
                break

    joined = " ".join(str(o.get("text", "")) for o in observations)
    meta = {
        "frame_rate": frame_rate,
        "format_4_6k": bool(re.search(r"4\.6\s*K|46K", joined, re.IGNORECASE)),
        "format_raw": bool(re.search(r"\bRAW\b", joined, re.IGNORECASE)),
        "live": bool(re.search(r"\bLIVE\b", joined, re.IGNORECASE)),
    }
    return cameras, {"lines": lines, **meta}


def timecode_seconds(value: str | None) -> int | None:
    if not value:
        return None
    parts = re.split(r"[:;；]", str(value))
    if len(parts) < 3:
        return None
    try:
        hour, minute, second = (int(part) for part in parts[:3])
    except (TypeError, ValueError):
        return None
    if not (0 <= hour < 24 and 0 <= minute < 60 and 0 <= second < 60):
        return None
    return hour * 3600 + minute * 60 + second


def annotate_timecode_consensus(cameras: dict[str, dict]) -> set[str]:
    """Cross-check timecodes (HH:MM:SS, frames ignored) between cameras.

    Any camera whose timecode is more than a couple of seconds away from a
    strict majority is a mismatch candidate.  This is only evidence; the
    ltc_loss alert additionally requires the orange "时间码" label pixels.
    """
    values: dict[str, int] = {}
    for channel, record in cameras.items():
        seconds = timecode_seconds(record.get("timecode"))
        if seconds is not None:
            values[channel] = seconds
        record["timecode_mismatch"] = False
    outliers: set[str] = set()
    if len(values) >= 3:
        def circular_distance(a: int, b: int) -> int:
            distance = abs(a - b)
            return min(distance, 86400 - distance)

        clusters = {
            channel: {
                other
                for other, other_seconds in values.items()
                if circular_distance(seconds, other_seconds) <= 2
            }
            for channel, seconds in values.items()
        }
        distinct_clusters = {frozenset(cluster) for cluster in clusters.values()}
        best = set(max(distinct_clusters, key=len))
        tied = sum(1 for cluster in distinct_clusters if len(cluster) == len(best))
        if len(best) >= 2 and tied == 1:
            outliers = set(values) - best
            reference = next(
                cameras[channel].get("timecode") for channel in sorted(best)
            )
            for channel in outliers:
                cameras[channel]["timecode_mismatch"] = True
                cameras[channel]["timecode_reference"] = reference
    return outliers


def attach_timecode_from_row(
    cameras: dict[str, dict], observations: list[dict]
) -> None:
    """Fill a rescued camera's missing timecode/label from its full-frame row.

    The crop rescue can restore the storage OSD but omit the far-right
    timecode text.  Match the row to its camera by its status_y position and
    recover the HH:MM:SS:FF (including one OCR-broken colon) plus label ink.
    """
    for row in group_lines(observations):
        center = float(row["center"])
        target = None
        best_distance = 1.0
        for record in cameras.values():
            status_y = record.get("status_y")
            if status_y is None:
                continue
            distance = abs(float(status_y) - center)
            if distance < best_distance:
                target = record
                best_distance = distance
        if target is None or best_distance > 0.04:
            continue
        for observation in row["items"]:
            translated = str(observation.get("text", "")).translate(DIGIT_MAP)
            if target.get("timecode") is None:
                match = TIMECODE_RE.search(translated)
                if match is not None:
                    target["timecode"] = match.group(1)
                else:
                    loose = TIMECODE_LOOSE_RE.search(translated)
                    if loose is not None:
                        hh, mm, ss, ff = (int(part) for part in loose.groups())
                        if hh < 24 and mm < 60 and ss < 60 and ff < 60:
                            target["timecode"] = (
                                f"{loose.group(1)}:{loose.group(2)}:"
                                f"{loose.group(3)}:{loose.group(4)}"
                            )
            if target.get("timecode_label_color") is None and observation.get("label_ink"):
                target["timecode_label_color"] = observation["label_ink"]


def append_json_line(path: Path, payload: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a", encoding="utf-8") as handle:
        handle.write(json.dumps(payload, ensure_ascii=False, sort_keys=True) + "\n")


def atomic_json(path: Path, payload: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix(path.suffix + ".tmp")
    temporary.write_text(json.dumps(payload, ensure_ascii=False, indent=2, sort_keys=True), encoding="utf-8")
    os.replace(temporary, path)


def applescript_string(value: str) -> str:
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'


def notify(title: str, message: str, sound: str = "Glass") -> None:
    script = (
        f"display notification {applescript_string(message)} "
        f"with title {applescript_string(title)} sound name {applescript_string(sound)}"
    )
    try:
        # Never let a notification permission prompt delay the alert path.
        subprocess.Popen(
            ["osascript", "-e", script],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
    except Exception:
        pass


def remove_ephemeral(path: str | Path | None) -> None:
    if not path:
        return
    try:
        Path(path).unlink(missing_ok=True)
    except OSError:
        pass


def preserve_alert_screenshot(image_path: str | None, channel: str) -> str | None:
    """Keep one short-lived screenshot for the threshold report, outside the runtime dir."""
    if not image_path or not Path(image_path).exists():
        return None
    out_dir = Path(tempfile.gettempdir()) / "qtake-monitor-watch-alerts"
    out_dir.mkdir(parents=True, exist_ok=True)
    try:
        os.chmod(out_dir, 0o700)
    except OSError:
        pass
    destination = out_dir / f"alert-{channel}-{compact_timestamp()}.png"
    shutil.copy2(image_path, destination)
    try:
        os.chmod(destination, 0o600)
    except OSError:
        pass
    return str(destination)


def capture_and_ocr(
    runtime_dir: Path,
    channel: str,
    keep_screenshots: bool = False,
) -> tuple[dict | None, dict | None, str | None, str | None]:
    if keep_screenshots:
        image_path = runtime_dir / f"{channel}.latest.png"
        image_path.parent.mkdir(parents=True, exist_ok=True)
    else:
        # Only used for the lifetime of this OCR call; removed by the main loop.
        image_path = Path(tempfile.gettempdir()) / f"qtake-monitor-watch-{channel}-{os.getpid()}.png"
    # Two channels may poll at the same instant.  Serialize ScreenCaptureKit
    # calls; concurrent captures of the same window can hang in the helper.
    lock_path = runtime_dir / "capture.lock"
    with lock_path.open("w", encoding="utf-8") as lock_handle:
        fcntl.flock(lock_handle, fcntl.LOCK_EX)
        result, error = run_json([str(CAPTURE), "--out", str(image_path)])
        if error or not isinstance(result, dict) or not result.get("ok"):
            detail = error or (result.get("error") if isinstance(result, dict) else None)
            remove_ephemeral(image_path)
            return None, None, None, detail or "capture failed"

        observations, error = run_json([str(OCR), str(image_path)])
        if error or not isinstance(observations, list):
            return None, None, None if not keep_screenshots else str(image_path), error or "OCR failed"
        return result, observations, str(image_path), None


def public_payload(
    channel: str,
    threshold: int,
    cameras: dict,
    meta: dict,
    capture: dict | None,
    image_path: str | None,
    event: str,
    extra: dict | None = None,
) -> dict:
    payload = {
        "event": event,
        "checked_at": now_iso(),
        "channel": channel,
        "threshold_min": threshold,
        "cameras": cameras,
        "frame_rate": meta.get("frame_rate"),
        "format_4_6k": meta.get("format_4_6k"),
        "format_raw": meta.get("format_raw"),
        "live": meta.get("live"),
        "capture": capture,
        "screenshot": image_path,
    }
    if extra:
        payload.update(extra)
    return payload


def compact_output(payload: dict) -> dict:
    """Small stdout wake-up line; full detail stays in alert_file.

    This keeps the agent's event turn cheap: no need to read the large
    payload with coordinates, formats and capture metadata.
    """
    out: dict = {
        "event": payload.get("event"),
        "at": payload.get("checked_at"),
        "message": payload.get("message"),
    }
    if payload.get("events"):
        out["events"] = payload["events"]
    if payload.get("cameras"):
        out["cameras"] = {
            channel: {
                "roll": record.get("roll"),
                "clip": record.get("clip"),
                "filename": (
                    str(record.get("roll") or "").replace("_", "")
                    + str(record.get("clip") or "")
                ),
                "status": record.get("status"),
                "remaining": record.get("remaining"),
                "fps": record.get("fps"),
                "format": record.get("format"),
                "timecode": record.get("timecode"),
                "timecode_label_color": record.get("timecode_label_color"),
                "timecode_mismatch": record.get("timecode_mismatch"),
            }
            for channel, record in sorted(payload["cameras"].items())
        }
        out["remaining"] = {
            channel: record.get("remaining")
            for channel, record in sorted(payload["cameras"].items())
        }
    for key in ("frame_rate", "format_4_6k", "format_raw", "live", "next_trigger"):
        if payload.get(key) is not None:
            out[key] = payload[key]
    if payload.get("consecutive_failures") is not None:
        out["consecutive_failures"] = payload["consecutive_failures"]
    if payload.get("error"):
        out["error"] = str(payload["error"])[:240]
    for key in ("alert_file", "screenshot", "rearm_required"):
        value = payload.get(key)
        if value is not None:
            out[key] = value
    return out


def format_remaining(minutes: int) -> str:
    return f"{minutes // 60}:{minutes % 60:02d}"


def quad_baseline(record: dict, step: int) -> dict:
    return {
        "roll": record.get("roll"),
        "last_notified_min": record["remaining_min"],
        "observed_min": record["remaining_min"],
        "next_trigger_min": record["remaining_min"] - step,
        "fps": record.get("fps"),
        "format": record.get("format"),
        "format_key": record.get("format_key"),
        "timecode_color": record.get("timecode_color"),
        "timecode": record.get("timecode"),
        "timecode_label_color": record.get("timecode_label_color"),
        "updated_at": now_iso(),
    }


def rescue_missing_cameras(
    cameras: dict[str, dict],
    observations: list[dict],
    image_path: str | None,
    capture: dict | None,
    known: set[str],
) -> int:
    """Re-OCR a narrow band when the full-frame OCR drops a pane's OSD row.

    In a tall single-column QUAD window the small storage-card row is
    sometimes missed entirely.  The panes are evenly spaced, so predict the
    missing row from the parsed rows and retry OCR on just that band (and a
    tighter x window, which avoids the text that confused the full frame).
    Returns the number of rescued cameras.
    """
    missing = set(known) - set(cameras)
    if not missing or not image_path or not capture:
        return 0
    try:
        width = int(capture.get("pixel_width") or 0)
        height = int(capture.get("pixel_height") or 0)
    except (TypeError, ValueError):
        return 0
    if width <= 0 or height <= 0:
        return 0

    centers = sorted(
        float(record["status_y"])
        for record in cameras.values()
        if record.get("status_side") is None and record.get("status_y") is not None
    )
    if len(centers) < 2:
        return 0
    gaps = [b - a for a, b in zip(centers, centers[1:]) if b - a > 0.05]
    if not gaps:
        return 0
    spacing = sum(gaps) / len(gaps)
    predicted = set()
    for center in centers:
        for k in (-2, -1, 1, 2):
            candidate_center = center + k * spacing
            if 0.05 < candidate_center < 0.95:
                predicted.add(round(candidate_center, 3))

    rescued = 0
    with tempfile.TemporaryDirectory(prefix="qtake-rescue-") as temp_dir:
        for center in sorted(predicted, key=lambda value: -value):
            if not missing:
                break
            half = 0.045
            top = max(0, int(round((1.0 - (center + half)) * height)))
            bottom = min(height, int(round((1.0 - (center - half)) * height)))
            if bottom <= top:
                continue
            for left_norm, right_norm in ((0.30, 0.90), (0.30, 0.82)):
                left = max(0, int(round(left_norm * width)))
                right = min(width, int(round(right_norm * width)))
                crop_path = Path(temp_dir) / f"band-{center:.3f}-{left_norm:.2f}.png"
                cropped = subprocess.run(
                    [
                        "/usr/bin/sips",
                        "-c", str(bottom - top), str(right - left),
                        "--cropOffset", str(top), str(left),
                        image_path, "--out", str(crop_path),
                    ],
                    capture_output=True,
                    timeout=8,
                    check=False,
                )
                if cropped.returncode != 0:
                    continue
                crop_obs, crop_err = run_json([str(OCR), str(crop_path)])
                if crop_err or not isinstance(crop_obs, list):
                    continue
                found, _ = parse_observations(crop_obs)
                for channel, record in found.items():
                    if channel not in missing:
                        continue
                    # The crop's normalized y belongs to the band; restore
                    # the full-frame center so later checks line up.
                    record["status_y"] = center
                    record["status_side"] = None
                    record.pop("fps", None)
                    record.pop("fps_y", None)
                    cameras[channel] = record
                    missing.discard(channel)
                    rescued += 1
                if rescued:
                    break
    if rescued:
        assign_fps(cameras, observations)
        annotate_timecode_consensus(cameras)
    return rescued


def run_quad_watch(args, runtime_dir: Path) -> int:
    """Watch all four panes in one OCR loop and exit on the next event."""
    step = max(1, int(args.step))
    lock_path = runtime_dir / "quad.lock"
    lock_handle = lock_path.open("w", encoding="utf-8")
    try:
        fcntl.flock(lock_handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        print(json.dumps({"event": "duplicate", "mode": "quad"}, ensure_ascii=False))
        return 5

    state_path = runtime_dir / "quad.state.json"
    latest_path = runtime_dir / "quad.latest.json"
    event_path = runtime_dir / "quad.events.jsonl"
    append_json_line(
        event_path,
        {"event": "start", "at": now_iso(), "mode": "quad", "step_min": step},
    )

    state = None
    try:
        loaded = json.loads(state_path.read_text(encoding="utf-8"))
        if isinstance(loaded, dict) and isinstance(loaded.get("cameras"), dict):
            state = loaded
    except Exception:
        state = None

    if state is not None:
        known: set[str] | None = set(state.get("known_channels", []))
        baselines: dict[str, dict] | None = dict(state.get("cameras", {}))
    else:
        known = None
        baselines = None

    failures = 0
    ever_valid = False
    pending: dict[str, int] = {}
    rise_streak: dict[str, int] = {}

    while True:
        capture, observations, image_path, error = capture_and_ocr(
            runtime_dir, "quad", args.keep_screenshots
        )
        cameras: dict = {}
        meta: dict = {}
        if error is None and observations is not None:
            cameras, meta = parse_observations(observations)
            if known and len(cameras) < len(known):
                try:
                    before = set(cameras)
                    rescued = rescue_missing_cameras(
                        cameras, observations, image_path, capture, known
                    )
                    if rescued:
                        append_json_line(
                            event_path,
                            {
                                "event": "ocr_rescue",
                                "at": now_iso(),
                                "cameras": sorted(set(cameras) - before),
                            },
                        )
                except Exception:
                    # Rescue is best effort; never break the poll loop for it.
                    pass
            attach_timecode_from_row(cameras, observations)
            annotate_timecode_consensus(cameras)

        if error is not None or observations is None:
            failures += 1
            detail = error or "OCR returned no observations"
            if detail != getattr(run_quad_watch, "_last_error", None):
                append_json_line(
                    event_path,
                    {"event": "poll_error", "at": now_iso(), "detail": detail},
                )
                run_quad_watch._last_error = detail
            state_payload = public_payload(
                "quad",
                step,
                cameras,
                meta,
                capture,
                image_path if args.keep_screenshots else None,
                "poll_error",
                {"ok": False, "error": detail, "consecutive_failures": failures},
            )
            atomic_json(latest_path, state_payload)
            if (ever_valid or not args.wait_for_feed) and failures >= args.max_fail:
                alert = public_payload(
                    "quad",
                    step,
                    cameras,
                    meta,
                    capture,
                    image_path if args.keep_screenshots else None,
                    "health",
                    {
                        "ok": False,
                        "error": detail,
                        "consecutive_failures": failures,
                        "message": "QTAKE Monitor capture/OCR has been unavailable; the watch has stopped.",
                        "rearm_required": True,
                    },
                )
                alert_path = runtime_dir / "alerts" / f"health-quad-{compact_timestamp()}.json"
                alert["alert_file"] = str(alert_path)
                temp_alert = preserve_alert_screenshot(image_path, "quad")
                if temp_alert:
                    alert["screenshot"] = temp_alert
                    alert["screenshot_ephemeral"] = True
                atomic_json(alert_path, alert)
                remove_ephemeral(image_path)
                print(json.dumps(compact_output(alert), ensure_ascii=False, sort_keys=True, separators=(",", ":")), flush=True)
                return 3
            remove_ephemeral(image_path)
            time.sleep(min(max(args.interval, 5.0), 60.0))
            continue

        failures = 0
        ever_valid = True
        run_quad_watch._last_error = None
        assign_formats(cameras, image_path, capture)

        if known is None or baselines is None:
            if not cameras:
                remove_ephemeral(image_path)
                time.sleep(max(1.0, args.interval))
                continue
            known = set(cameras)
            baselines = {channel: quad_baseline(record, step) for channel, record in cameras.items()}
            atomic_json(
                state_path,
                {
                    "known_channels": sorted(known),
                    "cameras": baselines,
                    "updated_at": now_iso(),
                },
            )
            append_json_line(
                event_path,
                {
                    "event": "baseline",
                    "at": now_iso(),
                    "known_channels": sorted(known),
                    "cameras": cameras,
                },
            )
            latest_payload = public_payload(
                "quad",
                step,
                cameras,
                meta,
                capture,
                image_path if args.keep_screenshots else None,
                "baseline",
                {"ok": True, "step_min": step, "known_channels": sorted(known)},
            )
            atomic_json(latest_path, latest_payload)
            remove_ephemeral(image_path)
            time.sleep(max(1.0, args.interval))
            continue

        active_channels = set(cameras)
        playback_present = any(
            re.search(r"回放|\bPLAY\b|\bPAUSE\b", str(observation.get("text", "")), re.IGNORECASE)
            for observation in (observations or [])
        )
        candidates: dict[str, dict] = {}
        for channel in sorted(active_channels - known):
            candidates[f"new:{channel}"] = {
                "kind": "new_machine",
                "camera": channel,
                "record": cameras[channel],
            }
        if active_channels and not playback_present:
            # A pane in QTAKE playback mode has no live card/status row.  That
            # is not a removed machine, so only test removals while no pane
            # shows the playback/PAUSE bar.  Also require at least one camera
            # to have been parsed: an empty parse (for example after the
            # window is resized into a layout the parser cannot read) is not
            # evidence that every machine disappeared.
            for channel in sorted(known - active_channels):
                entry = baselines.get(channel)
                candidates[f"removed:{channel}"] = {
                    "kind": "removed_machine",
                    "camera": channel,
                    "last": dict(entry) if entry else None,
                }

        for channel, record in cameras.items():
            if channel not in known:
                continue
            entry = baselines.get(channel)
            if entry is None:
                baselines[channel] = quad_baseline(record, step)
                continue

            # Older state files predate fps/format/timecode fields.
            for field in ("fps", "format", "format_key", "timecode_color"):
                value = record.get(field)
                if value is not None and entry.get(field) is None:
                    entry[field] = value

            if entry.get("roll") != record.get("roll"):
                # A roll/camera swap on an already-known channel resets that
                # channel's baseline silently (see SKILL.md).
                baselines[channel] = quad_baseline(record, step)
                append_json_line(
                    event_path,
                    {
                        "event": "roll_baseline_reset",
                        "at": now_iso(),
                        "camera": channel,
                        "previous_roll": entry.get("roll"),
                        "roll": record.get("roll"),
                        "remaining": record.get("remaining"),
                    },
                )
                continue

            current_fps = record.get("fps")
            stored_fps = entry.get("fps")
            if current_fps is not None and stored_fps is not None and current_fps != stored_fps:
                candidates[f"fps:{channel}"] = {
                    "kind": "fps_change",
                    "camera": channel,
                    "record": record,
                    "previous": stored_fps,
                    "current": current_fps,
                }

            current_format_key = record.get("format_key")
            stored_format_key = entry.get("format_key")
            if (
                current_format_key is not None
                and stored_format_key is not None
                and current_format_key != stored_format_key
            ):
                candidates[f"format:{channel}"] = {
                    "kind": "format_change",
                    "camera": channel,
                    "record": record,
                    "previous": entry.get("format"),
                    "current": record.get("format"),
                }

            # LTC-loss alert needs two independent signals: the "时间码"
            # label pixels are orange (yellow ink), AND this camera's
            # timecode is an outlier against the peer-majority timecode.
            label_color = record.get("timecode_label_color")
            ltc_suspect = bool(
                label_color == "yellow" and record.get("timecode_mismatch")
            )
            if ltc_suspect and not entry.get("ltc_loss_alerted"):
                candidates[f"ltc:{channel}"] = {
                    "kind": "ltc_loss",
                    "camera": channel,
                    "record": record,
                    "previous": "white",
                }
            elif label_color == "white":
                # Only a confirmed white label clears the alert latch.  A
                # missing peer/timecode comparison must not clear it and
                # cause a duplicate LTC-loss alert.
                entry["ltc_loss_alerted"] = False

            if record["remaining_min"] > entry["last_notified_min"] + 1:
                # A jump upward is normally a new card/reload.  OCR can also
                # misread 0:40 as 4:40, so reset the baseline only after the
                # higher value repeats on consecutive polls.
                rise_streak[channel] = rise_streak.get(channel, 0) + 1
                if rise_streak[channel] >= max(3, args.confirm):
                    baselines[channel] = quad_baseline(record, step)
                    rise_streak.pop(channel, None)
                    append_json_line(
                        event_path,
                        {
                            "event": "media_baseline_reset",
                            "at": now_iso(),
                            "camera": channel,
                            "remaining": record["remaining"],
                        },
                    )
                continue
            rise_streak.pop(channel, None)

            entry["observed_min"] = record["remaining_min"]
            entry["updated_at"] = now_iso()
            if record["remaining_min"] <= entry["next_trigger_min"]:
                candidates[f"dec:{channel}"] = {
                    "kind": "decrement",
                    "camera": channel,
                    "record": record,
                    "previous_min": entry["last_notified_min"],
                    "drop_min": entry["last_notified_min"] - record["remaining_min"],
                }

        # Only the documented watch events (card-time decrement, new
        # machine) plus the FPS / LTC checks are reported.  Pane-removal and
        # format-string enrichment proved to produce OCR false positives
        # (e.g. a 4.6K glyph read as 4.5K, missing panes during a layout
        # change), so those candidates are deliberately not confirmed.
        reportable = {"decrement", "new_machine", "fps_change", "ltc_loss"}
        candidates = {
            key: value for key, value in candidates.items() if value["kind"] in reportable
        }

        for key in list(pending):
            if key not in candidates:
                del pending[key]
        confirmed: list[str] = []
        for key in candidates:
            pending[key] = pending.get(key, 0) + 1
            if pending[key] >= max(1, args.confirm):
                confirmed.append(key)

        if confirmed:
            events = []
            for key in confirmed:
                candidate = candidates[key]
                kind = candidate["kind"]
                channel = candidate["camera"]
                record = candidate.get("record")
                if kind == "new_machine":
                    assert record is not None
                    known.add(channel)
                    baselines[channel] = quad_baseline(record, step)
                    events.append(
                        {
                            "type": "new_machine",
                            "camera": channel,
                            "roll": record.get("roll"),
                            "clip": record.get("clip"),
                            "status": record.get("status"),
                            "remaining": record.get("remaining"),
                            "fps": record.get("fps"),
                            "format": record.get("format"),
                            "timecode_color": record.get("timecode_color"),
                        }
                    )
                elif kind == "removed_machine":
                    last = candidate.get("last") or {}
                    known.discard(channel)
                    baselines.pop(channel, None)
                    last_min = last.get("last_notified_min")
                    events.append(
                        {
                            "type": "removed_machine",
                            "camera": channel,
                            "last_roll": last.get("roll"),
                            "last_remaining": (
                                format_remaining(last_min)
                                if isinstance(last_min, int)
                                else None
                            ),
                        }
                    )
                elif kind == "machine_change":
                    assert record is not None
                    previous_roll = candidate.get("previous_roll")
                    baselines[channel] = quad_baseline(record, step)
                    events.append(
                        {
                            "type": "machine_change",
                            "camera": channel,
                            "previous_roll": previous_roll,
                            "roll": record.get("roll"),
                            "clip": record.get("clip"),
                            "status": record.get("status"),
                            "remaining": record.get("remaining"),
                            "fps": record.get("fps"),
                            "format": record.get("format"),
                        }
                    )
                elif kind == "decrement":
                    assert record is not None
                    previous = candidate["previous_min"]
                    entry = baselines[channel]
                    entry["last_notified_min"] = record["remaining_min"]
                    entry["observed_min"] = record["remaining_min"]
                    entry["next_trigger_min"] = record["remaining_min"] - step
                    entry["updated_at"] = now_iso()
                    events.append(
                        {
                            "type": "decrement",
                            "camera": channel,
                            "roll": record.get("roll"),
                            "clip": record.get("clip"),
                            "status": record.get("status"),
                            "previous_remaining": format_remaining(previous),
                            "remaining": record.get("remaining"),
                            "drop_min": candidate["drop_min"],
                        }
                    )
                elif kind == "fps_change":
                    baselines[channel]["fps"] = candidate["current"]
                    events.append(
                        {
                            "type": "fps_change",
                            "camera": channel,
                            "previous": candidate["previous"],
                            "current": candidate["current"],
                            "status": record.get("status"),
                            "remaining": record.get("remaining"),
                        }
                    )
                elif kind == "format_change":
                    baselines[channel]["format"] = candidate["current"]
                    baselines[channel]["format_key"] = record.get("format_key")
                    events.append(
                        {
                            "type": "format_change",
                            "camera": channel,
                            "previous": candidate["previous"],
                            "current": candidate["current"],
                            "status": record.get("status"),
                            "remaining": record.get("remaining"),
                        }
                    )
                elif kind == "ltc_loss":
                    baselines[channel]["ltc_loss_alerted"] = True
                    events.append(
                        {
                            "type": "ltc_loss",
                            "camera": channel,
                            "previous_color": candidate["previous"],
                            "label_color": "orange",
                            "timecode": record.get("timecode"),
                            "reference_timecode": record.get("timecode_reference"),
                            "status": record.get("status"),
                            "remaining": record.get("remaining"),
                        }
                    )

            atomic_json(
                state_path,
                {
                    "known_channels": sorted(known),
                    "cameras": baselines,
                    "updated_at": now_iso(),
                },
            )
            parts = []
            for event in events:
                if event["type"] == "new_machine":
                    parts.append(f"{event['camera']} 新机位接入")
                elif event["type"] == "removed_machine":
                    parts.append(f"{event['camera']} 机位消失")
                elif event["type"] == "machine_change":
                    parts.append(
                        f"{event['camera']} 机位更换（{event.get('previous_roll')}→{event.get('roll')}）"
                    )
                elif event["type"] == "decrement":
                    parts.append(
                        f"{event['camera']} 存储卡 {event['previous_remaining']}h→{event['remaining']}h"
                    )
                elif event["type"] == "fps_change":
                    parts.append(
                        f"{event['camera']} 帧率 {event['previous']}→{event['current']}"
                    )
                elif event["type"] == "format_change":
                    parts.append(
                        f"{event['camera']} 格式 {event.get('previous')}→{event.get('current')}"
                    )
                elif event["type"] == "ltc_loss":
                    parts.append(f"{event['camera']}机时间码LTC信号丢失")
            alert = public_payload(
                "quad",
                step,
                cameras,
                meta,
                capture,
                None,
                "quad_event",
                {
                    "ok": True,
                    "events": events,
                    "known_channels": sorted(known),
                    "message": "；".join(parts),
                    "step_min": step,
                    "rearm_required": True,
                },
            )
            alert_path = runtime_dir / "alerts" / f"quad-{compact_timestamp()}.json"
            alert["alert_file"] = str(alert_path)
            alert["next_trigger"] = {
                channel: entry.get("next_trigger_min")
                for channel, entry in baselines.items()
            }
            temp_alert = preserve_alert_screenshot(image_path, "quad")
            if temp_alert:
                alert["screenshot"] = temp_alert
                alert["screenshot_ephemeral"] = True
            atomic_json(alert_path, alert)
            append_json_line(event_path, {**alert, "event": "quad_event"})
            remove_ephemeral(image_path)
            if not args.no_notify:
                notify("QTAKE 画面事件", alert["message"])
            print(json.dumps(compact_output(alert), ensure_ascii=False, sort_keys=True, separators=(",", ":")), flush=True)
            return 0

        atomic_json(
            state_path,
            {
                "known_channels": sorted(known),
                "cameras": baselines,
                "updated_at": now_iso(),
            },
        )
        latest_payload = public_payload(
            "quad",
            step,
            cameras,
            meta,
            capture,
            image_path if args.keep_screenshots else None,
            "poll",
            {
                "ok": True,
                "step_min": step,
                "known_channels": sorted(known),
                "pending_events": sorted(candidates),
            },
        )
        atomic_json(latest_path, latest_payload)
        remove_ephemeral(image_path)
        time.sleep(1.0 if candidates else max(1.0, args.interval))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--channel", choices=("A", "B", "C", "D"), help="single camera channel (legacy mode)")
    parser.add_argument("--quad", action="store_true", help="watch all four panes and exit on the next event")
    parser.add_argument("--step", type=int, default=10, help="quad mode: alert after this many minutes of card decrease (default 10)")
    parser.add_argument("--threshold", type=int, default=10, help="warn at this many minutes remaining")
    parser.add_argument("--interval", type=float, default=5.0, help="poll interval in seconds (default 5)")
    parser.add_argument("--confirm", type=int, default=2, help="consecutive low readings required")
    parser.add_argument("--max-fail", type=int, default=10, help="consecutive failed polls before health wake-up")
    parser.add_argument(
        "--wait-for-feed",
        action="store_true",
        help="keep polling silently while no valid reading has ever been seen (useful when launched before QTAKE reconnects)",
    )
    parser.add_argument("--runtime-dir", default=str(DEFAULT_RUNTIME))
    parser.add_argument("--no-notify", action="store_true")
    parser.add_argument("--once", action="store_true", help="capture/OCR/parse once and print JSON")
    parser.add_argument(
        "--keep-screenshots",
        action="store_true",
        help="debug only: retain <channel>.latest.png in the runtime directory",
    )
    args = parser.parse_args()

    runtime_dir = Path(args.runtime_dir).expanduser()
    runtime_dir.mkdir(parents=True, exist_ok=True)
    (runtime_dir / "alerts").mkdir(exist_ok=True)

    if args.quad:
        return run_quad_watch(args, runtime_dir)

    if args.once:
        if not args.channel:
            parser.error("--once requires --channel")
        capture, observations, image_path, error = capture_and_ocr(
            runtime_dir, args.channel, args.keep_screenshots
        )
        if error:
            print(json.dumps({"ok": False, "error": error}, ensure_ascii=False))
            return 2
        cameras, meta = parse_observations(observations)
        payload = public_payload(args.channel, args.threshold, cameras, meta, capture, image_path, "sample")
        if not args.keep_screenshots:
            payload["screenshot"] = None
        payload["ok"] = bool(cameras.get(args.channel) and cameras[args.channel].get("remaining_min") is not None)
        print(json.dumps(payload, ensure_ascii=False, indent=2))
        if not args.keep_screenshots:
            remove_ephemeral(image_path)
        return 0 if payload["ok"] else 2

    if not args.channel:
        parser.error("--channel is required unless --once is used")

    lock_path = runtime_dir / f"{args.channel}.lock"
    lock_handle = lock_path.open("w", encoding="utf-8")
    try:
        fcntl.flock(lock_handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        print(json.dumps({"event": "duplicate", "channel": args.channel}, ensure_ascii=False))
        return 5

    event_path = runtime_dir / f"{args.channel}.events.jsonl"
    latest_path = runtime_dir / f"{args.channel}.latest.json"
    append_json_line(
        event_path,
        {"event": "start", "at": now_iso(), "channel": args.channel, "threshold": args.threshold},
    )

    low_streak = 0
    failures = 0
    ever_valid = False
    previous_comparable: dict | None = None
    last_error: str | None = None

    while True:
        capture, observations, image_path, error = capture_and_ocr(
            runtime_dir, args.channel, args.keep_screenshots
        )
        cameras: dict = {}
        meta: dict = {}
        if error is None and observations is not None:
            cameras, meta = parse_observations(observations)

        target = cameras.get(args.channel) if cameras else None
        target_ok = bool(target and target.get("remaining_min") is not None)
        if error is not None or not target_ok:
            failures += 1
            detail = error or f"no storage reading for channel {args.channel}"
            if detail != last_error:
                append_json_line(event_path, {"event": "poll_error", "at": now_iso(), "channel": args.channel, "detail": detail})
                last_error = detail
            state = public_payload(
                args.channel,
                args.threshold,
                cameras,
                meta,
                capture,
                image_path if args.keep_screenshots else None,
                "poll_error",
                {"ok": False, "error": detail, "consecutive_failures": failures},
            )
            atomic_json(latest_path, state)
            if (ever_valid or not args.wait_for_feed) and failures >= args.max_fail:
                alert = public_payload(
                    args.channel,
                    args.threshold,
                    cameras,
                    meta,
                    capture,
                    image_path if args.keep_screenshots else None,
                    "health",
                    {
                        "ok": False,
                        "error": detail,
                        "consecutive_failures": failures,
                        "message": "QTAKE Monitor capture/OCR has been unavailable; the watch has stopped.",
                    },
                )
                alert_path = runtime_dir / "alerts" / f"health-{args.channel}-{compact_timestamp()}.json"
                alert["alert_file"] = str(alert_path)
                temp_alert = preserve_alert_screenshot(image_path, args.channel)
                if temp_alert:
                    alert["screenshot"] = temp_alert
                    alert["screenshot_ephemeral"] = True
                atomic_json(alert_path, alert)
                remove_ephemeral(image_path)
                print(json.dumps(compact_output(alert), ensure_ascii=False, sort_keys=True, separators=(",", ":")), flush=True)
                return 3
            remove_ephemeral(image_path)
            time.sleep(min(max(args.interval, 5.0), 60.0))
            continue

        failures = 0
        ever_valid = True
        last_error = None
        low_streak = low_streak + 1 if target["remaining_min"] <= args.threshold else 0

        comparable = {
            camera: {
                key: value
                for key, value in record.items()
                if key not in {"timecode", "power_v"}
            }
            for camera, record in sorted(cameras.items())
        }
        if comparable != previous_comparable:
            append_json_line(
                event_path,
                {
                    "event": "state",
                    "at": now_iso(),
                    "channel": args.channel,
                    "cameras": cameras,
                    "meta": meta,
                },
            )
            previous_comparable = comparable

        state = public_payload(
            args.channel,
            args.threshold,
            cameras,
            meta,
            capture,
            image_path if args.keep_screenshots else None,
            "poll",
            {
                "ok": True,
                "low_streak": low_streak,
                "consecutive_failures": failures,
            },
        )
        atomic_json(latest_path, state)

        if target["remaining_min"] <= args.threshold and low_streak >= max(1, args.confirm):
            alert = public_payload(
                args.channel,
                args.threshold,
                cameras,
                meta,
                capture,
                image_path if args.keep_screenshots else None,
                "threshold",
                {
                    "ok": True,
                    "trigger": {
                        "channel": args.channel,
                        "remaining": target["remaining"],
                        "remaining_min": target["remaining_min"],
                        "status": target["status"],
                        "roll": target["roll"],
                        "clip": target["clip"],
                    },
                    "low_streak": low_streak,
                    "message": f"{args.channel} 存储卡剩余 {target['remaining']} h，达到 {args.threshold} 分钟阈值。",
                },
            )
            alert_path = runtime_dir / "alerts" / f"alert-{args.channel}-{compact_timestamp()}.json"
            alert["alert_file"] = str(alert_path)
            temp_alert = preserve_alert_screenshot(image_path, args.channel)
            if temp_alert:
                alert["screenshot"] = temp_alert
                alert["screenshot_ephemeral"] = True
            atomic_json(alert_path, alert)
            remove_ephemeral(image_path)
            if not args.no_notify:
                notify("QTAKE 存储卡预警", alert["message"])
            print(json.dumps(compact_output(alert), ensure_ascii=False, sort_keys=True, separators=(",", ":")), flush=True)
            return 0

        remove_ephemeral(image_path)
        # Normal polling is 5 s.  Once a reading is at/below threshold, confirm
        # with the next frame quickly instead of waiting another full interval.
        sleep_for = args.interval
        if target["remaining_min"] <= args.threshold and low_streak < max(1, args.confirm):
            sleep_for = 1.0
        time.sleep(max(1.0, sleep_for))


if __name__ == "__main__":
    raise SystemExit(main())
