#!/usr/bin/env python3
"""Build the static site into docs/.

    python3 build.py                      # clone the catalogues, write docs/
    python3 build.py --offline            # reuse docs/playbooks.json
    python3 build.py --local two=/path    # use a local checkout instead of cloning

Needs only python3 and git. No runtime GitHub API on the page itself.
"""
import argparse
import datetime
import html
import json
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

import config

ROOT = Path(__file__).resolve().parent
DOCS = ROOT / "docs"
SRC = ROOT / "src"
DATA = DOCS / "playbooks.json"


SENSITIVE = re.compile(r"pass|secret|token|key|mega", re.I)  # defaults of these options are not published


def read_json(path):
    try:
        return json.loads(Path(path).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}


def readme_summary(folder):
    """First prose paragraph of a playbook README, used when no description exists."""
    for name in ("README.md", "readme.md", "README"):
        path = folder / name
        if path.is_file():
            para = []
            for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
                line = line.strip()
                if not line:
                    if para:
                        break
                    continue
                if line.startswith(("#", "```", "|", "![", "<")):
                    if para:
                        break
                    continue
                para.append(line)
            text = " ".join(para)
            return text[:280]
    return ""


def load_catalog(root, url):
    """Same rules as ansible-temple: manifest packages whose playbook file exists."""
    manifest = read_json(root / "manifest.json")
    packages = manifest.get("packages")
    if not isinstance(packages, list):
        raise SystemExit(f"{url}: manifest.json has no packages list")
    out = []
    for item in packages:
        if not isinstance(item, dict):
            continue
        playbook = item.get("playbook") or ""
        folder = Path(playbook).parent.name if playbook else (item.get("id") or "")
        info = read_json(root / "playbooks" / folder / "info.json") if folder else {}
        playbook = playbook or info.get("playbook") or f"playbooks/{folder}/main.yml"
        if not (root / playbook).is_file():
            continue
        options = item.get("options")
        if not isinstance(options, list):
            options = info.get("options") if isinstance(info.get("options"), list) else []
        slim = []
        for opt in options:
            if not isinstance(opt, dict) or not opt.get("key"):
                continue
            entry = {"key": opt["key"], "type": opt.get("type") or "text"}
            if opt.get("label"):
                entry["label"] = opt["label"]
            # never publish default secrets or private links
            if entry["type"] != "password" and not SENSITIVE.search(opt["key"]) and "default" in opt:
                default = opt["default"]
                if isinstance(default, str) and len(default) > 40:
                    default = default[:39] + "…"
                entry["default"] = default
            slim.append(entry)
        pbfolder = root / Path(playbook).parent
        description = item.get("description") or info.get("description") or readme_summary(pbfolder)
        ident = item.get("id") or info.get("id") or folder
        out.append({
            "id": ident,
            "name": item.get("name") or info.get("name") or folder,
            "category": item.get("category") or info.get("category") or "",
            "description": description,
            "options": slim,
            "remove": bool(item.get("remove") if "remove" in item else info.get("remove")),
            "source": f"{url}/tree/HEAD/{Path(playbook).parent.as_posix()}",
        })
    return out


def git_head(path):
    done = subprocess.run(["git", "-C", str(path), "rev-parse", "--short", "HEAD"], capture_output=True, text=True)
    return done.stdout.strip() if done.returncode == 0 else ""


def collect(local):
    catalogs = {}
    with tempfile.TemporaryDirectory() as tmp:
        for cat in config.CATALOGS:
            key, url = cat["key"], cat["url"]
            if key in local:
                path = Path(local[key]).resolve()
            else:
                path = Path(tmp) / key
                done = subprocess.run(["git", "clone", "--quiet", "--depth", "1", url + ".git", str(path)])
                if done.returncode != 0:
                    raise SystemExit(f"cannot clone {url}")
            catalogs[key] = {"url": url, "commit": git_head(path), "playbooks": load_catalog(path, url)}
    return {
        "generated": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d %H:%M UTC"),
        "catalogs": catalogs,
    }


def opts_line(options):
    parts = [o["key"] + (f"={o['default']}" if str(o.get("default", "")) != "" else "") for o in options]
    return "  ".join(parts[:6]) + ("  …" if len(parts) > 6 else "")


def esc(text):
    return html.escape(str(text), quote=True)


def loc(fr, en):
    """Visible French or English according to html[lang], via CSS."""
    if fr == en:
        return esc(fr)
    return f'<span data-l="fr">{esc(fr)}</span><span data-l="en">{esc(en)}</span>'


def load_i18n():
    path = SRC / "catalog-i18n.json"
    if not path.is_file():
        raise SystemExit(f"missing {path}")
    return json.loads(path.read_text(encoding="utf-8"))


def apply_i18n(data):
    """Attach English catalogue strings from src/catalog-i18n.json (does not touch the catalogue repos)."""
    books = load_i18n()
    missing = []
    seen = set()
    for cat in data["catalogs"].values():
        for pb in cat["playbooks"]:
            ident = pb["id"]
            seen.add(ident)
            tr = books.get(ident)
            if not tr or not str(tr.get("description") or "").strip():
                missing.append(f"{ident}:description")
                continue
            pb["name_en"] = tr.get("name") or pb["name"]
            pb["description_en"] = tr["description"]
            if tr.get("category"):
                pb["category_en"] = tr["category"]
            optmap = tr.get("options") or {}
            for o in pb.get("options") or []:
                if not o.get("label"):
                    continue
                if o["key"] not in optmap or not str(optmap[o["key"]]).strip():
                    missing.append(f"{ident}:{o['key']}")
                else:
                    o["label_en"] = optmap[o["key"]]
    unused = sorted(set(books) - seen)
    if missing:
        raise SystemExit("catalog-i18n.json missing translations: " + ", ".join(missing))
    if unused:
        raise SystemExit("catalog-i18n.json has unused playbook ids: " + ", ".join(unused))
    return data


def commands(cat, pb_id):
    inst = f"{config.BASE_URL}/install.sh"
    return f"curl -fsSL {inst} | bash -s -- --catalog {cat['url']} --run {pb_id}"


def render(data):
    cats = {c["key"]: c for c in config.CATALOGS}
    key, ident = config.SHORTCUT["catalog"], config.SHORTCUT["id"]
    default = next((p for p in data["catalogs"][key]["playbooks"] if p["id"] == ident), None)
    if default is None:
        default = data["catalogs"][key]["playbooks"][0]
        ident = default["id"]
    cat = cats[key]

    opts = opts_line(default["options"])
    pick = (
        f'<div class="pick-cat">{esc((default.get("category") or "") + (" · " if default.get("category") else ""))}{esc(cat["label"])}</div>'
        f'<h2 class="pick-name">{loc(default["name"], default.get("name_en") or default["name"])}</h2>'
        f'<p class="pick-desc">{loc(default["description"], default.get("description_en") or default["description"])}</p>'
        + (f'<p class="pick-meta">{loc("options : ", "options: ")}{esc(opts)}</p>' if opts else "")
    )
    cmd = "$ " + commands(cat, ident)
    cmd_html = f'<span class="ps">$ </span>{esc(commands(cat, ident))}'
    catsel = "".join(
        f'<button type="button" data-key="{esc(c["key"])}" aria-pressed="{"true" if c["key"] == key else "false"}">{esc(c["label"])}</button>'
        for c in config.CATALOGS
    )

    lists = []
    for c in config.CATALOGS:
        entry = data["catalogs"][c["key"]]
        items = []
        for pb in entry["playbooks"]:
            o = opts_line(pb["options"])
            items.append(
                f'<li><div class="card" data-id="{esc(pb["id"])}">'
                f'<div class="c">{esc(pb["category"])}</div>'
                f'<h3><a class="name" href="?run={esc(pb["id"])}&amp;catalog={esc(c["key"])}">{loc(pb["name"], pb.get("name_en") or pb["name"])}</a></h3>'
                f'<p>{loc(pb["description"], pb.get("description_en") or pb["description"])}</p>'
                f'<code class="cmd">{esc(commands(c, pb["id"]))}</code>'
                + (f'<div class="opts-line">{esc(o)}</div>' if o else "")
                + "</div></li>"
            )
        lists.append(
            f'<div data-catalog="{esc(c["key"])}">'
            f'<div class="cathead"><h3>{esc(c["label"])}</h3>'
            f'<a href="{esc(c["url"])}">{esc(c["url"].replace("https://github.com/", ""))}</a>'
            f'<span>{len(entry["playbooks"])} playbooks</span></div>'
            f'<ul class="plist">{"".join(items)}</ul></div>'
        )
    stamp = (
        '<span data-l="fr">Liste générée le </span><span data-l="en">List generated on </span>'
        + esc(data["generated"]) + " — "
        + " · ".join(
            f'{esc(c["url"].replace("https://github.com/", ""))}@{esc(data["catalogs"][c["key"]]["commit"] or "?")}'
            for c in config.CATALOGS
        )
    )
    cta = "\n".join(
        f'      <a class="btn" href="{esc(c["url"])}">{esc(c["url"].replace("https://github.com/", ""))}</a>'
        for c in config.CATALOGS
    )
    cfg = {
        "base": config.BASE_URL,
        "defaultCatalog": key,
        "shortcut": config.SHORTCUT,
        "catalogs": [{"key": c["key"], "url": c["url"], "label": c["label"]} for c in config.CATALOGS],
    }
    return {
        "pick": pick, "cmd": cmd_html, "catsel": catsel, "lists": "\n".join(lists), "stamp": stamp, "cta": cta,
        "cfg": cfg,
    }


def script_json(obj):
    return json.dumps(obj, ensure_ascii=False, separators=(",", ":")).replace("</", "<\\/")


def build(data):
    DOCS.mkdir(exist_ok=True)
    apply_i18n(data)
    parts = render(data)
    tpl = (SRC / "index.template.html").read_text(encoding="utf-8")
    repl = {
        "@PICK@": parts["pick"], "@CMD@": parts["cmd"], "@CATSEL@": parts["catsel"], "@LISTS@": parts["lists"],
        "@STAMP@": parts["stamp"], "@CTA@": parts["cta"],
        "@CFG@": script_json(parts["cfg"]),
        "@DATA@": script_json({"generated": data["generated"], "catalogs": data["catalogs"]}),
        "@UI_REPO@": ui_repo_url(),
        "@BASE_HOST@": config.BASE_URL.replace("https://", ""),
    }
    for k, v in repl.items():
        tpl = tpl.replace(k, v)
    tpl = tpl.replace("@BASE_URL@", config.BASE_URL)
    (DOCS / "index.html").write_text(tpl, encoding="utf-8")

    cats = {c["key"]: c for c in config.CATALOGS}
    sh = subst_sh((SRC / "install.sh").read_text(encoding="utf-8"))
    (DOCS / "install.sh").write_text(sh, encoding="utf-8")
    (DOCS / "install.sh").chmod(0o755)

    q = subst_sh((SRC / "qwen.sh").read_text(encoding="utf-8"))
    q = (q.replace("@SHORTCUT_CATALOG@", cats[config.SHORTCUT["catalog"]]["url"])
          .replace("@SHORTCUT_ID@", config.SHORTCUT["id"]))
    (DOCS / "qwen.sh").write_text(q, encoding="utf-8")
    (DOCS / "qwen.sh").chmod(0o755)

    (DOCS / "playbooks.json").write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    (DOCS / ".nojekyll").write_text("", encoding="utf-8")
    leftover = [f for f in (DOCS / "index.html", DOCS / "install.sh", DOCS / "qwen.sh") if "@" in "".join(re.findall(r"@[A-Z_]+@", f.read_text(encoding="utf-8")))]
    if leftover:
        raise SystemExit(f"unreplaced placeholders in {leftover}")


def ui_repo_url():
    m = re.match(r"https://([^.]+)\.github\.io/([^/]+)", config.BASE_URL)
    return f"https://github.com/{m.group(1)}/{m.group(2)}" if m else config.BASE_URL


def raw_docs_base():
    m = re.match(r"https://([^.]+)\.github\.io/([^/]+)", config.BASE_URL)
    if m:
        return f"https://raw.githubusercontent.com/{m.group(1)}/{m.group(2)}/main/docs"
    return config.BASE_URL


def subst_sh(text):
    return (text
            .replace("@BASE_URL@", config.BASE_URL)
            .replace("@UI_REPO@", ui_repo_url())
            .replace("@RAW_BASE@", raw_docs_base())
            .replace("@TEMPLE_SOURCE@", getattr(config, "ANSIBLE_TEMPLE_SOURCE", "vendored")))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--offline", action="store_true", help="reuse docs/playbooks.json instead of cloning")
    ap.add_argument("--local", action="append", default=[], metavar="KEY=PATH", help="use a local checkout for a catalogue")
    args = ap.parse_args()
    if args.offline:
        data = read_json(DATA)
        if not data:
            raise SystemExit("docs/playbooks.json is missing; run without --offline once")
    else:
        local = dict(item.split("=", 1) for item in args.local)
        data = collect(local)
    build(data)
    total = sum(len(c["playbooks"]) for c in data["catalogs"].values())
    print(f"built docs/ for {config.BASE_URL}: {total} playbooks")


if __name__ == "__main__":
    sys.exit(main())
