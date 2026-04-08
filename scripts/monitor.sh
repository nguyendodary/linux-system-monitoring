#!/bin/bash
# =============================================================================
# Main Monitoring Script
# =============================================================================
# Orchestrates all monitoring scripts and provides unified interface
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

source "${SCRIPT_DIR}/logger.sh"
source "${SCRIPT_DIR}/utils.sh"

readonly SCRIPT_NAME="monitor"
readonly VERSION="1.0.0"
readonly LOCK_FILE="/var/run/${SCRIPT_NAME}.lock"

declare -A SCRIPT_STATUS

trap cleanup EXIT

show_help() {
    cat <<EOF
Linux System Monitoring - Main Control Script
===============================================

Usage: $(basename "$0") [COMMAND] [OPTIONS]

Commands:
    disk          Check disk usage and send alerts
    report        Generate system performance report
    all           Run all monitoring checks
    status        Show current system status
    config        Show current configuration
    help          Show this help message

Global Options:
    --dry-run           Run in dry-run mode
    --debug             Enable debug output
    --config FILE       Use specified config file

Examples:
    $(basename "$0") disk --threshold 85
    $(basename "$0") report --report-dir /var/log/reports
    $(basename "$0") all --dry-run
EOF
}

parse_arguments() {
    if [[ $# -eq 0 ]]; then
        show_help
        exit 0
    fi

    COMMAND="${1:-}"
    shift 2>/dev/null || true

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --dry-run)
                export DRY_RUN=true
                shift
                ;;
            --debug)
                export DEBUG=true
                shift
                ;;
            --config)
                CONFIG_FILE="$2"
                shift 2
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
}

initialize() {
    load_config

    init_logger "$LOG_DIR" "INFO" "true"

    log_info "Linux System Monitoring v${VERSION}"
    log_info "Run mode: $(get_run_mode)"

    ensure_dir "$LOG_DIR"
}

run_disk_check() {
    log_info "Running disk usage check..."

    if [[ "$DRY_RUN" == "true" ]]; then
        log_info "DRY-RUN: Would execute disk_alert.sh"
        return 0
    fi

    local result=0
    bash "${SCRIPT_DIR}/disk_alert.sh" "$@" || result=$?

    SCRIPT_STATUS["disk"]=$result
    return $result
}

run_system_report() {
    log_info "Generating system report..."

    if [[ "$DRY_RUN" == "true" ]]; then
        log_info "DRY-RUN: Would execute system_report.sh"
        return 0
    fi

    local result=0
    bash "${SCRIPT_DIR}/system_report.sh" "$@" || result=$?

    SCRIPT_STATUS["report"]=$result
    return $result
}

show_status() {
    echo "============================================="
    echo "     Linux System Monitoring Status"
    echo "============================================="
    echo

    echo "System Information:"
    echo "  Hostname: $(hostname)"
    echo "  Kernel: $(uname -r)"
    echo "  Uptime: $(uptime -p 2>/dev/null || uptime)"
    echo

    echo "Current Metrics:"
    echo "  CPU Usage: $(get_cpu_usage)%"
    echo "  Memory Usage: $(get_memory_usage)%"
    echo "  Disk Usage (/): $(get_disk_usage /)%"
    echo

    echo "Load Average: $(uptime | awk -F'load average:' '{print $2}')"
    echo

    echo "Configuration:"
    echo "  Disk Threshold: ${DISK_THRESHOLD}%"
    echo "  Log Directory: ${LOG_DIR}"
    echo "  Report Directory: ${REPORT_DIR}"
    echo "  Slack Alerts: ${ENABLE_SLACK_ALERTS}"
    echo

    echo "============================================="
}

show_config() {
    echo "Current Configuration:"
    echo "======================="
    echo

    if [[ -f "$CONFIG_FILE" ]]; then
        cat "$CONFIG_FILE"
    else
        echo "Configuration file not found: $CONFIG_FILE"
        return 1
    fi
}

show_summary() {
    log_info "=== Monitoring Summary ==="

    local all_ok=true

    for script in "${!SCRIPT_STATUS[@]}"; do
        local status=${SCRIPT_STATUS[$script]}
        if [[ $status -eq 0 ]]; then
            log_info "✓ $script: OK"
        else
            log_warning "✗ $script: FAILED (exit code: $status)"
            all_ok=false
        fi
    done

    if [[ "$all_ok" == "true" ]]; then
        log_info "All monitoring tasks completed successfully"
    else
        log_error "Some monitoring tasks failed"
        return 1
    fi

    return 0
}

main() {
    parse_arguments "$@"

    initialize

    if ! acquire_lock "$LOCK_FILE" 10; then
        log_error "Failed to acquire lock. Another instance may be running."
        exit 1
    fi

    case "${COMMAND:-}" in
        disk)
            run_disk_check "$@"
            ;;
        report)
            run_system_report "$@"
            ;;
        all)
            run_disk_check "$@"
            run_system_report "$@"
            show_summary
            ;;
        status)
            show_status
            ;;
        config)
            show_config
            ;;
        help|--help|-h)
            show_help
            ;;
        *)
            echo "ERROR: Unknown command: $COMMAND" >&2
            show_help
            exit 1
            ;;
    esac

    local result=$?

    release_lock "$LOCK_FILE"

    exit $result
}

main "$@"