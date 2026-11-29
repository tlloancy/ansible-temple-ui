"""Single place to configure the site. Edit, then run: python3 build.py"""

# Where the built site is served. To move it to the elestranobaron account,
# change this one line (and nothing else), then rebuild:
#   BASE_URL = "https://elestranobaron.github.io/ansible-temple-ui"
BASE_URL = "https://tlloancy.github.io/ansible-temple-ui"

# Playbook catalogues offered by the selector. The first one is the default.
# A catalogue is a git repository with manifest.json + playbooks/<id>/...
CATALOGS = [
    {
        "key": "two",
        "url": "https://github.com/tlloancy/wp-package-installator-playbooks-two",
        "label": "tlloancy · playbooks-two",
    },
    {
        "key": "main",
        "url": "https://github.com/elestranobaron/wp-package-installator-playbooks",
        "label": "elestranobaron · playbooks",
    },
]

# Pre-selected on the page, and the target of docs/qwen.sh.
SHORTCUT = {"catalog": "two", "id": "qwen-3-8-27b"}

# How install.sh / qwen.sh obtain the ansible-temple tool:
#   "vendored"  — the ansible-temple/ folder of this repository
#                 (elestranobaron/ansible-temple at 19f6ce4 + the minimal CLI patch)
#   "upstream"  — clone https://github.com/elestranobaron/ansible-temple
# Override at runtime with --upstream, --source, ANSIBLE_TEMPLE_SOURCE,
# or ANSIBLE_TEMPLE_REPO_URL (a complete ansible-temple git repository).
ANSIBLE_TEMPLE_SOURCE = "vendored"
