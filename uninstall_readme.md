# Uninstall

2026 turtle2a &lt;354865938+turtle2a@users.noreply.github.com&gt;

`uninstall.sh` (top folder of this project) removes what `install.sh` put on
the appliance.

## Before you start

- Use a local console, the serial console or the USB Ethernet adapter. The
  `octep` ports stop being configured, so a session through them will drop.
- Run it from the same project version that was installed. The script compares
  each installed file with the copy in the project folder and only removes the
  ones that still match.

## Run

From the project folder:

```sh
sudo sh ./uninstall.sh
```

Then reboot:

```sh
sudo systemctl reboot
```

The script has no options.

## What is removed

| Item | Action |
|---|---|
| systemd units (`xgs-octep-sdp-bringup`, `xgs-octep-sdp-status`, `xgs-npu-health`, `xgs-nat`, `xgs-hardening`) | stopped, disabled, unit files removed |
| `xgs-octep` DKMS module | removed for every kernel |
| `/usr/src/xgs-octep-<version>` | driver source removed |
| `/etc/modules-load.d/xgs-vfio.conf`, `/etc/modprobe.d/xgs-octep.conf`, `/etc/sysctl.d/90-xgs-octep-forwarding.conf` | removed |
| `/etc/kea/kea-dhcp4.conf` | removed only if it is still the project's file |
| `/etc/cron.d/xgs-auto-update` | removed |
| `/usr/local/xgs/linux` | installed scripts and files removed |
| `ufw` LAN rule (`allow in from 10.4.4.0/28`), LAN-to-WAN route rules, and per-port rules of earlier releases | removed |
| `ufw` itself, and the management subnet rule | kept: ufw stays installed and enabled, so a remote session is not cut off |
| `ufw` rules on the NPU's own link | kept (they only deny; remove with `sudo ufw status numbered` and `sudo ufw delete <number>`) |
| NetworkManager profiles for the `octep` ports | removed |
| `/etc/xgs-nat.conf` (your WAN port and address settings) | set aside as `/etc/xgs-nat.conf.removed`, so the next install starts with the default layout |
| files left by older installer versions | removed |

## What is kept

- Any managed file you changed by hand. The script prints
  `preserving modified or unrecognized file: <path>` and lists what is still
  under `/usr/local/xgs/linux` at the end. Delete those by hand if you no
  longer want them.
- Installed OS packages (DKMS, Kea, kernel headers and so on).
- Local health data and logs.
- The boot loader settings.
- NetworkManager profiles for any interface that is not an `octep` port.
- The project folder.

## After the run

If the driver was loaded, it stays loaded until the reboot; the script says
so. After the reboot there are no `octep` interfaces.

This uninstaller covers the OCTEON TX `xgs-octep` install only. It does not
remove Armada or other NPU software.

## Install again

```sh
sudo sh ./install.sh
```
