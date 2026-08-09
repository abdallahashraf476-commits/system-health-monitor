#!/usr/bin/env bash
# Lightweight Linux system health monitor.
# Uses Bash + awk/grep/free/df and appends timestamped reports to a log.

set -uo pipefail

LOG_FILE="${SYS_MONITOR_LOG:-./system_health.log}"
DISK_PATH="${SYS_MONITOR_DISK:-/}"
RAM_WARN_THRESHOLD="${RAM_WARN_THRESHOLD:-80}"
RAM_CRIT_THRESHOLD="${RAM_CRIT_THRESHOLD:-90}"
DISK_WARN_THRESHOLD="${DISK_WARN_THRESHOLD:-80}"
DISK_CRIT_THRESHOLD="${DISK_CRIT_THRESHOLD:-90}"

USE_STDOUT_ONLY=0

timestamp() { date '+%Y-%m-%d %H:%M:%S'; }

require_cmd() { command -v "$1" >/dev/null 2>&1; }

valid_threshold() {
    [[ "$1" =~ ^([0-9]+([.][0-9]+)?)$ ]] &&
    awk -v n="$1" 'BEGIN { exit !(n >= 0 && n <= 100) }'
}

init_log() {
    local dir
    dir="$(dirname -- "$LOG_FILE")"

    if [[ ! -d "$dir" ]] && ! mkdir -p -- "$dir" 2>/dev/null; then
        echo "WARNING: Cannot create log directory '$dir'; using console-only mode." >&2
        USE_STDOUT_ONLY=1
        return
    fi

    if ! touch -- "$LOG_FILE" 2>/dev/null || [[ ! -w "$LOG_FILE" ]]; then
        echo "WARNING: Cannot write '$LOG_FILE'; using console-only mode." >&2
        USE_STDOUT_ONLY=1
    fi
}

log_line() {
    local line="$1"
    printf '%s\n' "$line"

    if (( USE_STDOUT_ONLY == 0 )); then
        if ! printf '%s\n' "$line" >> "$LOG_FILE" 2>/dev/null; then
            echo "WARNING: Log write failed; switching to console-only mode." >&2
            USE_STDOUT_ONLY=1
        fi
    fi
}

status_label() {
    local value="$1" warn="$2" crit="$3"
    awk -v v="$value" -v w="$warn" -v c="$crit" '
        BEGIN {
            if (v >= c) print "CRITICAL";
            else if (v >= w) print "WARNING";
            else print "OK";
        }'
}

get_cpu_load() {
    local load1 load5 load15 cores pct

    if [[ -r /proc/loadavg ]]; then
        read -r load1 load5 load15 _ < /proc/loadavg || {
            echo "ERROR|N/A|N/A|N/A|N/A|N/A"
            return
        }
    elif require_cmd uptime; then
        local out
        out="$(uptime 2>/dev/null)" || {
            echo "ERROR|N/A|N/A|N/A|N/A|N/A"
            return
        }
        IFS=',' read -r load1 load5 load15 < <(
            awk -F'load average:\s*' '{gsub(/ /,"",$2); gsub(/,/," ",$2); print $2}' <<< "$out"
        )
    else
        echo "ERROR|N/A|N/A|N/A|N/A|N/A"
        return
    fi

    cores="$(grep -c '^processor' /proc/cpuinfo 2>/dev/null || true)"
    [[ -z "$cores" || "$cores" -lt 1 ]] && cores=1

    pct="$(awk -v l="$load1" -v c="$cores" 'BEGIN { printf "%.1f", (l/c)*100 }')"
    echo "OK|$load1|$load5|$load15|$cores|$pct"
}

get_ram_usage() {
    require_cmd free || {
        echo "ERROR|N/A|N/A|N/A|N/A"
        return
    }

    local out total used available pct
    out="$(free -m 2>/dev/null)" || {
        echo "ERROR|N/A|N/A|N/A|N/A"
        return
    }

    total="$(awk '/^Mem:/ {print $2}' <<< "$out")"
    used="$(awk '/^Mem:/ {print $3}' <<< "$out")"
    available="$(awk '/^Mem:/ {print $7}' <<< "$out")"

    [[ -z "$total" || "$total" -le 0 ]] && {
        echo "ERROR|N/A|N/A|N/A|N/A"
        return
    }

    [[ -z "$available" ]] && available=$((total - used))
    pct="$(awk -v u="$used" -v t="$total" 'BEGIN { printf "%.1f", (u/t)*100 }')"
    echo "OK|$total|$used|$available|$pct"
}

get_disk_usage() {
    local mount="$1"

    require_cmd df || {
        echo "ERROR|N/A|N/A|N/A|N/A"
        return
    }

    local out size used available pct
    out="$(df -P -h -- "$mount" 2>/dev/null)" || {
        echo "ERROR|N/A|N/A|N/A|N/A"
        return
    }

    size="$(awk 'NR==2 {print $2}' <<< "$out")"
    used="$(awk 'NR==2 {print $3}' <<< "$out")"
    available="$(awk 'NR==2 {print $4}' <<< "$out")"
    pct="$(awk 'NR==2 {gsub(/%/,"",$5); print $5}' <<< "$out")"

    [[ -z "$size" || -z "$pct" ]] && {
        echo "ERROR|N/A|N/A|N/A|N/A"
        return
    }

    echo "OK|$size|$used|$available|$pct"
}

build_report() {
    local ts
    ts="$(timestamp)"

    log_line "=================================================================="
    log_line "SYSTEM HEALTH REPORT — $ts"
    log_line "=================================================================="

    local status load1 load5 load15 cores cpu_pct
    IFS='|' read -r status load1 load5 load15 cores cpu_pct <<< "$(get_cpu_load)"
    if [[ "$status" == "ERROR" ]]; then
        log_line "CPU LOAD      : Unable to read"
    else
        log_line "CPU LOAD      : [$(status_label "$cpu_pct" 70 90)]"
        log_line "  1-min avg   : $load1   5-min avg: $load5   15-min avg: $load15"
        log_line "  Cores       : $cores   Approx load/core: ${cpu_pct}%"
    fi

    log_line "------------------------------------------------------------------"

    local total used available ram_pct
    IFS='|' read -r status total used available ram_pct <<< "$(get_ram_usage)"
    if [[ "$status" == "ERROR" ]]; then
        log_line "RAM USAGE     : Unable to read"
    else
        log_line "RAM USAGE     : [$(status_label "$ram_pct" "$RAM_WARN_THRESHOLD" "$RAM_CRIT_THRESHOLD")]"
        log_line "  Total: ${total} MB   Used: ${used} MB   Available: ${available} MB   (${ram_pct}%)"
    fi

    log_line "------------------------------------------------------------------"

    local size disk_used disk_available disk_pct
    IFS='|' read -r status size disk_used disk_available disk_pct <<< "$(get_disk_usage "$DISK_PATH")"
    if [[ "$status" == "ERROR" ]]; then
        log_line "DISK USAGE ($DISK_PATH): Unable to read"
    else
        log_line "DISK USAGE ($DISK_PATH): [$(status_label "$disk_pct" "$DISK_WARN_THRESHOLD" "$DISK_CRIT_THRESHOLD")]"
        log_line "  Size: $size   Used: $disk_used   Available: $disk_available   (${disk_pct}%)"
    fi

    log_line "=================================================================="
    log_line ""
}

main() {
    trap 'printf "\nInterrupted. Exiting cleanly.\n"; exit 130' INT TERM

    if [[ "$(uname -s 2>/dev/null)" != "Linux" ]]; then
        echo "WARNING: This monitor is designed for Linux." >&2
    fi

    for cmd in awk grep free df date; do
        if ! require_cmd "$cmd"; then
            echo "ERROR: Required command not found: $cmd" >&2
            exit 1
        fi
    done

    for value in "$RAM_WARN_THRESHOLD" "$RAM_CRIT_THRESHOLD" \
                 "$DISK_WARN_THRESHOLD" "$DISK_CRIT_THRESHOLD"; do
        if ! valid_threshold "$value"; then
            echo "ERROR: Threshold must be between 0 and 100: $value" >&2
            exit 2
        fi
    done

    init_log

    if (( USE_STDOUT_ONLY )); then
        echo "Logging disabled; console output only." >&2
    else
        echo "Logging results to: $LOG_FILE"
    fi

    build_report
}

main "$@"
