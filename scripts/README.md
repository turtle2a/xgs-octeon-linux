# Scripts

2026 turtle2a &lt;354865938+turtle2a@users.noreply.github.com&gt;

`install.sh` copies what the appliance needs to
`/usr/local/xgs/linux/scripts/`. Usage is at the top of each file.

## `octep/` - NPU bring-up and offload

| Script | What it does |
| --- | --- |
| `sdp-bringup.sh` | Brings up the NPU data link at boot. Run by the boot unit. |
| `rpc-port-setup.sh` | Sets up the front ports after bring-up. Run by the boot unit. |
| `sdp-status-check.sh` | Retries the bring-up until it succeeds. Run by a timer. |
| `sdp-recover-npu.sh --auto` / `--wedged` | Recovers a stuck NPU. |
| `sdp-ring-test.sh` | Tests the data rings of the driver. |
| `coproc-inventory.sh` | Saves the platform details the NPU reports. |
| `offload-check.sh` | Read-only: is flow offload enabled? Run before every test. |
| `offload-enable.sh` | Turns flow offload on. Fails loudly if any part stays off. |
| `offload-summary.sh`, `offload-end-summary.sh` | Read-only summaries of an offload test run. |
| `offload-agent.py`, `flow-build.py` | Development tools for offloading flows by hand. |

## `nat/` - optional LAN and NAT

| Script | What it does |
| --- | --- |
| `xgs-lan.sh` | Gives the LAN ports their router addresses for DHCP. |
| `xgs-nat.sh start` / `stop` | NAT out Port 2 (`octep1`), the default. |
| `nat-port4.sh` | NAT out Port 4 (`octep3`) instead. |
| `nat-off.sh` | No NAT. |
| `90-xgs-nat-octep-wan` | Re-applies the NAT route when the WAN port gets an address. |
| `xgs-hardening.sh start` / `stop` / `status` | Optional connection-tracking tuning and packet filtering. |
| `xgs-ufw-admin.sh` | Optional: limits ssh and RDP to an admin subnet. Dry run unless `--apply`. |

**Firewall (ufw).** `install.sh` installs and enables ufw with two inbound rules: the management
subnet and the first LAN subnet (`10.4.4.0/28`), neither tied to a port. Everything else inbound, including
the WAN, is blocked by default. To change a rule:

```sh
sudo ufw status numbered                  # 1. list the rules with their numbers
sudo ufw delete 5                         # 2. remove one (use the number shown)
sudo ufw allow in from 192.168.50.0/24    # 3. add your own
```

## `xgs/` - health and updates

| Script | What it does |
| --- | --- |
| `npu-health.sh collect` / `show` | Collects and shows the NPU health report. Run by a timer. |
| `coproc-exec.sh <seconds> <command>` | Runs one command on the NPU, over ssh or its console. |
| `coproc-mgmt-net.sh show` / `up` / `peer` / `enroll` / `login` | Sets up and checks the management network to the NPU. |
| `xgs-auto-update.sh` | Unattended system update from cron. Never reboots. |
| `xgs-auto-update-ctl.sh disable` / `enable` / `status` | Unattended updates off or on. |
| `xgs-boot-gate.sh` | Keeps the next boot on a kernel that has a matching driver. |

## `boot/` - boot options

| Script | What it does |
| --- | --- |
| `xgs-grub-required.sh [--check]` | Adds the required boot options to GRUB. |
| `xgs-boot-profile.sh performance` / `hardened` / `status` | Switches the CPU and DMA boot options. Dry run unless `--apply`. |
| `low_perf_disable_vuln_grub_options.sh` | Secure, lower-performance boot mode. |

## `tests/`

Test scripts: see [tests/README.md](tests/README.md).
