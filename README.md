# global-nix

NixOS, nix-darwin and Home Manager configuration for `macinator`, `macmini`
(Apple Silicon) and `system76` (x86_64 Linux).

Usernames, paths and services are hard-coded for these machines. Adapt them before
using this configuration elsewhere. For a first Nix setup, start with a small
package flake before managing a whole host.

## Setup

Install Nix with the [Determinate installer](https://github.com/DeterminateSystems/nix-installer).
Run these commands from this checkout on the matching host.

On macOS, build and activate once to bootstrap `darwin-rebuild`:

```sh
nix build .#darwinConfigurations.macinator.system
sudo ./result/sw/bin/darwin-rebuild switch --flake .#macinator
```

For later rebuilds, use `sudo darwin-rebuild switch --flake .#macinator`.
Replace `macinator` with `macmini` for the mini.

On NixOS:

```sh
sudo nixos-rebuild switch --flake .#system76
```

`nix store gc` removes unused store paths.

Linux starts Tailscale automatically and applies the Tailscale SSH setting at
startup. A new machine still needs its initial `tailscale up` login and tailnet
policy permission for SSH.

Linux installs Ghostty and runs Rex and the agent worker as systemd user services,
with account-wide lingering so user services start at boot and survive logout.
The worker starts after Rex and the shared Codex daemon. Initialize its private
`~/.config/agent/config.toml` once with
`beep-boop init --coordinator …`
before starting the worker. Connection details and credentials stay outside Nix.
Check the worker with `systemctl --user status agent`.
Check Rex with `rex --autostart=false server status` or `systemctl --user status rex`.
Its own Tailscale node is named `system76-rex`. On first setup, follow the sign-in
link from `rex server status`; `rex server tailscale login` requests a new link.
Its pinned preview builds without a package token and stays out of the public cache.
On macOS, the `rex` launcher requires Rex.app or Rex Beta.app in `/Applications`
or `~/Applications`.
The macOS Agent service uses the system and Home Manager package environments
so provider backends resolve to the same pinned tools as interactive shells.
Home Manager starts the shared Codex daemon at login. After the first switch,
relaunch the desktop app when its current work finishes so it uses the same
private socket as Beep Boop. Phone access uses the host account’s Codex Remote
Control setting. If the old desktop process still owns that connection while the
daemon owns the chat, Remote Control can return HTTP 409 and iOS can report that
another session is using the chat.

System76 also provides wired pre-boot disk unlocking through OpenSSH in the
systemd initrd. It uses DHCP on Ethernet and port 2222, with the configured
YubiKey public key restricted to the disk-unlock prompt. Wi-Fi and Tailscale
start in the normal OS; no cable is required for local unlocking.

Before the first bootloader update with this configuration, generate a separate
initrd host key on Linux:

```sh
sudo install -d -m 0700 /etc/secrets/initrd
sudo ssh-keygen -t ed25519 -N '' -f /etc/secrets/initrd/ssh_host_ed25519_key
sudo nixos-rebuild boot --flake .#system76
```

Keep that private key outside Git. The bootloader injects it into the initrd on
the unencrypted boot partition, so it must be separate from normal SSH host keys.
After rebooting with Ethernet connected, use `ssh -t -p 2222 root@LAN_IP` from a
machine with the authorized key. Unlocking continues normal startup and ends the
initrd SSH connection.

The laptop profile installs Auto DND; the Mac Mini does not run it. Auto DND
watches the main work calendar and every editable calendar in the personal
account. It ignores all-day and canceled events, starts two minutes before a
meeting, and groups overlapping meetings. Calendar changes and wake events
reschedule the next boundary without repeatedly running Shortcuts.

Calendar selectors live in `~/.config/auto-dnd/config.json`, with `workCalendar`
and `personalAccount` fields. Provision this owner-only file separately; account
values never enter the Nix package or public configuration.

On a new laptop, sync the calendar accounts, allow Auto DND to read Calendars,
and accept the bundled `Auto DND Apply (Nix v2)` shortcut import. The shortcut
source ships with the Nix package; iCloud shortcut sync is optional. Shortcuts
only applies DND at a meeting boundary and preserves an already active Focus.
macOS owns the meeting's DND expiry. Use `auto-dnd --check` for a read-only
calendar check, or `auto-dnd --check-shortcut` to validate the actuator's event
lookup without changing Focus. A manual override is kept for the handled
meeting; a subsequently added meeting can request DND at its next boundary.

## Checks and updates

```sh
just ci          # Formatting, lint and tool tests
just eval        # Evaluate all platforms without building packages or updating the lockfile
just test-tools  # Tool tests only
just check-codex # Build Codex and check its daemon lifecycle in a temporary home
just update-pins # Refresh artifact pins and all flake inputs; validate Zoo's vendor tree
```

Individual updates: `just update-codex`, `just update-kicad`,
`just update-freecad`, `just update-mole`, `just update-orcaslicer`,
`just update-ramp` and `just update-zoo`. The Zoo update also refreshes its Rust
toolchain. Failed pin, lock or vendor validation restores the original pin and
lockfile contents, including local edits. `nix flake update` refreshes flake
inputs alone.

The Mac laptop includes FreeCAD and LibreDWG for editing CAD drawings. Run
`freecad drawing.dwg` or `freecad drawing.FCStd`; the launcher supplies the DWG
converter automatically. To install them without a host rebuild, run
`nix profile install .#freecad .#libredwg`.

`just update-flakes-all` also commits and pushes lockfile updates in the sibling
`../dotfiles` and `../vim` clones before updating this checkout. Use it only when
those pushes are intended. See the [justfile](justfile) for all tasks.

[CI](.github/workflows/nix.yml) builds Linux Home Manager and both macOS hosts.
On `main`, CI publishes the HA and Zoo CLIs (`ci-cli-cache`) before building the
rest of `packages.<system>.ci-cache`. Only this package closure belongs in the
public cache. Never publish host generations, Home Manager generations or the
whole store. macOS CI checks both uploads for host configuration.

The [daily check](.github/workflows/refresh-cache.yml) probes Cachix at 09:23 UTC
for both cache roots, the HA and Zoo CLIs, Beep Boop, GWS, Switchboard and Codex
on both platforms. A missing output triggers the normal `main` build. A warm
cache needs no rebuild. A network or service error fails the check instead.

The [dependency updater](.github/workflows/weekly-updates.yml) runs at 17:17 UTC
on days 1, 4, 7, etc. of each month. Updates on `automation/weekly-updates` merge
after all three CI jobs pass against the current base; they never deploy a host.
If `main` changes during CI, rebase and rerun. Unmerged human repairs block the
next generated refresh. The updater App needs Contents and Pull requests write
access, `DEPENDENCY_APP_CLIENT_ID` and `DEPENDENCY_APP_PRIVATE_KEY`; keep its key
in 1Password and the Actions secret.

Codex uses the complete upstream release archives. The Nix pin controls the CLI;
the daemon installed in the user's Codex home manages its own updates.

Run `disktree PATH` or `nix run .#disktree -- PATH` to scan a directory.
macOS also gets `Disktree.app`, but mount discovery and Trash handling still use
upstream's Linux conventions. `phone` requires separate local setup through the
[Switchboard phone guide](https://github.com/jessfraz/switchboard/blob/main/docs/phone.md).
Keep provider credentials and transcript keys outside Nix and Git.

`chrome-control --user-data-dir PATH --port 9222` recovers unattended native
debugging in an existing nondefault macOS Chrome data root. It reuses a working
connection or quits Chrome normally and restores its session with the debugging
flag. Unsaved work can cancel the restart; Chrome is never force-killed. The data
root must already exist. No accounts, credentials, or website settings belong in
Nix.

## Home Assistant API CLIs

The shared package set includes `ha-shop`, `haas-stats`,
`ha-packages`, `ha-maintenance`, `ha-filevault`,
`ha-downloads`, `ha-closet`, `ha-utilities`, `ha-mail`, and `ha-property`, built by
their owning repositories. Use `--help` for commands and connection options.
FileVault and Downloads expose read-only status. Credentials stay outside Nix
and Git.

For a shop instance, select that instance's credentials and run
`ha-shop --transport home-assistant list`. To inspect or extend a private
collector file, use `haas-stats --config collector.toml machines list` or
`haas-stats --config collector.toml machines add --help`. Neither enrollment
command talks to a controller.

Use the selected Home Assistant credential for native integration access:

```sh
fetch-home-assistant -- ha-packages --transport home-assistant system
fetch-home-assistant -- ha-maintenance --transport home-assistant health
fetch-home-assistant -- ha-filevault --transport home-assistant status
fetch-home-assistant -- ha-downloads --transport home-assistant status
fetch-home-assistant -- ha-mail --transport home-assistant health
fetch-home-assistant -- ha-utilities --transport home-assistant summary
fetch-home-assistant -- ha-property --transport home-assistant summary
```

To install just these tools without activating unrelated host changes:

```sh
nix profile install .#ha-shop .#haas-stats
nix profile install .#ha-packages .#ha-maintenance .#ha-filevault .#ha-downloads
nix profile install .#ha-closet .#ha-utilities .#ha-mail .#ha-property
```

## Credentials

`with-credentials PROFILE -- COMMAND` resolves credentials before starting a child
command and preserves its exit status. It works in scripts and GUI jobs too.
The `ssh` profile preserves a reachable inherited `SSH_AUTH_SOCK`; when it is
missing or stale, it restores the configured GPG agent socket.

```sh
with-credentials axiom -- axiom query "['corp-kubernetes'] | take 5"
fetch-axiom-key axiom query "['corp-kubernetes'] | take 5"
with-credentials google.personal -- gws gmail users getProfile --params '{"userId":"me"}'
with-credentials ssh -- git fetch origin
with-credentials op.personal -- op item list --categories Login --format json
with-credentials --doctor
```

With no command, the `fetch-*` shell functions export into the current shell.
Home Manager loads them in Bash and managed Zsh. In an existing or unmanaged shell:

```sh
source "${XDG_CONFIG_HOME:-$HOME/.config}/with-credentials/shell.sh"
```

Bare GitHub helpers also update `.netrc` and Nix's GitHub access token.
`vault-login` uses OIDC and retains `VAULT_ADDR` in the shell.
Prefer `zoo-prod`, `zoo-dev`, `easypost-live` or `easypost-test` when one credential
is enough. Profile mappings are in [credentials.nix](home/programs/credentials.nix).

Configured provider namespaces use Switchboard. Add `--draft` before the profile
to prepare a write, or `--apply` to approve and execute it. Exit 70 means the write
outcome is uncertain: reconcile it before retrying.

`op.AUTH_PROFILE` runs read-only 1Password CLI commands with that configured
service account. The agent chooses the vault, item and fields at runtime;
websites need no Nix entries. Only the CLI receives its bootstrap token, and
lookup failures stop without desktop fallback. Supported commands are `read`,
`item get/list/ls`, `item template get`, `vault get/list/ls` and `whoami`, with flags
after the command.
Capture successful CLI stdout privately inside the consuming script; failed CLI
output and any response containing its bootstrap token are withheld. Never
print returned credentials in routine output or save them in Git. This route
does not depend on website profiles or Switchboard namespace discovery.

For an authorized host update, select the machine by name:

```sh
with-credentials --rebuild-host macmini
with-credentials --rebuild-host system76
```

Run the Mac Mini command locally as `minitron` through its existing Rex
connection. Run the System76 command on a personal credential host with
Tailscale SSH access to the fully qualified System76 address in its machine
login. The SSH client verifies the node’s advertised host key.
Each command resolves this repository’s `main` through `github.personal`,
prints its exact commit, and activates that revision with the host’s native
rebuild tool. Only the standard login password is supplied to `sudo` on the
target. The 1Password service account stays on the initiating host. After an
interrupted switch, compare the active system path on the target with the
build for the printed commit. A match confirms activation even if the SSH
client lost the final exit status.

In the Mini’s Rex session set
`output=darwinConfigurations.macmini.system.outPath`. In the System76
Tailscale SSH session use
`output=nixosConfigurations.system76.config.system.build.toplevel.outPath`.
Then compare the selected output with the active system on that host:

```sh
revision='REPLACE_WITH_PRINTED_COMMIT'
expected=$(nix eval --raw "github:jessfraz/global-nix/${revision}#${output}") &&
  test "$(readlink -f /run/current-system)" = "$expected" &&
  echo "Active system matches $revision"
```

Carrier API credentials have a separate write command:
`with-credentials --apply --store-carrier-api ups op.personal`.
Pipe JSON with `client_id`, `client_secret` and optional `account_number`;
`{}` initializes an empty record. `fedex` and `usps` are also supported. Only
dedicated API items in the configured vault can change; website logins stay
untouched. An uncertain write requires verified readback, not a blind retry.

Provision scoped 1Password access separately. Store the `personal` service-account
token at `~/.config/agent-credentials/personal.token` (under `XDG_CONFIG_HOME` when
set). Its directory must be owned by the current user with mode `0700`; the token
must be a regular, user-owned file with mode `0600` or `0400`. Missing tokens,
symlinks and invalid permissions fail without desktop fallback. Verify read-only
vault grants before enabling a profile. Carrier storage additionally needs
provider-granted write access to its configured vault; the helper does not add
grants or change service accounts. Never export the token globally or put it
in Nix, Git or logs.

Rotate the token by atomically replacing its file. Revoke the service account and
remove the file to disable access; revoke provider sessions and clear persistent
files such as `.netrc` separately. These permissions do not isolate processes
running as the same OS user. SSH still needs the YubiKey, PIN or touch where
required. Doctor checks configuration and socket health without reading secrets;
it does not prove remote authorization.

## Cleanup

`git cleanup` refreshes the remote base, fast-forwards the local base and removes
the current clean, merged branch or linked worktree. `gcleanup` also returns the
shell to the primary clone. On the base branch, cleanup only refreshes it.

Preview and review a saved plan before executing it. Keep it outside the target:

```sh
git cleanup --plan > /tmp/cleanup-plan.json
git cleanup --execute /tmp/cleanup-plan.json
```

Execution rechecks refs, merge evidence and local files. Missing remote branches
do not prove a merge. Ignored build output may be deleted with a linked worktree;
other ignored files block removal. Local changes are never discarded. `--force`
waives only the merge check and must be repeated when executing a force plan.
Submodule Git stores are retained under `cleanup-submodules/`; inspect the archive
named in the receipt before deleting it. `--no-gc` skips Git garbage collection.

`cleanup --dry-run` previews inactive build-cache removal and the merged Codex
worktree sweep. `cleanup-worktrees --dry-run` saves just worktree plans under
`$XDG_STATE_HOME/cleanup` (default `~/.local/state/cleanup`);
`cleanup-worktrees --execute DIRECTORY` executes reviewed plans. Busy, dirty,
locked or unverifiable worktrees are skipped. Sweeps retain primary clones and
their submodule checkouts. Removing a finished linked worktree also removes its
checked-out submodules.
Use existing home clones for normal work, or `wknew <branch>` for a sibling
worktree. See [git-cleanup](scripts/git-cleanup) and
[cleanup-worktrees.py](scripts/cleanup-worktrees.py) for options and refusal rules.

## Mac mini services

### Tailscale

The system `tailscaled` LaunchDaemon and
[reconciliation job](hosts/darwin/tailscale-home-server.nix) run after FileVault
unlock, before desktop login. A cold boot still needs the initial FileVault
password over LAN SSH.

For a handover from the GUI client, keep an independent management connection and
a timed rollback. The clients have separate login state but share routing; a
Tailscale ping alone does not prove SSH or Screen Sharing works.

1. Pause reconciliation with `sudo launchctl bootout system/org.nixos.tailscale-home-server`.
   Enroll the daemon with a `tag:home-server` auth key outside Nix and Git, a
   temporary hostname and `--socket=/var/run/tailscaled.socket`. Keep
   `--accept-dns=false` and `--accept-routes=false` during the overlap.
2. Disconnect the GUI VPN, then run
   `sudo launchctl kickstart -k system/com.tailscale.tailscaled` to recreate routes.
   Test fresh SSH and Screen Sharing connections through the daemon's own IP.
   If they fail, run `sudo tailscale --socket=/var/run/tailscaled.socket down`
   before reconnecting with `/Applications/Tailscale.app/Contents/MacOS/Tailscale up`.
3. Once verified, keep the GUI disconnected and disable its login item. Stop the
   old user job if loaded with
   `sudo launchctl bootout gui/$(id -u minitron)/org.nixos.tailscale-home-server`.
   Free the final `macmini` name, then resume reconciliation with
   `sudo launchctl bootstrap system /Library/LaunchDaemons/org.nixos.tailscale-home-server.plist`.
   Verify the name, tag, approved routes and Service hosts before retiring the old
   node. Preserve daemon state on rebuilds.

Check the client with `sudo tailscale --socket=/var/run/tailscaled.socket status`
and its job with `sudo launchctl print system/com.tailscale.tailscaled`.
Reconciliation logs are in `/Library/Logs/tailscale-home-server.{log,err}`.
Verify daemon access before a reboot or logout.

### ZNC

[ZNC](hosts/darwin/containers/znc.nix) keeps state in `~/.local/state/znc` on the
native filesystem. Do not put this mutable bind mount on exFAT. Before migrating,
make a private, checksum-verified backup of all state, including encryption
material and saved buffers. Copy and verify it, then change only ZNC's bind mount
during a planned interruption. Activation does not migrate data or create an
empty configuration.

Container port 6697 is published without TLS only at `127.0.0.1:12345`.
Tailscale terminates TLS on port 443. Define `svc:irc` with `tcp:443` in the
tailnet control plane and approve macmini as its service host; local Serve
configuration alone does not publish its DNS name. Keep existing access rules;
Funnel is unnecessary.

Before startup, verified AppleDouble metadata in savebuff directories moves to
`.appledouble-savebuff`. Preserve it: ZNC 1.8 otherwise mistakes it for encrypted
buffers and stops loading valid buffers. Saved buffers and encryption settings
are left intact.
