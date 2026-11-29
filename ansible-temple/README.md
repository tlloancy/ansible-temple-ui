# ansible-temple

Terminal selector for an Ansible playbook catalogue. It reads a Git repository, lists the services across the full width of the screen, and runs `ansible-playbook` on this machine.

The repository follows this layout:

```text
manifest.json
playbooks/<id>/info.json
playbooks/<id>/main.yml
```

The reference catalogue is <https://github.com/elestranobaron/wp-package-installator-playbooks>. Another address is accepted when the repository has the same layout.

From the service list, `p` proposes a pull request to that address.
`s` sends the selected playbook as it is.
`n` asks for a name and writes `info.json`, `main.yml`, and a manifest entry.
`f` opens the selected playbook in `$EDITOR`.
Opening the request needs `gh` and `gh auth login`.
A playbook that becomes root asks for the sudo password before it runs.

```bash
ansible-temple
ansible-temple https://github.com/example/catalogue
```

To deploy one service without the menu, name it with `--run`. The options come from the catalogue defaults; `-e KEY=VALUE` overrides one (repeatable). The plan is printed first and the program asks `Continue? [y/N]`; `--yes` skips that question (sudo may still ask for its password) and `--dry-run` runs `ansible-playbook --check` and changes nothing.

```bash
ansible-temple https://github.com/example/catalogue --run redis --dry-run
ansible-temple https://github.com/example/catalogue --run redis -e redis_port=6380 --yes
```

The last address is kept in `~/.config/ansible-temple/repository`. An address given on the command line is used for that run, and the saved address stays. The checkout is kept in `~/.cache/ansible-temple/catalog`.

A playbook sets `"remove": true` when it contains removal tasks. The service screen then shows Remove. Remove runs that playbook with the options on screen and `remove` set. Delete data sets `remove_data`; the playbook uses it for stored data. A successful deploy is written to `~/.local/state/ansible-temple/deployments.json`, and the next visit fills the options from that record. A successful remove drops the record.

License: GPL-3.0-or-later.
