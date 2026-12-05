# Stock SFOS capture scripts (XGS 2300)

Read-only scripts for a stock Sophos boot, run as root in the SFOS advanced shell. They write only under `/tmp`. Copy them to `/tmp` on the appliance first.

| Script | Purpose | Output |
|---|---|---|
| `sop_accel_onoff.sh <label>` | One iperf window in the current firewall-acceleration state: settings, NPU command counters, flow tables every 5 s, counters, host CPU | `/tmp/sop_accel_<label>.txt` |
| `sop_rx_steering_capture.sh` | What the NPU side looks like while traffic works: device, modules, tables, counters, ports | `/tmp/sop_rx_capture.txt` |
| `sop_ethtool_capture.sh` | `ethtool` details for the NPU transport, port and front-panel devices | `/tmp/sop_ethtool_capture.txt` |

On/off comparison: run `sop_accel_onoff.sh on`, switch with `system firewall-acceleration disable` on the device console, run `sop_accel_onoff.sh off`, enable again, run `sop_accel_onoff.sh on2`. Start a 30 s iperf from a LAN client when each run asks.

Captures hold MAC addresses and serial details; scrub them before sharing.
