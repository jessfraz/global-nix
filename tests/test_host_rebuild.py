"""Run the host update launcher against a disposable vault, SSH transport and sudo."""

import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

SCRIPT = Path(__file__).resolve().parents[1] / "scripts/with-credentials.py"
SHA = "a" * 40


class HostRebuildTests(unittest.TestCase):
    def setUp(self) -> None:
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.env = {
            "HOME": temp.name,
            "PATH": temp.name,
            "OP_SERVICE_ACCOUNT_TOKEN": "unrelated-bootstrap",
        }
        self.env["FIXTURE_SSH"] = shutil.which("ssh") or "/usr/bin/ssh"
        (self.root / "ssh-config").write_text("Host *\n    RequestTTY force\n")
        config = self.root / ".config/with-credentials"
        config.mkdir(parents=True)
        private = self.root / "private"
        private.mkdir(mode=0o700)
        token = private / "token"
        token.write_text("fixture-bootstrap")
        token.chmod(0o600)
        (config / "auth-profiles.json").write_text(
            json.dumps({"personal": {"token_file": str(token)}})
        )
        self.fixture(
            "switchboard",
            """
assert sys.argv[1:] == [
    '--config', str(root / '.config/switchboard/config.toml'), 'github.cli.read',
    '--ns', 'github.personal', '--json', '--', 'api',
    'repos/jessfraz/global-nix/git/ref/heads/main', '--jq', '.object.sha',
]
assert 'OP_SERVICE_ACCOUNT_TOKEN' not in os.environ
print(json.dumps({'status':'executed','fields':{'stdout_text': os.getenv('REV', 'a'*40)}}))
""",
        )
        self.fixture(
            "op",
            """
assert sys.argv[1:3] == ['read', '--no-newline'] and len(sys.argv) == 4
assert os.environ.get('OP_SERVICE_ACCOUNT_TOKEN') == 'fixture-bootstrap'
reference = 'op://6f2yinpr4l6tp3qctbinvb3cky/' + (
    'il5v3cln7l3oxusfcylos3kssq' if os.getenv('MINI') else 'o7b55tgvvauh2u2yhqkv2d7hva')
if sys.argv[3] == reference + '/website' and not os.getenv('MINI'):
    sys.stdout.write(os.getenv('SITE', 'ssh://jessfraz@system76.example.ts.net:22'))
    sys.exit(0)
assert sys.argv[3] == reference + '/password'
(root / 'lookup').touch()
sys.stdout.write('fixture-password' + ('\\nextra' if os.getenv('INVALID') else ''))
""",
        )
        self.fixture(
            "tailscale",
            """
import shlex, subprocess
assert sys.argv[1:3] == ['ssh', 'jessfraz@system76.example.ts.net']
options = sys.argv[3:-1]
if "-F" not in options:
    options = ["-F", str(root / "ssh-config"), *options]
effective = subprocess.check_output(
    [os.environ["FIXTURE_SSH"], "-G", *options, "jessfraz@system76.example.ts.net"],
    stderr=subprocess.DEVNULL, text=True,
).splitlines()
assert "requesttty false" in effective and "batchmode yes" in effective
assert not any(k.startswith('OP_') for k in os.environ)
assert 'fixture-password' not in str(sys.argv) + str(os.environ)
command = shlex.split(sys.argv[-1])
assert command[0] == '/run/wrappers/bin/sudo'
index = command.index('--')
assert '-S' in command[1:index]
assert command[index+1] == '/bin/sh'
assert command[-3:] == ['switch','--flake','github:jessfraz/global-nix/'+'a'*40+'#system76']
assert command[-4] == '/run/current-system/sw/bin/nixos-rebuild'
command[-4] = str(root / 'nixos-rebuild')
# A cached or passwordless sudo may leave stdin untouched.
if not os.getenv('PASSWORDLESS'):
    assert sys.stdin.buffer.readline() == b'fixture-password\\n'
os.execv(command[index+1], command[index+1:])
""",
        )
        self.fixture(
            "nixos-rebuild",
            """
assert not sys.stdin.buffer.read()
assert not any(k.startswith('OP_') for k in os.environ)
assert 'fixture-password' not in str(sys.argv) + str(os.environ)
(root / 'activated').write_text(json.dumps(sys.argv[1:]))
sys.exit(19)
""",
        )

    def fixture(self, name: str, body: str) -> None:
        path = self.root / name
        path.write_text(
            f"#!{sys.executable}\n"
            "import json, os, sys\nfrom pathlib import Path\n"
            "root = Path(os.environ['HOME'])\n" + body
        )
        path.chmod(0o700)

    def run_cli(self, *args: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [sys.executable, str(SCRIPT), "--rebuild-host", *args],
            env=self.env,
            capture_output=True,
            text=True,
            check=False,
        )

    def test_pinned_rebuild_and_credential_lifetime(self) -> None:
        for passwordless in ("", "yes"):
            with self.subTest(passwordless=passwordless):
                self.env["PASSWORDLESS"] = passwordless
                result = self.run_cli("system76")
                self.assertEqual(result.returncode, 19, result.stderr)
                self.assertIn(SHA, result.stdout)
                self.assertNotIn("fixture-password", result.stdout + result.stderr)
                self.assertNotIn("fixture-bootstrap", result.stdout + result.stderr)
                self.assertEqual(
                    json.loads((self.root / "activated").read_text()),
                    ["switch", "--flake", f"github:jessfraz/global-nix/{SHA}#system76"],
                )
                (self.root / "activated").unlink()

    def test_macmini_needs_its_local_account_and_password(self) -> None:
        spec = importlib.util.spec_from_file_location("host_credentials", SCRIPT)
        module = importlib.util.module_from_spec(spec)
        with patch.dict(sys.modules, {"host_credentials": module}):
            spec.loader.exec_module(module)
        config = self.root / ".config/switchboard/config.toml"
        self.env["MINI"] = "yes"
        with (
            patch.dict(os.environ, self.env, clear=True),
            patch.object(sys, "platform", "darwin"),
            patch.object(module, "run_child", return_value=17) as child,
        ):
            for host, user in (("macinator", "minitron"), ("macmini", "jessfraz")):
                with (
                    patch.object(module.socket, "gethostname", return_value=host),
                    patch.object(
                        module.pwd,
                        "getpwuid",
                        return_value=SimpleNamespace(pw_name=user),
                    ),
                    self.assertRaises(module.CredentialError),
                ):
                    module.rebuild_host("macmini", config)
                self.assertFalse((self.root / "lookup").exists())
            child.assert_not_called()
            with (
                patch.object(
                    module.socket, "gethostname", return_value="macmini.local"
                ),
                patch.object(
                    module.pwd,
                    "getpwuid",
                    return_value=SimpleNamespace(pw_name="minitron"),
                ),
            ):
                self.assertEqual(module.rebuild_host("macmini", config), 17)
            command, env, password = child.call_args.args
            self.assertEqual(command[0], "/usr/bin/sudo")
            self.assertEqual(
                command[-4:],
                [
                    "/run/current-system/sw/bin/darwin-rebuild",
                    "switch",
                    "--flake",
                    f"github:jessfraz/global-nix/{SHA}#macmini",
                ],
            )
            self.assertNotIn("fixture-password", str(command) + str(env))
            self.assertNotIn("OP_SERVICE_ACCOUNT_TOKEN", env)
            self.assertEqual(password, b"fixture-password\n")

    def test_untrusted_selection_fails_before_vault_access(self) -> None:
        self.env["REV"] = "main"
        for args in (("system76",), ("other",), ("system76", "--", "whoami")):
            with self.subTest(args=args):
                self.assertNotEqual(self.run_cli(*args).returncode, 0)
                self.assertFalse((self.root / "lookup").exists())
                self.assertFalse((self.root / "activated").exists())

    def test_reject_unexpected_enrolled_destination_before_password(self) -> None:
        for site in (
            "ssh://jessfraz@system76",
            "ssh://root@system76.example.ts.net",
            "ssh://jessfraz@system76.example.ts.net:2244",
            "ssh://jessfraz@other.example.ts.net",
            "ssh://jessfraz@system76.example.ts.net/extra",
        ):
            with self.subTest(site=site):
                self.env["SITE"] = site
                result = self.run_cli("system76")
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse((self.root / "lookup").exists())
                self.assertFalse((self.root / "activated").exists())

    def test_invalid_password_never_starts_rebuild(self) -> None:
        self.env["INVALID"] = "yes"
        result = self.run_cli("system76")
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("fixture-password", result.stdout + result.stderr)
        self.assertTrue((self.root / "lookup").exists())
        self.assertFalse((self.root / "activated").exists())
