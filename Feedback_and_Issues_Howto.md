# Feedback and Issues: How To

2026 turtle2a &lt;354865938+turtle2a@users.noreply.github.com&gt;

How to send feedback or report a problem with this project.

## In a browser

1. Open the repository on GitHub: <https://github.com/turtle2a/xgs-octeon-linux>

2. Click **Issues**, then **New issue**. A free GitHub account is needed.

3. Say what happened and what you expected. Give the appliance model, the
   distribution and the kernel version (`uname -r`).

4. Attach the logs (drag the file into the text box), or paste the text.

5. Click **Submit new issue**. Replies arrive in the same issue.

## Logs to attach

If bring-up fails, collect the service and kernel logs:

```sh
sudo journalctl -b -u xgs-octep-sdp-bringup.service \
  -u xgs-octep-sdp-status.service --no-pager > "$HOME/bringup-log.txt"
sudo journalctl -k -b --no-pager > "$HOME/kernel-log.txt"
```

For a port, NAT or address problem, add:

```sh
sudo journalctl -b -u xgs-nat.service --no-pager > "$HOME/nat-log.txt"
/usr/local/xgs/linux/scripts/nat/xgs-port.sh status > "$HOME/port-status.txt"
```

## Before you attach anything

**Issues are public.** Remove MAC addresses, IP addresses, host names and
serial numbers from the logs first.

## Email

Email is not used for this project. The address in the file headers is a
GitHub privacy address and does not receive mail. Please use Issues.
