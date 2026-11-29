#!/usr/bin/env python3
"""Screenshots and og.png from docs/ (needs playwright + chrome)."""
import sys
from pathlib import Path
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[1]
URL = "file://" + str(ROOT / "docs" / "index.html")
SHOTS = ROOT / "shots"
SHOTS.mkdir(exist_ok=True)

SETS = [
    # name, viewport, query, hover-id  (qwen = 27B shortcut; other = 9B still selectable)
    ("desktop-en-qwen", (1440, 900), "?run=qwen-3-8-27b&lang=en", False),
    ("mobile-en-qwen", (390, 844), "?run=qwen-3-8-27b&lang=en", False),
    ("desktop-fr-qwen", (1440, 900), "?run=qwen-3-8-27b&lang=fr", False),
    ("desktop-fr-other", (1440, 900), "?run=qwen-3-5-9b&catalog=two&lang=fr", False),
    ("desktop-fr-main-catalog", (1440, 900), "?run=t4c-server-linux&catalog=main&lang=fr", False),
    ("mobile-fr-qwen", (390, 844), "?run=qwen-3-8-27b&lang=fr", False),
    ("mobile-fr-other", (390, 844), "?run=qwen-3-5-9b&catalog=two&lang=fr", False),
]

with sync_playwright() as p:
    b = p.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])
    for name, vp, q, _ in SETS:
        loc = "en-US" if "&lang=en" in q or q.endswith("lang=en") else "fr-FR"
        c = b.new_context(viewport={"width": vp[0], "height": vp[1]}, device_scale_factor=1, locale=loc)
        pg = c.new_page()
        pg.goto(URL + q)
        pg.wait_for_timeout(500)
        pg.screenshot(path=str(SHOTS / f"{name}-hero.png"))
        if name.startswith("desktop-en-qwen") or name.startswith("mobile-en-qwen") or name.startswith("desktop-fr-qwen") or name.startswith("mobile-fr-qwen"):
            pg.screenshot(path=str(SHOTS / f"{name}-full.png"), full_page=True)
        c.close()
    # og.png: 1200x630, EN, Qwen preselected
    c = b.new_context(viewport={"width": 1200, "height": 630}, device_scale_factor=1, locale="en-US")
    pg = c.new_page()
    pg.goto(URL + "?run=qwen-3-8-27b&lang=en")
    pg.wait_for_timeout(500)
    pg.screenshot(path=str(ROOT / "docs" / "og.png"))
    b.close()
print("shots written to", SHOTS)
