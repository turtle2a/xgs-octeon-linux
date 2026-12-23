#!/bin/sh
# SPDX-License-Identifier: GPL-2.0
#
# 2026 turtle2a <354865938+turtle2a@users.noreply.github.com>
# Optional: fixed (manual) addresses on the front ports, by command.
# Faceplate port N = interface octep(N-1); <port> is octepN or PortN.
#   xgs-port.sh status
#   sudo xgs-port.sh lan <port> <address/prefix>     that LAN port on its own subnet; a LAN port
#                                                    that had this subnet is released first
#   sudo xgs-port.sh lan <port> default              back to the project's address, served by the
#                                                    DHCP server again (release or dhcp mean the same)
#   sudo xgs-port.sh wan <port> <address/prefix> <gateway> [<dns>[,<dns>...]]
#                                                    fixed address on the WAN; any port can be the WAN
#   sudo xgs-port.sh wan <port> dhcp                 the WAN on DHCP
#   sudo xgs-port.sh reset                           the install default: Port 2 is the WAN on
#                                                    DHCP, every other port a normal LAN port
# This only writes the settings into /etc/xgs-nat.conf (old file kept as .bak) and
# restarts xgs-nat.service; xgs-lan.sh and xgs-nat.sh do the work and set the same
# again at every start-up. The change is made at once: traffic is interrupted.
# When the WAN moves to another port, the old WAN port goes back to its normal
# setting. ufw is not changed: the installer's rules allow inbound by subnet
# (management and project LAN subnets), so the WAN port stays behind ufw's
# default deny, and a LAN port on its own subnet is forwarded and NATed but
# needs "ufw allow in from <subnet>" to reach the appliance's own services.
set -u
CONF=/etc/xgs-nat.conf
DEF_WAN=octep1
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)

die() { echo "xgs-port: $*" >&2; exit 1; }
say() { echo "xgs-port: $*"; }
usage() {
	echo "usage: $0 status | lan <port> <address/prefix>|default|release|dhcp | wan <port> <address/prefix> <gateway> [<dns>[,<dns>...]] | wan <port> dhcp | reset" >&2
	exit 64
}
is_ipv4() {
	echo "$1" | awk -F. '
		NF != 4 { bad = 1 }
		{ for (i = 1; i <= NF; i++) if ($i !~ /^[0-9]+$/ || $i > 255) bad = 1 }
		END { exit bad + 0 }
	'
}
valid_addr() {
	case $1 in */*) is_ipv4 "${1%/*}" || return 1 ;; *) return 1 ;; esac
	echo "${1#*/}" | awk '/^[0-9]+$/ && $0 >= 1 && $0 <= 32 { ok = 1 } END { exit(ok ? 0 : 1) }'
}
net_of() {	# net_of <address/prefix>: the subnet it is in
	echo "$1" | awk -F'[./]' '{
		ip = (($1 * 256 + $2) * 256 + $3) * 256 + $4; s = 1
		for (i = $5; i < 32; i++) s *= 2
		ip = int(ip / s) * s
		printf "%d.%d.%d.%d/%d", int(ip / 16777216), int(ip / 65536) % 256, int(ip / 256) % 256, ip % 256, $5 }'
}
resolve() {
	case $1 in
	octep[0-9]) echo "$1" ;;
	[Pp]ort[1-9] | [Pp]ort10) echo "octep$((${1#[Pp]ort} - 1))" ;;
	*) return 1 ;;
	esac
}
check_port() {	# sets P
	P=$(resolve "$1") || die "port '$1' not known (octep0 to octep9, or Port1 to Port10)"
	[ -d "/sys/class/net/$P" ] || die "$P does not exist"
}
fascia() { echo "Port$((${1#octep} + 1))"; }
project_lan() {	# the project's address for a LAN port; empty for Port 2
	case ${1#octep} in
	0) echo 10.4.4.10/28 ;;
	[2-9]) echo "10.4.$((10 + ${1#octep})).10/28" ;;
	esac
}
conf_ok() { [ ! -e "$CONF" ] || sh -n "$CONF" 2>/dev/null || die "$CONF has a mistake; check it with: sh -n $CONF"; }
conf_get() {	# conf_get <name> [default]
	( eval "$1=\${2:-}"; [ -r "$CONF" ] && . "$CONF" >/dev/null 2>&1; eval "printf '%s' \"\$$1\"" )
}
BACKED_UP=
conf_set() {	# conf_set <name> <value>; an empty value removes the line
	if [ -z "$BACKED_UP" ] && [ -f "$CONF" ]; then cp -p "$CONF" "$CONF.bak" || die "cannot back up $CONF"; fi
	BACKED_UP=1
	tmp=$(mktemp "$CONF.XXXXXX") || die "cannot write next to $CONF"
	{
		[ -f "$CONF" ] && grep -v "^[[:space:]]*$1=" "$CONF"
		[ -z "$2" ] || echo "$1=$2"
	} > "$tmp"
	chmod 644 "$tmp" && mv -f "$tmp" "$CONF" || { rm -f "$tmp"; die "cannot replace $CONF"; }
}
nat_stop() {
	if command -v systemctl >/dev/null 2>&1 && systemctl cat xgs-nat.service >/dev/null 2>&1; then
		systemctl stop xgs-nat.service
	else
		/bin/sh "$HERE/xgs-nat.sh" stop >/dev/null
	fi
}
nat_start() {	# nat_start [--no-block]
	if [ -e /etc/xgs-nat-off ]; then
		/bin/sh "$HERE/xgs-lan.sh"
		say "NAT is switched off (/etc/xgs-nat-off): the addresses are set, NAT is not"
	elif command -v systemctl >/dev/null 2>&1 && systemctl cat xgs-nat.service >/dev/null 2>&1; then
		# shellcheck disable=SC2086
		systemctl ${1:-} start xgs-nat.service || die "xgs-nat.service did not start; see: journalctl -u xgs-nat -b"
	else
		/bin/sh "$HERE/xgs-lan.sh"
		/bin/sh "$HERE/xgs-nat.sh" start
	fi
}
ufw_on() { command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q '^Status: active'; }
old_wan_back() {	# old_wan_back <iface>: a port that stops being the WAN loses the WAN settings
	if command -v nmcli >/dev/null 2>&1 && systemctl is-active --quiet NetworkManager; then
		u=$(nmcli -g GENERAL.CON-UUID device show "$1" 2>/dev/null)
		case $u in '' | --) u= ;; esac
		# only a profile bound to this port by name is changed; any other belongs to the operator
		if [ -n "$u" ] && [ "$(nmcli -g connection.interface-name connection show "$u" 2>/dev/null)" != "$1" ]; then
			say "$1: its active profile is not bound to $1; left unchanged"
			u=
		fi
		if [ -n "$u" ]; then
			if [ -n "$(project_lan "$1")" ]; then
				# xgs-lan.sh gives it its LAN address at the start that follows
				nmcli connection modify "$u" ipv4.gateway "" ipv4.dns "" ipv4.ignore-auto-dns no
			else
				nmcli connection modify "$u" ipv4.method auto ipv4.addresses "" ipv4.gateway "" \
					ipv4.dns "" ipv4.ignore-auto-dns no
				nmcli --wait 0 connection up "$u" ifname "$1" >/dev/null 2>&1
			fi
		fi
	else
		ip -4 addr flush dev "$1" scope global 2>/dev/null
	fi
	say "$1 ($(fascia "$1")) is no longer the WAN"
}

# After a change the appliance must be as it is after a start-up, with no restart needed:
# the DHCP server listens on the ports as they are now (it is otherwise only restarted
# once per boot), and connections the kernel still remembers do not keep their old path.
after_change() {
	for u in kea-dhcp4-server.service kea-dhcp4.service; do
		systemctl try-restart "$u" >/dev/null 2>&1
	done
	if command -v conntrack >/dev/null 2>&1; then
		conntrack -F >/dev/null 2>&1
	else
		say "note: the conntrack tool is not installed; a connection that was running during the change may need to be started again"
	fi
	return 0
}

conf_ok
WAN_NOW=$(conf_get WAN "$DEF_WAN")
case $WAN_NOW in *[!A-Za-z0-9_.-]* | '') WAN_NOW=$DEF_WAN ;; esac

case ${1:-} in
status)
	WA=$(conf_get WAN_ADDR)
	printf '%-7s %-7s %-5s %-5s %-20s %s\n' port fascia role link address setting
	for d in /sys/class/net/octep[0-9]; do
		[ -d "$d" ] || continue
		n=${d##*/}
		[ "$(cat "$d/carrier" 2>/dev/null)" = 1 ] && l=up || l=down
		a=$(ip -4 -o addr show dev "$n" 2>/dev/null | awk '{ print $4; exit }')
		if [ "$n" = "$WAN_NOW" ]; then
			r=wan
			case $WA in '' | dhcp) s=DHCP ;; *) s="fixed $WA gw $(conf_get GW) dns $(conf_get WAN_DNS)" ;; esac
		else
			r=lan
			s=$(conf_get "LAN_ADDR_$n")
			if [ -n "$s" ]; then s="fixed $s"; elif [ -n "$(project_lan "$n")" ]; then s=project; else r=-; s=unused; fi
		fi
		printf '%-7s %-7s %-5s %-5s %-20s %s\n' "$n" "$(fascia "$n")" "$r" "$l" "${a:--}" "$s"
	done
	[ -e /etc/xgs-nat-off ] && echo "NAT: off (/etc/xgs-nat-off)"
	echo "settings: $CONF"
	exit 0
	;;
lan)
	[ "$#" -eq 3 ] || usage
	[ "$(id -u)" = 0 ] || die "run as root"
	check_port "$2"
	[ "$P" != "$WAN_NOW" ] || die "$P is the WAN port; move the WAN first (xgs-port.sh wan <port> ...)"
	[ -n "$(project_lan "$P")" ] || die "$P ($(fascia "$P")) is not one of the LAN ports"
	if [ "$3" = default ] || [ "$3" = release ] || [ "$3" = dhcp ]; then
		conf_set "LAN_ADDR_$P" ""
		say "$P ($(fascia "$P")): back to the project address $(project_lan "$P"), served by the DHCP server again"
	else
		valid_addr "$3" || die "invalid address '$3' (need ipv4/prefix, for example 192.168.50.1/28)"
		# one subnet on two ports does not route: the port that had it goes back to its project address
		for o in 0 2 3 4 5 6 7 8 9; do
			[ "octep$o" != "$P" ] || continue
			oa=$(conf_get "LAN_ADDR_octep$o")
			[ -n "$oa" ] && valid_addr "$oa" && [ "$(net_of "$oa")" = "$(net_of "$3")" ] || continue
			conf_set "LAN_ADDR_octep$o" ""
			say "octep$o ($(fascia "octep$o")) had $oa: released, back to the project address $(project_lan "octep$o")"
		done
		conf_set "LAN_ADDR_$P" "$3"
		say "$P ($(fascia "$P")): fixed address $3"
		say "note: the DHCP server (Kea) only serves the project's subnets; clients on this port need fixed addresses"
		ufw_on && say "note: to let these clients reach the appliance itself: sudo ufw allow in from $(net_of "$3")"
	fi
	nat_stop
	nat_start
	after_change
	say "applied"
	;;
reset)
	[ "$#" -eq 1 ] || usage
	[ "$(id -u)" = 0 ] || die "run as root"
	for o in 0 2 3 4 5 6 7 8 9; do
		[ -n "$(conf_get "LAN_ADDR_octep$o")" ] || continue
		conf_set "LAN_ADDR_octep$o" ""
		say "octep$o ($(fascia "octep$o")): back to the project address $(project_lan "octep$o")"
	done
	if [ -e /etc/xgs-nat-off ]; then
		rm -f /etc/xgs-nat-off
		say "NAT is switched on again (/etc/xgs-nat-off removed)"
	fi
	for u in kea-dhcp4-server.service kea-dhcp4.service; do
		systemctl cat "$u" >/dev/null 2>&1 || continue
		systemctl is-enabled --quiet "$u" 2>/dev/null && continue
		systemctl enable --quiet --now "$u" 2>/dev/null && say "the LAN DHCP server is switched on again ($u)"
	done
	say "install default: Port 2 is the WAN on DHCP, every other port is a LAN port with DHCP served"
	exec /bin/sh "$0" wan "$DEF_WAN" dhcp
	;;
wan)
	[ "$#" -ge 3 ] || usage
	[ "$(id -u)" = 0 ] || die "run as root"
	check_port "$2"
	if [ "$3" = dhcp ]; then
		[ "$#" -eq 3 ] || usage
		ADDR=dhcp; GW=; DNS=
	else
		[ "$#" -ge 4 ] && [ "$#" -le 5 ] || usage
		ADDR=$3; GW=$4; DNS=${5:-}
		valid_addr "$ADDR" || die "invalid address '$ADDR' (need ipv4/prefix)"
		is_ipv4 "$GW" || die "invalid gateway '$GW' (need ipv4)"
		for ns in $(echo "$DNS" | tr ',' ' '); do is_ipv4 "$ns" || die "invalid DNS server '$ns' (need ipv4[,ipv4...])"; done
	fi
	# NAT is stopped while the old WAN port is still named in the settings
	nat_stop
	[ "$P" = "$WAN_NOW" ] || old_wan_back "$WAN_NOW"
	if [ "$P" = "$DEF_WAN" ]; then conf_set WAN ""; else conf_set WAN "$P"; fi
	conf_set WAN_ADDR "$ADDR"
	conf_set GW "$GW"
	conf_set WAN_DNS "$DNS"
	conf_set "LAN_ADDR_$P" ""
	if ufw_on; then say "ufw: the WAN port is behind ufw's default deny (inbound is allowed by source subnet only)"
	else say "NOTICE: ufw is not active: the appliance's own services can be reached on the WAN port"
	fi
	if [ "$ADDR" = dhcp ]; then
		say "$P ($(fascia "$P")) is the WAN, on DHCP; waiting for an address from the DHCP server (up to 90 s)"
		nat_start
	else
		say "$P ($(fascia "$P")) is the WAN: $ADDR, gateway $GW${DNS:+, DNS $DNS}"
		nat_start
	fi
	after_change
	say "applied"
	;;
*) usage ;;
esac
exit 0
