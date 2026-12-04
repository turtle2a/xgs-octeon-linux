#!/bin/sh
# SPDX-License-Identifier: GPL-2.0
#
# 2026 turtle2a <354865938+turtle2a@users.noreply.github.com>
#
# Run one shell command on the appliance's coprocessor and print what it wrote.
#
# Usage: coproc-exec.sh <seconds> <command>
#   <seconds>  how long the command may take
#
# Two ways in, tried in this order:
#   1. ssh over the management network, when NPU_MGMT_IF names its interface
#      and the coprocessor answers there;
#   2. the coprocessor's serial console (NPU_CONSOLE, default /dev/ttyS2).
#
# Settings (environment): NPU_MGMT_IF, NPU_HOST_ADDR, NPU_LINK_PEER,
# NPU_CONSOLE, NPU_CONSOLE_LOCK.
set -eu

me=coproc-exec
local_ip=${NPU_HOST_ADDR:-169.254.254.1}
peer_ip=${NPU_LINK_PEER:-169.254.254.2}
tty=${NPU_CONSOLE:-/dev/ttyS2}
lockfile=${NPU_CONSOLE_LOCK:-/run/lock/xgs-npu-console.lock}

die() { echo "$me: $2" >&2; exit "$1"; }
usage() { die 64 "usage: coproc-exec.sh <seconds> <command>"; }

[ $# -ge 2 ] || usage
limit=$1
remote_cmd=$2
case $limit in ''|*[!0-9]*) usage ;; esac
[ -n "$remote_cmd" ] || usage

# ---- 1. management network -------------------------------------------------
# $1 = connect timeout in seconds, $2 = command
by_ssh() {
	ssh -b "$local_ip" -o BatchMode=yes -o StrictHostKeyChecking=accept-new \
		-o ConnectTimeout="$1" "root@$peer_ip" "$2"
}
if [ -n "${NPU_MGMT_IF:-}" ] && [ -d "/sys/class/net/$NPU_MGMT_IF" ] &&
   command -v ssh >/dev/null 2>&1; then
	if by_ssh 3 true >/dev/null 2>&1; then
		# the remote side ends the command; timeout only guards a dead link
		if command -v timeout >/dev/null 2>&1; then
			exec timeout "$((limit + 10))" ssh -b "$local_ip" -o BatchMode=yes \
				-o StrictHostKeyChecking=accept-new -o ConnectTimeout=8 \
				"root@$peer_ip" "$remote_cmd"
		fi
		by_ssh 8 "$remote_cmd"
		exit $?
	fi
fi

# ---- 2. serial console -----------------------------------------------------
[ -n "$tty" ] || die 1 "no serial device set; set NPU_CONSOLE (for example /dev/ttyS2)"
[ -c "$tty" ] || die 1 "$tty is not a serial device; check which UART the coprocessor console is on"
command -v flock >/dev/null 2>&1 || die 1 "flock is required"

capture=$(mktemp "${TMPDIR:-/tmp}/coproc-exec.XXXXXX")
listener=
finish() {
	[ -z "$listener" ] || { kill "$listener" 2>/dev/null; wait "$listener" 2>/dev/null; } || true
	rm -f "$capture"
}
trap finish EXIT
trap 'exit 130' HUP INT TERM

exec 8>"$lockfile"
flock -w 5 8 || die 75 "the coprocessor console is in use by another command"

# what the console has printed so far, without carriage returns and colour codes
seen() { tr -d '\r' <"$capture" | sed -E 's/\x1b\[[0-9;?]*[A-Za-z]//g'; }
send() { printf '%s\r' "$1" >"$tty"; }
last_line() { seen | awk 'NF { l = $0 } END { print l }'; }

stty -F "$tty" 115200 raw -echo
timeout "$((limit + 15))" cat "$tty" >"$capture" 2>/dev/null &
listener=$!

sleep 1
send ""
sleep 1
case $(last_line) in
*login:*)
	send root
	sleep 2
	case $(last_line) in *assword*) send ""; sleep 2 ;; esac
	;;
*'#'*) ;;
*) die 1 "the coprocessor console shows neither a login nor a shell prompt; nothing was sent" ;;
esac

# The two halves of each mark are joined by the remote shell, so the echo of
# the typed line can never be taken for the mark itself.
tag="xgsrun$$"
send "printf '%s%s\\n' $tag :open; $remote_cmd; printf '%s%s\\n' $tag :shut"

waited=0
until seen | grep -q "^$tag:shut\$"; do
	[ "$waited" -lt "$limit" ] || die 1 "the coprocessor did not finish the command within ${limit}s"
	sleep 1
	waited=$((waited + 1))
done
seen | sed -n "/^$tag:open\$/,/^$tag:shut\$/p" | sed '1d;$d'
