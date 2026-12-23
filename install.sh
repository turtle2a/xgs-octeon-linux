#!/bin/sh
# SPDX-License-Identifier: GPL-2.0
#
# 2026 turtle2a <354865938+turtle2a@users.noreply.github.com>
set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SOURCE_DIR="$SCRIPT_DIR/octep"
VFIO_CONFIG="$SCRIPT_DIR/modules-load.d/xgs-vfio.conf"
SYSCTL_CONFIG="$SCRIPT_DIR/sysctl.d/90-xgs-octep-forwarding.conf"
NAT_SCRIPT="$SCRIPT_DIR/scripts/nat/xgs-nat.sh"
NAT_LAN_SCRIPT="$SCRIPT_DIR/scripts/nat/xgs-lan.sh"
NAT_PORT4_SCRIPT="$SCRIPT_DIR/scripts/nat/nat-port4.sh"
NAT_OFF_SCRIPT="$SCRIPT_DIR/scripts/nat/nat-off.sh"
NAT_SERVICE="$SCRIPT_DIR/systemd/xgs-nat.service"
KEA_CONFIG="$SCRIPT_DIR/kea/kea-dhcp4.conf"
BLACKLIST_CONFIG="$SCRIPT_DIR/modprobe.d/xgs-octep.conf"
HEALTH_SCRIPT="$SCRIPT_DIR/scripts/xgs/npu-health.sh"
RUN_SCRIPT="$SCRIPT_DIR/scripts/xgs/coproc-exec.sh"
PLATFORM_SCRIPT="$SCRIPT_DIR/scripts/octep/coproc-inventory.sh"
OCTEP_PORT_SETUP_SCRIPT="$SCRIPT_DIR/scripts/octep/rpc-port-setup.sh"
OCTEP_RING_TEST_SCRIPT="$SCRIPT_DIR/scripts/octep/sdp-ring-test.sh"
OCTEP_OFFLOAD_ENABLE_SCRIPT="$SCRIPT_DIR/scripts/octep/offload-enable.sh"
OCTEP_OFFLOAD_CHECK_SCRIPT="$SCRIPT_DIR/scripts/octep/offload-check.sh"
OCTEP_SDP_BRINGUP_SCRIPT="$SCRIPT_DIR/scripts/octep/sdp-bringup.sh"
MGMT_LINK_SCRIPT="$SCRIPT_DIR/scripts/xgs/coproc-mgmt-net.sh"
HEALTH_SERVICE="$SCRIPT_DIR/systemd/xgs-npu-health.service"
HEALTH_TIMER="$SCRIPT_DIR/systemd/xgs-npu-health.timer"
OCTEP_SDP_BRINGUP_SERVICE="$SCRIPT_DIR/systemd/xgs-octep-sdp-bringup.service"
OCTEP_SDP_STATUS_SCRIPT="$SCRIPT_DIR/scripts/octep/sdp-status-check.sh"
OCTEP_SDP_STATUS_SERVICE="$SCRIPT_DIR/systemd/xgs-octep-sdp-status.service"
OCTEP_SDP_STATUS_TIMER="$SCRIPT_DIR/systemd/xgs-octep-sdp-status.timer"
UNINSTALL_SCRIPT="$SCRIPT_DIR/uninstall.sh"
DKMS_NAME=xgs-octep
DKMS_VERSION=0.1.2
EXPECTED_ALIAS='pci:v0000177Dd0000A300sv*sd*bc*sc*i*'
REPLACE_MANAGED=0
STEP_NO=0
STEP_TOTAL=9

DESTDIR=${DESTDIR:-}
XGS_ROOT="$DESTDIR/usr/local/xgs/linux"
KVER=${KVER:-$(uname -r)}
KDIR=${KDIR:-/lib/modules/$KVER/build}

fail() {
	echo "xgs-linux-install: $*" >&2
	exit 1
}

say() {
	echo "xgs-linux-install: $*"
}

# A warning is shown when it happens and listed again at the end.
WARNINGS=
warn() {
	echo "xgs-linux-install: WARNING: $*" >&2
	WARNINGS="$WARNINGS
  - $*"
}

# Any stop before the end says so, and where: the scroll above it can be long.
STEP_TITLE=
on_exit() {
	rc=$?
	[ -z "${BUILD_DIR:-}" ] || rm -rf "$BUILD_DIR"
	if [ "$rc" -ne 0 ]; then
		echo "" >&2
		if [ "$STEP_NO" = 0 ]; then
			echo "xgs-linux-install: *** INSTALL NOT COMPLETED: stopped before the first step ***" >&2
		else
			echo "xgs-linux-install: *** INSTALL NOT COMPLETED: stopped in step $STEP_NO of $STEP_TOTAL ($STEP_TITLE) ***" >&2
		fi
		echo "xgs-linux-install: the steps after it were not done. Fix the error shown above and run the installer again." >&2
	fi
}
trap on_exit EXIT

# Visible progress: every phase announces itself before it can block.
step() {
	STEP_NO=$((STEP_NO + 1))
	STEP_TITLE=$*
	echo ""
	echo "xgs-linux-install: [$STEP_NO/$STEP_TOTAL] $* ($(date +%H:%M:%S))"
}

# Bound a service action so a stuck unit cannot hang the installer.
run_timeout() {
	secs=$1
	shift
	if command -v timeout >/dev/null 2>&1; then
		timeout "$secs" "$@"
	else
		"$@"
	fi
}

KEEP_PORTS=0
for arg in "$@"; do
	case $arg in
	--replace-managed) REPLACE_MANAGED=1 ;;
	--keep-ports) KEEP_PORTS=1 ;;
	*) fail "usage: $0 [--replace-managed] [--keep-ports]" ;;
	esac
done

require_command() {
	command -v "$1" >/dev/null 2>&1 || fail "$1 is required"
}

install_config() {
	source=$1
	target=$2

	if [ -e "$target" ]; then
		if cmp -s "$source" "$target"; then
			return
		fi
		source_rules=$(grep -Ev '^[[:space:]]*(#|$)' "$source" || true)
		target_rules=$(grep -Ev '^[[:space:]]*(#|$)' "$target" || true)
		[ "$source_rules" = "$target_rules" ] ||
			fail "refusing to overwrite a different file: $target"
		echo "xgs-linux-install: preserving equivalent local config $target"
		return
	fi
	install -D -m 0644 "$source" "$target"
}

install_script() {
	source=$1
	target=$2

	install_file "$source" "$target" 0755
}

install_unit() {
	source=$1
	target=$2

	install_file "$source" "$target" 0644
}

install_data() {
	source=$1
	target=$2

	install_file "$source" "$target" 0644
}

install_file() {
	source=$1
	target=$2
	mode=$3

	if [ -e "$target" ] && ! cmp -s "$source" "$target" &&
	   [ "$REPLACE_MANAGED" -ne 1 ]; then
		fail "refusing to overwrite a different file: $target"
	fi
	install -D -m "$mode" "$source" "$target"
}

verify_module() {
	module=$1
	aliases=$(modinfo -F alias "$module") ||
		fail "cannot read PCI aliases from $module"
	printf '%s\n' "$aliases" | grep -Fqx "$EXPECTED_ALIAS" ||
		fail "module does not declare the expected PCI alias $EXPECTED_ALIAS"

	vermagic=$(modinfo -F vermagic "$module") ||
		fail "cannot read vermagic from $module"
	module_kernel=${vermagic%% *}
	[ "$module_kernel" = "$KVER" ] ||
		fail "module vermagic $module_kernel does not match target kernel $KVER"
}

for command in install cmp grep mktemp; do
	require_command "$command"
done

[ -f "$SOURCE_DIR/Makefile" ] || fail "missing external-module Makefile"
[ -f "$SOURCE_DIR/octep.c" ] || fail "missing OCTEP source"
[ -f "$SOURCE_DIR/dkms.conf" ] || fail "missing DKMS configuration"
[ -f "$VFIO_CONFIG" ] || fail "missing VFIO modules-load configuration"
[ -f "$BLACKLIST_CONFIG" ] || fail "missing OCTEP modprobe configuration"
[ -f "$HEALTH_SCRIPT" ] || fail "missing NPU health-check script"
[ -f "$RUN_SCRIPT" ] || fail "missing NPU console runner"
[ -f "$PLATFORM_SCRIPT" ] || fail "missing NPU platform script"
[ -f "$OCTEP_PORT_SETUP_SCRIPT" ] || fail "missing OCTEP port-setup script"
[ -f "$OCTEP_RING_TEST_SCRIPT" ] || fail "missing OCTEP ring-test script"
[ -f "$OCTEP_OFFLOAD_ENABLE_SCRIPT" ] || fail "missing OCTEP offload-enable script"
[ -f "$OCTEP_OFFLOAD_CHECK_SCRIPT" ] || fail "missing OCTEP offload-check script"
[ -f "$OCTEP_SDP_BRINGUP_SCRIPT" ] || fail "missing OCTEP SDP bring-up script"
[ -f "$MGMT_LINK_SCRIPT" ] || fail "missing NPU management-link script"
[ -f "$HEALTH_SERVICE" ] || fail "missing NPU health-check systemd unit"
[ -f "$HEALTH_TIMER" ] || fail "missing NPU health-check timer"
[ -f "$OCTEP_SDP_BRINGUP_SERVICE" ] ||
	fail "missing OCTEP SDP bring-up systemd unit"
[ -f "$OCTEP_SDP_STATUS_SCRIPT" ] ||
	fail "missing OCTEP SDP status-check script"
[ -f "$OCTEP_SDP_STATUS_SERVICE" ] ||
	fail "missing OCTEP SDP status-check systemd unit"
[ -f "$OCTEP_SDP_STATUS_TIMER" ] ||
	fail "missing OCTEP SDP status-check timer"
[ -f "$UNINSTALL_SCRIPT" ] || fail "missing Linux uninstall script"
for f in "$SYSCTL_CONFIG" "$NAT_SCRIPT" "$NAT_LAN_SCRIPT" "$NAT_PORT4_SCRIPT" "$NAT_OFF_SCRIPT" \
	"$NAT_SERVICE" "$KEA_CONFIG"; do
	[ -f "$f" ] || fail "missing file in the checkout: $f"
done

if [ -z "$DESTDIR" ]; then
	[ "$(id -u)" -eq 0 ] || fail "run as root, or set DESTDIR for a staged install"
	[ -f "$KDIR/Makefile" ] ||
		fail "kernel build tree not found: $KDIR; install matching kernel headers/devel or set KDIR"
	[ -f "/lib/modules/$KVER/build/Makefile" ] ||
		fail "DKMS requires matching kernel headers/devel at /lib/modules/$KVER/build; the installer will not install or upgrade a kernel"

	PACKAGE_MANAGER=
	PACKAGE_MANAGER_KIND=
	if command -v dnf >/dev/null 2>&1; then
		PACKAGE_MANAGER=$(command -v dnf)
		PACKAGE_MANAGER_KIND=dnf
	elif command -v yum >/dev/null 2>&1; then
		PACKAGE_MANAGER=$(command -v yum)
		PACKAGE_MANAGER_KIND=yum
	elif command -v apt-get >/dev/null 2>&1; then
		PACKAGE_MANAGER=$(command -v apt-get)
		PACKAGE_MANAGER_KIND=apt
	fi

	step "checking requirements (kernel $KVER, headers, build tools, DKMS)"
	say "kernel headers: /lib/modules/$KVER/build ok"
	if command -v dkms >/dev/null 2>&1; then
		say "dkms: $(command -v dkms) ($(dkms --version 2>/dev/null | head -n 1))"
	else
		say "dkms: not installed, will be installed"
	fi

	set --
	if [ "$PACKAGE_MANAGER_KIND" = apt ]; then
		command -v dkms >/dev/null 2>&1 || set -- "$@" dkms
		command -v iptables >/dev/null 2>&1 || set -- "$@" iptables
		command -v conntrack >/dev/null 2>&1 || set -- "$@" conntrack
		if ! command -v make >/dev/null 2>&1 || ! command -v gcc >/dev/null 2>&1 ||
		   ! command -v ld >/dev/null 2>&1; then
			set -- "$@" build-essential
		fi
		if ! command -v modinfo >/dev/null 2>&1 || ! command -v depmod >/dev/null 2>&1 ||
		   ! command -v modprobe >/dev/null 2>&1; then
			set -- "$@" kmod
		fi
	else
		command -v dkms >/dev/null 2>&1 || set -- "$@" dkms
		command -v iptables >/dev/null 2>&1 || set -- "$@" iptables
		command -v conntrack >/dev/null 2>&1 || set -- "$@" conntrack-tools
		command -v make >/dev/null 2>&1 || set -- "$@" make
		command -v gcc >/dev/null 2>&1 || set -- "$@" gcc
		command -v ld >/dev/null 2>&1 || set -- "$@" binutils
		if ! command -v modinfo >/dev/null 2>&1 || ! command -v depmod >/dev/null 2>&1 ||
		   ! command -v modprobe >/dev/null 2>&1; then
			set -- "$@" kmod
		fi
	fi
	if [ "$#" -gt 0 ]; then
		[ -n "$PACKAGE_MANAGER" ] ||
			fail "dnf, yum, or apt-get is required to install missing kernel-module build tools: $*"
		step "installing required packages: $*"
		say "these are downloaded with $PACKAGE_MANAGER_KIND: an internet connection is needed"
		if [ "$PACKAGE_MANAGER_KIND" = apt ]; then
			DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a "$PACKAGE_MANAGER" install -y \
				--no-install-recommends \
				-o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold "$@" ||
				fail "could not download or install the required packages: $*. Check the internet connection (the package manager's messages are above)"
		else
			"$PACKAGE_MANAGER" install -y "$@" ||
				fail "could not download or install the required packages: $*. Check the internet connection (the package manager's messages are above)"
		fi
	else
		step "required packages"
		say "all required packages are already installed"
	fi

	command -v dkms >/dev/null 2>&1 ||
		fail "DKMS package installation did not provide the dkms command"
	require_command modprobe
fi

for command in make gcc ld modinfo depmod; do
	require_command "$command"
done
[ -f "$KDIR/Makefile" ] || fail "kernel build tree not found: $KDIR"

BUILD_DIR=$(mktemp -d "${TMPDIR:-/tmp}/xgs-octep.XXXXXX")
trap 'exit 1' HUP INT TERM

step "compiling the OCTEP module against $KDIR (about 1 minute)"
install -d -m 0755 "$BUILD_DIR"
cp "$SOURCE_DIR/Makefile" "$SOURCE_DIR/octep.c" "$BUILD_DIR/"
make -C "$KDIR" M="$BUILD_DIR" W=1 modules
MODULE="$BUILD_DIR/octep.ko"
[ -f "$MODULE" ] || fail "kernel build did not produce octep.ko"
verify_module "$MODULE"
say "module built and verified"

step "installing configuration, scripts and systemd units"

install_config "$VFIO_CONFIG" "$DESTDIR/etc/modules-load.d/xgs-vfio.conf"
install_config "$SYSCTL_CONFIG" "$DESTDIR/etc/sysctl.d/90-xgs-octep-forwarding.conf"
install_config "$SYSCTL_CONFIG" "$XGS_ROOT/sysctl.d/90-xgs-octep-forwarding.conf"
install_config "$BLACKLIST_CONFIG" "$DESTDIR/etc/modprobe.d/xgs-octep.conf"
install_config "$VFIO_CONFIG" "$XGS_ROOT/modules-load.d/xgs-vfio.conf"
install_config "$BLACKLIST_CONFIG" "$XGS_ROOT/modprobe.d/xgs-octep.conf"
install_script "$SCRIPT_DIR/install.sh" "$XGS_ROOT/install.sh"
install_script "$UNINSTALL_SCRIPT" "$XGS_ROOT/uninstall.sh"
install_data "$SOURCE_DIR/Makefile" "$XGS_ROOT/octep/Makefile"
install_data "$SOURCE_DIR/octep.c" "$XGS_ROOT/octep/octep.c"
install_data "$SOURCE_DIR/dkms.conf" "$XGS_ROOT/octep/dkms.conf"
install_script "$HEALTH_SCRIPT" "$XGS_ROOT/scripts/xgs/npu-health.sh"
install_script "$RUN_SCRIPT" "$XGS_ROOT/scripts/xgs/coproc-exec.sh"
install_script "$PLATFORM_SCRIPT" "$XGS_ROOT/scripts/octep/coproc-inventory.sh"
install_script "$OCTEP_PORT_SETUP_SCRIPT" "$XGS_ROOT/scripts/octep/rpc-port-setup.sh"
install_script "$OCTEP_RING_TEST_SCRIPT" "$XGS_ROOT/scripts/octep/sdp-ring-test.sh"
install_script "$OCTEP_OFFLOAD_ENABLE_SCRIPT" "$XGS_ROOT/scripts/octep/offload-enable.sh"
install_script "$OCTEP_OFFLOAD_CHECK_SCRIPT" "$XGS_ROOT/scripts/octep/offload-check.sh"
install_script "$OCTEP_SDP_BRINGUP_SCRIPT" "$XGS_ROOT/scripts/octep/sdp-bringup.sh"
install_script "$MGMT_LINK_SCRIPT" "$XGS_ROOT/scripts/xgs/coproc-mgmt-net.sh"
# Names used by installs made before 2026-12-04: the three scripts above under
# their earlier names. The health data folder is now /var/lib/xgs-octeon and is
# filled again by the health check within five minutes.
for old in scripts/xgs/npu-run.sh scripts/octep/npu-platform.sh scripts/npuctl/mgmt-link.sh; do
	if [ -e "$XGS_ROOT/$old" ]; then
		rm -f -- "$XGS_ROOT/$old" && echo "xgs-linux-install: removed earlier $XGS_ROOT/$old"
	fi
done
[ ! -d "$XGS_ROOT/scripts/npuctl" ] || rmdir "$XGS_ROOT/scripts/npuctl" 2>/dev/null || true
install_unit "$HEALTH_SERVICE" "$XGS_ROOT/systemd/xgs-npu-health.service"
install_unit "$HEALTH_TIMER" "$XGS_ROOT/systemd/xgs-npu-health.timer"
install_unit "$OCTEP_SDP_BRINGUP_SERVICE" \
	"$XGS_ROOT/systemd/xgs-octep-sdp-bringup.service"
install_script "$OCTEP_SDP_STATUS_SCRIPT" \
	"$XGS_ROOT/scripts/octep/sdp-status-check.sh"
install_unit "$OCTEP_SDP_STATUS_SERVICE" \
	"$XGS_ROOT/systemd/xgs-octep-sdp-status.service"
install_unit "$OCTEP_SDP_STATUS_TIMER" \
	"$XGS_ROOT/systemd/xgs-octep-sdp-status.timer"
# Reference copies the uninstaller compares against: with these in place the
# installed uninstall.sh works on its own, without the project folder.
install_unit "$NAT_SERVICE" "$XGS_ROOT/systemd/xgs-nat.service"
install_unit "$SCRIPT_DIR/systemd/xgs-hardening.service" "$XGS_ROOT/systemd/xgs-hardening.service"
install_data "$KEA_CONFIG" "$XGS_ROOT/kea/kea-dhcp4.conf"
install_data "$SCRIPT_DIR/cron/xgs-auto-update" "$XGS_ROOT/cron/xgs-auto-update"
# A first install starts with the default layout; an update of an existing
# install keeps the port settings (see the check after the NAT service below).
FIRST_INSTALL=0
[ -e "$XGS_ROOT/scripts/nat/xgs-nat.sh" ] || FIRST_INSTALL=1
install_script "$NAT_SCRIPT" "$XGS_ROOT/scripts/nat/xgs-nat.sh"
install_script "$NAT_LAN_SCRIPT" "$XGS_ROOT/scripts/nat/xgs-lan.sh"
install_script "$NAT_PORT4_SCRIPT" "$XGS_ROOT/scripts/nat/nat-port4.sh"
install_script "$NAT_OFF_SCRIPT" "$XGS_ROOT/scripts/nat/nat-off.sh"
install_script "$SCRIPT_DIR/scripts/nat/xgs-port.sh" "$XGS_ROOT/scripts/nat/xgs-port.sh"
install_data "$SCRIPT_DIR/scripts/nat/README.md" "$XGS_ROOT/scripts/nat/README.md"
install_script "$SCRIPT_DIR/scripts/nat/xgs-hardening.sh" "$XGS_ROOT/scripts/nat/xgs-hardening.sh"
install_script "$SCRIPT_DIR/scripts/nat/xgs-ufw-admin.sh" "$XGS_ROOT/scripts/nat/xgs-ufw-admin.sh"
install_script "$SCRIPT_DIR/scripts/xgs/xgs-auto-update.sh" "$XGS_ROOT/scripts/xgs/xgs-auto-update.sh"
install_script "$SCRIPT_DIR/scripts/xgs/xgs-auto-update-ctl.sh" "$XGS_ROOT/scripts/xgs/xgs-auto-update-ctl.sh"
install_data "$SCRIPT_DIR/cron/xgs-auto-update" "$DESTDIR/etc/cron.d/xgs-auto-update"
install_unit "$NAT_SERVICE" "$DESTDIR/usr/lib/systemd/system/xgs-nat.service"
install_unit "$SCRIPT_DIR/systemd/xgs-hardening.service" "$DESTDIR/usr/lib/systemd/system/xgs-hardening.service"
install_unit "$HEALTH_SERVICE" "$DESTDIR/usr/lib/systemd/system/xgs-npu-health.service"
install_unit "$HEALTH_TIMER" "$DESTDIR/usr/lib/systemd/system/xgs-npu-health.timer"
install_unit "$OCTEP_SDP_BRINGUP_SERVICE" \
	"$DESTDIR/usr/lib/systemd/system/xgs-octep-sdp-bringup.service"
install_unit "$OCTEP_SDP_STATUS_SERVICE" \
	"$DESTDIR/usr/lib/systemd/system/xgs-octep-sdp-status.service"
install_unit "$OCTEP_SDP_STATUS_TIMER" \
	"$DESTDIR/usr/lib/systemd/system/xgs-octep-sdp-status.timer"

DKMS_SOURCE="$DESTDIR/usr/src/$DKMS_NAME-$DKMS_VERSION"
DKMS_SOURCE_CHANGED=0
for source_file in Makefile octep.c dkms.conf; do
	if [ ! -f "$DKMS_SOURCE/$source_file" ] ||
	   ! cmp -s "$SOURCE_DIR/$source_file" "$DKMS_SOURCE/$source_file"; then
		DKMS_SOURCE_CHANGED=1
	fi
done
install -d -m 0755 "$DKMS_SOURCE"
install -m 0644 "$SOURCE_DIR/Makefile" "$SOURCE_DIR/octep.c" \
	"$SOURCE_DIR/dkms.conf" "$DKMS_SOURCE/"

if [ -n "$DESTDIR" ]; then
	MODULE_TARGET="$DESTDIR/lib/modules/$KVER/updates/xgs-octep/octep.ko"
	if [ -e "$MODULE_TARGET" ] && ! cmp -s "$MODULE" "$MODULE_TARGET"; then
		fail "refusing to overwrite a different module: $MODULE_TARGET"
	fi
	install -D -m 0644 "$MODULE" "$MODULE_TARGET"
	depmod -b "$DESTDIR" "$KVER"
	echo "xgs-linux-install: staged OCTEP module and VFIO configuration for $KVER"
	echo "xgs-linux-install: DKMS registration occurs when install.sh runs on the target"
	exit 0
fi

	step "registering and building the DKMS module (slow: may rebuild initramfs; please wait)"
	DKMS_STATUS=$(dkms status -m "$DKMS_NAME" -v "$DKMS_VERSION" -k "$KVER" 2>/dev/null || true)
	if ! printf '%s\n' "$DKMS_STATUS" | grep -Fq ': installed' ||
	   [ "$DKMS_SOURCE_CHANGED" -eq 1 ]; then
		if ! dkms status -m "$DKMS_NAME" -v "$DKMS_VERSION" 2>/dev/null |
			grep -Fq "$DKMS_NAME/$DKMS_VERSION"; then
			dkms add -m "$DKMS_NAME" -v "$DKMS_VERSION"
		fi
		say "dkms build running"
		dkms build --force -m "$DKMS_NAME" -v "$DKMS_VERSION" -k "$KVER"
		say "dkms install running (initramfs update can take a minute)"
		dkms install --force -m "$DKMS_NAME" -v "$DKMS_VERSION" -k "$KVER"
	else
		echo "xgs-linux-install: OCTEP is already installed for $KVER; skipping DKMS rebuild"
fi

# Drop superseded registrations so a new kernel never auto-builds stale source. A version is
# removed only when no kernel has it installed, because "dkms remove" deletes the module file
# of every kernel it is installed for.
for OLD_VER in $(dkms status -m "$DKMS_NAME" 2>/dev/null |
	sed -E 's#^[^/,]+[/,] ?([^,: ]+).*#\1#' | sort -u); do
	[ "$OLD_VER" != "$DKMS_VERSION" ] || continue
	if dkms status -m "$DKMS_NAME" -v "$OLD_VER" 2>/dev/null | grep -Fq ': installed'; then
		echo "xgs-linux-install: keeping $DKMS_NAME/$OLD_VER (still installed for an older kernel)"
	else
		dkms remove -m "$DKMS_NAME" -v "$OLD_VER" --all >/dev/null 2>&1 &&
			echo "xgs-linux-install: removed unused $DKMS_NAME/$OLD_VER" ||
			echo "xgs-linux-install: could not remove $DKMS_NAME/$OLD_VER (continuing)"
	fi
done

INSTALLED_ALIASES=$(modinfo -k "$KVER" -F alias octep) ||
	fail "DKMS did not install octep for kernel $KVER"
printf '%s\n' "$INSTALLED_ALIASES" | grep -Fqx "$EXPECTED_ALIAS" ||
	fail "installed octep module is missing the expected PCI alias"
INSTALLED_VERMAGIC=$(modinfo -k "$KVER" -F vermagic octep) ||
	fail "cannot read installed octep vermagic"
[ "${INSTALLED_VERMAGIC%% *}" = "$KVER" ] ||
	fail "installed octep module does not match kernel $KVER"

step "loading VFIO modules"
for module in vfio vfio_iommu_type1 vfio-pci; do
	modprobe "$module"
done

require_command systemctl
step "enabling OCTEP systemd units"
systemctl daemon-reload
systemctl enable --quiet xgs-octep-sdp-bringup.service
systemctl enable --quiet xgs-npu-health.service
systemctl enable --quiet xgs-npu-health.timer
systemctl start --quiet xgs-npu-health.timer
systemctl enable --quiet xgs-octep-sdp-status.timer
systemctl start --quiet xgs-octep-sdp-status.timer

step "installing DHCP (Kea) for the LAN ports"
if ! systemctl cat kea-dhcp4.service >/dev/null 2>&1 &&
   ! systemctl cat kea-dhcp4-server.service >/dev/null 2>&1; then
	if [ "$PACKAGE_MANAGER_KIND" = apt ]; then
		kea_pkg=kea-dhcp4-server
	else
		kea_pkg=kea
	fi
	say "downloading and installing $kea_pkg (an internet connection is needed)"
	if [ "$PACKAGE_MANAGER_KIND" = apt ]; then
		DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a "$PACKAGE_MANAGER" install -y \
			--no-install-recommends \
			-o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold \
			"$kea_pkg" || warn "could not download or install $kea_pkg (no internet connection?); LAN ports will not serve DHCP"
	else
		"$PACKAGE_MANAGER" install -y "$kea_pkg" ||
			warn "could not download or install $kea_pkg (no internet connection?); LAN ports will not serve DHCP"
	fi
fi
kea_unit=
for u in kea-dhcp4.service kea-dhcp4-server.service; do
	if systemctl cat "$u" >/dev/null 2>&1; then kea_unit=$u; break; fi
done
if [ -e /etc/dnsmasq.d/xgs-lan.conf ]; then
	rm -f /etc/dnsmasq.d/xgs-lan.conf
	systemctl try-restart dnsmasq.service >/dev/null 2>&1 || true
fi
if [ -n "$kea_unit" ]; then
	# The distro package ships its own kea-dhcp4.conf; keep it once as .dist
	if [ -e /etc/kea/kea-dhcp4.conf ] && ! cmp -s "$KEA_CONFIG" /etc/kea/kea-dhcp4.conf &&
	   [ ! -e /etc/kea/kea-dhcp4.conf.dist ]; then
		cp -p /etc/kea/kea-dhcp4.conf /etc/kea/kea-dhcp4.conf.dist
		say "kept the distro Kea config as /etc/kea/kea-dhcp4.conf.dist"
	fi
	install -D -m 0644 "$KEA_CONFIG" /etc/kea/kea-dhcp4.conf
	# Operator-owned static leases; never overwritten once it exists
	[ -e /etc/kea/xgs-reservations.json ] ||
		printf '[]\n' | install -D -m 0644 /dev/stdin /etc/kea/xgs-reservations.json
	systemctl enable --quiet "$kea_unit"
	say "starting $kea_unit (up to 60 s)"
	run_timeout 60 systemctl restart "$kea_unit" ||
		warn "$kea_unit did not start now (LAN ports appear after bring-up); check: journalctl -u $kea_unit"
else
	warn "no Kea service found; LAN ports will not serve DHCP"
fi

step "NAT and firewall (ufw)"
systemctl enable --quiet xgs-nat.service
# Optional conntrack tuning and packet sanity filtering: installed always, enabled only on request.
if [ "${XGS_HARDENING:-0}" = 1 ]; then
	systemctl enable --quiet xgs-hardening.service
	say "xgs-hardening.service enabled (conntrack tuning, mangle sanity filter)"
fi
# Unattended updates at 05:00 and 13:00 (/etc/cron.d/xgs-auto-update) need a cron daemon
# (Fedora: cronie/crond; Debian/Mint: cron). Kernel packages are held back.
cron_unit=
find_cron_unit() {
	cron_unit=
	for u in crond.service cron.service; do
		if systemctl cat "$u" >/dev/null 2>&1; then cron_unit=$u; break; fi
	done
}
step "Unattended updates (cron)"
find_cron_unit
if [ -z "$cron_unit" ]; then
	if command -v dnf >/dev/null 2>&1; then
		say "no cron daemon found; installing cronie (dnf)"
		dnf -y install cronie >/dev/null 2>&1 || true
	elif command -v apt-get >/dev/null 2>&1; then
		say "no cron daemon found; installing cron (apt)"
		DEBIAN_FRONTEND=noninteractive apt-get -y install cron >/dev/null 2>&1 || true
	elif command -v pacman >/dev/null 2>&1; then
		say "no cron daemon found; installing cronie (pacman)"
		pacman -S --needed --noconfirm cronie >/dev/null 2>&1 || true
	else
		echo "xgs-linux-install: no dnf, apt-get or pacman; skipping cron install (continuing)" >&2
	fi
	find_cron_unit
else
	say "cron daemon present: $cron_unit"
fi
if [ -n "$cron_unit" ]; then
	systemctl enable --quiet --now "$cron_unit" || echo "xgs-linux-install: could not start $cron_unit" >&2
	say "unattended updates scheduled 05:00 and 13:00 (disable: $XGS_ROOT/scripts/xgs/xgs-auto-update-ctl.sh disable)"
else
	echo "xgs-linux-install: no cron daemon (cronie/cron); unattended updates will not run until one is installed" >&2
fi
# CPU microcode comes from the distro (best effort; Debian needs non-free-firmware for these).
# XGS_SKIP_MICROCODE=1 skips it.
if [ "${XGS_SKIP_MICROCODE:-0}" != 1 ]; then
	ucode_pkg=
	case $(grep -m1 '^vendor_id' /proc/cpuinfo 2>/dev/null) in
	*AuthenticAMD*) ucode_pkg_dnf=amd-ucode-firmware; ucode_pkg_apt=amd64-microcode; ucode_pkg_pacman=amd-ucode ;;
	*GenuineIntel*) ucode_pkg_dnf=microcode_ctl; ucode_pkg_apt=intel-microcode; ucode_pkg_pacman=intel-ucode ;;
	*) ucode_pkg_dnf=; ucode_pkg_apt=; ucode_pkg_pacman= ;;
	esac
	if command -v dnf >/dev/null 2>&1; then
		ucode_pkg=$ucode_pkg_dnf
		[ -z "$ucode_pkg" ] || rpm -q "$ucode_pkg" >/dev/null 2>&1 || dnf -y install "$ucode_pkg" >/dev/null 2>&1 || ucode_pkg="!$ucode_pkg"
	elif command -v apt-get >/dev/null 2>&1; then
		ucode_pkg=$ucode_pkg_apt
		[ -z "$ucode_pkg" ] || dpkg -s "$ucode_pkg" >/dev/null 2>&1 || DEBIAN_FRONTEND=noninteractive apt-get -y install "$ucode_pkg" >/dev/null 2>&1 || ucode_pkg="!$ucode_pkg"
	elif command -v pacman >/dev/null 2>&1; then
		ucode_pkg=$ucode_pkg_pacman
		[ -z "$ucode_pkg" ] || pacman -Q "$ucode_pkg" >/dev/null 2>&1 || pacman -S --needed --noconfirm "$ucode_pkg" >/dev/null 2>&1 || ucode_pkg="!$ucode_pkg"
	fi
	case $ucode_pkg in
	'') ;;
	!*) echo "xgs-linux-install: could not install CPU microcode package ${ucode_pkg#!}; install it manually" >&2 ;;
	*) say "CPU microcode package present: $ucode_pkg" ;;
	esac
fi
say "xgs-nat.service enabled: NAT/policy route out Port 2 (octep1) starts at boot"
# The installer leaves the ports, NAT and addressing at the default layout:
# Port 2 is the WAN on DHCP, the other ports are LAN ports. --keep-ports keeps
# the settings in /etc/xgs-nat.conf instead (the automatic update uses it).
if [ -z "$DESTDIR" ]; then
	if [ "$KEEP_PORTS" = 1 ]; then
		if [ -r /etc/xgs-nat.conf ] &&
		   grep -Eq '^(WAN|WAN_ADDR|GW|WAN_DNS|LAN_ADDR_octep[0-9])=' /etc/xgs-nat.conf; then
			warn "--keep-ports: your port settings in /etc/xgs-nat.conf are kept and used: $(grep -E '^(WAN|WAN_ADDR|GW|WAN_DNS|LAN_ADDR_octep[0-9])=' /etc/xgs-nat.conf | tr '\n' ' '). For the default layout: sudo $XGS_ROOT/scripts/nat/xgs-port.sh reset"
		fi
	elif [ "$FIRST_INSTALL" = 0 ] && [ -e /sys/class/net/octep1 ] &&
	     /bin/sh "$XGS_ROOT/scripts/nat/xgs-port.sh" reset; then
		say "ports, NAT and addressing are at the install default (Port 2 is the WAN on DHCP, the other ports are LAN ports)"
	else
		rm -f /etc/xgs-nat-off
		if [ -e /etc/xgs-nat.conf ]; then
			mv -f /etc/xgs-nat.conf /etc/xgs-nat.conf.before-install &&
				warn "earlier port settings were set aside as /etc/xgs-nat.conf.before-install; the default layout (Port 2 is the WAN on DHCP, the other ports are LAN ports) applies from the next restart of the appliance"
		fi
	fi
fi
# Firewall: ufw is installed and enabled here, and stays enabled at boot. Two basic inbound rules,
# both by source subnet and not tied to a port name: the management subnet and the LAN subnets. Nothing is allowed in from
# the WAN, so ufw's default (deny incoming, allow outgoing) covers it. Outbound needs no rules.
#   XGS_UFW=0            leave the firewall alone (nothing installed or enabled)
#   XGS_UFW_MGMT_NET=    management subnet(s) (default: the subnet of every non-NPU port that has an address)
#   XGS_UFW_LAN_NETS=    LAN subnets (default: the first LAN, 10.4.4.0/28; a list adds more; "none" adds no LAN rule)
XGS_LAN_NETS_DEFAULT="10.4.4.0/28"
ufw_active() { ufw status 2>/dev/null | grep -q '^Status: active'; }
# Management subnets: the IPv4 subnet of every port that is not an NPU port and has an address now.
# No port name is assumed, so an onboard port and a USB Ethernet adapter are found the same way.
ufw_mgmt_nets() {
	if [ -n "${XGS_UFW_MGMT_NET:-}" ]; then
		echo "$XGS_UFW_MGMT_NET"
		return 0
	fi
	ip -o -4 route show scope link 2>/dev/null | while read -r net _ dev _; do
		case $dev in lo | octep* | docker* | virbr* | veth* | br-* | tun* | tap* | wg*) continue ;; esac
		[ ! -e "/sys/bus/pci/devices/${NPU_PCI:-0000:01:00.0}/net/$dev" ] || continue
		case $net in 169.254.* | *[!0-9./]* | '') continue ;; esac
		echo "$net"
	done | sort -u
}
UFW_MGMT_OK=0
ufw_lan_rules() {
	for mgmt_net in $(ufw_mgmt_nets); do
		case $mgmt_net in *[!0-9./]*) warn "ufw: skipping invalid management subnet $mgmt_net"; continue ;; esac
		# The subnet rule goes in before the rules of earlier releases are removed, so a session is never cut off.
		if ufw allow in from "$mgmt_net" >/dev/null; then
			say "ufw: allow in from $mgmt_net (management subnet)"
			UFW_MGMT_OK=1
			ufw delete allow in on enp2s0 from "$mgmt_net" >/dev/null 2>&1 || true
		fi
	done
	if [ "$UFW_MGMT_OK" = 1 ]; then
		ufw delete allow in on enp2s0 >/dev/null 2>&1 || true
	else
		warn "ufw: no management subnet found (no non-NPU port has an address); set XGS_UFW_MGMT_NET=<subnet> and run the installer again"
	fi
	# Per-port rules written by earlier releases.
	for i in 0 2 3 4 5 6 7 8 9; do
		ufw delete allow in on octep$i proto udp to any port 67 >/dev/null 2>&1 || true
		ufw delete allow in on octep$i >/dev/null 2>&1 || true
	done
	lan_nets=${XGS_UFW_LAN_NETS:-$XGS_LAN_NETS_DEFAULT}
	[ "$lan_nets" != none ] || return 0
	for net in $lan_nets; do
		case $net in *[!0-9./]*) warn "ufw: skipping invalid LAN subnet $net"; continue ;; esac
		ufw allow in from "$net" >/dev/null && say "ufw: allow in from $net"
	done
}
if [ "${XGS_UFW:-1}" = 1 ]; then
	if systemctl is-active --quiet firewalld 2>/dev/null; then
		warn "firewalld is active; ufw is not installed or enabled next to it. Firewall rules are yours to set."
	else
		if ! command -v ufw >/dev/null 2>&1; then
			say "installing ufw"
			if [ "$PACKAGE_MANAGER_KIND" = apt ]; then
				DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a "$PACKAGE_MANAGER" install -y \
					--no-install-recommends \
					-o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold \
					ufw || warn "could not install ufw"
			elif [ -n "$PACKAGE_MANAGER" ]; then
				"$PACKAGE_MANAGER" install -y ufw || warn "could not install ufw"
			else
				warn "no package manager found; install ufw yourself and run the installer again"
			fi
		fi
		if command -v ufw >/dev/null 2>&1 && ! ufw_active; then
			# The allow rules go in first, so an ssh session from the management or a LAN subnet survives the enable.
			ufw_lan_rules
			if [ "$UFW_MGMT_OK" = 1 ] || [ "${XGS_UFW_FORCE:-0}" = 1 ]; then
				ufw --force enable >/dev/null && say "ufw enabled (also at boot)"
				systemctl enable --quiet ufw.service 2>/dev/null || true
			else
				warn "ufw NOT enabled: without a management rule it could lock you out. Set XGS_UFW_MGMT_NET=<subnet>, or XGS_UFW_FORCE=1 to enable anyway"
			fi
		fi
	fi
fi
if command -v ufw >/dev/null 2>&1 && ufw_active; then
	say "ufw is active: inbound allowed from the management subnet and the LAN subnet; the WAN is blocked by ufw's default"
	ufw_lan_rules
	# Forwarded LAN traffic: ufw's FORWARD policy is drop by default
	if grep -q '^DEFAULT_FORWARD_POLICY="DROP"' /etc/default/ufw 2>/dev/null; then
		for i in 0 2 3 4 5 6 7 8 9; do
			ufw route allow in on octep$i out on octep1 >/dev/null &&
				say "ufw: route octep$i -> octep1"
		done
	fi
	# The NPU is a separate Linux system with PCIe DMA into the host: on its link only the NPU address
	# may reach the host's own link address; nothing else is accepted and nothing is forwarded. The link
	# is the netdev the driver registers on the NPU's PCI function (not octepN); XGS_NPU_LINK_IF overrides.
	# XGS_UFW_NPU_ISOLATE=0 skips this; XGS_NPU_PORTS="22 ..." limits it to those tcp ports.
	if [ "${XGS_UFW_NPU_ISOLATE:-1}" = 1 ]; then
		npu_host=${NPU_HOST_ADDR:-169.254.254.1}
		npu_addr=${NPU_LINK_PEER:-169.254.254.2}
		npu_if=${XGS_NPU_LINK_IF:-}
		if [ -z "$npu_if" ]; then
			for d in /sys/bus/pci/devices/${NPU_PCI:-0000:01:00.0}/net/*; do
				n=${d##*/}
				case $n in octep*|'*') ;; *) npu_if=$n; break ;; esac
			done
		fi
		if [ -z "$npu_if" ]; then
			say "ufw: NPU link interface not found (set XGS_NPU_LINK_IF); NPU isolation rules skipped"
		else
			ufw route insert 1 deny in on "$npu_if" >/dev/null && say "ufw: no forwarding from $npu_if"
			ufw insert 1 deny in on "$npu_if" >/dev/null
			if [ -n "${XGS_NPU_PORTS:-}" ]; then
				for p in $XGS_NPU_PORTS; do
					ufw insert 1 allow in on "$npu_if" proto tcp from "$npu_addr" to "$npu_host" port "$p" >/dev/null
				done
			else
				ufw insert 1 allow in on "$npu_if" from "$npu_addr" to "$npu_host" >/dev/null
			fi
			say "ufw: $npu_if accepts only $npu_addr -> $npu_host"
		fi
	fi
	# The NPU's ssh private key must not be readable by other users (ssh also refuses it otherwise)
	[ -f /etc/keys/mvmgt.x86 ] && chmod 600 /etc/keys/mvmgt.x86
else
	warn "ufw is not active: the router's own services are not firewalled (forwarded traffic still is, by xgs-nat)"
fi

# Boot options from docs/boot-loader-requirements.md: missing ones are merged into /etc/default/grub
# (backup first, restored on failure). XGS_BOOT_EDIT=0 skips; DESTDIR installs never touch it.
BOOT_CHANGED=0
if [ -z "$DESTDIR" ]; then
	boot_rc=0
	sh "$SCRIPT_DIR/scripts/boot/xgs-grub-required.sh" || boot_rc=$?
	case $boot_rc in
	0) ;;
	3) BOOT_CHANGED=1 ;;
	*) echo "xgs-linux-install: boot option update failed; boot loader unchanged, apply docs/boot-loader-requirements.md manually" >&2 ;;
	esac
fi

echo ""
echo "xgs-linux-install: DONE. Summary:"
echo "xgs-linux-install: default NAT: all LAN ports routed via Port 2 (octep1); optional: $XGS_ROOT/scripts/nat/nat-port4.sh or nat-off.sh"
echo "xgs-linux-install: installed OCTEP for $KVER and enabled DKMS kernel-update builds"
echo "xgs-linux-install: loaded VFIO modules only; octep was not loaded or bound"
echo "xgs-linux-install: enabled boot-time OCTEP load, SDP ring bring-up, and front-port setup"
echo "xgs-linux-install: enabled 30-second status checks and retries until OCTEP bring-up succeeds"
echo "xgs-linux-install: enabled read-only PCI and serial-console health collection at boot and every five minutes"
echo "xgs-linux-install: scripts and controls installed under /usr/local/xgs/linux"
echo "xgs-linux-install: use sudo /usr/local/xgs/linux/scripts/octep/sdp-bringup.sh to manually arm rings"
echo "xgs-linux-install: use sudo /usr/local/xgs/linux/scripts/octep/sdp-ring-test.sh for a guarded ring reload test"
if [ "$BOOT_CHANGED" = 1 ]; then
	echo "xgs-linux-install: boot loader updated (backup under /var/backups/xgs-grub-*); DKMS initramfs behavior follows system configuration"
elif [ -z "$DESTDIR" ]; then
	echo "xgs-linux-install: boot loader unchanged (required options already present, skipped, or not GRUB); DKMS initramfs behavior follows system configuration"
fi
# Read-only check of the management port. Nothing is changed: that port and its
# NetworkManager profiles belong to the operator. An automatic (DHCP) profile on
# it can win at boot and take an address from the LAN DHCP server set up above,
# which moves the port off its fixed address.
mgmt_if=${XGS_MGMT_IF:-enp2s0}
if [ -z "$DESTDIR" ] && [ -d "/sys/class/net/$mgmt_if" ] && command -v nmcli >/dev/null 2>&1 &&
   systemctl is-active --quiet NetworkManager; then
	for mgmt_uuid in $(nmcli -g UUID connection show 2>/dev/null); do
		[ "$(nmcli -g connection.interface-name connection show "$mgmt_uuid" 2>/dev/null)" = "$mgmt_if" ] || continue
		[ "$(nmcli -g ipv4.method connection show "$mgmt_uuid" 2>/dev/null)" = auto ] || continue
		[ "$(nmcli -g connection.autoconnect connection show "$mgmt_uuid" 2>/dev/null)" = yes ] || continue
		mgmt_name=$(nmcli -g connection.id connection show "$mgmt_uuid" 2>/dev/null)
		echo ""
		warn "management port $mgmt_if has an automatic (DHCP) profile: '$mgmt_name'"
		echo "xgs-linux-install: it can replace the fixed address of $mgmt_if after a reboot and cut off management access."
		echo "xgs-linux-install: if $mgmt_if should keep a fixed address, delete it yourself: sudo nmcli connection delete uuid $mgmt_uuid"
	done
fi
# Name resolution for the appliance itself (git, package updates over SSH).
# /etc/resolv.conf must name at least one DNS server other than this host.
# When it does not, keep a copy and put two public servers first; lines already
# in the file stay below them. A file that names an outside server is left
# alone, and no NetworkManager profile is changed.
if [ -z "$DESTDIR" ]; then
	dns_remote=$(awk '$1 == "nameserver" && $2 !~ /^(127\.|::1$)/ { print $2 }' /etc/resolv.conf 2>/dev/null || true)
	if [ -z "$dns_remote" ]; then
		echo ""
		if [ -L /etc/resolv.conf ]; then
			echo "xgs-linux-install: NOTE: /etc/resolv.conf is a link to $(readlink /etc/resolv.conf) (managed by a local resolver); left unchanged."
		else
			[ -e /etc/resolv.conf ] && cp -p /etc/resolv.conf /etc/resolv.conf.xgs-bak
			{
				printf 'nameserver 9.9.9.9\nnameserver 64.6.64.6\n'
				if [ -e /etc/resolv.conf ]; then cat /etc/resolv.conf.xgs-bak; fi
			} > /etc/resolv.conf.xgs-new && mv /etc/resolv.conf.xgs-new /etc/resolv.conf
			echo "xgs-linux-install: /etc/resolv.conf named no outside DNS server: added 9.9.9.9 and 64.6.64.6 (a previous file is kept as /etc/resolv.conf.xgs-bak)."
			echo "xgs-linux-install: NetworkManager can rewrite this file at a reboot; to keep your own servers, set them on the management port"
			echo "xgs-linux-install: and remove any DNS override under /etc/NetworkManager/conf.d/ ([global-dns-domain-*] or a dns= line)."
		fi
	fi
fi
if [ -n "$WARNINGS" ]; then
	echo ""
	echo "xgs-linux-install: finished with warnings:$WARNINGS"
fi
if [ -z "$DESTDIR" ]; then
	echo ""
	echo "xgs-linux-install: *** REBOOT REQUIRED to load OCTEP and apply boot options: sudo reboot ***"
fi
