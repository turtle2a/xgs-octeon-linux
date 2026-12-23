# OCTEP Linux Driver and Install Tools

Copyright (c) 2026 turtle2a &lt;354865938+turtle2a@users.noreply.github.com&gt;

This project contains the Linux OCTEP driver source, DKMS configuration,
installer, service scripts, and clean-install instructions for the tested
OCTEON TX NPU appliance. It is not a complete Linux image or a general-purpose
installer for every OCTEON or XGS appliance.

The current boot-verified configuration is Fedora 44 with kernel
`7.3.3-200.fc44` on the tested appliance. Debian/Linux Mint and other
appliances or kernel versions need separate testing. Debian, openSUSE, and
Arch Linux have booted on the appliance, but full NPU functionality remains a
work in progress. XGS 136 uses a different Armada platform; SFP cage operation
and hardware acceleration are not verified. NPU flow offload is opt-in and
experimental; see [docs/npu-flow-offload.md](docs/npu-flow-offload.md). The installed
bring-up service enables it at every boot (`offload-enable.sh`); check with
`/usr/local/xgs/linux/scripts/octep/offload-check.sh`.

The optional NAT helper is under `scripts/nat/`. It is not invoked or installed
by `install.sh`; it adds NAT rules only when explicitly run and confirmed.

Project page: <https://turtle2a.github.io/xgs-octeon-linux/>

Keywords: OCTEON TX, OCTEP, Linux NPU driver, DKMS, XGS 2300, XGS 3300, Fedora, Debian,
Linux Mint, network appliance, NAT router, flow offload, nftables, kea DHCP.

## Hardware Compatibility

| Appliance or family | Status | Notes |
| --- | --- | --- |
| XGS 2300 | Tested for OCTEP startup | Fedora 44, kernel `7.3.3-200.fc44`; ten front-port interfaces were observed. This does not verify SFP cages or hardware acceleration. |
| XGS 3300 | Unverified candidate | Do not assume compatibility from the model name. Confirm the OCTEON TX PCI ID, firmware/NWA interface, and port mapping, then test on the appliance. |
| Other OCTEON TX appliances | Unverified candidates | The installer expects PCI vendor/device `177d:a300`; matching that ID alone does not establish firmware, port-map, or full hardware compatibility. |
| Armada appliances (XGS 87 to 138) | Installer option available, not validated | `install.sh --allow-untested-platform`. Armada needs vendor drivers that are not included, so the NPU ports will not appear. See [appliances/](appliances/). |

The optional NAT helper is currently specific to the tested port layout: WAN
choices are physical ports 2 and 4. Check the target appliance's port mapping
before using it; it does not configure other models automatically.

The NPU-bearing appliances found in the vendor property spec files (Octeon, Armada and
others) are listed in [docs/compatible-appliances.md](docs/compatible-appliances.md).
It is an inference from spec files, not a test result: use it at your own risk.

## Vulnerabilities

Brief: the router was reviewed for security. Medium and High findings were fixed without changing how
the appliance operates (NAT, DHCP, NPU offload all unchanged). Low findings and platform limits are
documented and accepted. Everything lives in the [`vulnerabilities/`](vulnerabilities/) tree.

| Area | Where |
| --- | --- |
| Changes, options, test results, assessment table, risk register (R1-R17) | [vulnerabilities/docs/vulnerability-mitigation.md](vulnerabilities/docs/vulnerability-mitigation.md) |
| Review findings | [docs/security-review.md](docs/security-review.md) |
| Stub and `--live` test script | `vulnerabilities/scripts/xgs-hardening-test.sh` |
| IOMMU strict-mode test script | `vulnerabilities/scripts/octep-iommu-strict-test.sh` |

| Risk | Status |
| --- | --- |
| WAN reaching LAN or management (R2), LAN reaching router services (R3), NPU network attack (R4) | Fixed |
| Flood and malformed traffic (R6) | Optional `xgs-hardening` service |
| OS and kernel updates (R9, R10) | Fixed (auto-update) |
| NPU DMA (R5), CPU side channels (R7), unpatchable BIOS and NPU firmware (R8) | Accepted |
| ssh and RDP open to the WAN (R13) | Open, awaiting decision |

## Installation (in order)

1. **Check the requirements.** Matching kernel headers (`linux-headers-$(uname -r)`
   on Debian/Mint, `kernel-devel` on Fedora) and root access. See
   [Install Requirements](docs/install-requirements.md). The installer itself
   installs `dkms`, build tools, `kmod`, `iptables` and the Kea DHCP server
   (`kea-dhcp4-server` on Debian/Mint, `kea` on Fedora) if they are missing; it
   never installs or upgrades the kernel.

2. **Configure the boot loader** (PCI bus and serial console settings):
   [Boot Loader Requirements](docs/boot-loader-requirements.md). `install.sh`
   merges any missing options into `/etc/default/grub` (backup first;
   `XGS_BOOT_EDIT=0` skips), so this is only needed before moving a donor disk.

3. **Clone and install:**

   ```sh
   git clone https://github.com/turtle2a/xgs-octeon-linux.git
   cd xgs-octeon-linux
   sudo sh ./install.sh
   ```

   **The installer always leaves the ports, NAT and addressing at the
   install default** (Port 2 is the WAN on DHCP, the other ports are LAN
   ports). `--replace-managed` updates an existing install; add
   `--keep-ports` to keep your own port settings through the update.

   The installer prints nine numbered steps with timestamps
   (`[3/9] compiling the OCTEP module ...`). The module compile, the DKMS
   build and the initramfs update are slow and can each take a minute or more;
   that is normal, the current step is always shown.

   Re-running over an existing install: if the installer stops with
   `refusing to overwrite a different file: <path>`, a managed file under
   `/usr/local/xgs/linux` or `/etc` was changed by hand. Check the file, then
   rerun with `sudo sh ./install.sh --replace-managed`, which replaces the files
   the installer manages (your edits to them are lost).

   The installer checks the NPU PCI ID. On an Armada (`11ab:7080`) or OCTEON TX2
   (`177d:b200`, `177d:b100`) appliance it prints a disclaimer and stops, because
   those need vendor drivers that are not in this project. `sudo sh ./install.sh
   --allow-untested-platform` continues anyway; that is untested and the NPU
   ports will not appear.

4. **Reboot**, then verify:

   ```sh
   systemctl status xgs-octep-sdp-bringup.service --no-pager
   dkms status -m xgs-octep -v 0.1.2 -k "$(uname -r)"
   ip -o link show | grep -E ': octep[0-9]+:' | wc -l
   ```

   Expected: bring-up service `active (exited)` and ten `octep` interfaces
   (`octep0` through `octep9`). Physical port N maps to `octep(N-1)`. Test
   copper links separately. SFP cage operation and hardware acceleration are
   not verified by this startup test.

5. **Router use:** plug the WAN into faceplate Port 2 and the LAN clients into
   the other ports. NAT, DHCP and the firewall rules are set up by the
   installer; see [NAT, DHCP and firewall](#nat-dhcp-and-firewall).

6. **Management port** (`enp2s0` or an equivalent name; `ip -br link` lists
   them). The installer never changes it.

   **WARNING: an address set in the desktop network tool may not survive a
   restart. SSH and remote desktop are then unreachable.**

   **First:** keep one NetworkManager profile only for this port.

   **If the address still does not hold:** set it at start-up, with your
   port's name, address and mask.

   - **Debian, Linux Mint:** in `/etc/rc.local` (first line `#!/bin/sh`, then
     `sudo chmod +x /etc/rc.local`):

     ```sh
     ip addr replace 10.1.1.14/28 dev enp2s0
     ip link set enp2s0 up
     ```

   - **Fedora, Red Hat:** save as `/etc/systemd/system/xgs-mgmt-addr.service`,
     then `sudo systemctl enable --now xgs-mgmt-addr.service`:

     ```ini
     [Unit]
     Description=Management port address
     After=network.target

     [Service]
     Type=oneshot
     RemainAfterExit=yes
     ExecStart=/usr/sbin/ip addr replace 10.1.1.14/28 dev enp2s0
     ExecStart=/usr/sbin/ip link set enp2s0 up

     [Install]
     WantedBy=multi-user.target
     ```

   Once the port is up you can still change it in the desktop tool.

   More in [Install Requirements](docs/install-requirements.md).

### Offline alternative: copy a test bundle instead of cloning

From this directory on the source machine, create a temporary bundle of this
Linux install folder, excluding Git metadata and compiled kernel artifacts:

```sh
tar -czf "$HOME/xgs-linux-test.tar.gz" \
  --exclude='.git' \
  --exclude='*.o' --exclude='*.ko' --exclude='*.mod' \
  --exclude='*.mod.c' --exclude='*.cmd' \
  --exclude='Module.symvers' --exclude='modules.order' \
  .
```

Copy the archive to the test machine using USB or another trusted method. Use a
separate machine or spare SSD so the working installation remains available as
a fallback.

Then extract it on the test machine and run the same installer:

```sh
mkdir -p "$HOME/xgs-test"
tar -xzf "$HOME/xgs-linux-test.tar.gz" -C "$HOME/xgs-test"
cd "$HOME/xgs-test" && sudo sh ./install.sh
```

## Uninstall

From a local console, in the project folder (your clone):

```sh
cd xgs-octeon-linux
sudo sh ./uninstall.sh
```

If you changed installed files by hand or updated since installing, run
`git pull` there first, so the folder matches what is installed.

**Run it from the project folder.** On a system installed before 23 Dec 2026,
`/usr/local/xgs/linux/uninstall.sh` stops with "managed reference file is
missing"; on a system installed with the current installer it works too. More
in [uninstall_readme.md](uninstall_readme.md).

The script stops and disables this installer's systemd units and removes its
OCTEP DKMS registration across kernels. It removes installed files only when
they still match the managed versions, preserving locally modified files. It
does not remove OS packages or local health data, and it does not forcibly
unload a running module; reboot to complete removal if OCTEP is still loaded.
Details: [uninstall_readme.md](uninstall_readme.md).

This uninstaller is scoped to the OCTEON TX `xgs-octep` installation described
here. It does not remove or manage XGS 136 (Armada) software or other NPU
families. Those need their own validated installation and removal paths.

## NAT, DHCP and firewall

The installer sets up the router functions automatically:

- **NAT:** every LAN port is NATed out **Port 2 (WAN)**, which is `octep1`.
  Faceplate Port N is interface `octep(N-1)`. `xgs-nat.service` applies this at
  every boot (iptables masquerade plus a policy route, table 100, so LAN
  traffic uses the WAN even if another uplink has a lower-metric default
  route; the gateway is read from the WAN's DHCP default route, or is the
  one you set with a fixed WAN address, see "Fixed (manual) addresses" below).
- **LAN addressing:** `scripts/nat/xgs-lan.sh` (run by `xgs-nat.service`)
  gives each LAN port its router address: `octep0` = `10.4.4.10/28`, `octepN`
  (N = 2 to 9) = `10.4.(10+N).10/28`, through NetworkManager profiles or plain
  `ip addr` when NetworkManager is not running. A port given its own address
  with `xgs-port.sh` keeps that address instead.
- **DHCP:** the Kea DHCPv4 server (installed by `install.sh`, config
  `/etc/kea/kea-dhcp4.conf`) serves `.2`-`.9` on each LAN `/28`. A distro
  default config is kept as `/etc/kea/kea-dhcp4.conf.dist`. Static leases go
  in `/etc/kea/xgs-reservations.json`.
- **Firewall:** `ufw` is installed and switched on by the installer, and stays on at
  every boot, with two basic rules:

  ```sh
  sudo ufw allow in from 10.1.1.0/28   # management subnet (found by the installer)
  sudo ufw allow in from 10.4.4.0/28   # first LAN subnet
  ```

  The management subnet is taken from whichever non-NPU port has an address, so an
  onboard port and a USB Ethernet adapter work the same way; yours may differ from the
  example. All other inbound traffic, including the WAN port, is blocked by ufw's default, and
  outbound is allowed. The NPU's own link accepts only the NPU's address.

  To change a rule, for example to allow a different subnet:

  ```sh
  sudo ufw status numbered                  # 1. list the rules with their numbers
  sudo ufw delete 5                         # 2. remove one (use the number shown)
  sudo ufw allow in from 192.168.50.0/24    # 3. add your own
  ```

  More in [docs/install-requirements.md](docs/install-requirements.md#firewall-ufw).

`octep1` (WAN) is left as it is, typically on DHCP, unless you give it a fixed
address with `xgs-port.sh` (see "Fixed (manual) addresses" below). The
out-of-band management port `enp2s0` is never reconfigured; step 6 of the
installation and [docs/install-requirements.md](docs/install-requirements.md)
show how to give it an address.

If you only have the WAN gateway and don't want `enp2s0` (management) NATed out the WAN, put `MGMT_NAT=0` in `/etc/xgs-nat.conf` and run `sudo systemctl restart xgs-nat`; the LAN ports are still NATed.

Optional scripts in `/usr/local/xgs/linux/scripts/nat/` (run with `sudo`):

| Script | Result |
| --- | --- |
| `xgs-nat.sh start` | Default: LAN and management subnet out Port 2 (`octep1`) |
| `nat-port4.sh` | Same, but out Port 4 (`octep3`) |
| `nat-off.sh` | No NAT |
| `xgs-port.sh` | Fixed (manual) addresses on the WAN and LAN ports, and which port is the WAN; see below |
| `xgs-nat.sh stop` | Remove NAT and the policy routes |

To keep NAT off across reboots run `sudo touch /etc/xgs-nat-off`. Overrides
(`WAN=`, `GW=`, `LAN_NETS=`, `MGMT_NET=`, `MGMT_IF=`) go in `/etc/xgs-nat.conf`.

### Changing ports, NAT and DHCP

After install, with nothing changed:

- **Port 2** is the WAN, on DHCP.
- **Port 1 and Ports 3 to 10** are LAN ports, each on its own subnet, with
  DHCP served.
- Every LAN port is NATed out the WAN.

| Change | Script | Result |
| --- | --- | --- |
| Show the layout | `xgs-port.sh status` | Each port: role, link, address, setting |
| Back to the install default | `xgs-port.sh reset` | Port 2 is the WAN on DHCP, all other ports are LAN ports |
| Fixed address on the WAN | `xgs-port.sh wan <port> <address/prefix> <gateway> [<dns>,<dns>]` | WAN with that address, gateway and DNS servers |
| Another port becomes the WAN | `xgs-port.sh wan <port> dhcp`, or with an address as above | NAT follows that port; the old WAN port is a LAN port again |
| WAN on DHCP | `xgs-port.sh wan <port> dhcp` | Address from the upstream DHCP server |
| LAN port on its own subnet | `xgs-port.sh lan <port> <address/prefix>` | That address on the port, NATed like the others |
| LAN port back to normal | `xgs-port.sh lan <port> default` | Project address again, DHCP served |
| NAT off | `nat-off.sh`, and `sudo touch /etc/xgs-nat-off` to keep it off | No LAN port is NATed |
| LAN DHCP server off | `sudo systemctl disable --now kea-dhcp4-server` | LAN hosts need their own addresses |

> [!CAUTION]
> 🔴 **RESET THE PORTS, NAT AND ADDRESSING TO THE INSTALL DEFAULT** 🔴
>
> **Either run the installer again from the project folder:**
>
> ```
> sudo sh ./install.sh --replace-managed
> sudo reboot
> ```
>
> **or run the port script:**
>
> ```
> sudo /usr/local/xgs/linux/scripts/nat/xgs-port.sh reset
> ```
>
> **Result: Port 2 is the WAN on DHCP. Port 1 and Ports 3 to 10 are LAN ports
> on their project addresses, with DHCP served and NAT out the WAN. NAT and
> the LAN DHCP server are switched on again if they were off. The port script
> needs no restart of the appliance; the installer always asks for one.**
>
> **The installer always does this. To update and keep your own port
> settings, add `--keep-ports`: `sudo sh ./install.sh --replace-managed
> --keep-ports`. The automatic update keeps them.**

`<port>` is the faceplate name (`Port1` to `Port10`) or the Linux name
(`octep0` to `octep9`). The scripts are in `/usr/local/xgs/linux/scripts/nat/`;
run them with `sudo`. A change is made at once and kept across restarts. The
current layout is shown by:

    sudo /usr/local/xgs/linux/scripts/nat/xgs-port.sh status

**Good to know**

- A change takes effect at once; no restart of the appliance is needed. A
  client that had an address from before may have to renew it: unplug its
  cable and plug it in again.
- **A WAN with no DHCP server upstream needs a fixed address.** Without one
  NAT has no gateway and no LAN port reaches the internet.
- **A new install always starts with the default layout.** The settings are
  stored in `/etc/xgs-nat.conf`; `uninstall.sh` sets that file aside as
  `/etc/xgs-nat.conf.removed`, and a first install sets a leftover one aside
  as `/etc/xgs-nat.conf.before-install`. Running the installer again also gives the default layout, unless
  `--keep-ports` is added. The automatic update keeps your settings.
- Do not give a LAN port a subnet that the WAN network uses.
- The Kea DHCP server only serves the project's subnets: clients on a LAN
  port with its own subnet need fixed addresses.
- `ufw` is not changed. For clients on a new LAN subnet to reach the
  appliance itself: `sudo ufw allow in from <subnet>`.
- Use these scripts and not the desktop network tool: the LAN ports are set
  again at every start-up.

The same table, with the other files in that folder, is in
[scripts/nat/README.md](scripts/nat/README.md), installed on the appliance as
`/usr/local/xgs/linux/scripts/nat/README.md`.

### Changing the DNS servers for LAN hosts

The LAN DHCP server (Kea) hands out two DNS servers with each lease:
`8.8.8.8` and `1.1.1.1`. To use others, edit `/etc/kea/kea-dhcp4.conf` on the
appliance and change this line (one or more addresses, separated by commas):

    { "name": "domain-name-servers", "data": "8.8.8.8, 1.1.1.1" }

Check the file, then restart the DHCP server:

```sh
sudo kea-dhcp4 -t /etc/kea/kea-dhcp4.conf
sudo systemctl restart kea-dhcp4-server
```

On Fedora the service is `kea-dhcp4`. If the check reports an error, correct
the file before restarting. LAN hosts pick up the change when they renew
their lease (reconnect the cable or the connection).

A re-install with `--replace-managed` puts the project's file back, so keep a
copy of your change.

## Automatic system updates

`install.sh` installs a cron job (`/etc/cron.d/xgs-auto-update`) that runs
`xgs-auto-update.sh` as root at **05:00 and 13:00** daily. It works on Fedora
(`dnf`), Debian/Ubuntu/Mint (`apt`) and Arch (`pacman`), never prompts, and never reboots.

- **Kernels on Fedora (`dnf`)** are updated with everything else. DKMS builds, signs and
  installs the OCTEP module for the new kernel, and after every run the boot gate
  (`xgs-boot-gate.sh`) checks that the newest kernel has a matching `octep` module. If it
  does not, the default boot entry is pinned to the running kernel, so a reboot never lands
  on a kernel without the driver. Hold kernels instead with `DNF_EXCLUDE='kernel*'`.
- **Kernels on Debian/Ubuntu/Mint (`apt`) and Arch (`pacman`)** are held back by default
  (`linux-image`, `linux-headers` and similar on apt; `linux*` on pacman), because there is no
  boot gate on those systems. Set `XGS_ALLOW_KERNEL_UPDATE=1` in `/etc/xgs-auto-update.conf`
  to allow them.
- The updater never reboots; if a reboot is needed, only `reboot required` is logged.
- Log: `/var/log/xgs-auto-update.log`. A lock prevents overlapping runs.
- Preview without changing anything: `sudo DRY_RUN=1 /usr/local/xgs/linux/scripts/xgs/xgs-auto-update.sh`
- Switch off or on: `sudo /usr/local/xgs/linux/scripts/xgs/xgs-auto-update-ctl.sh disable|enable|status`
  (creates or removes `/etc/xgs-auto-update-off`).
- Overrides in `/etc/xgs-auto-update.conf`: `DNF_EXCLUDE`, `APT_SKIP`, `PACMAN_IGNORE`,
  `XGS_ALLOW_KERNEL_UPDATE`. Only full `pacman -Syu` syncs are run, never partial.

### Kernel updates and the OCTEP driver

- **No need to run `install.sh` again** for a kernel update; DKMS rebuilds the module for each
  new kernel. Run `install.sh` again only after updating this project.
- **Matching kernel headers must be installed for every new kernel** (`kernel-devel` on Fedora,
  `linux-headers` on Debian/Mint), otherwise DKMS cannot build the module for it.
- **Reboot to use the new kernel.** Before you do, check
  `dkms status -m xgs-octep` shows `installed` for it and
  `modinfo -k <new kernel> -F vermagic octep` matches that kernel.
- **Secure Boot:** the DKMS signing key must be enrolled (MOK), or the new module will not load.
- If a new kernel misbehaves, boot the previous one from the boot menu; the older kernel and its
  module stay installed.
- On Debian-based systems `needrestart` runs in list-only mode, so services
  are not restarted automatically.
- `install.sh` installs and enables `cronie` (dnf) or `cron` (apt) if missing.

## Performance Testing and Scripts

Layout (Linux):

```
octep/            OCTEP kernel driver (octep.c, Makefile)
scripts/
  boot/           boot-option merge and CPU/DMA boot profiles
  nat/            NAT, DHCP and LAN/WAN port routing
  octep/          port bring-up, offload enable, health checks
  xgs/            auto-update and NPU run helpers
  tests/          performance and offload tests
docs/             install, boot loader and offload notes
```

Test scripts live in `scripts/tests/`. A one-line summary of each is in
[Performance Testing and Scripts/README.md](Performance%20Testing%20and%20Scripts/README.md).

## Pre-Upload Test Record

Running the uninstaller is optional and is not required to upload the source.
Use it only when intentionally removing this installer's managed runtime from a
test system before reinstalling. It does not remove the source tree or create a
provenance report by itself.

For a reproducible pre-upload test record, save the uninstaller output if used,
then record the distribution, running kernel, DKMS result, service state,
interface count, and relevant boot logs after installation. For example:

```sh
cat /etc/os-release
uname -a
dkms status -m xgs-octep -v 0.1.2 -k "$(uname -r)"
systemctl status xgs-octep-sdp-bringup.service --no-pager
ip -o link show | grep -E ': octep[0-9]+:' | wc -l
sudo journalctl -b -u xgs-octep-sdp-bringup.service \
  -u xgs-octep-sdp-status.service --no-pager
```

Keep the saved test record with the tested source/archive and clearly identify
the distribution and kernel. Do not describe other distributions, kernels,
SFP cages, or hardware acceleration as tested unless they were verified
separately.

## Failure Logs

If bring-up fails, collect the service and kernel logs:

```sh
sudo journalctl -b -u xgs-octep-sdp-bringup.service \
  -u xgs-octep-sdp-status.service --no-pager
sudo journalctl -k -b --no-pager > "$HOME/kernel-log.txt"
```

Record the distribution and `uname -r` with the results. The currently
boot-verified combination is Fedora 44 with kernel
`7.3.3-200.fc44`; other distribution and kernel combinations require their own
clean-install test.

## License

This project is licensed under the GNU General Public License, version 2 or
(at your option) any later version. See [LICENSE](LICENSE). Source files use
the SPDX identifier `GPL-2.0-or-later`.

## Reporting a problem

In a browser, open this repository on GitHub, click **Issues**, then
**New issue** (a free GitHub account is needed). Say what happened, give the
appliance model, the distribution and `uname -r`, and attach the logs from
[Failure Logs](#failure-logs).

**Issues are public:** remove MAC addresses, IP addresses, host names and
serial numbers from the logs before you attach them.

Step by step: [Feedback_and_Issues_Howto.md](Feedback_and_Issues_Howto.md).
