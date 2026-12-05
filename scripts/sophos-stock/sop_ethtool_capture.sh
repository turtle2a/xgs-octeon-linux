#!/bin/sh
# SPDX-License-Identifier: GPL-2.0
#
# 2026 turtle2a <354865938+turtle2a@users.noreply.github.com>
# XGS 2300 (OCTEON) version of the XGS126 sop_ethtool_capture.sh.
# Run as root in the SFOS advanced shell. Read-only: ethtool info/flags/offload for the NPU
# transport, the pport devices and the front ports. Output: /tmp/sop_ethtool_capture.txt
# No `command` builtin on this /bin/sh: do not use it.
OUT=/tmp/sop_ethtool_capture.txt
{
date; uname -r
for p in /sys/class/net/*; do
	ifc=${p##*/}
	case "$ifc" in
		oct*|pport*|Port*|mgmt*) ;;
		*) continue ;;
	esac
	echo "-- $ifc --"
	echo "ethtool:"; ethtool "$ifc" 2>&1
	echo "ethtool -i (driver):"; ethtool -i "$ifc" 2>&1
	echo "ethtool -k (features/offload flags):"; ethtool -k "$ifc" 2>&1
	echo "ethtool -g (ring params):"; ethtool -g "$ifc" 2>&1
	echo "ethtool -a (pause):"; ethtool -a "$ifc" 2>&1
	echo "ethtool -c (coalesce):"; ethtool -c "$ifc" 2>&1
	echo "ethtool -l (channels):"; ethtool -l "$ifc" 2>&1
done
} > "$OUT" 2>&1
echo "wrote $OUT"
