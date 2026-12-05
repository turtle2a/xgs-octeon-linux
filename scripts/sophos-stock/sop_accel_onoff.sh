#!/bin/sh
# SPDX-License-Identifier: GPL-2.0
#
# 2026 turtle2a <354865938+turtle2a@users.noreply.github.com>
# XGS 2300: one performance run with firewall acceleration in its CURRENT state.
# Run it once per state (the toggle itself is typed by hand on the device console):
#   /bin/sh /tmp/sop_accel_onoff.sh on      (as booted: acceleration enabled)
#   device console: system firewall-acceleration disable
#   /bin/sh /tmp/sop_accel_onoff.sh off
#   device console: system firewall-acceleration enable
#   /bin/sh /tmp/sop_accel_onoff.sh on2
# Each run: snapshot, you start a 30 s iperf from the LAN client, it samples for SECS seconds
# (flow tables every 5 s), snapshot, then prints host CPU for the window. /proc/net/fp_telemetry
# resets when read, so the path split is taken from the worker_sys_cnt counters in the file.
# Read-only; writes only /tmp/sop_accel_<label>.txt. Comparing the cmd- counters of two
# files shows which NPU commands the toggle sent.
# No `command` builtin on this /bin/sh: do not use it.
L=${1:-run}
SECS=${SECS:-25}
PORT=${PORT:-5201}
OUT=/tmp/sop_accel_$L.txt
DBG=/sys/kernel/debug

state() {
	echo "## $1 up=$(cat /proc/uptime)"
	echo "offload_mode=$(cat /proc/sys/net/netfilter/sfos/sp/offload_mode 2>&1)"
	for p in /sys/module/usfp_firewall/parameters/* /sys/module/sp2fp/parameters/*; do
		[ -f "$p" ] && echo "$p=$(cat "$p" 2>&1)"
	done
	echo "-- rpc_provider stats"; cat "$DBG/rpc_provider/stats" 2>&1
	echo "-- fp_telemetry"; cat /proc/net/fp_telemetry 2>&1
	echo "-- worker_sys_cnt"; cat "$DBG/usfp/table/worker_sys_cnt" 2>&1
	echo "-- mflow ACTIVE count: $(grep -c 'State      : ACTIVE' "$DBG/usfp/table/mflow" 2>&1)"
	echo "-- lsmod"; lsmod | grep -i -E "octeon|octnic|mv_|pport|mgmt_net|usfp|sp2fp"
	echo "-- cpu"; head -1 /proc/stat
}

flows() {
	echo "## flows up=$(cat /proc/uptime)"
	echo "-- mflow entries with port $PORT"
	awk -v p="$PORT" '/^Entry index:/{if (b ~ p) printf "%s", b; b=""} {b = b $0 "\n"} END{if (b ~ p) printf "%s", b}' "$DBG/usfp/table/mflow" 2>&1 | head -200
	echo "-- conn (head)"; head -c 6000 "$DBG/usfp/table/conn" 2>&1
	echo "-- nhop (head)"; head -c 2000 "$DBG/usfp/table/nhop" 2>&1
	echo "-- counters"; grep -E "RX_WIRE|TX_WIRE|WIRE_TO_WIRE|RX_KN|TX_KN|MFLOW_NOT|NON_ACCEL|NHOP" "$DBG/usfp/table/worker_sys_cnt" 2>&1
}

cpu() { # -> "busy total" jiffies
	read -r _ u n s i w q sq st _ < /proc/stat
	echo "$((u + n + s + q + sq + st)) $((u + n + s + i + w + q + sq + st))"
}

{
echo "### sop_accel_onoff label=$L $(date) $(uname -r)"
echo "-- luid (head)"; head -40 "$DBG/usfp/table/luid" 2>&1
echo "-- platform_info"; cat "$DBG/usfp/table/platform_info" 2>&1
state BEFORE
} > "$OUT" 2>&1

set -- $(cpu); cb0=$1; ct0=$2
echo "label=$L offload_mode=$(cat /proc/sys/net/netfilter/sfos/sp/offload_mode 2>&1)"
echo "Start a 30 s iperf from the LAN client NOW, then press Enter here straight away."
read -r _ < /dev/tty
t=0
while [ "$t" -lt "$SECS" ]; do
	sleep 5; t=$((t + 5))
	flows >> "$OUT" 2>&1
done
set -- $(cpu); cb1=$1; ct1=$2

{
state AFTER
echo "-- dmesg octeon|usfp|sp2fp|npu|accel|flow (last 50)"
dmesg | grep -i "octeon\|usfp\|sp2fp\|npu\|accel\|flow" | tail -50
cb=$((cb1 - cb0)); ct=$((ct1 - ct0)); [ "$ct" -gt 0 ] || ct=1
echo "### SUMMARY label=$L window=${SECS}s (path split: compare the worker_sys_cnt blocks BEFORE and AFTER)"
echo "host cpu busy  : $((cb * 100 / ct))%"
} >> "$OUT" 2>&1
tail -2 "$OUT"
echo "wrote $OUT"
