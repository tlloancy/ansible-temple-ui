#!/usr/bin/python3
import importlib.machinery
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PROGRAM = importlib.machinery.SourceFileLoader(
    "ansible_temple", str(ROOT / "ansible-temple")
).load_module()


class CatalogTest(unittest.TestCase):
    def test_manifest_keeps_only_playbooks_that_exist(self):
        catalog = PROGRAM.load_catalog(ROOT / "tests" / "fixture")
        self.assertEqual([item["id"] for item in catalog], ["redis", "freqtrade"])
        self.assertFalse(catalog[0]["remove"])
        freqtrade = catalog[1]
        self.assertEqual(freqtrade["playbook"], "playbooks/freqtrade/main.yml")
        self.assertEqual(PROGRAM.option_key(freqtrade["options"][0]), "freqtrade_port")

    def test_boolean_and_number_encoding(self):
        options = [
            {"key": "port", "type": "number"},
            {"key": "dry", "type": "boolean"},
        ]
        encoded = PROGRAM.encode(options, ["6379", "oui"])
        self.assertEqual(encoded, {"port": 6379, "dry": True})

    def test_new_playbook_is_listed(self):
        self.assertEqual(PROGRAM.github_parts(PROGRAM.DEFAULT_REPO), (
            "elestranobaron", "wp-package-installator-playbooks"))
        self.assertEqual(PROGRAM.playbook_id("Radio Cache"), "radio-cache")
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            shutil.copytree(ROOT / "tests" / "fixture", root, dirs_exist_ok=True)
            original = (root / "manifest.json").read_text(encoding="utf-8")
            ident = PROGRAM.add_playbook(root, "Radio Cache")
            self.assertEqual(ident, "radio-cache")
            text = (root / "manifest.json").read_text(encoding="utf-8")
            self.assertIn("Instance Redis simple.", text)
            self.assertIn('"id": "radio-cache"', text)
            self.assertIn(original.splitlines()[4], text)
            catalog = PROGRAM.load_catalog(root)
            added = [item for item in catalog if item["id"] == "radio-cache"][0]
            self.assertEqual(added["playbook"], "playbooks/radio-cache/main.yml")
            self.assertEqual(PROGRAM.option_key(added["options"][0]), "install_dir")
            self.assertTrue(added["remove"])
            play = (root / "playbooks" / "radio-cache" / "main.yml").read_text(encoding="utf-8")
            self.assertIn("Remove the service files", play)
            info = json.loads((root / "playbooks" / "radio-cache" / "info.json").read_text())
            self.assertEqual(info["name"], "Radio Cache")
            self.assertTrue(info["remove"])

    def test_deployment_record_keeps_the_options(self):
        service = {
            "id": "qwen-3-5-9b",
            "name": "Qwen 3.5 9B",
            "playbook": "playbooks/qwen-3-5-9b/main.yml",
        }
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "deployments.json"
            PROGRAM.remember_deployment("/catalogue", service, {
                "model": "qwen3.5:9b",
                "use_docker": False,
                "remove": True,
                "remove_data": True,
            }, path)
            self.assertEqual(path.stat().st_mode & 0o777, 0o600)
            found = PROGRAM.find_deployment("/catalogue", "qwen-3-5-9b", path)
            self.assertEqual(found, {"model": "qwen3.5:9b", "use_docker": False})
            PROGRAM.forget_deployment("/catalogue", "qwen-3-5-9b", path)
            self.assertIsNone(PROGRAM.find_deployment("/catalogue", "qwen-3-5-9b", path))

    def test_github_remote_drops_credentials(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            subprocess.run(["git", "init"], cwd=root, check=True, capture_output=True)
            subprocess.run(
                ["git", "remote", "add", "origin", "https://user:secret@github.com/acme/widgets.git"],
                cwd=root, check=True, capture_output=True,
            )
            found = PROGRAM.github_remote(str(root))
            self.assertEqual(found, "https://github.com/acme/widgets.git")
            self.assertNotIn("secret", found)

    def test_become_asks_sudo_through_askpass(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            privileged = root / "root.yml"
            plain = root / "plain.yml"
            privileged.write_text("become: true\n", encoding="utf-8")
            plain.write_text("hosts: localhost\n", encoding="utf-8")
            self.assertTrue(PROGRAM.playbook_needs_root(privileged))
            self.assertFalse(PROGRAM.playbook_needs_root(plain))
            self.assertNotIn("--ask-become-pass", PROGRAM.playbook_command(privileged, "extra.json"))
        args = PROGRAM.askpass_sudo_args(
            ["-H", "-S", "-n", "-p", "password:", "-u", "root", "/bin/sh", "-c", "true"]
        )
        self.assertEqual(args, ["sudo", "-A", "-H", "-u", "root", "/bin/sh", "-c", "true"])

    def test_default_answers_and_overrides(self):
        service = {
            "id": "example",
            "options": [
                {"key": "model", "type": "text", "default": "small"},
                {"key": "enabled", "type": "boolean", "default": False},
            ],
        }
        answers = PROGRAM.default_answers(service)
        self.assertEqual(answers["model"], "small")
        self.assertFalse(answers["enabled"])
        answers = PROGRAM.default_answers(service, ["model=large", "enabled=yes"])
        self.assertEqual(answers["model"], "large")
        self.assertTrue(answers["enabled"])
        with self.assertRaises(PROGRAM.Fail):
            PROGRAM.default_answers(service, ["not-a-pair"])

    def test_find_service_and_parse_run(self):
        catalog = PROGRAM.load_catalog(ROOT / "tests" / "fixture")
        redis = PROGRAM.find_service(catalog, "redis")
        self.assertEqual(redis["id"], "redis")
        with self.assertRaises(PROGRAM.Fail):
            PROGRAM.find_service(catalog, "qwen")
        args = PROGRAM.parse_args([
            "ansible-temple",
            str(ROOT / "tests" / "fixture"),
            "--run",
            "redis",
            "--dry-run",
            "-e",
            "redis_port=6380",
        ])
        self.assertEqual(args.run, "redis")
        self.assertTrue(args.dry_run)
        self.assertEqual(args.extra, ["redis_port=6380"])
        answers = PROGRAM.default_answers(redis, args.extra)
        self.assertEqual(answers["redis_port"], 6380)

    def test_run_named_service_dry_run_on_fixture(self):
        if shutil.which("ansible-playbook") is None:
            self.skipTest("ansible-playbook is not on PATH")
        args = PROGRAM.parse_args([
            "ansible-temple",
            str(ROOT / "tests" / "fixture"),
            "--run",
            "redis",
            "--dry-run",
            "--yes",
        ])
        self.assertEqual(PROGRAM.run_named_service(args), 0)

    def test_run_requires_a_service_name(self):
        for flags in (["--dry-run"], ["--yes"], ["-e", "a=b"]):
            with self.assertRaises(SystemExit):
                PROGRAM.parse_args(["ansible-temple"] + flags)

    def test_unknown_service_is_refused_without_running_anything(self):
        completed = subprocess.run(
            [sys.executable, str(ROOT / "ansible-temple"), str(ROOT / "tests" / "fixture"),
             "--run", "nope", "--yes"],
            text=True, capture_output=True,
        )
        self.assertEqual(completed.returncode, 2)
        self.assertIn("unknown service", completed.stderr)


if __name__ == "__main__":
    unittest.main()
