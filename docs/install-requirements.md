# Install Requirements

The installer supports DNF/YUM and APT for missing build tools. It does not
install or upgrade the running kernel or its matching build files.

## Prepare and Transfer the Linux Installation

First perform a full or minimal Linux OS installation onto the donor disk on
another system. This must be an actual bootable OS installation; installing
only libraries or build dependencies on the donor is not sufficient. Before
moving the disk, apply the GRUB settings and regenerate the boot configuration
as described in [Boot Loader Requirements](boot-loader-requirements.md).

Prior to shutting down this donor pc ensure SSH server and XRDP are installed 
and working prior on this donor machine,this will help in the event the serial
console is a problem.

It will help if dhcp is on the donor machine and appliance LAN i.e. 
( MGMT port on facia of appliance) and is operational, as ssh and xrdp should work directly
after the disk is transferred to the appliance.

Preparing for the WAN adapter's network (PORTS 2 & 4 on appliance facia) 
( see post installation section) when it comes up after the final boot is optional ,
but its is recommended to have a separate network with dhcp.

Note,this can be changed later.


Shut down the donor system, remove the prepared disk, and install or attach it
to the XGS appliance. Configure the appliance's firmware or boot selection to
boot from this donor-installed disk. After booting the appliance, complete any
remaining OS setup there, install the matching kernel build files described
below. Copy or extract the Linux project tree onto the appliance. The OCTEP
project installer is `install.sh` at the root of that tree, alongside
`README.md` and the `octep/` directory. From the project root, run:

```sh
sudo sh ./install.sh
```

Or run it by absolute path from another directory, replacing the example path
with the location of the project tree:

```sh
sudo sh /path/to/xgs-octeon-linux/install.sh
```



## Requirements

- A supported OCTEON TX appliance and a Linux system using systemd.
- Root access to install the driver and systemd units.
- `ufw` as the firewall. The installer installs and enables it; see [Firewall (ufw)](#firewall-ufw).
- Kernel development files matching the running kernel:
  - Fedora, RHEL, Rocky Linux, or AlmaLinux: `kernel-devel` for `uname -r`.
  - Debian or Linux Mint: `linux-headers` for `uname -r`.
- Kernel-module build tools: GCC (`gcc`), `make`, the linker (`ld`, from
  `binutils`), DKMS, and kmod utilities (`modinfo`, `depmod`, and `modprobe`).
- Network access to the distribution's package repositories if the installer
  needs to install missing build tools.

The installer checks for `/lib/modules/$(uname -r)/build/Makefile` before
installing the driver. Do not continue if this file is missing. The installer
can install missing build tools, but it does not install the matching kernel
development files.

**After install, keep the development files current.** DKMS rebuilds the driver for every
new kernel, but only if the matching `kernel-devel` or `linux-headers` package is installed
for that kernel. Install it together with each kernel update, and see "Automatic system
updates" in the README for the update safeguards.

Upstream Linux kernel 7.3.3 from kernel.org was used during development because
it contained upstream patches and Marvell-specific libraries. That exact
kernel version is not required. Kernel 7.2.10 was also compiled and used as a
development reference. Build the module against the target system's running
kernel using its matching development files; other kernel versions still
require testing.

**Note:** This XGS appliance was built with kernel 7.3.3, a stable release from
kernel.org. A new configuration was created with all Marvell, Cavium, and other
modules selected, along with debugging modules.

Please contact me via GitHub if you need the configuration added to the Git
tree. It was not required for installation, but was used during development.



## Post Donor Disk Installation - XGS Pre-Installation

For easier access and management of the XGS while its disk is connected to the
donor machine, install and configure the SSH server, or leave it as is. Check
that it is running with `systemctl status sshd.server`.

If UFW is installed, allow access from your LAN to the appliance's LAN subnet.
If DHCP is not running on your LAN, configure the adapter address manually
later from the console, along with the required UFW rules.



## Firewall (ufw)

`ufw` is part of the standard install. `install.sh` installs it if it is missing, adds the two
basic rules below and enables it, so it is also on at every boot. If `firewalld` is active, the
installer leaves the firewall alone and warns instead.

Install it yourself first if you prefer; the installer does this when `ufw` is missing:

```sh
# Debian, Ubuntu, Linux Mint
sudo apt-get update
sudo apt-get install -y ufw

# Fedora
sudo dnf install -y ufw

# RHEL, Rocky Linux, AlmaLinux (ufw comes from EPEL)
sudo dnf install -y epel-release
sudo dnf install -y ufw
```

Fedora and the RHEL family run `firewalld` by default. The installer does not run two firewalls:
with `firewalld` active it leaves the firewall alone and warns. To use `ufw` there, run
`sudo systemctl disable --now firewalld` first, then the installer.

The two basic rules:

```sh
sudo ufw allow in from 10.1.1.0/28   # management subnet
sudo ufw allow in from 10.4.4.0/28   # first LAN subnet
```

- The management subnet is found by the installer: the subnet of every port that is not an NPU
  port and has an address when it runs. No port name is assumed, so the onboard management port
  and a USB Ethernet adapter are handled the same way. The port is only read, never configured.
  `10.1.1.0/28` is the test appliance's.
- If no such port has an address, the installer adds no management rule, warns, and does not
  enable ufw (so it cannot lock you out). Set `XGS_UFW_MGMT_NET` and run it again.
- Both rules go by source subnet and are not tied to a port name, so they keep working if a
  port is renamed or the disk is moved to another appliance.
- Inbound only. ufw blocks all other inbound by default, which includes the WAN port, and
  allows outbound by default, so no other rules are needed.
- Traffic forwarded from the LAN to the WAN is handled by `xgs-nat.service`.

To change a rule, for example to allow a different subnet:

```sh
sudo ufw status numbered                  # 1. list the rules with their numbers
sudo ufw delete 5                         # 2. remove one (use the number shown)
sudo ufw allow in from 192.168.50.0/24    # 3. add your own
```

To tie a rule to one port, put `on <port>` after `in`, as in
`sudo ufw allow in on enp2s0 from 192.168.50.0/24`. The changes last across reboots. Do not
delete the rule your own session comes in on until its replacement is added.

`sudo ufw disable` switches the firewall off until you run `sudo ufw enable`.

Installer settings:

| Setting | Effect |
|---|---|
| `XGS_UFW=0` | Do not install, enable or change ufw. |
| `XGS_UFW_MGMT_NET="<subnet> ..."` | Use these management subnets instead of the ones the installer finds. |
| `XGS_UFW_FORCE=1` | Enable ufw even when no management subnet was found. |
| `XGS_UFW_LAN_NETS="<subnet> ..."` | LAN subnets to allow instead of `10.4.4.0/28`; `none` adds no LAN rule. |

Example, all nine LAN subnets:
`sudo XGS_UFW_LAN_NETS="10.4.4.0/28 10.4.12.0/28 10.4.13.0/28 10.4.14.0/28 10.4.15.0/28 10.4.16.0/28 10.4.17.0/28 10.4.18.0/28 10.4.19.0/28" sh ./install.sh`

On an upgrade, the installer removes the rules earlier releases added (one per `octep` port, and
the rules tied to `enp2s0`), after the management subnet rule is in place.

`uninstall.sh` removes the LAN rule. It leaves ufw enabled and keeps the management rule, so a
remote session is not cut off.

## Appliance BIOS Setting Requirements

Before booting the XGS appliance with the connected disk:

Open PuTTY (preferred) or a serial terminal on your PC. Set the baud rate and
stop bits according to the GRUB information provided for accessing the XGS BIOS
(press DEL during boot). For this system, the BIOS baud rate must be 38400.

Do not open the connection until the machine is booting.

Hold the DEL key on your PC until the XGS BIOS screen opens.

Enter the XGS BIOS and ensure Secure Boot is off and VT-d/IOMMU is on.

You can select the boot drive in the BIOS or press ESC during boot to select
it in the serial console (38400 baud). Note that you will need to reconnect the
console at 115200 baud to view the Linux OS boot on the XGS.


## Serial Console Access After BIOS Settings - Booting the XGS

Open the serial console on a machine connected to the XGS appliance via USB
serial. Once the XGS is booted from the donor disk installation, set the baud
rate to 115200 and keep the other settings the same as the GRUB settings.



## Network Setup from the Serial Console on the XGS Appliance

After connecting the disk to the XGS appliance, boot the appliance.

Open the serial console on a machine connected to the XGS appliance via USB
serial, which is now booted from the donor disk installation.

Note: The initial XGS boot screen is available only at 38400 baud for BIOS
access and boot-drive selection. Change the baud rate to 115200 to view the OS
boot and access the login prompt.

A serial console window should open on your machine, displaying the XGS
appliance console.

Log in as the user you set up, then configure the interface.

Connect an Ethernet cable to the port labelled MGMT on the XGS appliance, to
the right-hand side (RHS) of the front USB ports. This is the management port
for setting up the appliance until SSH and XRDP are installed and running. On
Fedora, it should appear as `enp2s0`.

Give the management port one NetworkManager profile only, with a manual
(fixed) address, and bind that profile to `enp2s0`. Delete any other profile
for it, in particular an automatic (DHCP) one such as `Wired connection 2`:
after the install the LAN ports run a DHCP server, and an automatic profile on
the management port can then win at boot and move the port off its fixed
address, which cuts off SSH. Keep the management port on its own network, not
on the same switch as a LAN port. To list the profiles and delete a spare one:

    nmcli -f NAME,DEVICE connection show
    sudo nmcli connection delete "Wired connection 2"

If the address still does not hold after a restart, set it at start-up
instead (`/etc/rc.local` on Debian and Linux Mint, a small service on
Fedora and Red Hat type systems): see step 6 of the installation in the
[README](../README.md).

The installer and its scripts never configure the management port. At the end
of the install it only checks for an automatic profile there and prints a
warning.

If the LAN to which the cable is connected has a DHCP server, the MGMT adapter
may obtain an address.

Run `ifconfig` to check which adapter (LAN) has an address.

### What the management port is, and giving it an address

`enp2s0` is the appliance's out-of-band management port (the MGMT port beside
the front USB ports). It is a normal host Ethernet adapter, separate from the
OCTEP faceplate ports (`octep0`-`octep9`), and carries SSH and XRDP. The
installer never configures it, so on a fresh install (including Linux Mint and
Debian) it has no address until you give it one, and SSH and XRDP are not
reachable until then. The name may differ; check with `ip -br link`.

Use either option (run as root or with `sudo`):

- DHCP from the LAN it is plugged into: `nmcli connection add type ethernet ifname enp2s0 con-name xgs-mgmt ipv4.method auto 802-3-ethernet.cloned-mac-address permanent`
- Static address (the NAT script's management subnet is `10.1.1.0/28`, so
  `10.1.1.14/28` fits): `nmcli connection add type ethernet ifname enp2s0 con-name xgs-mgmt ipv4.method manual ipv4.addresses 10.1.1.14/28 802-3-ethernet.cloned-mac-address permanent`
  then `nmcli connection up xgs-mgmt`

Either `10.1.1.0/28` (for example `10.1.1.14/28`) or `10.1.1.0/24` works for
the port itself. The NAT script only NATs `10.1.1.0/28` by default; if you use a
`/24`, add `MGMT_NET=10.1.1.0/24` to `/etc/xgs-nat.conf` and run
`sudo systemctl restart xgs-nat`. If the WAN gateway is all you have and you
do not want `enp2s0` NATed, set `MGMT_NAT=0` there instead.

In the Mint/Ubuntu network GUI, edit the wired connection for `enp2s0`, set the
IPv4 address, and set "Cloned MAC address" to "Permanent" so the address
sticks across reboots. Without NetworkManager, use
`ip addr add 10.1.1.14/28 dev enp2s0 && ip link set enp2s0 up` (not persistent).

Run `lsof` to check whether the SSH ports are open.

Connect to your SSH server on the XGS appliance.

`ssh -l <yourusername> -p <theportforssh> <xgs-hostname-or-IP>`

If successful, you will be logged in as the user you selected, hopefully with
sudo privileges.



## Optional Fedora Kernel-Source Build Environment

These steps are for rebuilding Fedora's kernel from source, not for the normal
OCTEP DKMS install when matching `kernel-devel` files are available. Run
`dnf builddep` from the Fedora kernel source tree containing `kernel.spec`:

```sh
sudo dnf install fedpkg
sudo dnf builddep kernel.spec
sudo dnf install bc binutils bison dwarves
sudo dnf install elfutils-devel
sudo dnf install elfutils-libelf-devel
sudo dnf install gcc make openssl openssl-devel perl python3 rsync
sudo dnf install ccache
```

`ccache` is optional and can speed up repeated kernel builds.

For the optional `make xconfig` interface, the additional packages used were:

```sh
sudo dnf install qt3-devel libXi-devel gcc-c++
```


This machine was built with kernel 7.3.3, a stable release from kernel.org.

`make menuconfig` was run with all Marvell and Cavium modules selected, along
with debugging modules.

Package names and availability can vary between Fedora releases.



## Fedora, RHEL, Rocky Linux, and AlmaLinux

On the test machine, install the build files matching its running kernel:

```sh
sudo dnf makecache
sudo dnf install "kernel-devel-$(uname -r)" dkms make gcc binutils kmod iptables kea
```

Verify the build tree exists:

```sh
test -f "/lib/modules/$(uname -r)/build/Makefile" \
  && echo "Matching kernel build files found"
```

If the exact `kernel-devel` package is unavailable, stop and resolve the
kernel/package version mismatch before running the installer.

## Debian and Linux Mint

Update package lists and install headers for the running kernel:

```sh
sudo apt-get update
sudo apt-get install "linux-headers-$(uname -r)" dkms build-essential kmod iptables kea-dhcp4-server
```

The matching headers provide the build tree needed for this external DKMS
module; the separate full `linux-source` package is not required.

Verify the build tree exists:

```sh
test -f "/lib/modules/$(uname -r)/build/Makefile" \
  && echo "Matching kernel build files found"
```

If matching headers are unavailable, stop and resolve the kernel/package
version mismatch before running the installer. The installer uses APT to
install missing tool packages (`dkms`, `build-essential`, `kmod`, `iptables` and the Kea DHCP server `kea-dhcp4-server`).

Linux Mint 22.x is Ubuntu-based; Linux Mint Debian Edition (LMDE) is
Debian-based. Both use APT, but their kernel packages may differ. Always verify
that `/lib/modules/$(uname -r)/build/Makefile` exists before installing.

## Optional Desktop and Remote-Access Setup

These are host-management choices, not OCTEP build or runtime requirements:

### Fedora

- Install and configure MATE with xrdp for remote desktop access.
- Install and configure SSH access.
- Configure `xrdp.ini` to listen on IPv4 where required by the setup.
- KDE Plasma was removed in favor of MATE because it was too resource-intensive.
- Install AMD SMI separately if it is needed for platform monitoring.

### Ubuntu Server

For a lightweight XFCE desktop with xrdp:

```sh
sudo apt update && sudo apt install -y xfce4 xfce4-goodies xrdp
sudo systemctl enable --now xrdp
```

If prompted to choose a display manager, select one appropriate for the
installation; LightDM is a lightweight option. Review `/etc/xrdp/xrdp.ini` for
the desired session and IPv4 listener configuration. Restrict RDP firewall
access to trusted management hosts or networks; check service status with
`systemctl status xrdp` if needed.

These desktop and remote-access steps are optional and do not establish OCTEP
or NPU compatibility. Package names and configuration details may vary by
distribution release and local network setup.
