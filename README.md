# 🖥️ System Health Monitor

A lightweight Linux Bash monitor for CPU load, RAM usage, and filesystem capacity.

## Production-Safety Improvements

- CPU is explicitly reported as **load average normalized by CPU cores**, not instantaneous CPU utilization.
- The monitor uses the required standard tools and avoids pretending that load average is a utilization percentage.
- Threshold comparisons are centralized and consistently use `awk` for decimal-safe comparison.
- Log creation and writes fail gracefully into console-only mode.
- Missing metrics are reported instead of terminating the entire report.

## Features

- `awk`, `grep`, `free`, `df`, and standard shell utilities.
- Timestamped persistent logging.
- Configurable RAM and disk thresholds.
- Configurable log and filesystem paths.
- Graceful Ctrl+C handling.
- No external dependencies.

## Usage

```bash
chmod +x sys_monitor.sh
./sys_monitor.sh
```

Custom configuration:

```bash
SYS_MONITOR_LOG=/var/log/system_health.log \
SYS_MONITOR_DISK=/home \
RAM_WARN_THRESHOLD=75 \
RAM_CRIT_THRESHOLD=90 \
DISK_WARN_THRESHOLD=80 \
DISK_CRIT_THRESHOLD=95 \
./sys_monitor.sh
```

## Example Output

```text
==================================================================
SYSTEM HEALTH REPORT — 2026-08-09 14:45:02
==================================================================
CPU LOAD      : [OK]
  1-min avg   : 0.42   5-min avg: 0.51   15-min avg: 0.39
  Cores       : 8   Approx load/core: 5.2%
------------------------------------------------------------------
RAM USAGE     : [WARNING]
  Total: 16024 MB   Used: 13210 MB   Available: 2814 MB   (82.4%)
------------------------------------------------------------------
DISK USAGE (/): [OK]
  Size: 476G   Used: 210G   Available: 242G   (46%)
==================================================================
```

## CPU Metric — Important

The CPU section uses Linux load average divided by the detected CPU-core count. A value of `100%` means approximately one runnable workload per CPU core according to load average; it does **not** mean that a CPU utilization sampler measured exactly 100% busy time.

This distinction is intentional and documented so the monitor does not misrepresent the metric.

## Thresholds

| Variable | Default | Purpose |
|---|---:|---|
| `RAM_WARN_THRESHOLD` | `80` | RAM warning percentage |
| `RAM_CRIT_THRESHOLD` | `90` | RAM critical percentage |
| `DISK_WARN_THRESHOLD` | `80` | Disk warning percentage |
| `DISK_CRIT_THRESHOLD` | `90` | Disk critical percentage |

All thresholds must be between `0` and `100`.

## Error Handling

| Condition | Behavior |
|---|---|
| Missing command | Clear error and exit |
| Missing log directory | Attempt to create it |
| Log permission denied | Console-only mode |
| Metric unavailable | `Unable to read` |
| Invalid threshold | Exit `2` |
| Ctrl+C / SIGTERM | Clean exit `130` |

## Portfolio Skills

Linux • Bash • `/proc` • load average • resource monitoring • shell error handling • logging • `awk` • `df` • `free`
