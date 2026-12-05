#!/bin/sh
# SPDX-License-Identifier: GPL-2.0
#
# 2026 turtle2a <354865938+turtle2a@users.noreply.github.com>
# XGS 2300 (OCTEON) version of the XGS126 sop_rx_steering_capture.sh.
# Run as root in the SFOS advanced shell on a WORKING Sophos boot.
# Read-only: records what the NPU side looks like while traffic works.
# Differences from the XGS126 script: finds the OCTEON by vendor 0x177d, uses the 2300 module
# and interface names, and does NOT read BARs through /dev/mem or touch
# /proc/Octeon0/{csrreg,read_csr,configreg,iq_perf}.
# Output: /tmp/sop_rx_capture.txt  (copy it back to lill1)
# No `command` builtin on this /bin/sh: do not use it.
OUT=/tmp/sop_rx_capture.txt
DBG=/sys/kernel/debug
DEV=$(for d in /sys/bus/pci/devices/*; do
	[ "$(cat $d/vendor)" = 0x177d ] && echo $d
done | head -1)
BDF=${DEV##*/}
{
echo "== date/uname"; date; uname -r; cat /proc/uptime
echo "== device $DEV"; ls -l "$DEV" | head -30
echo "== resource (BAR start/end/flags)"; cat "$DEV/resource" 2>&1 | head -8
echo "== /proc/iomem (near device)"; grep -i -E "177d|octeon|$BDF" -A2 -B2 /proc/iomem 2>&1
echo "== lspci -vvv -xxxx (config space, BARs, caps, MSI-X table size)"
lspci -vvv -xxxx -s "$BDF" 2>&1
echo "== interrupts (octeon|oct|rpc)"; grep -i -E "octeon|oct|rpc|usfp" /proc/interrupts
echo "== lsmod (npu transport, ports, acceleration)"
lsmod | grep -i -E "octeon|octnic|mv_|pport|mgmt_net|usfp|sp2fp|rpc|nwa|ust|prophandler"
echo "== module params"
for m in octeon_drv octnic mv_nwa_host mv_pport mgmt_net usfp_firewall sp2fp; do
	for p in /sys/module/$m/parameters/*; do [ -r "$p" ] && echo "$m/${p##*/}=$(cat $p 2>&1)"; done
done
echo "== acceleration switch"
echo "offload_mode=$(cat /proc/sys/net/netfilter/sfos/sp/offload_mode 2>&1)"
ls /proc/sys/net/netfilter/sfos/sp/ 2>&1
echo "== /proc/Octeon0 (files; stats only)"; ls /proc/Octeon0 2>&1; cat /proc/Octeon0/stats 2>&1 | head -80
echo "== /proc/net/pport"; ls -R /proc/net/pport 2>/dev/null | head -40
echo "== pport proc (first 3 ports)"
n=0; for f in /proc/net/pport/*; do [ -f "$f" ] || continue; echo "-- $f"; head -30 "$f" 2>&1; n=$((n + 1)); [ "$n" -ge 3 ] && break; done
echo "== nwa_pports/status"; cat /sys/kernel/nwa_pports/status 2>&1
echo "== usfp tables (static)"
for t in lif platform_info luid; do echo "-- $t"; head -c 20000 "$DBG/usfp/table/$t" 2>&1; done
echo "== usfp counters"
for t in worker_sys_cnt worker_port_cnt worker_dbg_cnt; do echo "-- $t"; head -c 20000 "$DBG/usfp/table/$t" 2>&1; done
echo "== rpc_provider"; cat "$DBG/rpc_provider/state" 2>&1 | head -120; cat "$DBG/rpc_provider/stats" 2>&1 | head -80
echo "== fp_telemetry"; cat /proc/net/fp_telemetry 2>&1
echo "== usfp_firewall control (read-only)"; for f in /sys/kernel/usfp_firewall/control/*; do [ -r "$f" ] && echo "${f##*/}=$(cat $f 2>&1 | head -5)"; done
echo "== adapter register/descriptor dump (ethtool -d, if supported)"
for ifc in oct0 pport_l0 Port1 Port2; do
	echo "-- ethtool -d $ifc --"; ethtool -d "$ifc" 2>&1 | head -60
done
echo "== non-zero stats Port1 / Port2 / oct0"
for ifc in Port1 Port2 oct0; do echo "-- $ifc"; ethtool -S "$ifc" 2>/dev/null | grep -v ': 0$'; done
echo "== ip -d link all (master/lower)"; ip -d link show 2>&1 | grep -E "^[0-9]+:|master|bridge_slave|vlan " | head -80
echo "== bridges"; brctl show 2>&1; bridge link show 2>&1; bridge fdb show 2>&1 | head -40
echo "== dmesg octeon|usfp|sp2fp|npu|accel|flow (last 50)"
dmesg | grep -i "octeon\|usfp\|sp2fp\|npu\|accel\|flow" | tail -50
echo "== dmesg usfp/lif/offload (first 40)"; dmesg | grep -i -E "usfp|lif|netdev_vlan|offload" | head -40
echo "== processes"; ps 2>&1 | grep -i -E "rpc|npu|usfp|nwa|octeon|fastpath" | grep -v grep
echo "== init system (which pid1)"
ls -l /proc/1/exe 2>&1
cat /proc/1/comm 2>&1
echo "== /etc/init.d, /etc/rc.d, inittab (if present)"
ls -la /etc/init.d 2>&1 | head -60
ls -la /etc/rc.d 2>&1 | head -40
cat /etc/inittab 2>&1 | head -60
echo "== service files referencing octeon/usfp/sp2fp/pport/nwa/fastpath/firewall-acceleration"
grep -rl -i -E "octeon|usfp|sp2fp|pport|nwa|fastpath|firewall.acceleration|offload_mode" /etc/init.d /etc/rc.d /etc/systemd 2>/dev/null | while read -r f; do
	echo "-- $f --"; head -40 "$f" 2>&1
done
echo "== ip -d link Port1 / Port2 / oct0"; for ifc in Port1 Port2 oct0; do ip -d link show "$ifc" 2>&1; done
echo "== debugfs (octeon/usfp/rpc, top level)"
for d in "$DBG"/octeon* "$DBG"/usfp "$DBG"/rpc_provider "$DBG"/ushmem*; do
	[ -e "$d" ] || continue
	echo "-- $d --"; ls -la "$d" 2>&1 | head -40
done
} > "$OUT" 2>&1
echo "wrote $OUT"
