#!/bin/sh
# SPDX-License-Identifier: GPL-2.0
#
# 2026 turtle2a <354865938+turtle2a@users.noreply.github.com>
# Updates this xgs-octeon-linux checkout from GitHub (fast-forward only), reports what
# changed, download speed and whether a reboot is recommended, and reruns ./install.sh only
# if install-relevant files changed in the pulled commits.
#   ./xgs-repo-update.sh           pull + install if required
#   ./xgs-repo-update.sh --check   report only, no pull, no install
# install.sh needs root; the pull itself does not. Run the whole thing with sudo
# so both steps succeed in one shot.
set -eu
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cd "$SCRIPT_DIR"

command -v git >/dev/null 2>&1 || { echo "xgs-repo-update: git not found" >&2; exit 1; }
[ -d .git ] || { echo "xgs-repo-update: $SCRIPT_DIR is not a git checkout" >&2; exit 1; }

ver() { git describe --tags --always --dirty 2>/dev/null || git rev-parse --short HEAD; }

before=$(git rev-parse HEAD)
before_ver=$(ver)
echo "xgs-repo-update: current $before_ver"

t0=$(date +%s)
fetch_log=$(git fetch --progress origin 2>&1) || { echo "$fetch_log"; echo "xgs-repo-update: fetch failed" >&2; exit 1; }
t1=$(date +%s)
dt=$((t1 - t0))
[ "$dt" -gt 0 ] || dt=1

# Pull the "NNN.NN KiB/s" (or MiB/s) token out of git's own progress line, normalized to KiB/s.
speed_line=$(printf '%s\n' "$fetch_log" | grep -E 'Receiving objects' | tail -n 1)
speed_kibps=0
if [ -n "$speed_line" ]; then
	echo "xgs-repo-update: fetch: $speed_line (${dt}s elapsed)"
	tok=$(printf '%s\n' "$speed_line" | grep -oE '[0-9]+(\.[0-9]+)? (K|M)iB/s' | tail -n 1)
	if [ -n "$tok" ]; then
		num=$(printf '%s\n' "$tok" | awk '{print $1}')
		unit=$(printf '%s\n' "$tok" | sed -E 's/.*([KM])iB\/s/\1/')
		speed_kibps=$(awk -v n="$num" -v u="$unit" 'BEGIN { if (u == "M") printf "%.2f", n * 1024; else printf "%.2f", n }')
	fi
else
	echo "xgs-repo-update: fetch: nothing new to receive (${dt}s elapsed)"
fi
echo "xgs-repo-update: speed_kibps=$speed_kibps"

behind=$(git rev-list --count 'HEAD..@{u}' 2>/dev/null || echo 0)

if [ "${1:-}" = "--check" ]; then
	if [ "$behind" -gt 0 ]; then
		echo "xgs-repo-update: $behind commit(s) behind origin"
		echo "xgs-repo-update: changed files:"
		git diff --stat 'HEAD..@{u}'
	else
		echo "xgs-repo-update: up to date"
	fi
	exit 0
fi

if [ "$behind" -eq 0 ]; then
	echo "xgs-repo-update: up to date, nothing to pull"
	exit 0
fi

git merge --ff-only '@{u}'
after=$(git rev-parse HEAD)
after_ver=$(ver)
echo "xgs-repo-update: pulled $before_ver -> $after_ver ($behind commit(s))"

changed=$(git diff --name-only "$before" "$after")
echo "xgs-repo-update: files changed:"
echo "$changed" | sed 's/^/  /'
echo "xgs-repo-update: diffstat:"
git diff --shortstat "$before" "$after" | sed 's/^/  /'

install_relevant=0
reboot_relevant=0
if printf '%s\n' "$changed" | grep -Eq '^(driver/|octep/|modprobe\.d/|modules-load\.d/)'; then
	reboot_relevant=1
fi
if printf '%s\n' "$changed" | grep -Eq '^(driver/|octep/|install\.sh|modprobe\.d/|systemd/|sysctl\.d/|modules-load\.d/|kea/)'; then
	install_relevant=1
fi

if [ "$install_relevant" -eq 1 ]; then
	echo "xgs-repo-update: install-relevant files changed, running install.sh"
	if [ "$(id -u)" -eq 0 ]; then
		./install.sh --keep-ports
	else
		echo "xgs-repo-update: need root to run install.sh (re-run this script with sudo)" >&2
		exit 1
	fi
else
	echo "xgs-repo-update: no install-relevant changes, nothing to reinstall"
fi

if [ "$reboot_relevant" -eq 1 ]; then
	echo "xgs-repo-update: REBOOT_RECOMMENDED=1 (driver/module files changed; the loaded kernel module is the old build until reboot or a manual rmmod/insmod)"
else
	echo "xgs-repo-update: REBOOT_RECOMMENDED=0 (only scripts/config/docs changed, no reboot required)"
fi
