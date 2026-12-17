#!/usr/bin/env python3
"""End-to-end smoke test for a running Windows LanClip instance.

Usage:
  python tests/e2e_smoke.py --base-url http://127.0.0.1:18765 --pair-code-file .tmp/paircode.txt

The test reads the pairing code from a file written by the operator/UI helper, pairs a fake Android
client, and exercises text, image, long-poll, idempotency and error handling against the real server.
It DOES change the Windows clipboard. Run only on a test desktop or snapshot/restore the clipboard.
"""

from __future__ import annotations

import argparse
import base64
import hashlib
import io
import json
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent


def ps(script: str) -> str:
    """Run a short STA Windows PowerShell snippet and return UTF-8 stdout."""
    prefix = "$OutputEncoding=[Console]::OutputEncoding=[Text.Encoding]::UTF8; Add-Type -AssemblyName System.Windows.Forms; Add-Type -AssemblyName System.Drawing; "
    result = subprocess.run(
        ["powershell.exe", "-Sta", "-NoProfile", "-Command", prefix + script],
        capture_output=True,
        timeout=30,
    )
    if result.returncode != 0:
        raise RuntimeError(f"PowerShell failed: {result.stderr.decode('utf-8', 'replace')}")
    return result.stdout.decode("utf-8", "replace")


def clipboard_get_text() -> str:
    return ps("[Console]::Out.Write([System.Windows.Forms.Clipboard]::GetText())")


def clipboard_set_text(text: str) -> None:
    encoded = base64.b64encode(text.encode("utf-8")).decode("ascii")
    ps(f"$t=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('{encoded}')); [System.Windows.Forms.Clipboard]::SetText($t)")


def clipboard_image_size() -> str:
    return ps("if([System.Windows.Forms.Clipboard]::ContainsImage()){ $i=[System.Windows.Forms.Clipboard]::GetImage(); [Console]::Out.Write(\"$($i.Width)x$($i.Height)\"); $i.Dispose() } else { [Console]::Out.Write('none') }").strip()


def clipboard_set_image(path: Path) -> None:
    p = str(path).replace("'", "''")
    ps(f"$i=[System.Drawing.Image]::FromFile('{p}'); [System.Windows.Forms.Clipboard]::SetImage($i); $i.Dispose()")


class Api:
    def __init__(self, base: str):
        self.base = base.rstrip("/")
        self.token: str | None = None
        self.last_raw: bytes = b""
        self.last_headers: dict = {}

    def call(self, method: str, path: str, body: object | None = None, token: str | None | object = ..., headers: dict | None = None):
        url = self.base + path
        data = None
        hdrs = dict(headers or {})
        if body is not None:
            data = bytes(body) if isinstance(body, (bytes, bytearray)) else json.dumps(body, ensure_ascii=False).encode("utf-8")
            hdrs.setdefault("Content-Type", "application/json; charset=utf-8")
        use_token = self.token if token is ... else token
        if use_token:
            hdrs["Authorization"] = f"Bearer {use_token}"
        req = urllib.request.Request(url, data=data, headers=hdrs, method=method)
        try:
            with urllib.request.urlopen(req, timeout=35) as resp:
                raw = resp.read()
                ctype = resp.headers.get("Content-Type", "")
                self.last_raw = raw
                self.last_headers = dict(resp.headers)
                parsed = json.loads(raw) if "json" in ctype else raw
                return resp.status, parsed, dict(resp.headers)
        except urllib.error.HTTPError as e:
            raw = e.read()
            try:
                parsed = json.loads(raw)
            except Exception:
                parsed = raw
            return e.code, parsed, dict(e.headers)

    def pair(self, code: str, device_name: str = "LanClip Test Phone"):
        status, body, _ = self.call("POST", "/api/pair", {"code": code, "deviceName": device_name, "platform": "android"}, token=None)
        if status != 200:
            raise AssertionError(f"pair failed: {status} {body}")
        self.token = body["token"]
        return body

    def clips(self, after: int | None = None, wait: int = 0, limit: int | None = None):
        q = []
        if after is not None:
            q.append(f"after={after}")
        if wait:
            q.append(f"wait={wait}")
        if limit is not None:
            q.append(f"limit={limit}")
        status, body, _ = self.call("GET", "/api/clips" + (("?" + "&".join(q)) if q else ""))
        return status, body

    def post_text(self, text: str, client_id: str | None = None):
        payload = {"kind": "text", "text": text}
        if client_id:
            payload["clientId"] = client_id
        return self.call("POST", "/api/clips", payload)

    def post_image(self, png: bytes, mime: str = "image/png", client_id: str | None = None):
        payload = {"kind": "image", "mime": mime, "dataBase64": base64.b64encode(png).decode("ascii")}
        if client_id:
            payload["clientId"] = client_id
        return self.call("POST", "/api/clips", payload)


def make_png(w: int, h: int, color_a: tuple[int, int, int], color_b: tuple[int, int, int], marker: str) -> bytes:
    img = Image.new("RGB", (w, h), color_a)
    draw = ImageDraw.Draw(img)
    for y in range(h):
        t = y / max(1, h - 1)
        draw.line([(0, y), (w, y)], fill=tuple(int(color_a[i] + (color_b[i] - color_a[i]) * t) for i in range(3)))
    draw.rounded_rectangle((20, 20, w - 20, h - 20), radius=20, outline=(255, 255, 255), width=4)
    draw.text((36, h // 2 - 8), marker, fill=(255, 255, 255))
    out = io.BytesIO()
    img.save(out, format="PNG")
    return out.getvalue()


def wait_for_clip(api: Api, after: int, timeout: float = 4.0, predicate=None):
    deadline = time.time() + timeout
    last = []
    while time.time() < deadline:
        status, body = api.clips(after=after)
        assert status == 200, (status, body)
        last = body["clips"]
        for clip in last:
            if predicate is None or predicate(clip):
                return clip
        time.sleep(0.15)
    raise AssertionError(f"no matching clip arrived after {after}; last={last}")


def main() -> int:
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
        sys.stderr.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass
    parser = argparse.ArgumentParser()
    parser.add_argument("--base-url", default="http://127.0.0.1:18765")
    parser.add_argument("--pair-code-file", default=str(ROOT / ".tmp" / "paircode.txt"))
    args = parser.parse_args()

    code = Path(args.pair_code_file).read_text(encoding="utf-8").strip()
    api = Api(args.base_url)
    passed: list[str] = []

    def ok(name: str):
        passed.append(name)
        print(f"PASS {name}")

    # 1. Ping + auth
    status, body, _ = api.call("GET", "/api/ping", token=None)
    assert status == 200 and body["ok"] and body["protocol"] == 1 and body["app"] == "LanClip", (status, body)
    ok("ping")
    status, body, _ = api.call("GET", "/api/info", token=None)
    assert status == 401 and body.get("error") == "unauthorized", (status, body)
    ok("unauthorized rejected")
    status, body, _ = api.call("GET", "/api/info", token="0" * 64)
    assert status == 401 and body.get("error") == "unauthorized", (status, body)
    ok("bad bearer token rejected")

    # 2. Pair
    pair = api.pair(code)
    assert pair["protocol"] == 1 and len(pair["token"]) == 64 and pair["deviceId"].startswith("d_"), pair
    ok("pair succeeds, protocol 1, 64-char token")
    status, info, _ = api.call("GET", "/api/info")
    assert status == 200 and info["protocol"] == 1 and info["deviceId"] == pair["deviceId"], (status, info)
    ok("authenticated info")

    # 3. Baseline history
    status, base = api.clips(limit=50)
    assert status == 200 and "clips" in base and "cursor" in base and "latestSeq" in base, (status, base)
    baseline_cursor = base["cursor"]
    ok(f"initial history query ({len(base['clips'])} existing clips)")

    # 4. Phone text -> PC clipboard
    text = "你好 LanClip 👋\n第二行 second line"
    status, body, _ = api.post_text(text, client_id="smoke-text-1")
    assert status == 201 and body["ok"], (status, body)
    clip = body["clip"]
    assert clip["kind"] == "text" and clip["text"] == text and clip["source"] == "phone" and clip["sourceName"] == "LanClip Test Phone", clip
    assert clip["sha256"] == hashlib.sha256(text.encode("utf-8")).hexdigest(), clip
    utf16_units = len(text.encode("utf-16-le")) // 2
    assert clip["chars"] == utf16_units and clip["size"] == len(text.encode("utf-8")), clip
    assert clip["seq"] > baseline_cursor, (clip, baseline_cursor)
    ok("POST text creates a phone clip")
    pc_text = clipboard_get_text()
    assert pc_text.replace("\r\n", "\n") == text, repr(pc_text)
    ok("phone text is written to the Windows clipboard")
    latest = clip["seq"]

    # 5. No echo of programmatic clipboard write
    time.sleep(2.6)
    status, after = api.clips(after=latest)
    assert status == 200 and after["clips"] == [], after
    ok("no PC echo clip after writing phone text to clipboard")

    # 6. Idempotency
    status, replay, _ = api.post_text(text, client_id="smoke-text-1")
    assert status == 200 and replay["clip"]["id"] == clip["id"] and replay["clip"]["seq"] == clip["seq"], (status, replay)
    ok("same clientId replays the original clip (200)")

    # 7. PC text capture
    pc_origin = "电脑端复制：hello from the PC 123"
    clipboard_set_text(pc_origin)
    pc_clip = wait_for_clip(api, latest, predicate=lambda c: c["kind"] == "text" and c["text"] == pc_origin)
    assert pc_clip["source"] == "pc" and pc_clip["sourceName"] == "ZPW", pc_clip
    latest = pc_clip["seq"]
    assert pc_clip["sha256"] == hashlib.sha256(pc_origin.encode("utf-8")).hexdigest()
    ok("PC clipboard text is captured automatically")
    time.sleep(0.6)
    status, after = api.clips(after=latest)
    assert after["clips"] == [], after
    ok("PC text produces exactly one clip")

    # 8. Long poll wakes on new clip
    long_result: dict = {}

    def poll():
        long_result["value"] = api.clips(after=latest, wait=8)

    thread = threading.Thread(target=poll)
    thread.start()
    time.sleep(0.7)
    lp_text = "long poll wakeup text"
    start = time.time()
    status, lp_body, _ = api.post_text(lp_text, client_id="smoke-longpoll")
    assert status == 201, (status, lp_body)
    thread.join(timeout=9)
    elapsed = time.time() - start
    assert not thread.is_alive(), "long poll did not return"
    st, lp_resp = long_result["value"]
    assert st == 200 and elapsed < 4.0, (st, elapsed, lp_resp)
    assert any(c["id"] == lp_body["clip"]["id"] for c in lp_resp["clips"]), lp_resp
    latest = lp_body["clip"]["seq"]
    ok(f"long poll wakes immediately ({elapsed:.2f}s)")
    time.sleep(2.0)
    assert api.clips(after=latest)[1]["clips"] == []

    # 9. Phone image -> PC clipboard + media API
    png = make_png(320, 180, (20, 40, 90), (30, 120, 160), "LanClip phone image")
    status, img_body, _ = api.post_image(png, client_id="smoke-image-1")
    assert status == 201 and img_body["ok"], (status, img_body)
    img_clip = img_body["clip"]
    assert img_clip["kind"] == "image" and img_clip["mime"] == "image/png" and img_clip["width"] == 320 and img_clip["height"] == 180, img_clip
    assert img_clip["size"] == len(png) and img_clip["sha256"] == hashlib.sha256(png).hexdigest(), img_clip
    ok("POST image creates a phone image clip")
    size = clipboard_image_size()
    assert size == "320x180", size
    ok("phone image is written to the Windows clipboard")
    status, media, headers = api.call("GET", f"/api/media/{img_clip['id']}")
    assert status == 200 and media == png, (status, len(media) if isinstance(media, bytes) else media)
    etag = headers.get("ETag") or headers.get("Etag")
    assert etag == f'"{img_clip["sha256"]}"', (etag, headers)
    status, _, _ = api.call("GET", f"/api/media/{img_clip['id']}", token=None)
    assert status == 401, status
    status, notmod, _ = api.call("GET", f"/api/media/{img_clip['id']}", headers={"If-None-Match": etag})
    assert status == 304, (status, notmod)
    ok("media download, ETag/304 and auth enforced")
    latest = img_clip["seq"]
    time.sleep(2.6)
    assert api.clips(after=latest)[1]["clips"] == [], "image echo appeared"
    ok("no PC echo clip after writing phone image to clipboard")

    # 10. PC image capture
    pc_png = make_png(240, 160, (120, 40, 60), (220, 140, 60), "PC image")
    image_path = ROOT / ".tmp" / "pc-test-image.png"
    image_path.write_bytes(pc_png)
    clipboard_set_image(image_path)
    pc_img = wait_for_clip(api, latest, predicate=lambda c: c["kind"] == "image" and c["source"] == "pc")
    assert pc_img["width"] == 240 and pc_img["height"] == 160 and pc_img["mime"] == "image/png", pc_img
    status, pc_media, _ = api.call("GET", f"/api/media/{pc_img['id']}")
    assert status == 200 and hashlib.sha256(pc_media).hexdigest() == pc_img["sha256"], pc_img
    ok("PC clipboard image is captured and downloadable")
    latest = pc_img["seq"]
    time.sleep(0.6)
    assert api.clips(after=latest)[1]["clips"] == []

    # 10b. A real PC copy immediately after a programmatic phone write must not be swallowed.
    quick_phone_text = "phone text right before a quick PC copy"
    status, quick_phone, _ = api.post_text(quick_phone_text, client_id="smoke-quick-switch")
    assert status == 201, (status, quick_phone)
    assert clipboard_get_text().replace("\r\n", "\n") == quick_phone_text
    time.sleep(0.15)
    quick_pc_text = "quick PC copy inside the old 2s guard window"
    clipboard_set_text(quick_pc_text)
    quick_pc = wait_for_clip(api, quick_phone["clip"]["seq"], predicate=lambda c: c["kind"] == "text" and c["text"] == quick_pc_text and c["source"] == "pc")
    latest = quick_pc["seq"]
    time.sleep(2.6)
    assert api.clips(after=latest)[1]["clips"] == [], "echo appeared after quick PC copy"
    recent = api.clips(limit=100)[1]["clips"]
    quick_phone_sha = hashlib.sha256(quick_phone_text.encode("utf-8")).hexdigest()
    assert not any(c["source"] == "pc" and c["sha256"] == quick_phone_sha for c in recent), "phone text echoed back as a PC clip"
    ok("quick PC copy right after phone write is captured; no echo")

    # 10c. A max-size all-CJK text clip round-trips, and JSON responses stay compact UTF-8 (not \\uXXXX-escaped).
    big_text = "汉" * 100000
    status, big_clip, _ = api.post_text(big_text, client_id="smoke-big-cjk")
    assert status == 201 and len(big_clip["clip"]["text"]) == 100000, (status, str(big_clip)[:200])
    latest = big_clip["clip"]["seq"]
    status, latest_page, _ = api.call("GET", "/api/clips?limit=1")
    assert status == 200 and latest_page["clips"][0]["text"] == big_text
    assert len(api.last_raw) < 500_000, f"JSON response was {len(api.last_raw)} bytes; Unicode escaping may still be enabled"
    ok(f"max-size CJK clip round-trips, UTF-8 response is {len(api.last_raw):,} bytes")

    # 10d. Truncated/corrupt images must be rejected (GDI+ alone is too lenient).
    valid_png = make_png(300, 200, (40, 80, 120), (160, 80, 40), "image validation")
    valid_png_bytes = bytearray(valid_png)
    valid_png_bytes[50] ^= 0x55  # corrupt one byte inside a chunk => CRC mismatch
    bad_pngs = [
        valid_png[: len(valid_png) // 2],
        valid_png[:100],
        bytes(valid_png_bytes),
    ]
    for index, bad in enumerate(bad_pngs):
        status, body, _ = api.post_image(bad, mime="image/png")
        assert status == 400 and body.get("error") == "bad_request", (index, status, body)
    valid_jpg_path = ROOT / ".tmp" / "valid-jpeg.jpg"
    Image.new("RGB", (320, 240), (30, 100, 150)).save(valid_jpg_path, format="JPEG", quality=88)
    valid_jpg = valid_jpg_path.read_bytes()
    status, body, _ = api.post_image(valid_jpg[: len(valid_jpg) // 2], mime="image/jpeg")
    assert status == 400 and body.get("error") == "bad_request", (status, body)
    ok("truncated/corrupted PNG and JPEG are rejected with 400")
    assert api.clips(after=latest)[1]["clips"] == [], "rejected images must not create clips"

    # 11. Error handling
    status, body, _ = api.call("POST", "/api/clips", {"kind": "text", "text": ""})
    assert status == 400 and body.get("error") == "bad_request", (status, body)
    ok("empty text -> 400 bad_request")
    status, body, _ = api.call("POST", "/api/clips", {"kind": "text", "text": "x" * 100001})
    assert status == 413 and body.get("error") == "too_large", (status, body)
    ok("100001 chars -> 413 too_large")
    status, body, _ = api.call("POST", "/api/clips", {"kind": "image", "mime": "image/svg+xml", "dataBase64": "AAAA"})
    assert status == 400 and body.get("error") == "unsupported_media", (status, body)
    ok("unsupported image mime -> 400 unsupported_media")
    status, body, _ = api.call("POST", "/api/clips", {"kind": "image", "mime": "image/png", "dataBase64": "not-base64!!!"})
    assert status == 400 and body.get("error") == "bad_request", (status, body)
    ok("invalid base64 -> 400 bad_request")
    status, body, _ = api.call("POST", "/api/clips", {"kind": "image", "mime": "image/png", "dataBase64": base64.b64encode(b"this is not a png").decode()})
    assert status == 400 and body.get("error") == "bad_request", (status, body)
    ok("invalid image bytes -> 400 bad_request")
    status, body, _ = api.call("POST", "/api/clips", b"not json at all")
    assert status == 400 and body.get("error") == "bad_request", (status, body)
    ok("malformed JSON -> 400 bad_request")
    status, body, _ = api.call("GET", "/api/clips?limit=0")
    assert status == 400 and body.get("error") == "bad_request", (status, body)
    ok("invalid limit -> 400 bad_request")
    status, body, _ = api.call("GET", "/api/not-a-route")
    assert status == 404 and body.get("error") == "not_found", (status, body)
    ok("unknown path -> JSON 404")
    status, body, _ = api.call("DELETE", "/api/clips")
    assert status == 405 and body.get("error") == "method_not_allowed", (status, body)
    ok("wrong method -> JSON 405")
    assert api.clips(after=latest)[1]["clips"] == [], "errors must not add clips"
    ok("error requests leave history unchanged")

    print(f"\nALL {len(passed)} CHECKS PASSED")
    print(f"latestSeq={latest}")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except AssertionError as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        raise
