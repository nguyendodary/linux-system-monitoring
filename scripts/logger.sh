#!/bin/bash
# =============================================================================
# Logging System for Linux System Monitoring
# =============================================================================
# Provides structured logging with timestamps, log levels, and colored output
# =============================================================================

# Color codes for terminal output
readonly COLOR_RESET='\033[0m'
readonly COLOR_RED='\033[0;31m'
readonly COLOR_YELLOW='\033[0;33m'
readonly COLOR_GREEN='\033[0;32m'
readonly COLOR_BLUE='\033[0;34m'
readonly COLOR_MAGENTA='\033[0;35m'
readonly COLOR_CYAN='\033[0;36m'
readonly COLOR_GRAY='\033[0;90m'

# Log level definitions
readonly LOG_LEVEL_DEBUG=0
readonly LOG_LEVEL_INFO=1
readonly LOG_LEVEL_WARNING=2
readonly LOG_LEVEL_ERROR=3

# Global variables
_LOG_FILE=""
_LOG_LEVEL="INFO"
_ENABLE_COLORS=true
_INITIALIZED=false

# =============================================================================
# Initialize logging system
# =============================================================================
init_logger() {
    local log_dir="$1"
    local log_level="${2:-INFO}"
    local enable_colors="${3:-true}"

    _LOG_LEVEL="$log_level"
    _ENABLE_COLORS="$enable_colors"

    if [[ -n "$log_dir" ]]; then
        if [[ ! -d "$log_dir" ]]; then
            if ! mkdir -p "$log_dir" 2>/dev/null; then
                echo "ERROR: Cannot create log directory: $log_dir" >&2
                return 1
            fi
        fi
        _LOG_FILE="${log_dir}/monitoring_$(date +%Y%m%d).log"
    fi

    _INITIALIZED=true
    return 0
}

# =============================================================================
# Get numeric log level from string
# =============================================================================
get_log_level_num() {
    local level="$1"
    case "${level^^}" in
        DEBUG) echo $LOG_LEVEL_DEBUG ;;
        INFO)  echo $LOG_LEVEL_INFO ;;
        WARNING|WARN) echo $LOG_LEVEL_WARNING ;;
        ERROR) echo $LOG_LEVEL_ERROR ;;
        *)     echo $LOG_LEVEL_INFO ;;
    esac
}

# =============================================================================
# Check if message should be logged based on current log level
# =============================================================================
should_log() {
    local msg_level="$1"
    local current_level_num=$(get_log_level_num "$_LOG_LEVEL")
    local msg_level_num=$(get_log_level_num "$msg_level")

    [[ $msg_level_num -ge $current_level_num ]]
}

# =============================================================================
# Get color for log level
# =============================================================================
get_color() {
    local level="$1"
    if [[ "$_ENABLE_COLORS" != "true" ]]; then
        echo ""
        return
    fi

    case "${level^^}" in
        DEBUG)   echo "$COLOR_GRAY" ;;
        INFO)    echo "$COLOR_GREEN" ;;
        WARNING) echo "$COLOR_YELLOW" ;;
        ERROR)   echo "$COLOR_RED" ;;
        *)       echo "$COLOR_RESET" ;;
    esac
}

# =============================================================================
# Format log message with timestamp
# =============================================================================
format_log_message() {
    local level="$1"
    local message="$2"
    local timestamp
    timestamp=$(date '+%Y-%m-%d %H:%M:%S')

    if [[ "$_ENABLE_COLORS" == "true" ]]; then
        local color=$(get_color "$level")
        echo -e "${color}[${timestamp}] [${level^^}] ${message}${COLOR_RESET}"
    else
        echo "[${timestamp}] [${level^^}] ${message}"
    fi
}

# =============================================================================
# Log debug message
# =============================================================================
log_debug() {
    local message="$1"
    if should_log "DEBUG"; then
        local formatted=$(format_log_message "DEBUG" "$message")
        echo -e "$formatted"
        [[ -n "$_LOG_FILE" ]] && echo -e "$formatted" >> "$_LOG_FILE"
    fi
}

# =============================================================================
# Log info message
# =============================================================================
log_info() {
    local message="$1"
    if should_log "INFO"; then
        local formatted=$(format_log_message "INFO" "$message")
        echo -e "$formatted"
        [[ -n "$_LOG_FILE" ]] && echo -e "$formatted" >> "$_LOG_FILE"
    fi
}

# =============================================================================
# Log warning message
# =============================================================================
log_warning() {
    local message="$1"
    if should_log "WARNING"; then
        local formatted=$(format_log_message "WARNING" "$message")
        echo -e "$formatted" >&2
        [[ -n "$_LOG_FILE" ]] && echo -e "$formatted" >> "$_LOG_FILE"
    fi
}

# =============================================================================
# Log error message
# =============================================================================
log_error() {
    local message="$1"
    if should_log "ERROR"; then
        local formatted=$(format_log_message "ERROR" "$message")
        echo -e "$formatted" >&2
        [[ -n "$_LOG_FILE" ]] && echo -e "$formatted" >> "$_LOG_FILE"
    fi
}

# =============================================================================
# Log message with custom level
# =============================================================================
log() {
    local level="$1"
    local message="$2"

    case "${level^^}" in
        DEBUG)   log_debug "$message" ;;
        INFO)    log_info "$message" ;;
        WARNING) log_warning "$message" ;;
        ERROR)   log_error "$message" ;;
        *)       log_info "$message" ;;
    esac
}

# =============================================================================
# Write directly to log file (raw)
# =============================================================================
log_raw() {
    local message="$1"
    if [[ -n "$_LOG_FILE" ]]; then
        echo "$message" >> "$_LOG_FILE"
    fi
}

# =============================================================================
# Get current log file path
# =============================================================================
get_log_file() {
    echo "$_LOG_FILE"
}

# =============================================================================
# Rotate log files
# =============================================================================
rotate_logs() {
    local max_count="${1:-5}"

    if [[ -z "$_LOG_FILE" ]] || [[ ! -f "$_LOG_FILE" ]]; then
        return 0
    fi

    local log_dir
    log_dir=$(dirname "$_LOG_FILE")
    local log_name
    log_name=$(basename "$_LOG_FILE" .log)

    local rotated_file="${log_dir}/${log_name}_$(date +%Y%m%d_%H%M%S).log"

    if [[ -f "$_LOG_FILE" ]]; then
        cp "$_LOG_FILE" "$rotated_file"
        : > "$_LOG_FILE"
    fi

    find "$log_dir" -name "${log_name}_*.log" -type f -mtime +7 -delete 2>/dev/null
    find "$log_dir" -name "${log_name}_*.log" -type f | tail -n +$((max_count + 1)) | xargs -r rm -f 2>/dev/null

    return 0
}

# =============================================================================
# Export logger functions for use in other scripts
# =============================================================================
export -f init_logger
export -f log_debug
export -f log_info
export -f log_warning
export -f log_error
export -f log
export -f log_raw
export -f get_log_file
export -f rotate_logs
export -f get_log_level_num
export -f should_log
export -f get_color
export -f format_log_message