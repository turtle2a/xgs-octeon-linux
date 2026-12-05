# Test scripts

2026 turtle2a &lt;354865938+turtle2a@users.noreply.github.com&gt;

Run on the appliance with `bash`, as root unless noted. Usage is at the top of
each file.

## Offload checks (need iperf3)

These need traffic through the appliance while they run. Start a new
transfer from a host behind the LAN port when the script says READY:

    iperf3 -c <WAN-side iperf3 server> -t 60

| Script | What it does |
| --- | --- |
| `octep-offload-quick.sh [seconds] [samples] [on\|off]` | Fast offload verdict without packet captures: per sample, host CPU, NPU CPU and packets/s by path. `off` measures the host path with offload switched off. Exit 0 = pass. |
| `octep-offload-check.sh [seconds] [LAN_IF] [WAN_IF]` | One-command offload check with a one-page summary. Exit 0 = pass. |
| `octep-offload-check_octep0_1.sh` | The same check, preset for `octep0` (LAN) and `octep1` (WAN). |
| `octep-offload-check_octep2_to_11.sh` | The same check for the other port pairs, one iperf3 run each. |
| `offload_check_live_with_cutin_at10.sh` | The same check with the flow handed to the NPU 10 s into the run. |
| `octep-offload-last.sh` | Shows the summary of the last run again. Runs no test. |
| `octep-hook-live.sh` | The live test the checks above are built on. |
| `octep-frame-ident.py LAN.pcap WAN.pcap` | Sorts one flow's packets into host-forwarded, NPU-forwarded, dropped and retransmitted. No root. |

## Throughput (start iperf3 themselves)

These run iperf3 from the appliance; an iperf3 server must be reachable.

| Script | What it does |
| --- | --- |
| `octep-iperf-gate.sh [server] [seconds]` | Throughput with the offload gate off, on, and off again. |
| `octep-tcp-offload.sh` | TCP through one port while the offload agent runs. |
| `octep-nat-offload.sh` | NAT offload test on one port. |

## Offline tests (change nothing)

| Script | What it does |
| --- | --- |
| `xgs-auto-update-test.sh` | Tests the auto-update script against stubs. |
| `xgs-boot-gate-test.sh` | Tests the boot gate against a fake module tree. |

## Development tools

Not needed to run the appliance: `octep-fastdeploy.sh`,
`octep-accel-telemetry-test.sh`, `octep-offload-commission.py`,
`octep-offload-loop.sh`, `octep-opcode-scan.sh`.
