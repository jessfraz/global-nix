#!/usr/bin/env python3
import argparse
import json
import os
import re
import subprocess
import sys
from collections.abc import Iterable, Sequence
from pathlib import Path
from shutil import which

REPO_ROOT = Path(__file__).resolve().parents[1]
FLAKE_PATH = REPO_ROOT / "flake.nix"
FLAKE_LOCK_PATH = REPO_ROOT / "flake.lock"
KICAD_BIN_PATH = REPO_ROOT / "pkgs" / "kicad-bin.nix"
FREECAD_BIN_PATH = REPO_ROOT / "pkgs" / "freecad-bin.nix"
MOLE_PATH = REPO_ROOT / "pkgs" / "mole.nix"
ORCA_SLICER_BIN_PATH = REPO_ROOT / "pkgs" / "orca-slicer-bin.nix"
RAMP_CLI_PATH = REPO_ROOT / "pkgs" / "ramp-cli.nix"
CODEX_PATH = REPO_ROOT / "pkgs" / "codex.nix"


class UpdateError(RuntimeError):
    pass


def run(
    cmd: Sequence[str],
    check: bool = True,
    cwd: Path | None = None,
) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        cmd,
        check=check,
        text=True,
        capture_output=True,
        cwd=cwd,
    )


def replace_one(pattern: str, repl: str, text: str, label: str) -> str:
    updated, count = re.subn(pattern, repl, text, flags=re.MULTILINE)
    if count != 1:
        raise UpdateError(f"Expected 1 match for {label}, found {count}.")
    return updated


def get_tags(repo_url: str) -> list[str]:
    result = run(["git", "ls-remote", "--tags", "--refs", repo_url])
    tags: list[str] = []
    for line in result.stdout.splitlines():
        parts = line.split("\t")
        if len(parts) != 2:
            continue
        ref = parts[1]
        if ref.startswith("refs/tags/"):
            tags.append(ref[len("refs/tags/") :])
    if not tags:
        raise UpdateError(f"No tags found for {repo_url}.")
    return tags


def get_github_release(repository: str) -> tuple[str, dict]:
    command = ["api", f"repos/{repository}/releases/latest"]
    use_switchboard = not (os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN"))
    if use_switchboard:
        command = [
            "switchboard",
            "github.cli.read",
            "--ns",
            "github.personal",
            "--json",
            "--",
            *command,
        ]
    else:
        command = ["gh", *command]
    try:
        result = subprocess.run(
            command,
            check=True,
            text=True,
            capture_output=True,
            timeout=30,
        )
        payload = json.loads(result.stdout)
        if use_switchboard and isinstance(payload, dict):
            fields = payload.get("fields")
            payload = fields.get("response") if isinstance(fields, dict) else None
    except (OSError, subprocess.SubprocessError, json.JSONDecodeError) as exc:
        raise UpdateError(
            f"Could not read the latest GitHub release for {repository}: {exc}"
        ) from exc

    if not isinstance(payload, dict):
        raise UpdateError(f"Invalid GitHub release response for {repository}.")
    tag_name = payload.get("tag_name")
    if not isinstance(tag_name, str) or not tag_name:
        raise UpdateError(f"GitHub returned no latest release tag for {repository}.")
    return tag_name, payload


def get_latest_github_release(repository: str) -> str:
    return get_github_release(repository)[0]


def version_key(tag: str) -> tuple[int, int, int, str]:
    match = re.search(r"(\d+)\.(\d+)\.(\d+)", tag)
    if not match:
        return (-1, -1, -1, tag)
    return (int(match.group(1)), int(match.group(2)), int(match.group(3)), tag)


def select_latest_tag(tags: Iterable[str], preferred_prefixes: Sequence[str]) -> str:
    tags_list = list(tags)
    if preferred_prefixes:
        preferred = [
            tag
            for tag in tags_list
            if any(tag.startswith(prefix) for prefix in preferred_prefixes)
        ]
        if preferred:
            tags_list = preferred
    stable = [tag for tag in tags_list if re.search(r"\d+\.\d+\.\d+$", tag)]
    if stable:
        tags_list = stable
    tags_list.sort(key=version_key)
    return tags_list[-1]


def prefetch_sri(url: str, *, unpack: bool = True) -> str:
    if which("nix"):
        command = ["nix", "store", "prefetch-file", "--json"]
        if unpack:
            command.append("--unpack")
        command.append(url)
        result = subprocess.run(
            command,
            text=True,
            capture_output=True,
            check=False,
        )
        if result.returncode == 0:
            data = json.loads(result.stdout)
            return data["hash"]
    if which("nix-prefetch-url"):
        command = ["nix-prefetch-url"]
        if unpack:
            command.append("--unpack")
        command.append(url)
        hash_result = run(command)
        base32_hash = hash_result.stdout.strip()
        sri_result = run(["nix", "hash", "to-sri", "--type", "sha256", base32_hash])
        return sri_result.stdout.strip()
    raise UpdateError("nix or nix-prefetch-url is required to compute source hashes.")


def refresh_zoo_vendor_hash(error_output: str) -> bool:
    # Only repair the resolved Zoo vendor output, never an unrelated dependency.
    expression = (
        "let flake = builtins.getFlake (toString ./.); "
        "vendor = flake.packages.${builtins.currentSystem}.zoo.cargoDeps.vendorStaging; "
        "in { revision = flake.inputs.zoo-cli.rev; "
        "drv = vendor.drvPath; hash = vendor.outputHash; }"
    )
    result = run(
        ["nix", "eval", "--impure", "--json", "--expr", expression], cwd=REPO_ROOT
    )
    try:
        metadata = json.loads(result.stdout)
    except json.JSONDecodeError as exc:
        raise UpdateError("Invalid Zoo vendor metadata.") from exc
    if not isinstance(metadata, dict):
        raise UpdateError("Invalid Zoo vendor metadata.")
    revision = metadata.get("revision")
    drv = metadata.get("drv")
    expected_hash = metadata.get("hash")
    if (
        not isinstance(revision, str)
        or not re.fullmatch(r"[0-9a-f]{40}", revision)
        or not isinstance(drv, str)
        or not re.fullmatch(r"/nix/store/[0-9a-z]{32}-[^/\n']+\.drv", drv)
        or not isinstance(expected_hash, str)
    ):
        raise UpdateError("Invalid Zoo vendor metadata.")
    mismatch = re.search(
        rf"hash mismatch in fixed-output derivation '{re.escape(drv)}':\s+"
        rf"specified: {re.escape(expected_hash)}\s+"
        r"got:\s+(sha256-[A-Za-z0-9+/]{43}=)(?:\s|$)",
        error_output,
    )
    if mismatch is None:
        return False
    cargo_hash = mismatch.group(1)
    updated = replace_one(
        r'(zoo-cli\.rev == ")[^"]+("\))',
        rf"\g<1>{revision}\g<2>",
        FLAKE_PATH.read_text(encoding="utf-8"),
        "Zoo vendor revision",
    )
    updated = replace_one(
        r'(cargoHash = ")[^"]+(";)',
        rf"\g<1>{cargo_hash}\g<2>",
        updated,
        "Zoo vendor hash",
    )
    FLAKE_PATH.write_text(updated, encoding="utf-8")
    print(f"Zoo Cargo vendor hash -> {cargo_hash} ({revision})", flush=True)
    return True


def validate_zoo_vendor() -> None:
    package_expr = (
        "let flake = builtins.getFlake (toString ./.); "
        "in flake.packages.${builtins.currentSystem}.zoo"
    )
    command = [
        "nix",
        "build",
        "--impure",
        "--expr",
        f"({package_expr}).cargoDeps",
        "--no-link",
    ]
    print("Zoo Cargo vendor build", flush=True)
    try:
        run(command, cwd=REPO_ROOT)
    except subprocess.CalledProcessError as exc:
        if not refresh_zoo_vendor_hash(exc.stderr or ""):
            raise
        run(command, cwd=REPO_ROOT)
    print("Zoo Cargo vendor reproducibility validation", flush=True)
    run([*command, "--rebuild"], cwd=REPO_ROOT)


def update_codex() -> bool:
    if not which("nix"):
        raise UpdateError("nix is required to update Codex.")

    latest_tag = get_latest_github_release("openai/codex")
    if not re.fullmatch(r"rust-v\d+\.\d+\.\d+", latest_tag):
        raise UpdateError(f"Unexpected Codex release tag: {latest_tag}")
    original_flake = FLAKE_PATH.read_text(encoding="utf-8")
    original_package = CODEX_PATH.read_text(encoding="utf-8")
    if f'github:openai/codex/{latest_tag}"' in original_flake:
        print(f"codex already at {latest_tag}")
        return False

    updated_package = original_package
    for system, target in (
        ("aarch64-darwin", "aarch64-apple-darwin"),
        ("x86_64-linux", "x86_64-unknown-linux-musl"),
    ):
        url = (
            f"https://github.com/openai/codex/releases/download/{latest_tag}/"
            f"codex-package-{target}.tar.gz"
        )
        archive_hash = prefetch_sri(url, unpack=False)
        updated_package = replace_one(
            rf'({re.escape(system)} = \{{\n\s+target = "{re.escape(target)}";\n\s+hash = ")[^"]+(";)',
            rf"\g<1>{archive_hash}\g<2>",
            updated_package,
            f"Codex {system} archive hash",
        )
    updated_flake = replace_one(
        r'(url = "github:openai/codex/)[^"]+(";)',
        rf"\g<1>{latest_tag}\g<2>",
        original_flake,
        "Codex tag",
    )
    CODEX_PATH.write_text(updated_package, encoding="utf-8")
    FLAKE_PATH.write_text(updated_flake, encoding="utf-8")
    print(f"codex -> {latest_tag}")
    return True


def update_kicad() -> None:
    latest_tag = get_latest_github_release("KiCad/kicad-source-mirror")
    if not re.fullmatch(r"\d+\.\d+\.\d+(?:\.\d+)?", latest_tag):
        raise UpdateError(f"Unexpected KiCad release tag: {latest_tag}")

    original_text = KICAD_BIN_PATH.read_text(encoding="utf-8")
    version_match = re.search(r'^\s*version = "([^"]+)";', original_text, re.MULTILINE)
    if not version_match:
        raise UpdateError("Could not find KiCad version in pkgs/kicad-bin.nix")

    current_version = version_match.group(1)
    if current_version == latest_tag:
        print(f"kicad already at {latest_tag}")
        return

    src_url = (
        "https://github.com/KiCad/kicad-source-mirror/releases/download/"
        f"{latest_tag}/kicad-unified-universal-{latest_tag}.dmg"
    )
    src_hash = prefetch_sri(src_url, unpack=False)

    updated = replace_one(
        r'^(\s*version = ")[^"]+(";)',
        rf"\g<1>{latest_tag}\g<2>",
        original_text,
        "KiCad version",
    )
    updated = replace_one(
        r'^(\s*hash = ")[^"]+(";)',
        rf"\g<1>{src_hash}\g<2>",
        updated,
        "KiCad hash",
    )

    KICAD_BIN_PATH.write_text(updated, encoding="utf-8")
    print(f"kicad -> {latest_tag}")


def update_freecad() -> None:
    latest_tag, release = get_github_release("FreeCAD/FreeCAD")
    version_pattern = r"[0-9]+\.[0-9]+(?:\.[0-9]+)?"
    if not re.fullmatch(version_pattern, latest_tag):
        raise UpdateError(f"Unexpected FreeCAD release tag: {latest_tag}")

    original_text = FREECAD_BIN_PATH.read_text(encoding="utf-8")
    version_match = re.search(
        rf'^\s*version = "({version_pattern})";', original_text, re.MULTILINE
    )
    if not version_match:
        raise UpdateError("Could not find FreeCAD version in pkgs/freecad-bin.nix")
    current_version = version_match.group(1)
    if tuple(map(int, current_version.split("."))) >= tuple(
        map(int, latest_tag.split("."))
    ):
        print(f"freecad already at {current_version}")
        return

    # Use a published ARM64 image; prefer the oldest deployment target for compatibility.
    pattern = re.compile(
        rf"FreeCAD_{re.escape(latest_tag)}-macOS([0-9]*)-arm64(?:-py[0-9]+)?\.dmg"
    )
    assets = release.get("assets")
    if not isinstance(assets, list):
        raise UpdateError(f"Invalid FreeCAD release assets for {latest_tag}")
    candidates = []
    for asset in assets:
        name = asset.get("name") if isinstance(asset, dict) else None
        if isinstance(name, str) and (match := pattern.fullmatch(name)):
            candidates.append((int(match.group(1) or 0), name))
    if not candidates:
        raise UpdateError(f"No FreeCAD macOS ARM64 disk image for {latest_tag}")
    _, asset_name = min(candidates)
    src_url = f"https://github.com/FreeCAD/FreeCAD/releases/download/{latest_tag}/{asset_name}"
    src_hash = prefetch_sri(src_url, unpack=False)
    updated = replace_one(
        r'^(\s*version = ")[^"]+(";)',
        rf"\g<1>{latest_tag}\g<2>",
        original_text,
        "FreeCAD version",
    )
    updated = replace_one(
        r'^(\s*releaseAsset = ")[^"]+(";)',
        rf"\g<1>{asset_name}\g<2>",
        updated,
        "FreeCAD release asset",
    )
    updated = replace_one(
        r'^(\s*hash = ")[^"]+(";)',
        rf"\g<1>{src_hash}\g<2>",
        updated,
        "FreeCAD hash",
    )
    FREECAD_BIN_PATH.write_text(updated, encoding="utf-8")
    print(f"freecad -> {latest_tag}")


def update_mole() -> None:
    tags = get_tags("https://github.com/tw93/Mole.git")
    latest_tag = select_latest_tag(tags, preferred_prefixes=("V", "v"))
    if not latest_tag:
        raise UpdateError("No Mole tags found.")

    version = latest_tag.lstrip("vV")
    original_text = MOLE_PATH.read_text(encoding="utf-8")

    version_match = re.search(r'^\s*version = "([^"]+)";', original_text, re.MULTILINE)
    if not version_match:
        raise UpdateError("Could not find Mole version in pkgs/mole.nix")

    current_version = version_match.group(1)
    if current_version == version:
        print(f"mole already at {version}")
        return

    src_url = f"https://github.com/tw93/Mole/archive/refs/tags/{latest_tag}.tar.gz"
    binaries_arm_url = (
        "https://github.com/tw93/Mole/releases/download/"
        f"{latest_tag}/binaries-darwin-arm64.tar.gz"
    )
    binaries_amd_url = (
        "https://github.com/tw93/Mole/releases/download/"
        f"{latest_tag}/binaries-darwin-amd64.tar.gz"
    )

    src_hash = prefetch_sri(src_url)
    binaries_hash_arm = prefetch_sri(binaries_arm_url)
    binaries_hash_amd = prefetch_sri(binaries_amd_url)

    updated = replace_one(
        r'^(\s*version = ")[^"]+(";)',
        rf"\g<1>{version}\g<2>",
        original_text,
        "mole version",
    )
    updated = replace_one(
        r'^(\s*srcHash = ")[^"]+(";)',
        rf"\g<1>{src_hash}\g<2>",
        updated,
        "mole srcHash",
    )
    updated = replace_one(
        r'^(\s*binariesHashArm64 = ")[^"]+(";)',
        rf"\g<1>{binaries_hash_arm}\g<2>",
        updated,
        "mole binariesHashArm64",
    )
    updated = replace_one(
        r'^(\s*binariesHashAmd64 = ")[^"]+(";)',
        rf"\g<1>{binaries_hash_amd}\g<2>",
        updated,
        "mole binariesHashAmd64",
    )

    MOLE_PATH.write_text(updated, encoding="utf-8")
    print(f"mole -> {version}")


def update_orcaslicer() -> None:
    latest_tag = get_latest_github_release("OrcaSlicer/OrcaSlicer")
    if not re.fullmatch(r"v\d+\.\d+\.\d+", latest_tag):
        raise UpdateError(f"Unexpected OrcaSlicer release tag: {latest_tag}")

    version = latest_tag[1:]
    original_text = ORCA_SLICER_BIN_PATH.read_text(encoding="utf-8")
    version_match = re.search(r'^\s*version = "([^"]+)";', original_text, re.MULTILINE)
    if not version_match:
        raise UpdateError(
            "Could not find OrcaSlicer version in pkgs/orca-slicer-bin.nix"
        )

    if version_match.group(1) == version:
        print(f"orcaslicer already at {version}")
        return

    src_url = (
        "https://github.com/OrcaSlicer/OrcaSlicer/releases/download/"
        f"{latest_tag}/OrcaSlicer_Mac_universal_V{version}.dmg"
    )
    src_hash = prefetch_sri(src_url, unpack=False)
    updated = replace_one(
        r'^(\s*version = ")[^"]+(";)',
        rf"\g<1>{version}\g<2>",
        original_text,
        "OrcaSlicer version",
    )
    updated = replace_one(
        r'^(\s*hash = ")[^"]+(";)',
        rf"\g<1>{src_hash}\g<2>",
        updated,
        "OrcaSlicer hash",
    )
    ORCA_SLICER_BIN_PATH.write_text(updated, encoding="utf-8")
    print(f"orcaslicer -> {version}")


def update_ramp() -> None:
    tags = get_tags("https://github.com/ramp-public/ramp-cli.git")
    latest_tag = select_latest_tag(tags, preferred_prefixes=("v",))
    if not latest_tag.startswith("v"):
        raise UpdateError(f"Unexpected Ramp tag format: {latest_tag}")

    version = latest_tag[1:]
    original_text = RAMP_CLI_PATH.read_text(encoding="utf-8")

    # Only update Ramp's own pins, not nested dependency versions or hashes.
    version_match = re.search(r'^  version = "([^"]+)";', original_text, re.MULTILINE)
    if not version_match:
        raise UpdateError("Could not find Ramp CLI version in pkgs/ramp-cli.nix")

    current_version = version_match.group(1)
    if current_version == version:
        print(f"ramp already at {version}")
        return

    src_url = (
        f"https://github.com/ramp-public/ramp-cli/archive/refs/tags/{latest_tag}.tar.gz"
    )
    src_hash = prefetch_sri(src_url)

    updated = replace_one(
        r'^(  version = ")[^"]+(";)',
        rf"\g<1>{version}\g<2>",
        original_text,
        "ramp version",
    )
    updated = replace_one(
        r'^(    hash = ")[^"]+(";)',
        rf"\g<1>{src_hash}\g<2>",
        updated,
        "ramp hash",
    )

    RAMP_CLI_PATH.write_text(updated, encoding="utf-8")
    print(f"ramp -> {version}")


def parse_args(argv: Sequence[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Update pinned tags and hashes.")
    parser.add_argument(
        "targets",
        nargs="+",
        choices=[
            "codex",
            "kicad",
            "freecad",
            "mole",
            "orcaslicer",
            "ramp",
            "zoo",
            "all",
        ],
        help="Targets to update.",
    )
    return parser.parse_args(argv)


def main(argv: Sequence[str]) -> int:
    args = parse_args(argv)
    targets = set(args.targets)
    update_all = "all" in targets
    if update_all:
        targets = {
            "codex",
            "kicad",
            "freecad",
            "mole",
            "orcaslicer",
            "ramp",
            "zoo",
        }

    # One transaction covers both artifact pins and the final dependency graph.
    # Restore the original bytes on failure, including any preexisting edits.
    original_files = {
        path: path.read_bytes()
        for path in (
            FLAKE_PATH,
            FLAKE_LOCK_PATH,
            CODEX_PATH,
            KICAD_BIN_PATH,
            FREECAD_BIN_PATH,
            MOLE_PATH,
            ORCA_SLICER_BIN_PATH,
            RAMP_CLI_PATH,
        )
    }
    succeeded = False
    try:
        lock_inputs: list[str] = []
        if "codex" in targets and update_codex():
            lock_inputs.append("codex")
        if "kicad" in targets:
            update_kicad()
        if "freecad" in targets:
            update_freecad()
        if "mole" in targets:
            update_mole()
        if "orcaslicer" in targets:
            update_orcaslicer()
        if "ramp" in targets:
            update_ramp()
        if "zoo" in targets:
            lock_inputs.extend(("zoo-cli", "rust-overlay"))
        if update_all or lock_inputs:
            # Resolve once before validation so both the vendor rebuild and
            # native CI exercise the graph that will be committed.
            result = run(
                [
                    "nix",
                    "flake",
                    "update",
                    *([] if update_all else lock_inputs),
                    "--option",
                    "warn-dirty",
                    "false",
                ],
                cwd=REPO_ROOT,
            )
            if result.stderr:
                print(result.stderr, file=sys.stderr, end="")
            print("flake inputs updated")
        if (
            "zoo" in targets
            and FLAKE_LOCK_PATH.read_bytes() != original_files[FLAKE_LOCK_PATH]
        ):
            validate_zoo_vendor()
        succeeded = True
    except UpdateError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1
    except subprocess.CalledProcessError as exc:
        detail = (exc.stderr or exc.stdout or str(exc)).strip()
        print(f"error: {detail}", file=sys.stderr)
        return 1
    except OSError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        print("error: interrupted", file=sys.stderr)
        return 130
    finally:
        if not succeeded:
            for path, contents in original_files.items():
                if not path.exists() or path.read_bytes() != contents:
                    path.write_bytes(contents)
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
