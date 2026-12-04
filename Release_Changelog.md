# Release Changelog

2026 turtle2a &lt;354865938+turtle2a@users.noreply.github.com&gt;

Newest entries first. Release-level changes only; development detail lives elsewhere.

## v1.04-alpha

- `uninstall.sh` now removes the NetworkManager profiles of the `octep` ports, so no stored LAN addresses are left behind; `install.sh` sets them up again.

## v1.03-alpha

- Added `xgs-repo-update.sh` at the repo root: a git fetch/merge (fast-forward only) pull-and-install script. Run `./xgs-repo-update.sh` (plain, no sudo) to check/pull, or `--check` to report only; it reruns `install.sh` under sudo only when install-relevant files changed.
- Any fresh `git clone` of this repo already has it, with nothing extra to set up.
