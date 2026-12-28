from __future__ import annotations

import os
import sys

_OPERATOR_DIR = os.path.dirname(os.path.abspath(__file__))
if _OPERATOR_DIR not in sys.path:
    sys.path.insert(0, _OPERATOR_DIR)

from operator_common import CdpError, PhaseLog, _cap_str


HEAL_IMAGE_TIE_EPSILON = 0.001
HEAL_IMAGE_THRESHOLD = 0.9



def _read_png(path):
    import struct as _struct
    import zlib as _zlib
    with open(path, "rb") as handle:
        data = handle.read()
    if not data.startswith(b"\x89PNG\r\n\x1a\n"):
        raise CdpError("heal_image", f"not a PNG: {path}")
    pos = 8
    width = height = bit_depth = color_type = None
    idat = b""
    palette = None
    while pos < len(data):
        length = _struct.unpack(">I", data[pos:pos + 4])[0]
        kind = data[pos + 4:pos + 8]
        chunk = data[pos + 8:pos + 8 + length]
        if kind == b"IHDR":
            width, height, bit_depth, color_type = _struct.unpack(
                ">IIBB", chunk[:10])
        elif kind == b"PLTE":
            palette = chunk
        elif kind == b"IDAT":
            idat += chunk
        elif kind == b"IEND":
            break
        pos += 12 + length
    if bit_depth != 8 or color_type not in (0, 2, 3, 4, 6):
        raise CdpError("heal_image",
                       f"unsupported PNG depth={bit_depth} type={color_type}")
    channels = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}[color_type]
    raw = _zlib.decompress(idat)
    stride = width * channels
    pixels = bytearray(width * height)
    prev = bytearray(stride)
    offset = 0
    for y in range(height):
        filt = raw[offset]
        line = bytearray(raw[offset + 1:offset + 1 + stride])
        offset += 1 + stride
        if filt == 1:
            for i in range(channels, stride):
                line[i] = (line[i] + line[i - channels]) & 0xFF
        elif filt == 2:
            for i in range(stride):
                line[i] = (line[i] + prev[i]) & 0xFF
        elif filt == 3:
            for i in range(stride):
                left = line[i - channels] if i >= channels else 0
                line[i] = (line[i] + ((left + prev[i]) >> 1)) & 0xFF
        elif filt == 4:
            for i in range(stride):
                a = line[i - channels] if i >= channels else 0
                b = prev[i]
                c = prev[i - channels] if i >= channels else 0
                pa, pb, pc = abs(b - c), abs(a - c), abs(a + b - 2 * c)
                pred = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                line[i] = (line[i] + pred) & 0xFF
        prev = line
        for x in range(width):
            base = x * channels
            if color_type == 0:
                pixels[y * width + x] = line[base]
            elif color_type == 3:
                idx = line[base] * 3
                if palette and idx + 2 < len(palette):
                    pixels[y * width + x] = (
                        palette[idx] * 299 + palette[idx + 1] * 587
                        + palette[idx + 2] * 114) // 1000
            else:
                pixels[y * width + x] = (
                    line[base] * 299 + line[base + 1] * 587
                    + line[base + 2] * 114) // 1000
    return width, height, pixels


def rank_template_matches(screen, screen_width, screen_height,
                          template, template_width, template_height,
                          top_n=5, step=2, sample_step=2):
    if template_width > screen_width or template_height > screen_height:
        return []
    scored = []
    for y in range(0, screen_height - template_height + 1, step):
        for x in range(0, screen_width - template_width + 1, step):
            diff = 0
            count = 0
            for ty in range(0, template_height, sample_step):
                srow = (y + ty) * screen_width + x
                trow = ty * template_width
                for tx in range(0, template_width, sample_step):
                    diff += abs(screen[srow + tx] - template[trow + tx])
                    count += 1
            score = 1.0 - (diff / max(count, 1)) / 255.0
            scored.append((score, x, y))
            if len(scored) >= 50000:
                scored.sort(reverse=True)
                scored = scored[:5000]
    scored.sort(reverse=True)
    candidates = []
    for score, x, y in scored:
        overlaps = any(
            abs(x - kept["rect"][0]) < template_width
            and abs(y - kept["rect"][1]) < template_height
            for kept in candidates)
        if overlaps:
            continue
        candidates.append({
            "rank": len(candidates) + 1,
            "score": round(score, 4),
            "rect": [x, y, template_width, template_height],
            "center": [x + template_width // 2,
                       y + template_height // 2],
        })
        if len(candidates) >= top_n:
            break
    return candidates


def heal_image(template_path, top_n=5, screen_path=None):
    phases = PhaseLog()
    if not isinstance(top_n, int) or isinstance(top_n, bool) \
            or not 1 <= top_n <= 20:
        phases.record("Planning", False,
                      f"top_n out of range 1-20: {top_n!r}")
        phases.skip_remaining("Planning", "planning check failed")
        return {"ok": False, "error": "top_n out of range 1-20",
                "candidates": [], "ambiguous": False,
                "phases": phases.as_list()}
    try:
        tw, th, template = _read_png(template_path)
    except (OSError, CdpError) as exc:
        phases.record("Planning", False, f"template unreadable: {exc}")
        phases.skip_remaining("Planning", "planning check failed")
        return {"ok": False, "error": _cap_str(exc, 500),
                "candidates": [], "ambiguous": False,
                "phases": phases.as_list()}
    phases.record("Planning", True,
                  f"template {tw}x{th}, top {top_n} candidates",
                  topN=top_n, threshold=HEAL_IMAGE_THRESHOLD,
                  tieEpsilon=HEAL_IMAGE_TIE_EPSILON)
    if screen_path is None:
        import subprocess
        import tempfile
        shot = os.path.join(tempfile.gettempdir(), "heal-screen.png")
        ps = (
            "Add-Type -AssemblyName System.Windows.Forms,System.Drawing; "
            "$b=[System.Windows.Forms.Screen]::PrimaryScreen.Bounds; "
            "$bmp=New-Object System.Drawing.Bitmap $b.Width,$b.Height; "
            "$g=[System.Drawing.Graphics]::FromImage($bmp); "
            "$g.CopyFromScreen($b.Location,[System.Drawing.Point]::Empty,$b.Size); "
            f"$bmp.Save('{shot}',[System.Drawing.Imaging.ImageFormat]::Png); "
            "$b.Width.ToString()+'x'+$b.Height.ToString()")
        result = subprocess.run(
            ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass",
             "-Command", ps], capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=60)
        if result.returncode != 0 or not os.path.exists(shot):
            phases.record("Collection", False,
                          _cap_str(result.stderr, 500) or "no screenshot")
            phases.skip_remaining("Collection", "collection failed")
            return {"ok": False, "error": _cap_str(result.stderr, 500),
                    "candidates": [], "ambiguous": False,
                    "phases": phases.as_list()}
        screen_path = shot
    try:
        sw, sh, screen = _read_png(screen_path)
    except (OSError, CdpError) as exc:
        phases.record("Collection", False, f"screen unreadable: {exc}")
        phases.skip_remaining("Collection", "collection failed")
        return {"ok": False, "error": _cap_str(exc, 500),
                "candidates": [], "ambiguous": False,
                "phases": phases.as_list()}
    phases.record("Collection", True, f"screen {sw}x{sh} collected",
                  screen=[sw, sh])
    candidates = rank_template_matches(screen, sw, sh, template, tw, th,
                                       top_n=top_n)
    phases.record("Processing", True,
                  f"{len(candidates)} non-overlapping candidate(s) scored",
                  candidates=len(candidates))
    if not candidates:
        phases.record("Analysis", False,
                      "template larger than screen or no position scored")
        phases.record("Dissemination", True, "empty ranking reported")
        return {"ok": False, "score": 0.0, "rect": None, "center": None,
                "screen": [sw, sh], "candidates": [],
                "ambiguous": False, "confident": False,
                "actionable": False,
                "actionRefusal": "no candidate scored",
                "tieMargin": None, "phases": phases.as_list()}
    best = candidates[0]
    tie_margin = None
    ambiguous = False
    if len(candidates) > 1:
        tie_margin = round(best["score"] - candidates[1]["score"], 4)
        ambiguous = tie_margin <= HEAL_IMAGE_TIE_EPSILON
    ok = best["score"] >= HEAL_IMAGE_THRESHOLD
    phases.record(
        "Analysis", True,
        f"best score {best['score']}"
        + (f"; tie/ambiguity with rank 2 (margin {tie_margin})"
           if ambiguous else
           f"; margin over rank 2: {tie_margin}"),
        ambiguous=ambiguous, tieMargin=tie_margin)
    phases.record("Dissemination", True,
                  f"top {len(candidates)} candidate(s) reported")
    confident = ok and not ambiguous
    return {"ok": ok, "confident": confident, "actionable": confident,
            "actionRefusal": None if confident else (
                "ambiguous tie between top candidates" if ambiguous
                else "best score below threshold"),
            "score": best["score"], "rect": best["rect"],
            "center": best["center"], "screen": [sw, sh],
            "candidates": candidates, "ambiguous": ambiguous,
            "tieMargin": tie_margin, "topN": top_n,
            "phases": phases.as_list()}


def heal_image_act(template_path, click, top_n=5, screen_path=None):
    result = heal_image(template_path, top_n=top_n, screen_path=screen_path)
    if not result.get("confident") or not result.get("center"):
        return {"ok": False, "acted": False, "refused": True,
                "ambiguous": bool(result.get("ambiguous")),
                "confident": False,
                "tieMargin": result.get("tieMargin"),
                "candidates": result.get("candidates") or [],
                "error": result.get("actionRefusal")
                or result.get("error")
                or "heal_image result is not confident enough to act"}
    center = result["center"]
    click(center)
    return {"ok": True, "acted": True, "refused": False,
            "ambiguous": False, "confident": True,
            "tieMargin": result.get("tieMargin"),
            "score": result.get("score"), "rect": result.get("rect"),
            "center": center,
            "candidates": result.get("candidates") or []}
