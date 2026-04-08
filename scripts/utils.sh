#!/bin/bash
# =============================================================================
# Utility Functions for Linux System Monitoring
# =============================================================================
# Provides common helper functions for scripts
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
CONFIG_DIR="${PROJECT_ROOT}/config"

# Configuration file path
CONFIG_FILE="${CONFIG_DIR}/threshold.conf"

# =============================================================================
# Load configuration from config file
# =============================================================================
load_config() {
    if [[ ! -f "$CONFIG_FILE" ]]; then
        echo "ERROR: Configuration file not found: $CONFIG_FILE" >&2
        return 1
    fi

    source "$CONFIG_FILE"

    export DISK_THRESHOLD
    export EXCLUDE_FS
    export EXCLUDE_MOUNT
    export REPORT_DIR
    export REPORT_RETENTION_DAYS
    export LOG_DIR
    export LOG_LEVEL
    export LOG_ROTATION_SIZE
    export LOG_ROTATION_COUNT
    export WEBHOOK_URL
    export ENABLE_SLACK_ALERTS
    export CHECK_INTERVAL
    export REPORT_INTERVAL
    export SAR_DATA_PATH
    export CPU_SAMPLES
    export MEMORY_SAMPLES
    export DISK_IO_SAMPLES
    export DRY_RUN
    export DEBUG

    return 0
}

# =============================================================================
# Check if required tools are available
# =============================================================================
check_dependencies() {
    local missing_tools=()
    local tool="$1"

    case "$tool" in
        df)
            if ! command -v df &>/dev/null; then
                missing_tools+=("df")
            fi
            ;;
        sar)
            if ! command -v sar &>/dev/null; then
                if ! command -v /usr/bin/sar &>/dev/null; then
                    missing_tools+=("sysstat (sar)")
                fi
            fi
            ;;
        curl)
            if ! command -v curl &>/dev/null; then
                missing_tools+=("curl")
            fi
            ;;
        awk)
            if ! command -v awk &>/dev/null; then
                missing_tools+=("awk")
            fi
            ;;
        sed)
            if ! command -v sed &>/dev/null; then
                missing_tools+=("sed")
            fi
            ;;
        all)
            check_dependencies "df"
            check_dependencies "awk"
            check_dependencies "sed"
            check_dependencies "curl"
            check_dependencies "sar"
            ;;
    esac

    if [[ ${#missing_tools[@]} -gt 0 ]]; then
        echo "ERROR: Missing required tools: ${missing_tools[*]}" >&2
        echo "Install with: apt-get install ${missing_tools[*]}" >&2
        return 1
    fi

    return 0
}

# =============================================================================
# Check if running as root
# =============================================================================
is_root() {
    [[ $EUID -eq 0 ]]
}

# =============================================================================
# Get script running mode
# =============================================================================
get_run_mode() {
    local dry_run="${DRY_RUN:-false}"
    local debug="${DEBUG:-false}"

    if [[ "$debug" == "true" ]]; then
        echo "DEBUG"
    elif [[ "$dry_run" == "true" ]]; then
        echo "DRY-RUN"
    else
        echo "PRODUCTION"
    fi
}

# =============================================================================
# Simulate action in dry-run mode
# =============================================================================
dry_run() {
    local message="$1"
    if [[ "$DRY_RUN" == "true" ]]; then
        echo "[DRY-RUN] $message"
        return 0
    fi
    return 1
}

# =============================================================================
# Debug message
# =============================================================================
debug_msg() {
    local message="$1"
    if [[ "$DEBUG" == "true" ]]; then
        echo "[DEBUG] $message" >&2
    fi
}

# =============================================================================
# Send webhook notification
# =============================================================================
send_webhook() {
    local webhook_url="$1"
    local message="$2"
    local title="${3:-System Alert}"

    if [[ -z "$webhook_url" ]]; then
        debug_msg "Webhook URL not configured, skipping notification"
        return 1
    fi

    if [[ "$DRY_RUN" == "true" ]]; then
        echo "[DRY-RUN] Would send webhook: $title - $message"
        return 0
    fi

    local payload=$(cat <<EOF
{
    "text": "*$title*",
    "attachments": [
        {
            "color": "danger",
            "text": "$message",
            "footer": "Linux System Monitor",
            "ts": $(date +%s)
        }
    ]
}
EOF
)

    local response
    response=$(curl -s -X POST \
        -H 'Content-Type: application/json' \
        -d "$payload" \
        "$webhook_url" 2>&1)

    if [[ $? -eq 0 ]]; then
        debug_msg "Webhook sent successfully"
        return 0
    else
        echo "ERROR: Failed to send webhook: $response" >&2
        return 1
    fi
}

# =============================================================================
# Send Slack alert
# =============================================================================
send_slack_alert() {
    local message="$1"
    local title="${2:-Disk Alert}"

    if [[ "$ENABLE_SLACK_ALERTS" != "true" ]]; then
        debug_msg "Slack alerts disabled"
        return 1
    fi

    if [[ -z "$WEBHOOK_URL" ]]; then
        echo "ERROR: Webhook URL not configured" >&2
        return 1
    fi

    send_webhook "$WEBHOOK_URL" "$message" "$title"
}

# =============================================================================
# Format bytes to human readable
# =============================================================================
format_bytes() {
    local bytes=$1
    local units=("B" "KB" "MB" "GB" "TB" "PB")
    local unit_index=0

    while [[ $bytes -ge 1024 ]] && [[ $unit_index -lt 5 ]]; do
        bytes=$((bytes / 1024))
        ((unit_index++))
    done

    echo "$bytes ${units[$unit_index]}"
}

# =============================================================================
# Get timestamp in specified format
# =============================================================================
get_timestamp() {
    local format="${1:-%Y-%m-%d %H:%M:%S}"
    date +"$format"
}

# =============================================================================
# Create lock file to prevent concurrent execution
# =============================================================================
acquire_lock() {
    local lock_file="$1"
    local lock_timeout="${2:-10}"

    if [[ -f "$lock_file" ]]; then
        local pid
        pid=$(cat "$lock_file" 2>/dev/null)

        if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
            echo "ERROR: Another instance is running (PID: $pid)" >&2
            return 1
        else
            rm -f "$lock_file"
        fi
    fi

    echo $$ > "$lock_file"
    return 0
}

# =============================================================================
# Release lock file
# =============================================================================
release_lock() {
    local lock_file="$1"
    rm -f "$lock_file"
}

# =============================================================================
# Cleanup function for script exit
# =============================================================================
cleanup() {
    local exit_code=$?
    if [[ -n "$LOCK_FILE" ]]; then
        release_lock "$LOCK_FILE"
    fi
    exit $exit_code
}

# =============================================================================
# Validate numeric threshold
# =============================================================================
validate_threshold() {
    local threshold="$1"
    if ! [[ "$threshold" =~ ^[0-9]+$ ]] || [[ $threshold -lt 1 ]] || [[ $threshold -gt 100 ]]; then
        echo "ERROR: Invalid threshold value: $threshold (must be 1-100)" >&2
        return 1
    fi
    return 0
}

# =============================================================================
# Parse command line arguments
# =============================================================================
parse_args() {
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
            --threshold)
                export DISK_THRESHOLD="$2"
                shift 2
                ;;
            --config)
                export CONFIG_FILE="$2"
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

# =============================================================================
# Show help message
# =============================================================================
show_help() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Options:
    --dry-run           Run in dry-run mode (no actual actions)
    --debug             Enable debug output
    --threshold VALUE   Set disk threshold percentage (1-100)
    --config FILE       Use specified config file
    --help, -h          Show this help message

Examples:
    $(basename "$0") --dry-run
    $(basename "$0") --threshold 90 --debug
    $(basename "$0") --config /path/to/config.conf
EOF
}

# =============================================================================
# Ensure directory exists
# =============================================================================
ensure_dir() {
    local dir="$1"
    if [[ ! -d "$dir" ]]; then
        if mkdir -p "$dir" 2>/dev/null; then
            debug_msg "Created directory: $dir"
            return 0
        else
            echo "ERROR: Cannot create directory: $dir" >&2
            return 1
        fi
    fi
    return 0
}

# =============================================================================
# Check disk space
# =============================================================================
get_disk_usage() {
    local mount_point="${1:-/}"
    df -h "$mount_point" 2>/dev/null | awk 'NR==2 {print $5}' | sed 's/%//'
}

# =============================================================================
# Get memory usage percentage
# =============================================================================
get_memory_usage() {
    free | awk 'NR==2 {printf "%.0f", $3/$2 * 100}'
}

# =============================================================================
# Get CPU usage
# =============================================================================
get_cpu_usage() {
    top -bn1 | grep "Cpu(s)" | sed "s/.*, *\([0-9.]*\)%* id.*/\1/" | awk '{print 100 - $1}'
}

# =============================================================================
# Export utility functions
# =============================================================================
export -f load_config
export -f check_dependencies
export -f is_root
export -f get_run_mode
export -f dry_run
export -f debug_msg
export -f send_webhook
export -f send_slack_alert
export -f format_bytes
export -f get_timestamp
export -f acquire_lock
export -f release_lock
export -f cleanup
export -f validate_threshold
export -f parse_args
export -f show_help
export -f ensure_dir
export -f get_disk_usage
export -f get_memory_usage
export -f get_cpu_usage