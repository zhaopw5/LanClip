# -*- coding: utf-8 -*-
"""Inline assets into the three review pages (ui-prototype.html, capture.html, overview.html).

Design-only build helper for Phase 06. Writes only inside docs/design/phase-06/ui/.
Usage:  python build.py
"""
from pathlib import Path

ROOT = Path(__file__).resolve().parent
SRC = ROOT / "src"
ASSETS = ROOT / "assets"


def read(p: Path) -> str:
    return p.read_text(encoding="utf-8")


def main() -> None:
    frames_css = read(ASSETS / "frames.css")
    shell_css = read(ASSETS / "shell.css")
    frames_js = read(ASSETS / "frames.js")
    viewer_js = read(ASSETS / "viewer.js")

    viewer = read(SRC / "viewer.html")
    viewer = viewer.replace("/*__FRAMES_CSS__*/", frames_css)
    viewer = viewer.replace("/*__SHELL_CSS__*/", shell_css)
    viewer = viewer.replace("/*__FRAMES_JS__*/", frames_js)
    viewer = viewer.replace("/*__VIEWER_JS__*/", viewer_js)
    (ROOT / "ui-prototype.html").write_text(viewer, encoding="utf-8", newline="\n")

    capture = read(SRC / "capture.html")
    capture = capture.replace("/*__FRAMES_CSS__*/", frames_css)
    capture = capture.replace("/*__FRAMES_JS__*/", frames_js)
    (ROOT / "capture.html").write_text(capture, encoding="utf-8", newline="\n")

    overview = read(SRC / "overview.html")
    overview = overview.replace("/*__FRAMES_CSS__*/", frames_css)
    overview = overview.replace("/*__SHELL_CSS__*/", shell_css)
    (ROOT / "overview.html").write_text(overview, encoding="utf-8", newline="\n")

    print("built: ui-prototype.html, capture.html, overview.html")


if __name__ == "__main__":
    main()
