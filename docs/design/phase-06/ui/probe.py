# -*- coding: utf-8 -*-
"""Layout probe for the Phase 06 mockups (dev helper).

Opens capture.html?id=..&debug=1 in our own headless Edge (via cdp.py), reads the
injected metrics (key element rects, scroll overflow, elements sticking out of the
frame) and prints a compact report. Usage: python probe.py w1 a1 ...
"""
import json
import sys

from cdp import EdgePage, page_url


def probe(sid):
    page = EdgePage(page_url(f"capture.html?id={sid}&debug=1"), width=1360, height=900, budget=2600)
    try:
        raw = page.eval("(document.getElementById('__metrics')||{}).textContent || ''")
        if not raw:
            print(sid, "NO METRICS")
            return
        data = json.loads(raw)
        print("=" * 20, sid, "frame", data["frame"], "=" * 20)
        for it in data["items"]:
            flag = ""
            if it["sh"] > it["ch"] + 1 or it["sw"] > it["cw"] + 1:
                flag = f"  [scroll {it['sh']}/{it['ch']} x {it['sw']}/{it['cw']}]"
            print(f"{it['s']:<44} {it['r']}{flag}")
        if data.get("over"):
            print("-- sticking out of frame:")
            for o in data["over"]:
                print("  ", o)
    finally:
        page.close()


if __name__ == "__main__":
    for sid in (sys.argv[1:] or ["w1", "w2", "w3", "w4", "w5", "w6", "a1", "a2", "a3", "a4", "a5", "a6"]):
        try:
            probe(sid)
        except Exception as exc:  # noqa: BLE001
            print(sid, "ERROR", repr(exc))
