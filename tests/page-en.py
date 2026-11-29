#!/usr/bin/env python3
"""Fail if a French string is visible in English mode.

Renders docs/index.html in headless Chrome:
  1. ?run=qwen-3-8-27b&lang=en  (the shared Notch link)
  2. navigator.language / locale en-US, no lang parameter, empty storage
Also checks the no-JS list with the static html lang (English default).
"""
import json
import re
import sys
from pathlib import Path
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[1]
URL = "file://" + str(ROOT / "docs" / "index.html")
I18N = json.loads((ROOT / "src" / "catalog-i18n.json").read_text(encoding="utf-8"))
DATA = json.loads((ROOT / "docs" / "playbooks.json").read_text(encoding="utf-8"))

# Accented letters that belong to French (not in English catalogue English we write).
ACCENTS = re.compile(r"[àâäéèêëïîôùûüçœÀÂÄÉÈÊËÎÏÔÙÛÜÇŒ]")

# Whole words / phrases that must not appear in visible English UI.
# Keep this to distinctive French; "catalogue", "confirmation", "terminal" are English too.
FRENCH_WORDS = re.compile(
    r"(?i)(?<![A-Za-z])("
    r"choisis|colle-la|colle une|uniquement|g[ée]n[ée]r[ée]e|copier la|"
    r"d[eé]j[àa] install[ée]|lire d['’]abord|mot de passe|mod[èe]le|"
    r"forcer \(|port de d[ée]part|secrets partag[ée]s|ip d['’][eé]coute|"
    r"haute disponibilit[ée]|ma[iî]tres|esclaves|files d['’]attente|"
    r"ultra-l[ée]ger|v[ée]rifier la liaison|t[ée]l[ée]charge|"
    r"d[ée]coch[ée]|coch[ée] :|le retrait|enl[èe]ve|"
    r"r[ée]pertoire d['’]installation|nom d['’]utilisateur|"
    r"environnement de d[ée]veloppement|relais turn|"
    r"liste g[ée]n[ée]r[ée]e|rien n['’]est cach[ée]|avant tout sudo|"
    r"dans ton terminal|tes? confirmation|parmi ceux|"
    r"linux uniquement|salle de pierre|incruste|"
    r"constellation des playbooks|copie la commande|"
    r"24 go|18 go|20 go de disque|disque libre"
    r")(?![A-Za-z])"
)

# Defaults that come from the catalogue (option values), not UI chrome.
# "Ma Radio 42" may appear as stream_name=Ma Radio 42; allow that exact value.
ALLOWED = {
    "ma radio 42",
}


def visible(pg):
    return pg.evaluate(
        """() => {
          const hidden = (el) => {
            const st = getComputedStyle(el);
            return st.display === "none" || st.visibility === "hidden" || st.opacity === "0";
          };
          const aria = [];
          for (const el of document.querySelectorAll("[aria-label]")) {
            if (!hidden(el)) aria.push(el.getAttribute("aria-label") || "");
          }
          const alts = [];
          for (const el of document.querySelectorAll("[alt]")) {
            if (!hidden(el)) alts.push(el.getAttribute("alt") || "");
          }
          return {
            lang: document.documentElement.lang,
            title: document.title,
            desc: (document.querySelector('meta[name="description"]') || {}).content || "",
            body: document.body.innerText,
            aria,
            alts
          };
        }"""
    )


def offences(blob):
    found = []
    if ACCENTS.search(blob):
        for m in ACCENTS.finditer(blob):
            i = m.start()
            ctx = blob[max(0, i - 24) : i + 24].replace("\n", " ")
            found.append(f"accent {m.group()!r} in {ctx!r}")
            if len(found) >= 8:
                break
    for m in FRENCH_WORDS.finditer(blob):
        word = m.group(1)
        if word.lower() in ALLOWED:
            continue
        ctx = blob[max(0, m.start() - 24) : m.end() + 24].replace("\n", " ")
        found.append(f"french {word!r} in {ctx!r}")
        if len(found) >= 12:
            break
    return found


def scan(label, info):
    ok = True
    if info["lang"] != "en":
        print(f"FAIL  {label}: html lang is {info['lang']!r}, expected en")
        ok = False
    if "pick a playbook" not in info["title"].lower():
        print(f"FAIL  {label}: title is not English: {info['title']!r}")
        ok = False
    if "linux only" not in info["desc"].lower() or "uniquement" in info["desc"].lower():
        print(f"FAIL  {label}: meta description is not English: {info['desc']!r}")
        ok = False
    chunks = [info["title"], info["desc"], info["body"], *info["aria"], *info["alts"]]
    bad = []
    for ch in chunks:
        bad.extend(offences(ch))
    if bad:
        print(f"FAIL  {label}: French still visible:")
        for b in bad[:12]:
            print("       ", b)
        ok = False
    else:
        print(f"PASS  {label}: no French in visible English UI")
    return ok


def main():
    failed = 0
    # translations cover every playbook currently in the built data
    ids = {pb["id"] for cat in DATA["catalogs"].values() for pb in cat["playbooks"]}
    missing = sorted(ids - set(I18N))
    extra = sorted(set(I18N) - ids)
    if missing:
        print("FAIL  catalog-i18n.json missing", missing); failed += 1
    else:
        print("PASS  catalog-i18n.json covers every playbook id")
    if extra:
        print("FAIL  catalog-i18n.json unused ids", extra); failed += 1

    with sync_playwright() as p:
        b = p.chromium.launch(executable_path="/usr/bin/google-chrome", args=["--no-sandbox"])

        # Shared Notch link
        c = b.new_context(locale="en-US", viewport={"width": 1440, "height": 900})
        pg = c.new_page()
        pg.goto(URL + "?run=qwen-3-8-27b&lang=en")
        info = visible(pg)
        if "24 GB" not in info["body"] or "24 Go" in info["body"]:
            print("FAIL  lang=en: 27B description is not the English one")
            failed += 1
        else:
            print("PASS  lang=en: 27B description is English (24 GB)")
        if not scan("?lang=en (Notch link)", info):
            failed += 1
        # walk every playbook in EN
        for key, cat in DATA["catalogs"].items():
            for pb in cat["playbooks"]:
                pg.goto(URL + f"?run={pb['id']}&catalog={key}&lang=en")
                text = pg.inner_text(".pick-desc")
                expected = I18N[pb["id"]]["description"]
                if text.strip() != expected.strip():
                    print(f"FAIL  EN description for {key}/{pb['id']}: {text!r}")
                    failed += 1
                    if failed > 8:
                        break
            if failed > 8:
                break
        else:
            print("PASS  every playbook description in EN matches catalog-i18n.json")
        c.close()

        # navigator.language en-US, no lang param, no stored preference
        c = b.new_context(locale="en-US", viewport={"width": 1440, "height": 900})
        pg = c.new_page()
        pg.goto(URL)
        info = visible(pg)
        if not scan("en-US, no lang param", info):
            failed += 1
        c.close()

        # no-JS, static default (English)
        c = b.new_context(java_script_enabled=False, locale="en-US", viewport={"width": 1280, "height": 800})
        pg = c.new_page()
        pg.goto(URL)
        info = visible(pg)
        if not scan("no-JS English default", info):
            failed += 1
        c.close()
        b.close()

    if failed:
        print(f"\nfailed: {failed}")
        return 1
    print("\npassed: English mode has no leftover French")
    return 0


if __name__ == "__main__":
    sys.exit(main())
