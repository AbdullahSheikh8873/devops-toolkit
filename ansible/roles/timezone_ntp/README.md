# Role: timezone_ntp

Sets the **time zone** and keeps the clock in sync with **chrony** (default) or **systemd-timesyncd**.

## What it does

- Installs `tzdata` and sets `timezone_ntp_timezone` (default `Etc/UTC`).
- chrony: installs it (Ubuntu then removes systemd-timesyncd), renders `/etc/chrony/chrony.conf`
  with your servers / pools, `makestep` and optional `allow` networks (to serve time).
- timesyncd: installs it and writes `/etc/systemd/timesyncd.conf.d/50-ansible.conf`.
- Inside containers the daemon is configured but not started (containers share the host clock).

## Variables

| Variable | Default | Description |
|---|---|---|
| `timezone_ntp_timezone` | `Etc/UTC` | IANA time zone |
| `timezone_ntp_service` | `chrony` | `chrony` / `timesyncd` |
| `timezone_ntp_servers` | `[]` | Preferred servers (cloud time source) |
| `timezone_ntp_pools` | Ubuntu pools | Pools |
| `timezone_ntp_makestep` | `"1.0 3"` | chrony step policy |
| `timezone_ntp_allow` | `[]` | chrony: serve time to these networks |

## Example

```yaml
# AWS: use the Amazon Time Sync Service first.
timezone_ntp_servers: [169.254.169.123]
```

## Notes

- Check sync: `chronyc tracking` / `timedatectl timesync-status`.
- Tags: `timezone_ntp`.
