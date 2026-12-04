#!/bin/sh
# SPDX-License-Identifier: GPL-2.0
#
# 2026 turtle2a <354865938+turtle2a@users.noreply.github.com>
#
# Management network over mvmgmt0: link-local addresses as in armada_host_setup.sh, ssh key as in xgs-ssh.sh (both in the Sophos GPL release).
#
# Usage: coproc-mgmt-net.sh <action>
#   show          the host side and whether the coprocessor answers (default)
#   up            give the host side its address and bring it up (until reboot)
#   peer          the same, then set the coprocessor's side over its console
#   enroll        create the host's ssh key if missing and install it on the coprocessor
#   login [cmd]   open ssh to the coprocessor, or run cmd there
#
# Settings (environment): NPU_MGMT_IF, NPU_PCI, NPU_HOST_ADDR, NPU_LINK_PEER,
# NPU_PREFIX_LEN, NPU_SSH_KEY, NPU_INPUT (replies|all), NPU_RUN_SCRIPT.
set -eu

me=coproc-mgmt-net
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
pci_fn=${NPU_PCI:-0000:01:00.0}
host_ip=${NPU_HOST_ADDR:-169.254.254.1}
peer_ip=${NPU_LINK_PEER:-169.254.254.2}
plen=${NPU_PREFIX_LEN:-30}
key_label=xgs-host-to-npu

say() { echo "$me: $*"; }
err() { echo "$me: $*" >&2; }

# The interface is the one network device on the coprocessor's PCI function
# that is not a front port.
find_iface() {
	if [ -n "${NPU_MGMT_IF:-}" ]; then
		echo "$NPU_MGMT_IF"
		return
	fi
	ls "/sys/bus/pci/devices/$pci_fn/net" 2>/dev/null | grep -v '^octep' | head -n 1
}
iface=$(find_iface)

need_iface() {
	if [ -z "$iface" ]; then
		err "no management interface found on $pci_fn; set NPU_MGMT_IF"
		exit 1
	fi
	[ -d "/sys/class/net/$iface" ] || { err "interface $iface does not exist"; exit 1; }
}

find_exec() {
	for t in "${NPU_RUN_SCRIPT:-}" "$here/coproc-exec.sh" /usr/local/xgs/linux/scripts/xgs/coproc-exec.sh; do
		if [ -n "$t" ] && [ -x "$t" ]; then
			echo "$t"
			return
		fi
	done
	err "coproc-exec.sh not found"
	exit 1
}

find_key() {
	if [ -n "${NPU_SSH_KEY:-}" ]; then
		echo "$NPU_SSH_KEY"
	elif [ -f /etc/keys/mvmgt.x86 ]; then
		echo /etc/keys/mvmgt.x86
	else
		echo "$HOME/.ssh/id_ed25519_npu"
	fi
}

# Plain nftables hosts only (with ufw, install.sh adds the rules): by default
# the coprocessor may answer connections the host opened and nothing else.
# NPU_INPUT=all accepts everything from it.
firewall_rule() {
	command -v nft >/dev/null 2>&1 || return 1
	nft list chain inet filter input >/dev/null 2>&1 || return 1
	match="iifname \"$iface\" ip saddr $peer_ip"
	case ${NPU_INPUT:-replies} in
	all) verdict="accept" ;;
	*) verdict="ct state established,related accept" ;;
	esac
	nft -a list chain inet filter input | grep -q -F "$match $verdict" && return 0
	# inserted in reverse: the drop first so that the accept ends up above it
	[ "$verdict" = accept ] ||
		nft insert rule inet filter input iifname "$iface" ip saddr "$peer_ip" drop
	# shellcheck disable=SC2086
	nft insert rule inet filter input iifname "$iface" ip saddr "$peer_ip" $verdict
}

host_side_up() {
	need_iface
	ip link set dev "$iface" up
	ip addr replace "$host_ip/$plen" dev "$iface"
	firewall_rule ||
		err "note: no nftables rule added; check that the host firewall lets $peer_ip answer on $iface"
}

action=${1:-show}
case $action in
show)
	if [ -z "$iface" ] || [ ! -d "/sys/class/net/$iface" ]; then
		say "no management interface (set NPU_MGMT_IF if it has another name)"
		exit 0
	fi
	ip -brief address show dev "$iface"
	ip -brief link show dev "$iface"
	if ping -q -c 2 -W 2 -I "$iface" "$peer_ip" >/dev/null 2>&1; then
		say "coprocessor $peer_ip answers"
	else
		say "coprocessor $peer_ip does not answer"
	fi
	;;
up)
	host_side_up
	say "$iface has $host_ip/$plen (until the next reboot)"
	;;
peer)
	host_side_up
	"$(find_exec)" 15 "ip link set dev mvmgmt0 up; ip addr replace $peer_ip/$plen dev mvmgmt0"
	;;
enroll)
	need_iface
	command -v ssh-keygen >/dev/null 2>&1 || { err "ssh-keygen is required"; exit 1; }
	key=$(find_key)
	if [ ! -f "$key" ]; then
		mkdir -p -m 0700 "$(dirname "$key")"
		ssh-keygen -q -t ed25519 -N '' -C "$key_label" -f "$key"
	fi
	pub_line=$(cat "$key.pub")
	pub_body=$(echo "$pub_line" | cut -d' ' -f2)
	auth=/root/.ssh/authorized_keys
	# the coprocessor's root file system is read-only: open it, replace any
	# earlier key of ours, close it again
	"$(find_exec)" 10 "xgs-remount.sh rw; if ! grep -q -F '$pub_body' $auth; then sed -i '/$key_label/d' $auth; echo '$pub_line' >> $auth; fi; xgs-remount.sh ro"
	;;
login)
	need_iface
	shift
	exec ssh -i "$(find_key)" -b "$host_ip" -o BatchMode=yes \
		-o StrictHostKeyChecking=accept-new -o ConnectTimeout=8 "root@$peer_ip" "$@"
	;;
*)
	err "usage: coproc-mgmt-net.sh show|up|peer|enroll|login [command]"
	exit 2
	;;
esac
