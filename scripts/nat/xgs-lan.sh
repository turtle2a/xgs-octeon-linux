#!/bin/sh
# SPDX-License-Identifier: GPL-2.0
#
# 2026 turtle2a <354865938+turtle2a@users.noreply.github.com>
# Gives the OCTEP LAN ports their router addresses (octep0 = 10.4.4.10/28,
# octepN = 10.4.(10+N).10/28) so Kea can serve DHCP on them. Uses
# NetworkManager profiles when nmcli exists, otherwise plain "ip addr".
# octep1 (WAN) and enp2s0 (management) are never touched.
# Run by xgs-nat.service before the NAT rules; safe to re-run.
# Optional fixed addresses, set in /etc/xgs-nat.conf and kept across restarts:
#   LAN_ADDR_octep6=192.168.50.1/28    that LAN port on its own subnet (any LAN port)
#   WAN_ADDR=192.0.2.5/28              fixed address on the WAN port, with its gateway
#   GW=192.0.2.1                       in GW= and its DNS servers in WAN_DNS=
#   WAN_DNS=198.51.100.1,198.51.100.2  (WAN_ADDR=dhcp puts the WAN port back on DHCP)
# Apply a change with: systemctl restart xgs-nat
set -u
DHCP_ATTEMPT_DIR=/run/xgs-octep-dhcp-attempted

log() {
	printf 'xgs-lan: %s\n' "$*"
}

WAN=octep1
GW=
WAN_ADDR=
WAN_DNS=
[ -r /etc/xgs-nat.conf ] && . /etc/xgs-nat.conf
case $WAN in *[!A-Za-z0-9_.-]* | '') WAN=octep1 ;; esac
case $WAN_ADDR in
'' | dhcp | [0-9]*.[0-9]*.[0-9]*.[0-9]*/[0-9] | [0-9]*.[0-9]*.[0-9]*.[0-9]*/[0-9][0-9]) ;;
*) log "WARNING: WAN_ADDR ignored (need address/prefix or dhcp)"; WAN_ADDR= ;;
esac
case $WAN_ADDR in *[!0-9./dhcp]*) log "WARNING: WAN_ADDR ignored (need address/prefix or dhcp)"; WAN_ADDR= ;; esac
case $GW$WAN_DNS in *[!0-9.,]*) log "WARNING: GW or WAN_DNS is not an address; fixed WAN address ignored"; WAN_ADDR= ;; esac

lan_addr() {	# lan_addr <iface> <project address>: the address set in /etc/xgs-nat.conf, else the project's
	eval "fixed=\${LAN_ADDR_$1:-}"
	case $fixed in
	'') echo "$2" ;;
	[0-9]*.[0-9]*.[0-9]*.[0-9]*/[0-9] | [0-9]*.[0-9]*.[0-9]*.[0-9]*/[0-9][0-9])
		case $fixed in *[!0-9./]*) log "WARNING: LAN_ADDR_$1 ignored (not an address/prefix)" >&2; echo "$2" ;; *) echo "$fixed" ;; esac ;;
	*) log "WARNING: LAN_ADDR_$1 ignored (not an address/prefix)" >&2; echo "$2" ;;
	esac
}

configure_octep_dhcp() {
	iface=$1
	# Front ports only. The management port (enp2s0) and every other interface
	# belong to the operator and are never configured from here.
	case $iface in
		octep[0-9]|octep[0-9][0-9]) ;;
		*) log "$iface is not a front port; not configured"; return 0 ;;
	esac
	# Optional: "manual <addr/prefix>" makes a LAN port static (it serves DHCP via Kea)
	method=${2:-auto}
	lan_addr=${3:-}
	profile_name=xgs-$iface-dhcp
	if ! command -v nmcli >/dev/null 2>&1 || ! systemctl is-active --quiet NetworkManager; then
		if [ -n "$lan_addr" ]; then
			ip addr replace "$lan_addr" dev "$iface" && ip link set "$iface" up &&
				log "$iface: $lan_addr set with ip (no NetworkManager)"
		fi
		return 0
	fi

	active_uuid=$(nmcli -g GENERAL.CON-UUID device show "$iface" 2>/dev/null || true)
	case $active_uuid in
		''|--) active_uuid= ;;
	esac
	# Adopt the profile that is active on the port only when it is bound to this
	# port by name. A profile with no interface name (for example the operator's
	# own profile for the management port) can be active here by accident and
	# must never be changed.
	profile_uuid=
	if [ -n "$active_uuid" ]; then
		active_iface=$(nmcli -g connection.interface-name connection show "$active_uuid" 2>/dev/null || true)
		if [ "$active_iface" = "$iface" ]; then
			profile_uuid=$active_uuid
		else
			log "$iface: active profile $active_uuid is not bound to $iface; left unchanged"
		fi
	fi

	if [ -z "$profile_uuid" ]; then
		profiles=$(nmcli -g UUID connection show) || {
			log "WARNING: could not list NetworkManager profiles for $iface"
			return 0
		}
		while IFS= read -r candidate_uuid; do
			[ -n "$candidate_uuid" ] || continue
			candidate_iface=$(nmcli -g connection.interface-name \
				connection show "$candidate_uuid") || {
				log "WARNING: could not inspect NetworkManager profile $candidate_uuid"
				return 0
			}
			if [ "$candidate_iface" = "$iface" ]; then
				if [ -n "$profile_uuid" ]; then
					log "WARNING: multiple NetworkManager profiles target $iface"
					return 0
				fi
				profile_uuid=$candidate_uuid
			fi
		done <<EOF
$profiles
EOF
	fi

	if [ -z "$profile_uuid" ]; then
		profile_uuid=$(nmcli -g connection.uuid connection show \
			"$profile_name" 2>/dev/null || true)
		case $profile_uuid in
			''|--)
				profile_uuid=
				;;
			*)
				candidate_iface=$(nmcli -g connection.interface-name \
					connection show "$profile_uuid") || {
					log "WARNING: could not inspect NetworkManager profile $profile_name"
					return 0
				}
				case $candidate_iface in
					''|--|"$iface") ;;
					*)
						log "WARNING: $profile_name is bound to $candidate_iface, not $iface"
						return 0
						;;
				esac
				nmcli connection modify "$profile_uuid" \
					connection.interface-name "$iface" || {
					log "WARNING: could not bind $profile_name to $iface"
					return 0
				}
				;;
		esac
	fi

	if [ -z "$profile_uuid" ]; then
		nmcli connection add type ethernet ifname "$iface" \
			con-name "$profile_name" ipv4.method "$method" \
			${lan_addr:+ipv4.addresses "$lan_addr"} \
			ipv6.method link-local 802-3-ethernet.cloned-mac-address permanent \
			ipv4.never-default yes ipv4.ignore-auto-routes no \
			connection.autoconnect yes connection.autoconnect-retries 0 || {
			log "WARNING: could not create a DHCP profile for $iface"
			return 0
		}
		profile_uuid=$(nmcli -g connection.uuid connection show "$profile_name") || {
			log "WARNING: created a DHCP profile for $iface but could not read its UUID"
			return 0
		}
	fi

	nmcli connection modify "$profile_uuid" ipv4.method "$method" \
		${lan_addr:+ipv4.addresses "$lan_addr" ipv4.never-default yes} \
		ipv6.method link-local 802-3-ethernet.cloned-mac-address permanent \
		connection.autoconnect yes connection.autoconnect-retries 0 || {
		log "WARNING: could not configure DHCP on $iface"
		return 0
	}

	address=$(nmcli -g IP4.ADDRESS device show "$iface" 2>/dev/null || true)
	case $address in
		''|--) address= ;;
	esac
	# a changed fixed address is not yet on the port: go on and activate the profile
	case " $address " in
	*" ${lan_addr:-$address} "*) address_ok=1 ;;
	*) address_ok=0 ;;
	esac
	if [ -n "$address" ] && [ "$address_ok" = 1 ] &&
		[ "$active_uuid" = "$profile_uuid" ]; then
		rm -f "$DHCP_ATTEMPT_DIR/$iface"
		log "DHCP is active on $iface ($address); existing default-route policy was preserved"
		return 0
	fi

	# A port that has an address, but not the one now set for it, had its setting changed:
	# activate the profile now. The retry delay below is for a port still waiting for an address.
	if [ -n "$address" ] && [ "$address_ok" = 0 ]; then
		rm -f "$DHCP_ATTEMPT_DIR/$iface"
		if nmcli --wait 15 connection up "$profile_uuid" ifname "$iface" >/dev/null; then
			log "$iface: address changed to $lan_addr"
		else
			log "WARNING: could not activate the changed address on $iface"
		fi
		return 0
	fi

	now=$(date +%s) || {
		log "WARNING: could not read current time for DHCP retry on $iface"
		return 0
	}
	cycle_link=1
	if [ -e "$DHCP_ATTEMPT_DIR/$iface" ]; then
		last_attempt=$(cat "$DHCP_ATTEMPT_DIR/$iface" 2>/dev/null || true)
		case $last_attempt in
			''|*[!0-9]*) ;;
			*)
				elapsed=$((now - last_attempt))
				if [ "$elapsed" -lt 60 ]; then
					log "DHCP is pending on $iface; next activation in $((60 - elapsed))s"
					return 0
				fi
				cycle_link=0
				;;
		esac
	fi

	if [ "$cycle_link" -eq 1 ]; then
		mkdir -p "$DHCP_ATTEMPT_DIR" || {
			log "WARNING: could not create DHCP attempt marker directory"
			return 0
		}
		log "cycling $iface link once to restart DHCP activation"
		if ! ip link set dev "$iface" down; then
			log "WARNING: could not bring $iface link down for DHCP activation"
			return 0
		fi
		sleep 1
		if ! ip link set dev "$iface" up; then
			log "WARNING: could not bring $iface link up after DHCP activation cycle"
			return 0
		fi
	fi

	printf '%s\n' "$now" > "$DHCP_ATTEMPT_DIR/$iface" || {
		log "WARNING: could not record DHCP activation time for $iface"
		return 0
	}
	nmcli --wait 0 connection up "$profile_uuid" ifname "$iface" || {
		log "WARNING: could not activate or refresh DHCP on $iface"
		return 0
	}

	address=$(nmcli -g IP4.ADDRESS device show "$iface" 2>/dev/null || true)
	case $address in
		''|--) address= ;;
	esac
	if [ -z "$address" ]; then
		log "DHCP activation requested on $iface; no IPv4 lease yet"
		return 0
	fi
	log "DHCP is active on $iface ($address); existing default-route policy was preserved"
}

configure_all_octep_dhcp() {
	# LAN ports only: octep0 is 10.4.4.0/28 and octepN (N >= 2) is
	# 10.4.(10+N).0/28, router at .10; Kea (kea/kea-dhcp4.conf) hands
	# out .2-.9 on each. octep1 (WAN) and enp2s0 (management) are left to the
	# operator and are never modified here.
	# the port named as the WAN (WAN= in /etc/xgs-nat.conf) is not set up as a LAN port
	[ "$WAN" = octep0 ] || configure_octep_dhcp octep0 manual "$(lan_addr octep0 10.4.4.10/28)"
	port=2
	while [ "$port" -lt 10 ]; do
		[ "$WAN" = "octep$port" ] ||
			configure_octep_dhcp "octep$port" manual "$(lan_addr "octep$port" "10.4.$((10 + port)).10/28")"
		port=$((port + 1))
	done
	# Kea only binds interfaces that already have an address, so restart it once
	# per boot after the LAN addresses are in place.
	if [ ! -e /run/xgs-kea-rebound ] && ip -4 -o addr show dev octep0 2>/dev/null | grep -q inet; then
		for u in kea-dhcp4.service kea-dhcp4-server.service; do
			systemctl try-restart "$u" >/dev/null 2>&1
		done
		: >/run/xgs-kea-rebound
		log "restarted Kea DHCP after the LAN addresses were applied"
	fi
}

# WAN_ADDR in /etc/xgs-nat.conf: fixed address, gateway (GW) and DNS (WAN_DNS) on the
# WAN port. Without WAN_ADDR the WAN port is not touched.
configure_wan_fixed() {
	[ -n "$WAN_ADDR" ] || return 0
	ip link show "$WAN" >/dev/null 2>&1 || { log "WAN_ADDR: $WAN not present"; return 0; }
	if ! command -v nmcli >/dev/null 2>&1 || ! systemctl is-active --quiet NetworkManager; then
		[ "$WAN_ADDR" = dhcp ] && return 0
		ip addr replace "$WAN_ADDR" dev "$WAN" && ip link set "$WAN" up &&
			{ [ -z "$GW" ] || ip route replace default via "$GW" dev "$WAN"; } &&
			log "$WAN: $WAN_ADDR${GW:+ gateway $GW} set with ip (no NetworkManager; DNS not set)"
		return 0
	fi
	wan_uuid=$(nmcli -g GENERAL.CON-UUID device show "$WAN" 2>/dev/null || true)
	case $wan_uuid in '' | --) wan_uuid= ;; esac
	# As for the LAN ports: the active profile is used only when it is bound to this
	# port by name. Any other profile belongs to the operator and is never changed.
	if [ -n "$wan_uuid" ] &&
		[ "$(nmcli -g connection.interface-name connection show "$wan_uuid" 2>/dev/null || true)" != "$WAN" ]; then
		log "$WAN: active profile $wan_uuid is not bound to $WAN; left unchanged"
		wan_uuid=
	fi
	# No active profile (for example a DHCP profile still waiting): use the profile
	# already stored for this port when there is exactly one, so the port does not
	# end up with two profiles that compete at start-up.
	if [ -z "$wan_uuid" ]; then
		wan_found=0
		for candidate_uuid in $(nmcli -g UUID connection show 2>/dev/null); do
			[ "$(nmcli -g connection.interface-name connection show "$candidate_uuid" 2>/dev/null || true)" = "$WAN" ] || continue
			wan_found=$((wan_found + 1))
			wan_uuid=$candidate_uuid
		done
		[ "$wan_found" -eq 1 ] || wan_uuid=
	fi
	[ -n "$wan_uuid" ] ||
		wan_uuid=$(nmcli -g connection.uuid connection show "xgs-$WAN-wan" 2>/dev/null || true)
	case $wan_uuid in
	'' | --)
		[ "$WAN_ADDR" = dhcp ] && return 0
		nmcli connection add type ethernet ifname "$WAN" con-name "xgs-$WAN-wan" \
			ipv6.method link-local 802-3-ethernet.cloned-mac-address permanent \
			connection.autoconnect yes >/dev/null || {
			log "WARNING: could not create a profile for $WAN"
			return 0
		}
		wan_uuid=$(nmcli -g connection.uuid connection show "xgs-$WAN-wan" 2>/dev/null || true)
		;;
	esac
	[ -n "$wan_uuid" ] || { log "WARNING: no NetworkManager profile for $WAN"; return 0; }
	if [ "$WAN_ADDR" = dhcp ]; then
		[ "$(nmcli -g ipv4.method connection show "$wan_uuid" 2>/dev/null)" = auto ] && return 0
		nmcli connection modify "$wan_uuid" ipv4.method auto ipv4.addresses "" ipv4.gateway "" \
			ipv4.dns "" ipv4.ignore-auto-dns no &&
			nmcli --wait 0 connection up "$wan_uuid" ifname "$WAN" >/dev/null &&
			log "$WAN: back to DHCP"
		return 0
	fi
	[ -n "$GW" ] || log "WARNING: WAN_ADDR is set without GW=: $WAN gets no default route"
	nmcli connection modify "$wan_uuid" ipv4.method manual ipv4.addresses "$WAN_ADDR" \
		ipv4.gateway "$GW" ipv4.dns "$WAN_DNS" ipv4.ignore-auto-dns yes ipv4.never-default no \
		connection.autoconnect yes || {
		log "WARNING: NetworkManager did not take the fixed settings for $WAN"
		return 0
	}
	# already active with these values: leave the link alone
	wan_dns_now=$(nmcli -g IP4.DNS device show "$WAN" 2>/dev/null | sed 's/ | /,/g')
	if ip -4 -o addr show dev "$WAN" 2>/dev/null | grep -q " inet $WAN_ADDR " &&
		{ [ -z "$GW" ] || ip -4 route show default dev "$WAN" 2>/dev/null | grep -q "via $GW "; } &&
		[ "$wan_dns_now" = "$WAN_DNS" ]; then
		log "$WAN: fixed address $WAN_ADDR is active"
		return 0
	fi
	nmcli --wait 15 connection up "$wan_uuid" ifname "$WAN" >/dev/null &&
		log "$WAN: fixed address $WAN_ADDR${GW:+, gateway $GW}${WAN_DNS:+, DNS $WAN_DNS} set" ||
		log "WARNING: fixed settings stored for $WAN but not active (no link?)"
}

# The interfaces appear when SDP bring-up finishes; wait for them.
i=0
while [ "$i" -lt 120 ] && ! ip link show octep0 >/dev/null 2>&1; do
	[ "$i" -eq 0 ] && log "waiting for octep0 (SDP bring-up)"
	sleep 1
	i=$((i + 1))
done
ip link show octep0 >/dev/null 2>&1 || { log "octep0 not present; nothing to do"; exit 0; }
configure_all_octep_dhcp
configure_wan_fixed
exit 0
