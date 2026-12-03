"""Create a GitHub App-signed commit from the index without moving a remote ref."""

import base64
import json
import os
import subprocess
import sys


def git(*args: str) -> bytes:
    return subprocess.check_output(["git", *args])


def git_api(path: str, **fields: object) -> dict:
    endpoint = f"repos/{os.environ['GITHUB_REPOSITORY']}/{path}"
    command = ["gh", "api", endpoint]
    payload = None
    if fields:
        command.extend(["--input", "-"])
        payload = json.dumps(fields).encode()
    return json.loads(subprocess.check_output(command, input=payload))


def signed_commit(message: str, bot: str) -> None:
    parent = git("rev-parse", "HEAD").decode().strip()
    staged_tree = git("write-tree").decode().strip()
    changes = git(
        "diff-index", "--cached", "--raw", "--no-abbrev", "--no-renames", "-z", parent
    ).split(b"\0")
    entries = []
    for header, filename in zip(changes[:-1:2], changes[1::2], strict=True):
        old_mode, new_mode, _, object_id, status = header[1:].decode().split()
        deleted = status == "D"
        mode = old_mode if deleted else new_mode
        kind = "commit" if mode == "160000" else "blob"
        if not deleted and kind == "blob":
            content = base64.b64encode(git("cat-file", "blob", object_id)).decode()
            git_api("git/blobs", encoding="base64", content=content)
        entries.append(
            {
                "path": filename.decode(),
                "mode": mode,
                "type": kind,
                "sha": None if deleted else object_id,
            }
        )

    base_tree = git("rev-parse", f"{parent}^{{tree}}").decode().strip()
    tree = git_api("git/trees", base_tree=base_tree, tree=entries)
    if tree["sha"] != staged_tree:
        raise SystemExit("GitHub tree differs from the staged index; not publishing")

    # GitHub signs for the installation only if author and committer are omitted.
    commit = git_api("git/commits", message=message, tree=staged_tree, parents=[parent])
    sha = commit["sha"]
    observed = git_api(f"commits/{sha}")
    details = observed["commit"]
    if not (
        observed["sha"] == sha
        and (observed["author"] or {}).get("login") == bot
        and details["verification"]["verified"] is True
        and details["tree"]["sha"] == staged_tree
        and [entry["sha"] for entry in observed["parents"]] == [parent]
    ):
        raise SystemExit("GitHub did not confirm the signed bot commit; not publishing")

    # Leave publication to the caller's guarded Git push, not a REST ref update.
    git("fetch", "--no-tags", "origin", sha)
    git("update-ref", "HEAD", sha, parent)


if __name__ == "__main__":
    signed_commit(*sys.argv[1:])
