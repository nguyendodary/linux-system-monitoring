#!/bin/bash
# =============================================================================
# System Report Script
# =============================================================================
# Generates comprehensive system reports using sar including:
# - CPU usage
# - Memory usage  
# - Disk I/O
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

source "${SCRIPT_DIR}/logger.sh"
source "${SCRIPT_DIR}/utils.sh"

readonly SCRIPT_NAME="system_report"
readonly LOCK_FILE="/var/run/${SCRIPT_NAME}.lock"
readonly DEFAULT_REPORT_DIR="/var/log/reports"
readonly DEFAULT_SAR_DATA_PATH="/var/log/sa"

report_file=""
timestamp=""

trap cleanup EXIT

show_help() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Generate system performance reports using sar data.

Options:
    --report-dir DIR    Directory for report output (default: $DEFAULT_REPORT_DIR)
    --sar-data DIR      Path to sar data files (default: $DEFAULT_SAR_DATA_PATH)
    --samples N         Number of samples to collect (default: 5)
    --dry-run           Run in dry-run mode
    --debug             Enable debug output
    --help, -h          Show this help message

Examples:
    $(basename "$0") --report-dir /var/log/reports
    $(basename "$0") --samples 10 --debug
EOF
}

parse_arguments() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --report-dir)
                REPORT_DIR="$2"
                shift 2
                ;;
            --sar-data)
                SAR_DATA_PATH="$2"
                shift 2
                ;;
            --samples)
                CPU_SAMPLES="$2"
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

    REPORT_DIR="${REPORT_DIR:-$DEFAULT_REPORT_DIR}"
    SAR_DATA_PATH="${SAR_DATA_PATH:-$DEFAULT_SAR_DATA_PATH}"
    CPU_SAMPLES="${CPU_SAMPLES:-5}"
    MEMORY_SAMPLES="${MEMORY_SAMPLES:-5}"
    DISK_IO_SAMPLES="${DISK_IO_SAMPLES:-5}"
}

initialize() {
    load_config

    parse_arguments "$@"

    ensure_dir "$REPORT_DIR"

    init_logger "$LOG_DIR" "INFO" "true"

    timestamp=$(get_timestamp "%Y%m%d_%H%M%S")
    report_file="${REPORT_DIR}/system_report_${timestamp}.txt"

    log_info "=== Starting System Report Generation ==="
    log_info "Report output: $report_file"
    log_info "SAR data path: $SAR_DATA_PATH"
}

check_sar_availability() {
    if ! command -v sar &>/dev/null; then
        if [[ ! -x /usr/bin/sar ]]; then
            log_error "sar command not found. Install sysstat: apt-get install sysstat"
            return 1
        fi
    fi

    if [[ ! -d "$SAR_DATA_PATH" ]]; then
        log_warning "SAR data directory not found: $SAR_DATA_PATH"
        log_warning "Will use live data collection instead"
        SAR_DATA_PATH=""
    fi

    return 0
}

generate_header() {
    cat >> "$report_file" <<EOF
================================================================================
                        LINUX SYSTEM MONITORING REPORT
================================================================================
Report Generated: $(get_timestamp "%Y-%m-%d %H:%M:%S")
Hostname: $(hostname)
Kernel: $(uname -r)
Uptime: $(uptime -p 2>/dev/null || uptime)

================================================================================
EOF
}

generate_cpu_report() {
    log_info "Generating CPU report..."

    cat >> "$report_file" <<EOF

================================================================================
                              CPU USAGE REPORT
================================================================================

EOF

    if [[ -n "$SAR_DATA_PATH" ]] && [[ -d "$SAR_DATA_PATH" ]]; then
        local today=$(date +%d)
        local sar_file="${SAR_DATA_PATH}/sa${today}"

        if [[ -f "$sar_file" ]]; then
            cat >> "$report_file" <<EOF

Historical Data (from sar):
----------------------------

EOF
            sar -u -f "$sar_file" 2>/dev/null >> "$report_file" || {
                log_warning "Could not read historical SAR data"
            }
        else
            log_warning "No SAR data file found for today"
        fi
    fi

    cat >> "$report_file" <<EOF

Current CPU Usage (samples):
----------------------------
EOF

    local cpu_avg=0
    local cpu_total=0

    for ((i=1; i<=CPU_SAMPLES; i++)); do
        local cpu_usage
        cpu_usage=$(get_cpu_usage 2>/dev/null || echo "0")
        cpu_total=$(echo "$cpu_total + $cpu_usage" | bc 2>/dev/null || echo "$cpu_total")

        echo "Sample $i: ${cpu_usage}%" >> "$report_file"
        log_debug "CPU Sample $i: ${cpu_usage}%"

        if [[ $i -lt CPU_SAMPLES ]]; then
            sleep 1
        fi
    done

    cpu_avg=$(echo "scale=2; $cpu_total / $CPU_SAMPLES" | bc 2>/dev/null || echo "0")

    cat >> "$report_file" <<EOF

CPU Usage Summary:
------------------
Average CPU Usage: ${cpu_avg}%
Peak CPU Usage: (See historical data above)

EOF
}

generate_memory_report() {
    log_info "Generating Memory report..."

    cat >> "$report_file" <<EOF

================================================================================
                            MEMORY USAGE REPORT
================================================================================

Current Memory Status:
----------------------
EOF

    if command -v free &>/dev/null; then
        free -h >> "$report_file"

        cat >> "$report_file" <<EOF

Detailed Analysis:
------------------
EOF

        local mem_used_pct
        mem_used_pct=$(get_memory_usage)
        local mem_available
        mem_available=$(free | awk 'NR==2 {print $7}')
        local mem_total
        mem_total=$(free | awk 'NR==2 {print $2}')

        cat >> "$report_file" <<EOF
Usage Percentage: ${mem_used_pct}%
Available Memory: $(format_bytes $((mem_available * 1024)))
Total Memory: $(format_bytes $((mem_total * 1024)))

EOF
    else
        echo "free command not available" >> "$report_file"
    fi

    if [[ -n "$SAR_DATA_PATH" ]] && [[ -d "$SAR_DATA_PATH" ]]; then
        local today=$(date +%d)
        local sar_file="${SAR_DATA_PATH}/sa${today}"

        if [[ -f "$sar_file" ]]; then
            cat >> "$report_file" <<EOF

Historical Memory (from sar):
-----------------------------
EOF
            sar -r -f "$sar_file" 2>/dev/null >> "$report_file" || {
                log_warning "Could not read historical memory data"
            }
        fi
    fi
}

generate_disk_io_report() {
    log_info "Generating Disk I/O report..."

    cat >> "$report_file" <<EOF

================================================================================
                            DISK I/O REPORT
================================================================================

Current Disk I/O:
-----------------
EOF

    if command -v iostat &>/dev/null; then
        iostat -x 1 2 >> "$report_file" || {
            log_warning "Could not run iostat"
        }
    else
        cat >> "$report_file" <<EOF
iostat not available. Using alternative method:
EOF
        if command -v sar &>/dev/null; then
            if [[ -n "$SAR_DATA_PATH" ]]; then
                local today=$(date +%d)
                local sar_file="${SAR_DATA_PATH}/sa${today}"
                if [[ -f "$sar_file" ]]; then
                    sar -b -f "$sar_file" 2>/dev/null >> "$report_file" || true
                fi
            fi
        fi
    fi

    cat >> "$report_file" <<EOF

Disk Usage by Mount Point:
--------------------------
EOF

    df -h >> "$report_file"
}

generate_network_report() {
    log_info "Generating Network report..."

    cat >> "$report_file" <<EOF

================================================================================
                            NETWORK STATISTICS
================================================================================

Network Interfaces:
-------------------
EOF

    if command -v ip &>/dev/null; then
        ip -s link show >> "$report_file" 2>/dev/null || true
    fi

    cat >> "$report_file" <<EOF

Network Statistics (from sar):
------------------------------
EOF

    if [[ -n "$SAR_DATA_PATH" ]] && [[ -d "$SAR_DATA_PATH" ]]; then
        local today=$(date +%d)
        local sar_file="${SAR_DATA_PATH}/sa${today}"

        if [[ -f "$sar_file" ]]; then
            sar -n DEV -f "$sar_file" 2>/dev/null >> "$report_file" || true
        fi
    fi
}

generate_load_average_report() {
    log_info "Generating Load Average report..."

    cat >> "$report_file" <<EOF

================================================================================
                          LOAD AVERAGE REPORT
================================================================================

Current Load Average:
---------------------
EOF

    uptime >> "$report_file"

    cat >> "$report_file" <<EOF

Processor Information:
---------------------
EOF

    if [[ -f /proc/cpuinfo ]]; then
        local cpu_count
        cpu_count=$(grep -c ^processor /proc/cpuinfo)
        echo "Number of CPUs: $cpu_count" >> "$report_file"
    fi
}

generate_process_report() {
    log_info "Generating Process report..."

    cat >> "$report_file" <<EOF

================================================================================
                            TOP PROCESSES
================================================================================

Top CPU Consumers:
------------------
EOF

    if command -v ps &>/dev/null; then
        ps aux --sort=-%cpu | head -11 >> "$report_file"

        cat >> "$report_file" <<EOF

Top Memory Consumers:
---------------------
EOF
        ps aux --sort=-%mem | head -11 >> "$report_file"
    fi
}

generate_summary() {
    log_info "Generating summary..."

    cat >> "$report_file" <<EOF

================================================================================
                              EXECUTIVE SUMMARY
================================================================================

Report Statistics:
------------------
Generated: $(get_timestamp "%Y-%m-%d %H:%M:%S")
Scripts: Linux System Monitoring Project

Key Metrics:
------------
EOF

    local cpu_usage
    cpu_usage=$(get_cpu_usage 2>/dev/null || echo "N/A")
    local mem_usage
    mem_usage=$(get_memory_usage 2>/dev/null || echo "N/A")

    echo "Current CPU Usage: ${cpu_usage}%" >> "$report_file"
    echo "Current Memory Usage: ${mem_usage}%" >> "$report_file"
    echo "Load Average (1min): $(uptime | awk -F'load average:' '{print $2}' | awk '{print $1}' | sed 's/,//')" >> "$report_file"

    cat >> "$report_file" <<EOF

Status: OK

================================================================================
                              END OF REPORT
================================================================================
EOF
}

cleanup_old_reports() {
    local retention_days="${REPORT_RETENTION_DAYS:-30}"

    log_info "Cleaning up reports older than ${retention_days} days..."

    if [[ -d "$REPORT_DIR" ]]; then
        find "$REPORT_DIR" -name "system_report_*.txt" -type f -mtime +$retention_days -delete 2>/dev/null || true
    fi
}

main() {
    initialize

    if ! check_sar_availability; then
        log_warning "SAR not fully available, will use available data"
    fi

    if ! acquire_lock "$LOCK_FILE" 10; then
        log_error "Failed to acquire lock. Another instance may be running."
        exit 1
    fi

    touch "$report_file"

    generate_header
    generate_cpu_report
    generate_memory_report
    generate_disk_io_report
    generate_network_report
    generate_load_average_report
    generate_process_report
    generate_summary
    cleanup_old_reports

    release_lock "$LOCK_FILE"

    log_info "Report generated successfully: $report_file"
    log_info "=== System Report Generation Completed ==="

    echo "Report saved to: $report_file"

    exit 0
}

main "$@"