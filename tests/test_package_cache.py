"""Check that a missing CLI triggers a repair even if the bundle exists."""

import importlib.util
import subprocess
import unittest
from pathlib import Path
from unittest.mock import patch

SPEC = importlib.util.spec_from_file_location(
    "package_cache",
    Path(__file__).resolve().parents[1] / "scripts/check-package-cache.py",
)
cache = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(cache)

ROOT = "/nix/store/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-ci-cache"
ZOO = "/nix/store/bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb-zoo-0.2.217"


class PackageCacheTests(unittest.TestCase):
    @patch("subprocess.check_output", side_effect=["200", "404"])
    def test_missing_package_beside_warm_root(self, request):
        self.assertEqual(cache.missing_paths([ROOT, ZOO]), [ZOO])
        self.assertEqual(
            request.call_args.args[0][-1],
            "https://jessfraz-global-nix.cachix.org/bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.narinfo",
        )

    @patch("subprocess.check_output", return_value="200")
    def test_warm_cache(self, request):
        self.assertEqual(cache.missing_paths([ROOT, ZOO]), [])

    @patch("subprocess.check_output", side_effect=["404", "503"])
    def test_service_error_is_not_a_cache_miss(self, request):
        with self.assertRaisesRegex(RuntimeError, "503"):
            cache.missing_paths([ROOT, ZOO])

    @patch(
        "subprocess.check_output", side_effect=subprocess.CalledProcessError(28, "curl")
    )
    def test_timeout_fails_the_probe(self, request):
        with self.assertRaises(subprocess.CalledProcessError):
            cache.missing_paths([ROOT])
