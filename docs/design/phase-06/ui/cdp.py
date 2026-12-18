# -*- coding: utf-8 -*-
"""Tiny Chrome DevTools Protocol helper (pure stdlib) for the Phase 06 mockups.

Why: Edge on Windows does not print `--dump-dom` to stdout, so we launch our own
headless Edge with a unique temp profile + `--remote-debugging-port=0`, read the
DevToolsActivePort file, and talk to it over a minimal WebSocket client.

Only ever talks to / terminates the Edge process started here.
"""
import base64
import json
import os
import shutil
import socket
import struct
import subprocess
import tempfile
import time
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent
EDGE = r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"


class WS:
    def __init__(self, url, timeout=20):
        # ws://127.0.0.1:PORT/devtools/page/ID
        rest = url.split("://", 1)[1]
        hostport, path = rest.split("/", 1)
        host, port = hostport.split(":")
        self.sock = socket.create_connection((host, int(port)), timeout=timeout)
        self.sock.settimeout(timeout)
        key = base64.b64encode(os.urandom(16)).decode()
        req = (
            f"GET /{path} HTTP/1.1\r\nHost: {hostport}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
            f"Sec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n\r\n"
        )
        self.sock.sendall(req.encode())
        buf = b""
        while b"\r\n\r\n" not in buf:
            buf += self.sock.recv(4096)
        head, self.buf = buf.split(b"\r\n\r\n", 1)
        if b" 101 " not in head.split(b"\r\n")[0]:
            raise RuntimeError("WS handshake failed: " + head.decode("latin1", "replace"))
        self.next_id = 0

    def _recv_exact(self, n):
        while len(self.buf) < n:
            chunk = self.sock.recv(max(4096, n - len(self.buf)))
            if not chunk:
                raise ConnectionError("socket closed")
            self.buf += chunk
        data, self.buf = self.buf[:n], self.buf[n:]
        return data

    def send(self, text):
        data = text.encode("utf-8")
        header = bytearray([0x81])
        n = len(data)
        if n < 126:
            header.append(0x80 | n)
        elif n < 65536:
            header.append(0x80 | 126)
            header += struct.pack(">H", n)
        else:
            header.append(0x80 | 127)
            header += struct.pack(">Q", n)
        mask = os.urandom(4)
        header += mask
        masked = bytes(b ^ mask[i % 4] for i, b in enumerate(data))
        self.sock.sendall(bytes(header) + masked)

    def recv(self):
        while True:
            b0, b1 = self._recv_exact(2)
            opcode = b0 & 0x0F
            n = b1 & 0x7F
            if n == 126:
                n = struct.unpack(">H", self._recv_exact(2))[0]
            elif n == 127:
                n = struct.unpack(">Q", self._recv_exact(8))[0]
            masked = b1 & 0x80
            mask = self._recv_exact(4) if masked else None
            payload = self._recv_exact(n)
            if masked:
                payload = bytes(b ^ mask[i % 4] for i, b in enumerate(payload))
            if opcode == 0x9:  # ping -> pong
                self.sock.sendall(bytes([0x8A, 0x80 | len(payload)]) + os.urandom(4) + payload)
                continue
            if opcode == 0x8:
                raise ConnectionError("ws closed")
            if opcode == 0x1:
                return payload.decode("utf-8", "replace")

    def call(self, method, params=None, timeout=30):
        self.next_id += 1
        mid = self.next_id
        self.send(json.dumps({"id": mid, "method": method, "params": params or {}}))
        deadline = time.time() + timeout
        while time.time() < deadline:
            msg = json.loads(self.recv())
            if msg.get("id") == mid:
                if "error" in msg:
                    raise RuntimeError(f"CDP error {method}: {msg['error']}")
                return msg.get("result", {})
        raise TimeoutError(method)

    def close(self):
        try:
            self.sock.close()
        except Exception:
            pass


class EdgePage:
    def __init__(self, url, width=1360, height=860, budget=2500):
        self.profile = tempfile.mkdtemp(prefix="lanclip-ui-cdp-")
        self.proc = subprocess.Popen([
            EDGE, "--headless=new", "--no-sandbox", "--disable-gpu", "--hide-scrollbars",
            "--no-first-run", "--disable-extensions", "--disable-background-networking", "--disable-sync",
            "--allow-file-access-from-files", "--force-device-scale-factor=1",
            f"--window-size={width},{height}", f"--user-data-dir={self.profile}",
            "--remote-debugging-port=0", "about:blank",
        ], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        port_file = Path(self.profile) / "DevToolsActivePort"
        port = None
        for _ in range(120):
            if port_file.exists():
                txt = port_file.read_text(encoding="utf-8", errors="replace").splitlines()
                if txt and txt[0].strip().isdigit():
                    port = int(txt[0].strip())
                    break
            time.sleep(0.15)
        if not port:
            self.close()
            raise RuntimeError("Edge did not open a DevTools port")
        self.port = port
        targets = None
        for _ in range(40):
            try:
                with urllib.request.urlopen(f"http://127.0.0.1:{port}/json", timeout=3) as r:
                    targets = json.loads(r.read().decode("utf-8"))
                if targets:
                    break
            except Exception:
                time.sleep(0.2)
        page = next((t for t in targets if t.get("type") == "page"), None)
        if not page:
            self.close()
            raise RuntimeError("no page target")
        self.ws = WS(page["webSocketDebuggerUrl"])
        self.ws.call("Page.enable")
        self.ws.call("Runtime.enable")
        self.ws.call("Emulation.setDeviceMetricsOverride", {
            "width": width, "height": height, "deviceScaleFactor": 1, "mobile": False,
        })
        self.ws.call("Page.navigate", {"url": url})
        # wait for load + app render
        time.sleep(max(0.6, budget / 1000.0))
        for _ in range(40):
            ready = self.eval("document.readyState === 'complete' && !!document.querySelector('.win-frame,.and-frame,.board')")
            if ready:
                break
            time.sleep(0.15)
        time.sleep(0.35)

    def eval(self, expr, timeout=30):
        res = self.ws.call("Runtime.evaluate", {
            "expression": expr, "returnByValue": True, "awaitPromise": True,
        }, timeout=timeout)
        if "exceptionDetails" in res:
            raise RuntimeError("JS error: " + json.dumps(res["exceptionDetails"])[:500])
        return res.get("result", {}).get("value")

    def screenshot(self, out_path):
        res = self.ws.call("Page.captureScreenshot", {"format": "png", "captureBeyondViewport": False}, timeout=60)
        data = base64.b64decode(res["data"])
        Path(out_path).write_bytes(data)

    def close(self):
        try:
            self.ws.close()
        except Exception:
            pass
        try:
            self.proc.terminate()
            try:
                self.proc.wait(timeout=8)
            except subprocess.TimeoutExpired:
                self.proc.kill()
                self.proc.wait(timeout=5)
        except Exception:
            pass
        for _ in range(8):
            try:
                shutil.rmtree(self.profile)
                break
            except OSError:
                time.sleep(0.35)


def page_url(rel):
    return "file:///" + (ROOT / rel).resolve().as_posix().lstrip("/")
