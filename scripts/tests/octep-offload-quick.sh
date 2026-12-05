#!/bin/sh
# SPDX-License-Identifier: GPL-2.0
#
# 2026 turtle2a <354865938+turtle2a@users.noreply.github.com>
# Quick offload verdict: no packet captures, a few NPU counter samples over the window.
# Usage: sudo octep-offload-quick.sh [seconds=30] [samples=3] [on|off]
# Offload must already be on (it is after boot). Start iperf on the LAN client when READY shows.
# Prints host CPU per sample and the NPU's own CPU load for the window.
# Env: OCTEP_FT_VERDICT (2), OCTEP_FT_BRCTL (15). Never touches enp2s0. Run takes seconds + a few.
SECS=${1:-30}
N=${2:-3}
DEV=${OCTEP_DEVICE_SYSFS:-/sys/bus/pci/devices/0000:01:00.0}
P=/sys/module/octep/parameters
case "$SECS$N" in '' | *[!0-9]*) echo "usage: $0 [seconds] [samples]" >&2; exit 2 ;; esac
[ "$N" -ge 1 ] && [ "$SECS" -ge "$N" ] || { echo "need samples >= 1 and seconds >= samples" >&2; exit 2; }

# Third argument "off": measure the host path with offload switched off (for the on/off comparison).
EXPECT=${3:-on}
case "$EXPECT" in on | off) ;; *) echo "usage: $0 [seconds] [samples] [on|off]" >&2; exit 2 ;; esac
case "$EXPECT:$(cat "$DEV/offload" 2>/dev/null)" in
on:*requested=on*acknowledged=yes*) ;;
off:*requested=off*) ;;
on:*) echo "FAIL: offload is not on: $(cat "$DEV/offload" 2>&1)  (to measure the host path, add: off)" >&2; exit 1 ;;
*) echo "FAIL: asked for the off measurement but offload is: $(cat "$DEV/offload" 2>&1)" >&2; exit 1 ;;
esac
[ "$EXPECT" = off ] || [ "$(cat $P/flow_offload 2>/dev/null)" = Y ] || { echo "FAIL: flow_offload is not Y" >&2; exit 1; }
echo "${OCTEP_FT_VERDICT:-2}" >$P/ft_verdict
echo "${OCTEP_FT_BRCTL:-15}" >$P/ft_brctl
echo "octep-offload-quick v4 (host CPU and NPU CPU per sample; expecting offload $EXPECT)"
echo "settings: $(cat "$DEV/offload")"
echo "          verdict=$(cat $P/ft_verdict) brctl=$(cat $P/ft_brctl) action=$(cat $P/ft_mflow_action) nhop_iface_base=$(cat $P/ft_nhop_iface_base 2>/dev/null) guard_ms=$(cat $P/ft_guard_ms)"

# -> "rx_wire wire_to_wire rx_kn mflow_not_active"
snap() { awk -F= '$1==0{a=$2} $1==2{b=$2} $1==3{c=$2} $1==59{d=$2} END{print a+0, b+0, c+0, d+0}' "$DEV/rpc_sys_counters"; }
# Host CPU between two /proc/stat copies -> "all-cores% busiest-core% cpuN"
T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT
hostcpu() {
	awk 'NR==FNR{b[$1]=$2+$3+$4+$7+$8+$9; t[$1]=$2+$3+$4+$5+$6+$7+$8+$9; next}
	     /^cpu/{db=$2+$3+$4+$7+$8+$9-b[$1]; dt=$2+$3+$4+$5+$6+$7+$8+$9-t[$1]; if (dt<=0) next; p=db*100/dt
	            if ($1=="cpu") all=p; else if (p>=mx) {mx=p; who=$1}}
	     END{printf "%d %d %s\n", all, mx, who}' "$1" "$2"
}
# NPU's own CPU counters (its Linux side), read through the coprocessor console; "busy total" or empty.
CX=${0%/*}/../xgs/coproc-exec.sh
npucpu() {
	[ -x "$CX" ] || return 0
	timeout 12 "$CX" 8 'head -n 1 /proc/stat' 2>/dev/null |
		awk '$1=="cpu"{print $2+$3+$4+$7+$8+$9, $2+$3+$4+$5+$6+$7+$8+$9; exit}'
}

STEP=$((SECS / N))
npupct() { # "busy total" before, "busy total" after -> NN% or n/a
	[ $# -eq 4 ] && [ $(($4 - $2)) -gt 0 ] && echo "$((($3 - $1) * 100 / ($4 - $2)))%" || echo "n/a"
}
set -- $(snap); w0=$1; f0=$2; k0=$3; m0=$4; W=$w0; F=$f0; K=$k0; M=$m0
NP0=$(npucpu); NPP=$NP0
cat /proc/stat >"$T/c0"; cp "$T/c0" "$T/prev"
START=$(date +%s); TP=$START
echo "READY: start iperf on the LAN client now (${SECS}s, $N samples)"
i=1
while [ "$i" -le "$N" ]; do
	left=$((START + i * STEP - $(date +%s))); [ "$left" -gt 0 ] && sleep "$left"
	set -- $(snap); now=$(date +%s); el=$((now - TP)); [ "$el" -gt 0 ] || el=1; TP=$now
	dw=$(($1 - W)); df=$(($2 - F)); dk=$(($3 - K)); W=$1; F=$2; K=$3; M=$4
	[ "$dw" -gt 0 ] && pc=$((df * 100 / dw)) || pc=0
	cat /proc/stat >"$T/now"; set -- $(hostcpu "$T/prev" "$T/now"); cp "$T/now" "$T/prev"
	NPN=$(npucpu); nl=$(npupct $NPP $NPN); NPP=$NPN
	echo "sample $i/$N (+$((now - START))s): HOST CPU $1% (busiest core $3 $2%)  |  NPU CPU $nl  |  packets/s wire=$((dw / el)) via_npu=$((df / el)) via_host=$((dk / el))"
	i=$((i + 1))
done
set -- $(hostcpu "$T/c0" "$T/prev"); hall=$1; hmax=$2; hwho=$3
npu=$(npupct $NP0 $NPP)
tw=$((W - w0)); tf=$((F - f0)); tk=$((K - k0))
[ "$tw" -gt 0 ] && share=$((tf * 100 / tw)) || share=0
echo "LOAD over the window: HOST CPU ${hall}% (busiest core $hwho ${hmax}%)  |  NPU CPU $npu"
echo "packets: wire=$tw via_npu=$tf via_host=$tk"
echo "events: $(dmesg | grep -c 'ft: offloaded conn') offloaded, $(dmesg | grep -c 'ft: guard:') guard releases since boot"
if [ "$tw" -lt $((SECS * 1000)) ]; then
	echo "VERDICT: NO TRAFFIC (under 1000 packets/s seen; was iperf started?)"; exit 3
elif [ "$EXPECT" = off ]; then
	if [ "$share" -lt 1 ]; then echo "VERDICT: OFF CONFIRMED - host carried the traffic (NPU forwarded ${share}%)"; exit 0; fi
	echo "VERDICT: FAIL - offload is off but the NPU still forwarded ${share}%"; exit 1
elif [ "$share" -ge 90 ]; then
	echo "VERDICT: PASS - NPU forwarded ${share}% of wire packets"; exit 0
elif [ "$share" -ge 10 ]; then
	echo "VERDICT: PARTIAL - NPU forwarded ${share}% (offload came and went)"; exit 1
else
	echo "VERDICT: FAIL - host path (NPU forwarded ${share}%)"; exit 1
fi
