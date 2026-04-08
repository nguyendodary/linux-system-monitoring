#!/bin/bash
# =============================================================================
# Disk Usage Alert Script
# =============================================================================
# Monitors disk usage across all partitions and sends alerts when threshold
# is exceeded
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

source "${SCRIPT_DIR}/logger.sh"
source "${SCRIPT_DIR}/utils.sh"

readonly SCRIPT_NAME="disk_alert"
readonly LOCK_FILE="/var/run/${SCRIPT_NAME}.lock"
readonly DEFAULT_THRESHOLD=80
readonly DEFAULT_LOG_DIR="/var/log/monitoring"
readonly DEFAULT_EXCLUDE_FS="tmpfs|devtmpfs|squashfs|overlay"
readonly DEFAULT_EXCLUDE_MOUNT="/snap|/run|/dev"

alert_count=0
warning_count=0

trap cleanup EXIT

show_help() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Monitor disk usage and send alerts when threshold is exceeded.

Options:
    --threshold VALUE   Set disk usage threshold percentage (default: $DEFAULT_THRESHOLD)
    --exclude-fs REGEX  Exclude filesystem types matching regex
    --exclude-mount REGEX  Exclude mount points matching regex
    --dry-run           Run in dry-run mode (no alerts sent)
    --debug             Enable debug output
    --help, -h          Show this help message

Examples:
    $(basename "$0") --threshold 85
    $(basename "$0") --dry-run --debug
    $(basename "$0") --exclude-fs "tmpfs|loop"
EOF
}

parse_arguments() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --threshold)
                DISK_THRESHOLD="$2"
                shift 2
                ;;
            --exclude-fs)
                EXCLUDE_FS="$2"
                shift 2
                ;;
            --exclude-mount)
                EXCLUDE_MOUNT="$2"
                shift 2
                ;;
            --dry-run)
                export DRY_RUN=true
                shift
                ;;
            --debug)
                export DEBUG=true
                shift
                ;;
            --help|-h)
                show_help
                exit 0
                ;;
            *)
                echo "ERROR: Unknown option: $1" >&2
                show_help
                exit 1
                ;;
        esac
    done

    DISK_THRESHOLD="${DISK_THRESHOLD:-$DEFAULT_THRESHOLD}"
    EXCLUDE_FS="${EXCLUDE_FS:-$DEFAULT_EXCLUDE_FS}"
    EXCLUDE_MOUNT="${EXCLUDE_MOUNT:-$DEFAULT_EXCLUDE_MOUNT}"
    LOG_DIR="${LOG_DIR:-$DEFAULT_LOG_DIR}"

    if ! validate_threshold "$DISK_THRESHOLD"; then
        exit 1
    fi
}

initialize() {
    load_config

    parse_arguments "$@"

    ensure_dir "$LOG_DIR"

    init_logger "$LOG_DIR" "INFO" "true"

    log_info "=== Starting Disk Usage Monitor ==="
    log_info "Threshold: ${DISK_THRESHOLD}%"
    log_info "Dry-run: ${DRY_RUN:-false}"
    log_info "Debug: ${DEBUG:-false}"
}

check_disk_usage() {
    local threshold="$1"
    local exclude_fs="$2"
    local exclude_mount="$3"

    log_info "Checking disk usage (threshold: ${threshold}%)..."

    local df_output
    df_output=$(df -h 2>/dev/null) || {
        log_error "Failed to execute df command"
        return 1
    }

    local headers=$(echo "$df_output" | head -1)
    log_debug "DF Headers: $headers"

    local partitions
    partitions=$(echo "$df_output" | tail -n +2)

    local alert_message=""
    local alert_count=0

    while IFS= read -r line; do
        [[ -z "$line" ]] && continue

        local filesystem use_percent used available mounted_on
        filesystem=$(echo "$line" | awk '{print $1}')
        use_percent=$(echo "$line" | awk '{print $5}' | sed 's/%//')
        used=$(echo "$line" | awk '{print $3}')
        available=$(echo "$line" | awk '{print $4}')
        mounted_on=$(echo "$line" | awk '{print $6}')

        log_debug "Checking: $mounted_on (${use_percent}%)"

        if echo "$mounted_on" | grep -qE "$exclude_mount"; then
            log_debug "Skipping (excluded mount): $mounted_on"
            continue
        fi

        if echo "$filesystem" | grep -qE "$exclude_fs"; then
            log_debug "Skipping (excluded filesystem): $filesystem"
            continue
        fi

        if [[ -z "$use_percent" ]] || ! [[ "$use_percent" =~ ^[0-9]+$ ]]; then
            log_debug "Skipping (invalid usage): $mounted_on"
            continue
        fi

        if [[ $use_percent -ge $threshold ]]; then
            ((alert_count++))

            local severity="WARNING"
            if [[ $use_percent -ge 90 ]]; then
                severity="CRITICAL"
            fi

            local alert_line="[$severity] ${mounted_on}: ${use_percent}% used (${used} used, ${available} available)"

            log_warning "$alert_line"
            alert_message="${alert_message}${alert_line}\n"

            write_alert_log "$mounted_on" "$use_percent" "$used" "$available" "$severity"
        else
            log_debug "OK: $mounted_on (${use_percent}%)"
        fi
    done <<< "$partitions"

    if [[ $alert_count -gt 0 ]]; then
        send_alert "$alert_count" "$alert_message"
    fi

    return 0
}

write_alert_log() {
    local mount_point="$1"
    local usage="$2"
    local used="$3"
    local available="$4"
    local severity="$5"

    local alert_log="${LOG_DIR}/alerts.log"
    local timestamp
    timestamp=$(get_timestamp "%Y-%m-%d %H:%M:%S")

    local log_entry="[${timestamp}] [${severity}] Mount: ${mount_point}, Usage: ${usage}%, Used: ${used}, Available: ${available}"

    echo "$log_entry" >> "$alert_log"
    log_debug "Alert logged to: $alert_log"
}

send_alert() {
    local count="$1"
    local message="$2"

    log_warning "Sending alert for ${count} partition(s) exceeding threshold"

    if [[ "$ENABLE_SLACK_ALERTS" == "true" ]] && [[ -n "$WEBHOOK_URL" ]]; then
        local slack_message="Disk Usage Alert: ${count} partition(s) above ${DISK_THRESHOLD}% threshold"
        send_slack_alert "$slack_message" "Disk Alert"
    else
        log_info "Slack alerts disabled or webhook not configured"
    fi

    if dry_run "Would send email notification"; then
        return 0
    fi
}

generate_summary() {
    local alert_count="$1"

    log_info "=== Disk Check Summary ==="
    log_info "Total alerts: $alert_count"

    if [[ $alert_count -eq 0 ]]; then
        log_info "All partitions within acceptable range"
    else
        log_warning "Review alerts above and take action"
    fi
}

main() {
    initialize

    if ! acquire_lock "$LOCK_FILE" 10; then
        log_error "Failed to acquire lock. Another instance may be running."
        exit 1
    fi

    check_disk_usage "$DISK_THRESHOLD" "$EXCLUDE_FS" "$EXCLUDE_MOUNT"
    local result=$?

    release_lock "$LOCK_FILE"

    log_info "=== Disk Usage Monitor Completed ==="

    exit $result
}

main "$@"