#!/usr/bin/env python3
"""Page test: docs/index.html with and without JavaScript. Needs playwright + chrome."""
import json
import re
import sys
from pathlib import Path
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
import config  # noqa: E402

URL = "file://" + str(ROOT / "docs" / "index.html")
DATA = json.loads((ROOT / "docs" / "playbooks.json").read_text(encoding="utf-8"))
BASE = config.BASE_URL
CATS = {c["key"]: c for c in config.CATALOGS}
passed = failed = 0


def check(name, cond, detail=""):
    global passed, failed
    if cond:
        passed += 1
        print("PASS ", name)
    else:
        failed += 1
        print("FAIL ", name, detail)


def run_cmd(cat, pid):
    return f"curl -fsSL {BASE}/install.sh | bash -s -- --catalog {CATS[cat]['url']} --run {pid}"


with sync_playwright() as p:
    b = p.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])

    # ---- with JavaScript
    c = b.new_context(permissions=["clipboard-read", "clipboard-write"], locale="en-US", viewport={"width": 1440, "height": 900})
    pg = c.new_page()
    errs = []
    pg.on("pageerror", lambda e: errs.append(str(e)))
    pg.goto(URL)
    check("language follows the browser (en-US -> en)", pg.evaluate("document.documentElement.lang") == "en")
    check("English title by default", "pick a playbook" in pg.title())
    check("English description in EN mode", "24 GB" in pg.inner_text(".pick-desc") and "qwen3.8:27b" in pg.inner_text(".pick-desc") and "24 Go" not in pg.inner_text(".pick-desc"))
    check("hint in English mentions confirmation before sudo", "confirmation before any" in pg.inner_text(".hint"))
    check("qwen.sh shortcut in English for Qwen 27B", f"{BASE}/qwen.sh" in pg.inner_text(".hint") and "24 GB" in pg.inner_text(".hint"))
    pg.click("[data-set=fr]")
    check("FR button switches to fr", pg.evaluate("document.documentElement.lang") == "fr")

    n_two = len(DATA["catalogs"]["two"]["playbooks"])
    check("default catalogue draws one point per playbook", pg.locator("#sky .star").count() == n_two, pg.locator("#sky .star").count())
    check("every point has an accessible name", all(pg.locator("#sky .star").nth(i).get_attribute("aria-label") for i in range(n_two)))
    check("Qwen 3.8 27B is preselected", pg.inner_text(".pick-name") == "Qwen 3.8 27B")
    sel = pg.locator('#sky .star[aria-pressed="true"]')
    check("exactly one point is pressed (qwen)", sel.count() == 1 and sel.get_attribute("data-id") == "qwen-3-8-27b")
    check("description comes from the catalogue", "qwen3.8:27b" in pg.inner_text(".pick-desc") and "24 Go" in pg.inner_text(".pick-desc"))
    check("command shows catalogue + id", run_cmd("two", "qwen-3-8-27b") in pg.inner_text("#cmd"))
    pg.click("#copy")
    pg.wait_for_timeout(200)
    clip = pg.evaluate("navigator.clipboard.readText()")
    check("copy puts the install command in the clipboard", clip == run_cmd("two", "qwen-3-8-27b"), clip)
    check("copy confirmation tells to paste in the terminal", "terminal" in pg.inner_text("#copy"))
    check("hint mentions confirmation before sudo", "confirmation avant tout" in pg.inner_text(".hint"))
    check("qwen.sh shortcut is shown for Qwen 27B", f"{BASE}/qwen.sh" in pg.inner_text(".hint") and "24 Go" in pg.inner_text(".hint"))

    # click another point
    pg.click('#sky .star[data-id="redis"]')
    check("clicking a point selects that playbook", pg.inner_text(".pick-name") == "Redis Standalone")
    check("URL deep link updated", "run=redis" in pg.url and "catalog=two" in pg.url, pg.url)
    check("no qwen.sh shortcut for other playbooks", f"{BASE}/qwen.sh" not in pg.inner_text(".hint"))
    pg.click('[data-cmd="dry"]'); pg.click("#copy"); pg.wait_for_timeout(200)
    check("dry-run tab copies --dry-run variant", "--dry-run --catalog" in pg.evaluate("navigator.clipboard.readText()"))
    pg.click('[data-cmd="have"]'); pg.click("#copy"); pg.wait_for_timeout(200)
    check("already-installed tab copies ansible-temple --run", pg.evaluate("navigator.clipboard.readText()") == f"ansible-temple {CATS['two']['url']} --run redis")
    pg.click('[data-cmd="read"]'); pg.click("#copy"); pg.wait_for_timeout(200)
    check("read-first tab copies download, less, run", pg.evaluate("navigator.clipboard.readText()").startswith(f"curl -fsSLO {BASE}/install.sh\nless install.sh\nbash install.sh --catalog"))

    # keyboard: focus a star and press Enter
    pg.click('[data-cmd="run"]')
    pg.focus('#sky .star[data-id="mariadb"]')
    pg.keyboard.press("Enter")
    check("keyboard: Enter on a focused point selects it", pg.inner_text(".pick-name") == "MariaDB Server")
    pg.focus('[data-cmd="run"]'); pg.keyboard.press("ArrowRight")
    check("keyboard: arrow keys move between tabs", pg.get_attribute('[data-cmd="dry"]', "aria-selected") == "true")

    # second catalogue
    pg.click('#catsel button[data-key="main"]')
    n_main = len(DATA["catalogs"]["main"]["playbooks"])
    check("selector switches the constellation", pg.locator("#sky .star").count() == n_main)
    check("selector picks the first playbook of that catalogue", pg.inner_text(".pick-name") == DATA["catalogs"]["main"]["playbooks"][0]["name"])
    first_main = DATA["catalogs"]["main"]["playbooks"][0]["id"]
    pg.click('[data-cmd="run"]')
    check("command uses the selected catalogue URL", CATS["main"]["url"] in pg.inner_text("#cmd"))
    check("only the selected catalogue's list is visible", pg.locator('[data-catalog="two"]').is_hidden() and pg.locator('[data-catalog="main"]').is_visible())

    # list link
    pg.click('#catsel button[data-key="two"]')
    pg.click('[data-catalog="two"] .card[data-id="coturn"] a.name')
    check("clicking a list card selects it", "Coturn" in pg.inner_text(".pick-name"))
    check("list card is marked current", pg.locator('[data-catalog="two"] .card[data-id="coturn"]').get_attribute("aria-current") == "true")
    check("no JavaScript errors", errs == [], errs)
    c.close()

    # ---- deep links
    for query, name in (("?run=qwen-3-8-27b", "Qwen 3.8 27B"), ("?run=qwen-3-5-9b", "Qwen 3.5 9B"),
                        ("?run=redis&catalog=two", "Redis Standalone"),
                        ("?run=t4c-server-linux", "T4C Server Linux 1.72"), ("?run=nope", "Qwen 3.8 27B"),
                        ("?run=redis&catalog=" + CATS["main"]["url"], "Redis Standalone")):
        c = b.new_context(locale="fr-FR"); pg = c.new_page(); pg.goto(URL + query)
        check(f"deep link {query} -> {name}", pg.inner_text(".pick-name") == name, pg.inner_text(".pick-name"))
        c.close()
    c = b.new_context(locale="fr-FR"); pg = c.new_page(); pg.goto(URL + "?run=redis&catalog=main")
    check("deep link with catalogue=main resolves in that catalogue", CATS["main"]["url"] in pg.inner_text("#cmd"))
    c.close()

    # ---- without JavaScript: plain list + static selection
    c = b.new_context(java_script_enabled=False, locale="fr-FR", viewport={"width": 1280, "height": 800})
    pg = c.new_page(); pg.goto(URL)
    check("no-JS: both catalogues are listed", pg.locator(".plist").count() == 2)
    check("no-JS: every playbook is in the list", pg.locator(".plist .card").count() == sum(len(v["playbooks"]) for v in DATA["catalogs"].values()))
    check("no-JS: each card shows its command", pg.locator(".plist .card .cmd").first.is_visible())
    check("no-JS: Qwen is shown with its command", run_cmd("two", "qwen-3-8-27b") in pg.inner_text("#cmd"))
    check("no-JS: JS-only controls are hidden", pg.locator("#sky").is_hidden() and pg.locator("#copy").is_hidden())
    c.close()
    b.close()

# ---- static checks on the built files
html = (ROOT / "docs" / "index.html").read_text(encoding="utf-8")
check("the page carries the configured base URL", BASE in html)
other = set(re.findall(r"https://[a-z0-9-]+\.github\.io/ansible-temple[a-z-]*", html)) - {BASE}
check("no other github.io base URL is hardcoded", not other, other)
check("no unreplaced placeholder in the built page", not re.search(r"@[A-Z_]+@", html))
check("og:image uses the base URL", f'content="{BASE}/og.png"' in html)
check("static html lang defaults to English", 'lang="en"' in html[:200])
check("static title and og tags are English", "pick a playbook, paste one line" in html and "Choisis un playbook" not in html.split("<body")[0])
check("playbooks.json is valid and non-empty", all(v["playbooks"] for v in DATA["catalogs"].values()))
leak = [o for v in DATA["catalogs"].values() for pb in v["playbooks"] for o in pb["options"] if "default" in o and re.search(r"pass|secret|token|key|mega", o["key"], re.I)]
check("no secret-looking option default is published", not leak, leak)

print(f"\npassed: {passed}  failed: {failed}")
sys.exit(1 if failed else 0)
