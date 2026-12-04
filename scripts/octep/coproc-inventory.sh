#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# 2026 turtle2a <354865938+turtle2a@users.noreply.github.com>
#
# Ask the coprocessor for its platform description (the "npu0.*" keys printed
# by its xgs-platform tool) and keep it in a file on the host.
#
# Usage: coproc-inventory.sh [output file]
set -eu

here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
dest=${1:-/var/lib/xgs-octeon/npu-platform.txt}

exec_tool=${NPU_RUN_SCRIPT:-}
for candidate in "$here/../xgs/coproc-exec.sh" /usr/local/xgs/linux/scripts/xgs/coproc-exec.sh; do
	[ -z "$exec_tool" ] || break
	[ -x "$candidate" ] && exec_tool=$candidate
done
[ -n "$exec_tool" ] || { echo "coproc-inventory: coproc-exec.sh not found" >&2; exit 1; }

mkdir -p "$(dirname "$dest")"
draft=$(mktemp "$dest.XXXXXX")
trap 'rm -f "$draft"' EXIT

reply=$("$exec_tool" 20 xgs-platform) || {
	echo "coproc-inventory: the coprocessor did not answer" >&2
	exit 1
}
printf '%s\n' "$reply" | grep '^npu0\.' >"$draft" || true
count=$(grep -c . "$draft" || true)
if [ "$count" -eq 0 ]; then
	echo "coproc-inventory: the answer held no npu0 keys" >&2
	exit 1
fi
chmod 0644 "$draft"
mv "$draft" "$dest"
echo "coproc-inventory: saved $count keys to $dest"
