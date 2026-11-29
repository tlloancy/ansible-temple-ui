# ansible-temple-ui

Page statique qui transforme un catalogue de playbooks ([`wp-package-installator-playbooks`](https://github.com/elestranobaron/wp-package-installator-playbooks), [`-two`](https://github.com/tlloancy/wp-package-installator-playbooks-two)) en **constellation** : un point par playbook. On clique un point, on voit son nom et sa description, un gros bouton copie la commande à coller dans un terminal. Linux uniquement.

Ce dépôt est **séparé** du paquet [ansible-temple](https://github.com/elestranobaron/ansible-temple) en amont, qui reste un paquet Linux minimal. Ici : la page, `install.sh`, le raccourci `qwen.sh`, et une **copie** d'`ansible-temple` dans le dossier `ansible-temple/` (commit amont `19f6ce4` + le patch CLI minimal `--run` / `-e` / `--dry-run` / `--yes`, licence GPL-3.0-or-later, voir `ansible-temple/COPYING` et `ansible-temple/UPSTREAM.md`). L'installateur utilise cette copie par défaut : il ne dépend plus de `elestranobaron/ansible-temple` sur `main`. Pour cloner l'amont à la place : `--upstream`, `--source upstream`, ou `ANSIBLE_TEMPLE_SOURCE=upstream` (réglable aussi dans `config.py`).

Page : <https://tlloancy.github.io/ansible-temple-ui/> (une fois GitHub Pages activé : branche `main`, dossier `/docs`). Tant que Pages n'est pas actif, les mêmes fichiers sont sur `main` : `https://raw.githubusercontent.com/tlloancy/ansible-temple-ui/main/docs/qwen.sh` (et `install.sh`). `qwen.sh` retombe sur cette adresse raw si l'URL Pages est injoignable.

La page est en **anglais par défaut** (titre, meta, Open Graph — l’aperçu des liens inclus), et en français si `navigator.language` commence par `fr` ou si l’URL a `?lang=fr`. Les textes du catalogue (noms, descriptions, libellés d’options) sont traduits côté UI dans `src/catalog-i18n.json`, appliqués par `build.py` : le dépôt des playbooks n’est pas modifié.

## Commande générée

```bash
curl -fsSL https://tlloancy.github.io/ansible-temple-ui/install.sh | bash -s -- --catalog URL --run ID
```

`install.sh` affiche son plan, demande confirmation sur le terminal **avant tout `sudo`**, installe `python3`/`git`/`ansible` s'ils manquent, installe ansible-temple dans `~/.local/share/ansible-temple` (depuis `ansible-temple/` de ce dépôt : copie locale si le script est lancé depuis un checkout, sinon `git clone --depth 1` de ce dépôt — ou l'archive `https://github.com/tlloancy/ansible-temple-ui/archive/refs/heads/main.tar.gz` en repli), puis lance `ansible-temple URL --run ID --yes`. Variantes : `--dry-run` (plan seul), `-e KEY=VALUE` (option du playbook), `--no-run`, `--skip-deps`, `--uninstall`, `--upstream`.

Lien direct : `?run=qwen-3-8-27b` (Qwen 3.8 27B, 18 Go ; il faut environ 24 Go de RAM et 20 Go de disque libre). Le 9B reste sélectionnable : `?run=qwen-3-5-9b`. Raccourci à la racine : `curl -fsSL https://tlloancy.github.io/ansible-temple-ui/qwen.sh | bash` (pointe sur le 27B).

`--run` est fourni par la copie vendored. Si une installation pointe vers une version sans ces options, `install.sh` s'arrête avec un message clair après avoir installé l'outil. Le patch d'origine est dans `tests/fixtures/ansible-temple-cli-minimal.patch`.

## Construire

```bash
python3 build.py              # clone les catalogues, écrit docs/ (index.html, install.sh, qwen.sh, playbooks.json)
python3 build.py --offline    # réutilise docs/playbooks.json
python3 build.py --local two=/chemin/vers/checkout
```

Pas d'appel à l'API GitHub à l'exécution : la liste est figée dans la page (et dans `docs/playbooks.json`) au moment du build. Les valeurs par défaut d'options qui ressemblent à des secrets (`pass`, `secret`, `token`, `key`, `mega`) ne sont pas publiées.

**Passer sur le compte elestranobaron** : changer la seule ligne `BASE_URL` de `config.py`, puis `python3 build.py --offline`. Tous les liens (page, `install.sh`, `qwen.sh`, og, dépôt UI, URL raw) suivent ; `tests/base-url-switch.sh` le vérifie. Les catalogues proposés, le raccourci Qwen et la source d'ansible-temple (`ANSIBLE_TEMPLE_SOURCE`) se règlent aussi dans `config.py`.

`og.png` et les captures : `python3 tools/shots.py` (playwright + chrome).

## Tests

```bash
tests/run-all.sh /chemin/vers/venv/bin   # dossier qui contient ansible-playbook (optionnel)
```

- `tests/test-install.sh` : `install.sh` (distributions, refus hors Linux, plan, `--catalog/--run/-e`, copie vendored, `--upstream`).
- `tests/chain-dry-run.sh` : installe la copie vendored via `install.sh` dans un HOME jetable, puis `ansible-temple CATALOGUE --run qwen-3-5-9b --dry-run` (`ansible-playbook --check`).
- `tests/page-test.py` : page avec et sans JavaScript, liens directs, clavier, presse-papiers.
- `tests/base-url-switch.sh` : le changement de `BASE_URL`.

Licence : à choisir pour ce dépôt (la copie `ansible-temple/` est GPL-3.0-or-later).
