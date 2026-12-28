#!/usr/bin/env python3
"""Probe public Cachix paths for both CI platforms without building them."""

import json
import subprocess
import sys
from pathlib import Path

# A bundle's presence doesn't tell us whether individual outputs are still cached.
OUTPUTS = """
packages: builtins.concatMap (system:
  let p = packages.${system}; in
  map (pkg: pkg.outPath) (
    [ p.ci-cache p.ci-cli-cache p.beep-boop p.gws p.switchboard p.codex ]
    ++ builtins.attrValues p.ci-cli-cache.entries
  )
) [ "aarch64-darwin" "x86_64-linux" ]
"""


def missing_paths(paths):
    missing = []
    for path in paths:
        store_hash = Path(path).name.split("-", 1)[0]
        status = subprocess.check_output(
            [
                "curl",
                "--silent",
                "--show-error",
                "--retry",
                "2",
                "--max-time",
                "15",
                "--output",
                "/dev/null",
                "--write-out",
                "%{http_code}",
                f"https://jessfraz-global-nix.cachix.org/{store_hash}.narinfo",
            ],
            text=True,
        )
        if status == "404":
            missing.append(path)
        elif status != "200":
            raise RuntimeError(f"Cachix returned HTTP {status} for {path}")
    return missing


def main():
    paths = json.loads(
        subprocess.check_output(
            [
                "nix",
                "eval",
                "--json",
                "--no-update-lock-file",
                ".#packages",
                "--apply",
                OUTPUTS,
            ],
            text=True,
        )
    )
    paths = sorted(set(paths))
    missing = missing_paths(paths)
    print(
        f"Checked {len(paths)} package paths, {len(missing)} missing.", file=sys.stderr
    )
    for path in missing:
        print(f"Missing: {path}", file=sys.stderr)
    print(f"refresh={'true' if missing else 'false'}")


if __name__ == "__main__":
    main()
