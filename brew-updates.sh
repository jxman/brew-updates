#!/bin/bash

# Brew Updates: keeps Homebrew updated, backed up and scanned (the engine behind the Brew Updates app)
# Author: John Xanthopoulos
#
# NOTE: Must stay compatible with macOS /bin/bash 3.2 (the LaunchAgent runs it):
# no associative arrays, no mapfile, and guard empty array expansions under set -u.

# Enable strict error handling
set -e
set -u
set -o pipefail

###################
# Configuration
###################
readonly SCRIPT_VERSION="2.10.0"
# Version of the <run>.summary.json format consumed by the UI (see docs/run-summary-schema.md)
readonly SUMMARY_SCHEMA_VERSION=1

readonly BACKUP_DIR="${HOME}/.brew_backups"
readonly LOG_DIR="${HOME}/.brew_logs"
readonly LOCK_DIR="${LOG_DIR}/.brew-updates.lock"
# Written by the Brew Updates app with its location; when present, the app shows the notifications
readonly APP_MARKER="${LOG_DIR}/.brew-updates-app"
readonly LAUNCHAGENT_LABEL="com.jxman.brew-updates"
# The Homebrew cask of the Brew Updates app. The app updates itself (Sparkle), and replacing
# a running app's bundle from a script it started leaves the open window on old code, so a
# run leaves this cask alone unless it is asked for by name (--packages brew-updates)
readonly SELF_CASK="brew-updates"
# Label used before 2.7.0; the app and setup.sh move such a LaunchAgent to LAUNCHAGENT_LABEL
readonly LEGACY_LAUNCHAGENT_LABEL="com.user.brew-update"

# One timestamp per run so every file it produces shares the same run ID
# Declare and assign separately to avoid masking return values (SC2155)
RUN_ID="$(date +%Y%m%d_%H%M%S)"
readonly RUN_ID
RUN_START_EPOCH="$(date +%s)"
readonly RUN_START_EPOCH

readonly BACKUP_FILE="${BACKUP_DIR}/brew_backup_${RUN_ID}"
readonly LOG_FILE="${LOG_DIR}/brew_update_${RUN_ID}.log"
readonly SUMMARY_FILE="${LOG_DIR}/brew_update_${RUN_ID}.summary.json"
# Overridable via BREW_UPDATE_MAX_RETRIES / BREW_UPDATE_TIMEOUT (made readonly after parsing)
MAX_RETRIES=3
TIMEOUT=300
readonly MIN_DISK_SPACE_GB=1
readonly CONFIG_FILE="${HOME}/.brew_update_config"
# One line: the day (YYYYMMDD, in the schedule's time zone) a scheduled run last started
readonly SCHEDULE_MARKER="${LOG_DIR}/.last-scheduled-run"
# "YYYYMMDD N": scheduled runs of that day that started and then lost the network
readonly SCHEDULE_ATTEMPTS="${LOG_DIR}/.schedule-attempts"
readonly MAX_SCHEDULE_ATTEMPTS=3
# Why a due scheduled run was put off, one line per half-hourly start (newest 200 kept)
readonly SCHEDULE_WAIT_LOG="${LOG_DIR}/schedule-wait.log"
# "EPOCH reason DAY" while a due scheduled run is waiting (reason: network or background-wake):
# when the wait began, why, and which day's run it is. Removed when a scheduled run ends without needing a retry.
# The app shows it
readonly SCHEDULE_WAITING="${LOG_DIR}/.schedule-waiting"

# Exit codes
readonly EXIT_SUCCESS=0
readonly EXIT_GENERAL_ERROR=1
readonly EXIT_NETWORK_ERROR=2
readonly EXIT_DISK_SPACE_ERROR=3
readonly EXIT_HOMEBREW_ERROR=4
readonly EXIT_ALREADY_RUNNING=5

# Color codes for better output (cleared by --no-color or the NO_COLOR env var)
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Script options (can be set via command line)
DRY_RUN=false
# --check: a dry run that refreshes the package index (brew update) first
CHECK_MODE=false
VERBOSE=false
AUTO_YES=false
SKIP_CASKS=false
SKIP_CLEANUP=false
SKIP_SECURITY_SCAN=false
# Space-separated package names from --packages (empty = all outdated packages)
REQUESTED_PACKAGES=""
# From --scheduled-gate (see scheduled_gate_open); empty = run immediately, as for manual runs
SCHEDULE_GATE=""
# The day (YYYYMMDD in the schedule's time zone) the gate let this run through
SCHEDULE_GATE_DAY=""

# Configuration variables (can be set via config file)
MAX_BACKUP_COUNT=5
LOG_RETENTION_DAYS=30
SKIP_CASKS_BY_DEFAULT=false
CLEANUP_BY_DEFAULT=true
EXCLUDED_FORMULAE=""
EXCLUDED_CASKS=""
# Check environment variable first, then default to false
ENABLE_NOTIFICATIONS="${ENABLE_NOTIFICATIONS:-false}"
SECURITY_SCAN_ENABLED=true
SECURITY_SCAN_SEVERITY="HIGH,CRITICAL"
# brew vulns (OSV.dev lookup by formula source); needs no extra tools, so on by default
VULNS_SCAN_ENABLED=true

# Run state recorded in the summary file. Package lists are space-separated names;
# *_DETAILS are newline-separated "name|installed|available" records.
LOCK_HELD=false
RUN_COMPLETED=false
# Set when a scheduled run lost the network and will be started again, so it isn't announced as a failure
WILL_RETRY=false
RUN_TRIGGER=""
HOMEBREW_VERSION=""
OUTDATED_FORMULAE=""
OUTDATED_CASKS=""
OUTDATED_DETAILS=""
UPGRADED_FORMULAE=""
UPGRADED_CASKS=""
FAILED_FORMULAE=""
FAILED_CASKS=""
SKIPPED_EXCLUDED=""
SKIPPED_SELF_UPDATE=""
SKIPPED_PINNED=""
SKIPPED_NOT_OUTDATED=""
BACKUP_CREATED=false
DOCTOR_STATUS="not_run"
SECURITY_STATUS="not_run"
SECURITY_VULN_COUNT=0
VULNS_STATUS="not_run"
# Compact JSON fragments for the summary, filled in by jq when the steps run
VULNS_COUNTS_JSON=""
VULNS_BEFORE_UPGRADE_JSON="[]"
DEPRECATIONS_STATUS="not_run"
DEPRECATIONS_JSON='{"formulae":[],"casks":[]}'
CLEANUP_STATUS="not_run"

if [[ -n "${NO_COLOR:-}" ]]; then
    RED='' GREEN='' YELLOW='' BLUE='' NC=''
fi

###################
# Error Handling
###################
cleanup_on_exit() {
    local exit_code=$?

    if [[ "$LOCK_HELD" == true ]]; then
        # A scheduled run that is done waiting (unless it gave its day back to try again)
        if [[ -n "$SCHEDULE_GATE_DAY" && "$WILL_RETRY" != true ]]; then
            rm -f "$SCHEDULE_WAITING"
        fi
        write_run_summary "$exit_code" || true
        rm -rf "$LOCK_DIR" 2>/dev/null || true
        # After the summary, because the app builds its notification from it
        notify_run_finished "$exit_code" || true
    fi

    if [[ $exit_code -ne 0 && $exit_code -ne $EXIT_ALREADY_RUNNING ]]; then
        echo -e "\n${RED}❌ Script failed with exit code: ${exit_code}${NC}" >&2
        echo -e "${YELLOW}💡 Check the log file: ${LOG_FILE}${NC}" >&2
    fi
    exit $exit_code
}

handle_error() {
    local line_number=$1
    local error_code=$2
    echo -e "\n${RED}❌ Error at line ${line_number}, code: ${error_code}${NC}" >&2
    echo -e "${BLUE}📝 Log: ${LOG_FILE}${NC}" >&2
    exit "${error_code:-$EXIT_GENERAL_ERROR}"
}

trap 'cleanup_on_exit' EXIT
trap 'handle_error ${LINENO} $?' ERR
# Convert signals into normal exits so the EXIT trap writes the summary and releases the lock
trap 'exit 130' INT
trap 'exit 143' TERM

###################
# Utility Functions
###################
print_header() {
    echo -e "\n${BLUE}🍺 Brew Updates v${SCRIPT_VERSION}${NC}"
    echo -e "${BLUE}===========================================${NC}\n"
}

print_separator() {
    echo -e "\n${BLUE}----------------------------------------${NC}"
}

log_message() {
    local level=${2:-INFO}
    # Declare and assign separately to avoid masking return values (SC2155)
    local message
    message="[$(date '+%Y-%m-%d %H:%M:%S')] [$level] $1"

    # Ensure log directory exists before writing
    if [[ -n "${LOG_FILE:-}" ]]; then
        mkdir -p "$(dirname "$LOG_FILE")" 2>/dev/null
        echo "$message" | tee -a "$LOG_FILE" 2>/dev/null || echo "$message"
    else
        echo "$message"
    fi
}

log_verbose() {
    if [ "$VERBOSE" = true ]; then
        log_message "$1" "VERBOSE"
    fi
}

log_error() {
    echo -e "${RED}$1${NC}" >&2
    log_message "$1" "ERROR"
}

log_warning() {
    echo -e "${YELLOW}$1${NC}"
    log_message "$1" "WARNING"
}

log_success() {
    echo -e "${GREEN}$1${NC}"
    log_message "$1" "SUCCESS"
}

# Path of the Brew Updates app, when the app has recorded one that still exists
installed_app_path() {
    local app_path=""
    if [[ -f "$APP_MARKER" ]]; then
        IFS= read -r app_path < "$APP_MARKER" || true
    fi
    [[ -n "$app_path" && -d "$app_path" ]] || return 1
    echo "$app_path"
}

# One notification at the end of each run, from the EXIT trap once the summary is written.
# With the app installed, the app shows it (with its own icon, and clicking opens the run);
# otherwise osascript shows a plain one.
notify_run_finished() {
    local exit_code="$1"

    # A run that will be started again once the network is back isn't worth announcing
    if [[ "$WILL_RETRY" == true ]]; then
        log_verbose "Not notifying: the scheduled run will be retried"
        return 0
    fi

    if [[ "${ENABLE_NOTIFICATIONS:-false}" != "true" ]]; then
        log_verbose "Notifications disabled (ENABLE_NOTIFICATIONS=${ENABLE_NOTIFICATIONS:-false})"
        return 0
    fi

    local app_path
    if app_path="$(installed_app_path)"; then
        # A running app sees the new summary file by itself. Otherwise start it in the
        # background; the variable tells it not to open its window.
        if pgrep -x "Brew Updates" >/dev/null 2>&1; then
            log_verbose "Brew Updates app is running; it will show the notification"
            return 0
        fi
        if open -g --env BREW_UPDATES_BACKGROUND_LAUNCH=1 -a "$app_path" 2>/dev/null; then
            log_verbose "Started the Brew Updates app in the background to show the notification"
            return 0
        fi
        log_verbose "Couldn't start the Brew Updates app; using osascript"
    fi

    local upgraded_count outdated_count message sound="Glass"
    upgraded_count=$(count_words "$UPGRADED_FORMULAE $UPGRADED_CASKS")
    outdated_count=$(count_words "$OUTDATED_FORMULAE $OUTDATED_CASKS")
    case "$exit_code" in
        0)
            if [[ "$CHECK_MODE" == true && $outdated_count -gt 0 ]]; then
                message="🔍 Check: $outdated_count package(s) can be upgraded"
            elif [[ "$DRY_RUN" == true && $outdated_count -gt 0 ]]; then
                message="🔍 Dry run: $outdated_count package(s) can be upgraded"
            elif [[ $upgraded_count -gt 0 ]]; then
                message="✅ Upgraded $upgraded_count package(s)"
            else
                message="✨ All packages are up to date"
            fi
            ;;
        130|143)
            message="⏹️ Update cancelled"
            sound="Basso"
            ;;
        *)
            message="⚠️ Update finished with problems (exit code: $exit_code)"
            sound="Basso"
            ;;
    esac
    send_notification "Homebrew Update" "$message" "$sound"
}

# Plain notification via osascript (not clickable). The text is passed as arguments, not
# pasted into the AppleScript, so quotes in it can't break the script.
send_notification() {
    local title="$1"
    local message="$2"
    local sound="${3:-default}"

    if ! command -v osascript &> /dev/null; then
        log_verbose "osascript not available; no notification"
        return 0
    fi

    log_verbose "Sending notification: $title - $message"
    if osascript -e 'on run argv' \
        -e 'display notification (item 2 of argv) with title (item 1 of argv) sound name (item 3 of argv)' \
        -e 'end run' "$title" "$message" "$sound" 2>/dev/null; then
        log_verbose "Notification sent via osascript"
    else
        log_verbose "Notification via osascript failed"
    fi
}

validate_input() {
    local input="$1"
    local pattern="$2"
    local description="$3"

    if [[ ! "$input" =~ $pattern ]]; then
        log_error "❌ Invalid $description: $input"
        return 1
    fi
    return 0
}

trim_whitespace() {
    local s="$1"
    s="${s#"${s%%[![:space:]]*}"}"
    s="${s%"${s##*[![:space:]]}"}"
    printf '%s' "$s"
}

# Normalize a raw config value: drop an inline " # comment", trim, and strip matching quotes
normalize_config_value() {
    local value="$1"
    local comment_pattern='^(.*[^[:space:]])?[[:space:]]+#'
    if [[ "$value" =~ $comment_pattern ]]; then
        value="${BASH_REMATCH[1]:-}"
    fi
    value="$(trim_whitespace "$value")"
    if [[ ${#value} -ge 2 ]]; then
        local first="${value:0:1}" last="${value: -1}"
        if [[ ( "$first" == '"' && "$last" == '"' ) || ( "$first" == "'" && "$last" == "'" ) ]]; then
            value="${value:1:${#value}-2}"
        fi
    fi
    printf '%s' "$value"
}

load_config() {
    if [[ -f "$CONFIG_FILE" ]]; then
        log_verbose "Loading configuration from $CONFIG_FILE"
        # Safely parse config file with validation (never sourced)
        while IFS='=' read -r key value || [[ -n "$key" ]]; do
            # Skip comments and empty lines
            [[ "$key" =~ ^[[:space:]]*# ]] && continue
            key="$(trim_whitespace "$key")"
            [[ -z "$key" ]] && continue
            value="$(normalize_config_value "${value:-}")"

            # Validate and set configuration variables
            case "$key" in
                MAX_BACKUP_COUNT)
                    validate_input "$value" '^[0-9]+$' "max backup count" && MAX_BACKUP_COUNT="$value"
                    ;;
                LOG_RETENTION_DAYS)
                    validate_input "$value" '^[0-9]+$' "log retention days" && LOG_RETENTION_DAYS="$value"
                    ;;
                SKIP_CASKS_BY_DEFAULT)
                    validate_input "$value" '^(true|false)$' "boolean value" && SKIP_CASKS_BY_DEFAULT="$value"
                    ;;
                CLEANUP_BY_DEFAULT)
                    validate_input "$value" '^(true|false)$' "boolean value" && CLEANUP_BY_DEFAULT="$value"
                    ;;
                ENABLE_NOTIFICATIONS)
                    validate_input "$value" '^(true|false)$' "boolean value" && ENABLE_NOTIFICATIONS="$value"
                    ;;
                SECURITY_SCAN_ENABLED)
                    validate_input "$value" '^(true|false)$' "boolean value" && SECURITY_SCAN_ENABLED="$value"
                    ;;
                VULNS_SCAN_ENABLED)
                    validate_input "$value" '^(true|false)$' "boolean value" && VULNS_SCAN_ENABLED="$value"
                    ;;
                SECURITY_SCAN_SEVERITY)
                    # Allow comma-separated severity levels
                    validate_input "$value" '^(LOW|MEDIUM|HIGH|CRITICAL)(,(LOW|MEDIUM|HIGH|CRITICAL))*$' "security scan severity" && SECURITY_SCAN_SEVERITY="$value"
                    ;;
                EXCLUDED_FORMULAE)
                    # Allow space-separated package names with hyphens, slashes, and other common characters
                    # Empty string is also valid
                    if [[ -z "$value" ]] || validate_input "$value" '^[a-zA-Z0-9@._/-]+( [a-zA-Z0-9@._/-]+)*$' "package list"; then
                        EXCLUDED_FORMULAE="$value"
                    fi
                    ;;
                EXCLUDED_CASKS)
                    if [[ -z "$value" ]] || validate_input "$value" '^[a-zA-Z0-9@._/-]+( [a-zA-Z0-9@._/-]+)*$' "package list"; then
                        EXCLUDED_CASKS="$value"
                    fi
                    ;;
                AUTO_UPGRADE|LOG_LEVEL|BACKUP_RETENTION_DAYS)
                    log_verbose "Ignoring retired config key: $key"
                    ;;
            esac
        done < "$CONFIG_FILE"
    fi

    # Config defaults can only add skips; CLI flags still win when they skip
    [[ "$SKIP_CASKS_BY_DEFAULT" == true ]] && SKIP_CASKS=true
    [[ "$CLEANUP_BY_DEFAULT" == false ]] && SKIP_CLEANUP=true
    return 0
}

show_usage() {
    cat << EOF
Usage: $(basename "$0") [OPTIONS]

OPTIONS:
    -d, --dry-run           Show what would be updated without making changes
                            (uses the package index from the last brew update;
                            takes no backup)
        --check             Like --dry-run, but runs brew update first so the
                            list of pending upgrades is current, and skips the
                            cleanup preview. Only Homebrew and its package index
                            change, no installed packages
    -v, --verbose           Enable verbose logging
    -y, --yes               Automatically answer yes to prompts
    -s, --skip-casks        Skip cask updates
    -c, --skip-cleanup      Skip cleanup operations
        --skip-security-scan Skip vulnerability scanning (grype and brew vulns)
    -p, --packages LIST     Only upgrade these packages (space- or comma-separated)
        --scheduled-gate SPEC
                            Used by the LaunchAgent, which starts the script every half
                            hour: run only when SPEC (daily@HH:MM, weekly@HH:MM@0,3 or
                            monthly@HH:MM@15) has come due in the time zone of
                            SCHEDULE_TIMEZONE, once per day. Otherwise exit quietly.
                            Waits for the network and, on battery, a full wake
        --no-color          Disable colored output (also honors NO_COLOR)
        --version           Show version and exit
    -h, --help              Show this help message

EXAMPLES:
    $(basename "$0")                    # Interactive update
    $(basename "$0") --dry-run          # Preview updates only
    $(basename "$0") --check            # Refresh the index, then preview updates
    $(basename "$0") --yes --verbose    # Automated update with verbose output
    $(basename "$0") --skip-casks       # Update formulae only
    $(basename "$0") --packages "node git" --yes   # Upgrade selected packages

EXIT CODES:
    0 success, 1 general error, 2 network, 3 disk space, 4 Homebrew,
    5 another run is already in progress

CONFIGURATION:
    Create ~/.brew_update_config to customize behavior
    See README.md for configuration options
EOF
}

disable_colors() {
    RED='' GREEN='' YELLOW='' BLUE='' NC=''
}

parse_arguments() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            -d|--dry-run)
                DRY_RUN=true
                shift
                ;;
            --check)
                DRY_RUN=true
                CHECK_MODE=true
                shift
                ;;
            -v|--verbose)
                VERBOSE=true
                shift
                ;;
            -y|--yes)
                AUTO_YES=true
                shift
                ;;
            -s|--skip-casks)
                SKIP_CASKS=true
                shift
                ;;
            -c|--skip-cleanup)
                SKIP_CLEANUP=true
                shift
                ;;
            --skip-security-scan)
                SKIP_SECURITY_SCAN=true
                shift
                ;;
            -p|--packages)
                if [[ $# -lt 2 || -z "$2" ]]; then
                    log_error "--packages requires a package list"
                    exit $EXIT_GENERAL_ERROR
                fi
                local package_list
                package_list="$(trim_whitespace "${2//,/ }")"
                validate_input "$package_list" '^[a-zA-Z0-9@._+/-]+([[:space:]]+[a-zA-Z0-9@._+/-]+)*$' "package list" || exit $EXIT_GENERAL_ERROR
                # Collapse runs of whitespace to single spaces
                local -a package_names=()
                read -ra package_names <<< "$package_list"
                REQUESTED_PACKAGES="${package_names[*]}"
                shift 2
                ;;
            --scheduled-gate)
                if [[ $# -lt 2 ]]; then
                    log_error "--scheduled-gate requires a schedule"
                    exit $EXIT_GENERAL_ERROR
                fi
                validate_input "$2" '^(daily@[0-9]{2}:[0-9]{2}|weekly@[0-9]{2}:[0-9]{2}@[0-6](,[0-6])*|monthly@[0-9]{2}:[0-9]{2}@[0-9]{1,2})$' "schedule" || exit $EXIT_GENERAL_ERROR
                SCHEDULE_GATE="$2"
                shift 2
                ;;
            --no-color)
                disable_colors
                shift
                ;;
            --version)
                echo "brew-updates.sh ${SCRIPT_VERSION}"
                exit $EXIT_SUCCESS
                ;;
            -h|--help)
                show_usage
                exit $EXIT_SUCCESS
                ;;
            --)
                shift
                break
                ;;
            -*)
                log_error "Unknown option: $1"
                show_usage >&2
                exit $EXIT_GENERAL_ERROR
                ;;
            *)
                log_error "Unexpected argument: $1"
                show_usage >&2
                exit $EXIT_GENERAL_ERROR
                ;;
        esac
    done

    # Validate environment variables
    if [[ -n "${BREW_UPDATE_TIMEOUT:-}" ]]; then
        validate_input "$BREW_UPDATE_TIMEOUT" '^[0-9]+$' "timeout value" || exit $EXIT_GENERAL_ERROR
        TIMEOUT="$BREW_UPDATE_TIMEOUT"
    fi

    if [[ -n "${BREW_UPDATE_MAX_RETRIES:-}" ]]; then
        validate_input "$BREW_UPDATE_MAX_RETRIES" '^[0-9]+$' "max retries" || exit $EXIT_GENERAL_ERROR
        MAX_RETRIES="$BREW_UPDATE_MAX_RETRIES"
    fi
    readonly TIMEOUT MAX_RETRIES
}

###################
# Setup Functions
###################
setup_directories() {
    mkdir -p "$BACKUP_DIR" "$LOG_DIR"
    log_verbose "Created directories: $BACKUP_DIR, $LOG_DIR"
}

# Prevent overlapping runs (e.g. a manual run from the UI during the scheduled run).
# mkdir is atomic, so only one process can create the lock directory.
acquire_lock() {
    mkdir -p "$LOG_DIR"

    if ! mkdir "$LOCK_DIR" 2>/dev/null; then
        local holder_pid
        holder_pid="$(cat "$LOCK_DIR/pid" 2>/dev/null || true)"

        if [[ -n "$holder_pid" ]] && kill -0 "$holder_pid" 2>/dev/null; then
            echo "Another Homebrew update is already running (PID $holder_pid)" >&2
            return $EXIT_ALREADY_RUNNING
        fi

        # No PID yet may mean another run is between mkdir and writing its PID; only
        # treat a PID-less lock as stale once it is a few minutes old
        if [[ -z "$holder_pid" ]] && [[ -z "$(find "$LOCK_DIR" -maxdepth 0 -mmin +5 2>/dev/null)" ]]; then
            echo "Another Homebrew update is starting up" >&2
            return $EXIT_ALREADY_RUNNING
        fi

        echo "Removing stale lock from a previous run (PID ${holder_pid:-unknown})" >&2
        rm -rf "$LOCK_DIR"
        if ! mkdir "$LOCK_DIR" 2>/dev/null; then
            echo "Another Homebrew update is already running" >&2
            return $EXIT_ALREADY_RUNNING
        fi
    fi

    echo "$$" > "$LOCK_DIR/pid"
    LOCK_HELD=true
}

# SCHEDULE_TIMEZONE from the config file without logging or creating anything: the gate runs
# before the script has touched a single file. Prints an IANA name (e.g. America/New_York),
# or nothing for "follow this Mac" (unset, "local", or a name that isn't a time zone here).
read_schedule_timezone() {
    local zone="" key value
    if [[ -f "$CONFIG_FILE" ]]; then
        while IFS='=' read -r key value || [[ -n "$key" ]]; do
            [[ "$key" =~ ^[[:space:]]*# ]] && continue
            [[ "$(trim_whitespace "$key")" == "SCHEDULE_TIMEZONE" ]] && zone="$(normalize_config_value "${value:-}")"
        done < "$CONFIG_FILE"
    fi
    if [[ "$zone" =~ ^[A-Za-z0-9_+/-]+$ && -f "/var/db/timezone/zoneinfo/$zone" ]]; then
        printf '%s' "$zone"
    fi
}

# The LaunchAgent starts the script every half hour with --scheduled-gate, because launchd
# can only fire at times in the Mac's *current* time zone (and keeps the zone it saw at login).
# The schedule's own time zone is applied here instead: run when the scheduled time has come
# in that zone and no scheduled run has started there today, so a Mac that was asleep at 8 AM
# catches up when it wakes. Returns 1 (skip) otherwise. Does no logging and writes nothing.
#
# BREW_UPDATE_GATE_NOW ("YYYYMMDD HHMM W DD", W = weekday 0-6) replaces the clock for tests.
scheduled_gate_open() {
    [[ -z "$SCHEDULE_GATE" ]] && return 0

    local kind="${SCHEDULE_GATE%%@*}" rest="${SCHEDULE_GATE#*@}"
    local at="${rest%%@*}" extra=""
    [[ "$rest" == *@* ]] && extra="${rest#*@}"
    local due_hm="${at/:/}"

    local zone now
    zone="$(read_schedule_timezone)"
    if [[ -n "${BREW_UPDATE_GATE_NOW:-}" ]]; then
        now="$BREW_UPDATE_GATE_NOW"
    elif [[ -n "$zone" ]]; then
        now="$(TZ="$zone" date '+%Y%m%d %H%M %w %d')"
    else
        now="$(date '+%Y%m%d %H%M %w %d')"
    fi
    local today now_hm weekday day
    read -r today now_hm weekday day <<< "$now"

    # 10# stops 0800 being read as octal
    (( 10#$now_hm >= 10#$due_hm )) || return 1
    case "$kind" in
        weekly) [[ ",$extra," == *",$weekday,"* ]] || return 1 ;;
        monthly) (( 10#$day == 10#$extra )) || return 1 ;;
    esac

    local last=""
    [[ -f "$SCHEDULE_MARKER" ]] && IFS= read -r last < "$SCHEDULE_MARKER" || true
    [[ "$last" == "$today" ]] && return 1

    SCHEDULE_GATE_DAY="$today"
    return 0
}

# Power source and system capabilities as pmset words them; empty without pmset (Linux)
read_power_state() {
    POWER_SOURCE="$(pmset -g batt 2>/dev/null | awk -F"'" 'NR == 1 { print $2 }' || true)"
    POWER_CAPABILITIES="$(pmset -g systemstate 2>/dev/null \
        | awk -F'are: *' '/Current System Capabilities/ { sub(/ +$/, "", $2); print $2 }' || true)"
}

describe_power_state() {
    echo "power: ${POWER_SOURCE:-unknown}; capabilities: ${POWER_CAPABILITIES:-unknown}"
}

# A background ("dark") wake lasts seconds, so a run started in one stalls halfway. It shows
# as capabilities without Graphics. Only matters on battery: a plugged-in Mac may run
# overnight. If pmset says nothing, assume the Mac is awake.
in_background_wake_on_battery() {
    [[ "$POWER_SOURCE" == "Battery Power" && -n "$POWER_CAPABILITIES" ]] || return 1
    [[ " $POWER_CAPABILITIES " != *" Graphics "* ]]
}

# Records that a due scheduled run is waiting. The time is kept from the first start that
# waited, so the app can say how long.
mark_schedule_waiting() {
    local reason="$1" since="" day=""
    mkdir -p "$LOG_DIR"
    if [[ -f "$SCHEDULE_WAITING" ]]; then
        read -r since _ day < "$SCHEDULE_WAITING" || true
    fi
    # A wait left over from an earlier day (the Mac slept through it) isn't this one
    if [[ ! "$since" =~ ^[0-9]+$ || "$day" != "$SCHEDULE_GATE_DAY" ]]; then
        since="$(date +%s)"
    fi
    echo "$since $reason $SCHEDULE_GATE_DAY" > "$SCHEDULE_WAITING"
}

note_schedule_wait() {
    mkdir -p "$LOG_DIR"
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] Waiting: $1 ($(describe_power_state))" >> "$SCHEDULE_WAIT_LOG"
    local recent
    recent="$(tail -n 200 "$SCHEDULE_WAIT_LOG")"
    echo "$recent" > "$SCHEDULE_WAIT_LOG"
}

# Whether a due scheduled run can usefully start now. If not, it leaves the day unmarked, so
# the next half-hourly start tries again: no run, no backup and no failure notification.
scheduled_run_ready() {
    read_power_state
    if in_background_wake_on_battery; then
        note_schedule_wait "background wake on battery"
        mark_schedule_waiting "background-wake"
        return 1
    fi
    if ! network_reachable; then
        note_schedule_wait "no network"
        mark_schedule_waiting "network"
        return 1
    fi
    return 0
}

# A scheduled run that lost the network before upgrading anything gives its day back, so a
# later start retries it, up to MAX_SCHEDULE_ATTEMPTS times a day
release_scheduled_day() {
    [[ -n "$SCHEDULE_GATE_DAY" ]] || return 0
    local day="" count=0
    if [[ -f "$SCHEDULE_ATTEMPTS" ]]; then
        read -r day count < "$SCHEDULE_ATTEMPTS" || true
    fi
    [[ "$day" == "$SCHEDULE_GATE_DAY" && "$count" =~ ^[0-9]+$ ]] || count=0
    count=$((count + 1))
    echo "$SCHEDULE_GATE_DAY $count" > "$SCHEDULE_ATTEMPTS"
    if [[ $count -lt $MAX_SCHEDULE_ATTEMPTS ]]; then
        rm -f "$SCHEDULE_MARKER"
        WILL_RETRY=true
        mark_schedule_waiting "network"
        log_message "🔁 The scheduled run will be retried once the network is back (attempt $count of $MAX_SCHEDULE_ATTEMPTS)"
    else
        log_warning "Giving up on today's scheduled run after $count attempts"
    fi
}

# scheduled = launched by our LaunchAgent; BREW_UPDATE_TRIGGER lets callers (e.g. the UI) label runs
detect_trigger() {
    if [[ -n "${BREW_UPDATE_TRIGGER:-}" ]]; then
        if validate_input "$BREW_UPDATE_TRIGGER" '^[a-z_]{1,32}$' "trigger name"; then
            RUN_TRIGGER="$BREW_UPDATE_TRIGGER"
            return 0
        fi
    fi

    if [[ "${XPC_SERVICE_NAME:-}" == "$LAUNCHAGENT_LABEL" || "${XPC_SERVICE_NAME:-}" == "$LEGACY_LAUNCHAGENT_LABEL" ]]; then
        RUN_TRIGGER="scheduled"
    else
        RUN_TRIGGER="manual"
    fi
}

check_homebrew() {
    if ! command -v brew >/dev/null 2>&1; then
        log_error "❌ Homebrew not found. Please install Homebrew first."
        echo "Visit: https://brew.sh" >&2
        exit $EXIT_HOMEBREW_ERROR
    fi
    log_verbose "✓ Homebrew found: $(command -v brew)"
}

check_prerequisites() {
    local missing_tools=()

    # Check for GNU coreutils (optional but recommended)
    if ! command -v gtimeout >/dev/null 2>&1; then
        log_warning "💡 Consider installing GNU coreutils for enhanced functionality:"
        echo "   brew install coreutils"
    fi

    # Check for other useful tools
    command -v git >/dev/null 2>&1 || missing_tools+=("git")

    if [ ${#missing_tools[@]} -gt 0 ]; then
        log_warning "⚠️  Missing recommended tools: ${missing_tools[*]}"
    fi
}

###################
# System Checks
###################
# True if both places `brew update` downloads from answer over HTTPS. A ping isn't enough:
# a Wi-Fi sign-in page lets it through while HTTPS gets the wrong certificate. Any HTTP
# status counts; only DNS, connection and certificate failures don't.
network_reachable() {
    command -v curl >/dev/null 2>&1 || return 0
    local url
    for url in "https://github.com" "${HOMEBREW_API_DOMAIN:-https://formulae.brew.sh}"; do
        curl --silent --head --output /dev/null --connect-timeout 5 --max-time 15 "$url" \
            >/dev/null 2>&1 || return 1
    done
    return 0
}

check_network() {
    log_verbose "Checking network connectivity..."
    if ! network_reachable; then
        log_warning "⚠️  Network connectivity issues detected"
        return $EXIT_NETWORK_ERROR
    fi
    log_verbose "✓ Network connectivity OK"
    return $EXIT_SUCCESS
}

get_disk_space() {
    local path="$1"
    local available_gb

    if command -v gdf >/dev/null 2>&1; then
        available_gb=$(gdf -BG "$path" 2>/dev/null | awk 'NR==2 {gsub("G",""); print $4}' || echo "unknown")
    else
        available_gb=$(df -g "$path" 2>/dev/null | awk 'NR==2 {print $4}' || echo "unknown")
    fi

    echo "$available_gb"
}

check_disk_space() {
    local brew_prefix
    brew_prefix=$(brew --prefix 2>/dev/null) || {
        log_error "Failed to get Homebrew prefix"
        return $EXIT_HOMEBREW_ERROR
    }

    local available_gb
    available_gb=$(get_disk_space "$brew_prefix")

    if [[ "$available_gb" == "unknown" ]]; then
        log_warning "⚠️  Could not determine available disk space"
        return $EXIT_SUCCESS
    fi

    log_verbose "Available disk space: ${available_gb}GB"

    if [[ "$available_gb" -lt "$MIN_DISK_SPACE_GB" ]]; then
        log_warning "⚠️  Low disk space: ${available_gb}GB (minimum: ${MIN_DISK_SPACE_GB}GB)"
        return $EXIT_DISK_SPACE_ERROR
    fi

    log_verbose "✓ Sufficient disk space available"
    return $EXIT_SUCCESS
}

###################
# Backup Functions
###################
create_backup() {
    # A dry run (and --check) installs and removes nothing, so there is nothing to protect,
    # and its backup would rotate out the ones taken around real upgrades
    if [[ "$DRY_RUN" == true ]]; then
        log_message "⏭️  Skipping backup (no packages will be changed)"
        return $EXIT_SUCCESS
    fi

    log_message "📑 Creating Homebrew backup..."

    if brew bundle dump --file="$BACKUP_FILE" 2>/dev/null; then
        BACKUP_CREATED=true
        log_success "✓ Backup created: $BACKUP_FILE"
    else
        log_warning "⚠️  Failed to create backup, continuing anyway..."
    fi

    # Keep only last 5 backups
    cleanup_old_backups
}

cleanup_old_backups() {
    local backup_count
    backup_count=$(find "$BACKUP_DIR" -name "brew_backup_*" -type f 2>/dev/null | wc -l | tr -d ' ')

    if [[ "$backup_count" -gt "$MAX_BACKUP_COUNT" ]]; then
        log_verbose "Cleaning up old backups (keeping last $MAX_BACKUP_COUNT)..."
        # Safer approach: get files, sort by modification time, remove oldest
        find "$BACKUP_DIR" -name "brew_backup_*" -type f -print0 2>/dev/null | \
            xargs -0 ls -t 2>/dev/null | \
            tail -n +$((MAX_BACKUP_COUNT + 1)) | \
            xargs rm -f 2>/dev/null || log_warning "Failed to clean some old backups"
    fi
}

cleanup_old_logs() {
    log_verbose "Cleaning up logs older than $LOG_RETENTION_DAYS days..."

    # Find and remove log files older than LOG_RETENTION_DAYS
    local deleted_count=0

    # Find log files older than retention period
    while IFS= read -r -d '' logfile; do
        if rm -f "$logfile" 2>/dev/null; then
            deleted_count=$((deleted_count + 1))
            log_verbose "Deleted old log: $(basename "$logfile")"
        fi
    # Matches every per-run file (.log, .security.json, .summary.json, ...)
    done < <(find "$LOG_DIR" -maxdepth 1 -name "brew_update_*" -type f -mtime +"$LOG_RETENTION_DAYS" -print0 2>/dev/null)

    if [[ $deleted_count -gt 0 ]]; then
        log_verbose "Cleaned up $deleted_count old log file(s)"
    else
        log_verbose "No old logs to clean up"
    fi
}

###################
# Core Functions
###################
run_with_timeout() {
    local -a cmd_array
    local description=${2:-"command"}

    # Parse command into array to avoid eval security issues
    read -ra cmd_array <<< "$1"

    log_verbose "Running: ${cmd_array[*]}"

    if command -v gtimeout >/dev/null 2>&1; then
        if ! gtimeout "$TIMEOUT" "${cmd_array[@]}"; then
            log_error "❌ Failed or timed out: $description"
            return $EXIT_GENERAL_ERROR
        fi
    elif command -v timeout >/dev/null 2>&1; then
        if ! timeout "$TIMEOUT" "${cmd_array[@]}"; then
            log_error "❌ Failed or timed out: $description"
            return $EXIT_GENERAL_ERROR
        fi
    else
        # Fallback without timeout - log warning
        log_warning "No timeout command available, running without timeout"
        if ! "${cmd_array[@]}"; then
            log_error "❌ Failed: $description"
            return $EXIT_GENERAL_ERROR
        fi
    fi

    return $EXIT_SUCCESS
}

run_with_retry() {
    local cmd="$1"
    local description="${2:-command}"
    local retry_count=0
    local exit_code=$EXIT_GENERAL_ERROR

    while [[ $retry_count -lt $MAX_RETRIES ]]; do
        # Capture the status with || - after `if cmd; then ... fi` $? is always 0
        exit_code=0
        run_with_timeout "$cmd" "$description" || exit_code=$?
        if [[ $exit_code -eq 0 ]]; then
            return $EXIT_SUCCESS
        fi

        retry_count=$((retry_count + 1))

        if [[ $retry_count -lt $MAX_RETRIES ]]; then
            local wait_time=$((retry_count * 2))
            log_warning "⚠️  Retry $retry_count/$MAX_RETRIES for: $description (waiting ${wait_time}s)"
            sleep "$wait_time"
        fi
    done

    log_error "❌ Failed after $MAX_RETRIES attempts: $description"
    return "$exit_code"
}

confirm_action() {
    local prompt="$1"
    local response

    if [[ "$AUTO_YES" == true ]]; then
        log_verbose "Auto-confirming: $prompt"
        return $EXIT_SUCCESS
    fi

    # Use read with prompt for better security
    read -r -p "$prompt (y/N): " response
    case "$response" in
        [Yy]|[Yy][Ee][Ss])
            return $EXIT_SUCCESS
            ;;
        *)
            return $EXIT_GENERAL_ERROR
            ;;
    esac
}

###################
# Update Functions
###################
update_homebrew() {
    log_message "1️⃣  Updating Homebrew..."

    # --check refreshes the index so the outdated list is current; a plain dry run doesn't
    if [[ "$DRY_RUN" == true && "$CHECK_MODE" != true ]]; then
        log_message "🔍 DRY RUN: Would update Homebrew"
        return $EXIT_SUCCESS
    fi

    if run_with_retry "brew update" "Homebrew update"; then
        log_success "✓ Homebrew updated successfully"
        return $EXIT_SUCCESS
    else
        log_error "❌ Failed to update Homebrew"
        return $EXIT_HOMEBREW_ERROR
    fi
}

# True if a package name is in a space-separated list. Compares the short name so
# "hashicorp/tap/terraform" and "terraform" match each other.
package_in_list() {
    local name="${1##*/}"
    local entry
    for entry in $2; do
        [[ "${entry##*/}" == "$name" ]] && return 0
    done
    return 1
}

append_word() {
    if [[ -z "$1" ]]; then
        printf '%s' "$2"
    else
        printf '%s %s' "$1" "$2"
    fi
}

count_words() {
    local -a words=()
    read -ra words <<< "$1"
    echo "${#words[@]}"
}

# Print "name|installed|available|pinned" for each package in `brew outdated --verbose`
# output, ignoring any other lines (e.g. auto-update notices).
#   formula: "z3 (5.3.1) < 5.3.2"   pinned: "foo (1.0) < 1.2 [pinned at 1.0]"
#   cask:    "firefox (130.0) != 131.0"
parse_outdated_output() {
    local line pinned
    local pattern='^([^[:space:]]+) \(([^)]*)\) (<|!=) ([^[:space:]]+)'
    while IFS= read -r line; do
        if [[ "$line" =~ $pattern ]]; then
            pinned=false
            [[ "$line" == *"[pinned at"* ]] && pinned=true
            echo "${BASH_REMATCH[1]}|${BASH_REMATCH[2]}|${BASH_REMATCH[4]}|${pinned}"
        fi
    done <<< "$1"
}

# List outdated packages of a kind (formula|cask) as parsed records; fails if brew fails
list_outdated() {
    local kind="$1"
    local output
    output=$(brew outdated "--${kind}" --verbose 2>/dev/null) || return 1
    parse_outdated_output "$output"
}

# Apply exclusions, pins and --packages to one kind and record what will be upgraded
select_outdated() {
    local kind="$1" records="$2" excluded="$3"
    local selected="" name installed available pinned

    while IFS='|' read -r name installed available pinned; do
        [[ -z "$name" ]] && continue
        if [[ -n "$REQUESTED_PACKAGES" ]] && ! package_in_list "$name" "$REQUESTED_PACKAGES"; then
            continue
        fi
        if package_in_list "$name" "$excluded"; then
            SKIPPED_EXCLUDED="$(append_word "$SKIPPED_EXCLUDED" "$name")"
            continue
        fi
        if [[ "$kind" == cask && "$name" == "$SELF_CASK" ]] && ! package_in_list "$name" "$REQUESTED_PACKAGES"; then
            SKIPPED_SELF_UPDATE="$(append_word "$SKIPPED_SELF_UPDATE" "$name")"
            continue
        fi
        if [[ "$pinned" == true ]]; then
            SKIPPED_PINNED="$(append_word "$SKIPPED_PINNED" "$name")"
            continue
        fi
        selected="$(append_word "$selected" "$name")"
        OUTDATED_DETAILS+="${name}|${installed}|${available}"$'\n'
    done <<< "$records"

    if [[ "$kind" == formula ]]; then
        OUTDATED_FORMULAE="$selected"
    else
        OUTDATED_CASKS="$selected"
    fi
}

# Log the selected packages of one kind with their versions
log_outdated_list() {
    local heading="$1" names="$2"
    local name record installed available

    log_message "$heading"
    for name in $names; do
        record="$(awk -F'|' -v n="$name" '$1 == n { print; exit }' <<< "$OUTDATED_DETAILS")"
        IFS='|' read -r _ installed available <<< "$record"
        log_message "  - ${name} (${installed}) → ${available}"
    done
}

check_outdated_packages() {
    log_message "2️⃣  Checking for outdated packages..."

    local formula_records="" cask_records=""

    if ! formula_records=$(list_outdated formula); then
        log_warning "Failed to check outdated formulae"
        formula_records=""
    fi

    if [[ "$SKIP_CASKS" == false ]]; then
        if ! cask_records=$(list_outdated cask); then
            log_warning "Failed to check outdated casks"
            cask_records=""
        fi
    fi

    select_outdated formula "$formula_records" "$EXCLUDED_FORMULAE"
    select_outdated cask "$cask_records" "$EXCLUDED_CASKS"

    # Report requested packages that have nothing to upgrade
    local requested
    for requested in $REQUESTED_PACKAGES; do
        if ! package_in_list "$requested" "$OUTDATED_FORMULAE $OUTDATED_CASKS $SKIPPED_EXCLUDED $SKIPPED_SELF_UPDATE $SKIPPED_PINNED"; then
            SKIPPED_NOT_OUTDATED="$(append_word "$SKIPPED_NOT_OUTDATED" "$requested")"
        fi
    done

    [[ -n "$OUTDATED_FORMULAE" ]] && log_outdated_list "📦 Outdated formulae:" "$OUTDATED_FORMULAE"
    [[ -n "$OUTDATED_CASKS" ]] && log_outdated_list "🎲 Outdated casks:" "$OUTDATED_CASKS"
    [[ -n "$SKIPPED_EXCLUDED" ]] && log_message "⏭️  Excluded by config: $SKIPPED_EXCLUDED"
    [[ -n "$SKIPPED_SELF_UPDATE" ]] && log_message "⏭️  Updates itself (use the app's Check for App Updates): $SKIPPED_SELF_UPDATE"
    [[ -n "$SKIPPED_PINNED" ]] && log_message "📌 Pinned (not upgraded): $SKIPPED_PINNED"
    [[ -n "$SKIPPED_NOT_OUTDATED" ]] && log_message "ℹ️  Requested but not outdated or not installed: $SKIPPED_NOT_OUTDATED"

    if [[ -z "$OUTDATED_FORMULAE" && -z "$OUTDATED_CASKS" ]]; then
        log_success "✨ All packages are up to date!"
        return 1  # Nothing to update (non-error condition)
    fi

    local formula_count cask_count
    formula_count=$(count_words "$OUTDATED_FORMULAE")
    cask_count=$(count_words "$OUTDATED_CASKS")
    local total_updates=$((formula_count + cask_count))

    log_message "📊 Total packages to update: $total_updates (formulae: $formula_count, casks: $cask_count)"

    return $EXIT_SUCCESS  # Has updates
}

show_upgrade_preview() {
    if [[ "$DRY_RUN" == true ]] || confirm_action "🔍 Show upgrade preview?"; then
        echo -e "\n🔍 Upgrade preview:"
        local -a names=()

        if [[ -n "$OUTDATED_FORMULAE" ]]; then
            read -ra names <<< "$OUTDATED_FORMULAE"
            if ! brew upgrade --formula --dry-run "${names[@]}" 2>/dev/null; then
                log_warning "Could not generate formulae upgrade preview"
            fi
        fi

        if [[ -n "$OUTDATED_CASKS" ]]; then
            read -ra names <<< "$OUTDATED_CASKS"
            if ! brew upgrade --cask --dry-run "${names[@]}" 2>/dev/null; then
                log_warning "Could not generate cask upgrade preview"
            fi
        fi

        print_separator
    fi
}

# After upgrading, anything still outdated failed. Sets UPGRADED_<KIND> and FAILED_<KIND>.
verify_upgrades() {
    local kind="$1" attempted="$2"
    local still_outdated="" records upgraded="" failed="" name

    if records=$(list_outdated "$kind"); then
        still_outdated="$(cut -d'|' -f1 <<< "$records" | tr '\n' ' ')"
    else
        log_warning "Could not re-check outdated ${kind}s; upgrade results may be incomplete"
    fi

    for name in $attempted; do
        if package_in_list "$name" "$still_outdated"; then
            failed="$(append_word "$failed" "$name")"
        else
            upgraded="$(append_word "$upgraded" "$name")"
        fi
    done

    if [[ "$kind" == formula ]]; then
        UPGRADED_FORMULAE="$upgraded"
        FAILED_FORMULAE="$failed"
    else
        UPGRADED_CASKS="$upgraded"
        FAILED_CASKS="$failed"
    fi
}

upgrade_packages() {
    if [[ "$DRY_RUN" == true ]]; then
        log_message "🔍 DRY RUN: Would upgrade packages"
        return $EXIT_SUCCESS
    fi

    if ! confirm_action "🚀 Proceed with upgrade?"; then
        log_message "⏭️  Skipping package upgrade"
        return $EXIT_SUCCESS
    fi

    log_message "3️⃣  Upgrading packages..."

    local formulae_result=0
    local cask_result=0
    local upgrade_log_file="${LOG_FILE%.log}.upgrades.log"
    local -a names=()

    # Upgrade only the selected formulae (explicit names so exclusions are honored) -
    # capture output to both display and log file
    if [[ -n "$OUTDATED_FORMULAE" ]]; then
        log_message "Starting formulae upgrade..."
        read -ra names <<< "$OUTDATED_FORMULAE"
        if brew upgrade --formula "${names[@]}" 2>&1 | tee -a "$upgrade_log_file"; then
            log_success "✓ Formulae upgraded successfully"
        else
            formulae_result=$?
            log_warning "⚠️  Some formulae upgrades failed"
        fi

        verify_upgrades formula "$OUTDATED_FORMULAE"
        [[ -n "$UPGRADED_FORMULAE" ]] && log_outdated_list "📦 Upgraded formulae:" "$UPGRADED_FORMULAE"
        [[ -n "$FAILED_FORMULAE" ]] && log_warning "⚠️  Formulae still outdated: $FAILED_FORMULAE"
    fi

    # Upgrade casks
    if [[ -n "$OUTDATED_CASKS" ]]; then
        log_message "Starting casks upgrade..."
        read -ra names <<< "$OUTDATED_CASKS"
        if brew upgrade --cask "${names[@]}" 2>&1 | tee -a "$upgrade_log_file"; then
            log_success "✓ Casks upgraded successfully"
        else
            cask_result=$?
            log_warning "⚠️  Some cask upgrades failed"
        fi

        verify_upgrades cask "$OUTDATED_CASKS"
        [[ -n "$UPGRADED_CASKS" ]] && log_outdated_list "🎲 Upgraded casks:" "$UPGRADED_CASKS"
        [[ -n "$FAILED_CASKS" ]] && log_warning "⚠️  Casks still outdated: $FAILED_CASKS"
    fi

    # Log the full upgrade details file location
    if [[ -f "$upgrade_log_file" ]]; then
        log_message "📋 Full upgrade details: $upgrade_log_file"
    fi

    # Return worst exit code
    if [[ $formulae_result -ne 0 ]]; then
        return $formulae_result
    elif [[ $cask_result -ne 0 ]]; then
        return $cask_result
    fi

    return $EXIT_SUCCESS
}

###################
# Maintenance Functions
###################
parse_doctor_output() {
    local doctor_file="$1"
    local has_warnings=false
    local has_errors=false

    if [[ ! -f "$doctor_file" ]]; then
        return 0
    fi

    # Check for common warning patterns
    if grep -q "Warning:" "$doctor_file" 2>/dev/null; then
        has_warnings=true
        echo -e "\n${YELLOW}📋 Homebrew Doctor Warnings:${NC}"

        # Extract and summarize key warnings with helpful context
        if grep -q "formulae have the same name as core formulae" "$doctor_file" 2>/dev/null; then
            echo "  • Formula naming conflicts detected"
            echo "    ${BLUE}ℹ️  Use full tap names (e.g., 'hashicorp/tap/terraform' instead of 'terraform')${NC}"
        fi

        if grep -q "outdated" "$doctor_file" 2>/dev/null; then
            echo "  • Some packages may be outdated"
            echo "    ${BLUE}ℹ️  This script should have updated them automatically${NC}"
        fi

        if grep -q "cask" "$doctor_file" 2>/dev/null; then
            echo "  • Cask-related warnings found"
            echo "    ${BLUE}ℹ️  Usually safe to ignore unless specific casks aren't working${NC}"
        fi

        if grep -q "link" "$doctor_file" 2>/dev/null; then
            echo "  • Linking issues detected"
            echo "    ${BLUE}ℹ️  Run 'brew link --overwrite <formula>' to fix if needed${NC}"
        fi

        if grep -q "just used to help.*maintainers" "$doctor_file" 2>/dev/null; then
            echo "  • ${GREEN}Note: Homebrew says these warnings are informational only${NC}"
            echo "    ${BLUE}ℹ️  Safe to ignore if everything works fine${NC}"
        fi
    fi

    # Check for actual errors (not just warnings)
    if grep -qE "(Error:|error:|failed)" "$doctor_file" 2>/dev/null; then
        if ! grep -q "just used to help" "$doctor_file" 2>/dev/null; then
            has_errors=true
            echo -e "\n${RED}❌ Homebrew Doctor Errors:${NC}"
            grep -E "(Error:|error:|failed)" "$doctor_file" 2>/dev/null | head -3 | sed 's/^/  • /' || true
        fi
    fi

    # Show summary
    if [[ "$has_errors" == true ]]; then
        return 1
    elif [[ "$has_warnings" == true ]]; then
        return 2
    else
        return 0
    fi
}

run_doctor() {
    log_message "🏥 Running Homebrew doctor..."

    # Use .doctor.log extension so it opens in console viewer
    local doctor_file="${LOG_FILE%.log}.doctor.log"
    # Run brew doctor (exit code intentionally ignored - warnings are informational)
    # shellcheck disable=SC2015  # Using short-circuit OR for intentional non-critical behavior
    brew doctor --verbose > "$doctor_file" 2>&1 && true || true

    # Parse the output for meaningful information
    local parse_result
    parse_doctor_output "$doctor_file" || parse_result=$?
    parse_result=${parse_result:-0}

    case $parse_result in
        0)
            DOCTOR_STATUS="ok"
            log_success "✓ Homebrew doctor: No issues found"
            ;;
        1)
            DOCTOR_STATUS="errors"
            log_warning "⚠️  Homebrew doctor found errors that need attention"
            echo -e "  ${BLUE}Full report: ${doctor_file}${NC}"
            ;;
        2)
            DOCTOR_STATUS="warnings"
            log_message "ℹ️  Homebrew doctor found warnings (mostly informational)"
            echo -e "  ${BLUE}Note: These are typically safe to ignore unless you're experiencing issues${NC}"
            if [[ "$VERBOSE" == true ]]; then
                echo -e "  ${BLUE}Full report: ${doctor_file}${NC}"
            fi
            ;;
    esac

    # Always return success - doctor warnings/errors are informational only
    # The script should continue even if doctor finds issues
    return $EXIT_SUCCESS
}

run_security_scan() {
    if [[ "$SKIP_SECURITY_SCAN" == true ]]; then
        SECURITY_STATUS="skipped"
        log_message "⏭️  Skipping security scan (--skip-security-scan)"
        return $EXIT_SUCCESS
    fi

    if [[ "$SECURITY_SCAN_ENABLED" != true ]]; then
        SECURITY_STATUS="disabled"
        log_verbose "Security scanning disabled in configuration"
        return $EXIT_SUCCESS
    fi

    # Check if grype is installed
    if ! command -v grype &> /dev/null; then
        SECURITY_STATUS="unavailable"
        log_warning "⚠️  Grype not found. Install with: brew install grype"
        log_message "   Skipping security vulnerability scan"
        return $EXIT_SUCCESS
    fi

    log_message "🔒 Running security vulnerability scan..."

    local security_file="${LOG_FILE%.log}.security.log"
    local security_json="${LOG_FILE%.log}.security.json"
    local security_detailed="${LOG_FILE%.log}.security.detailed.log"
    local vuln_count=0

    # Dry runs scan too: grype only reads the Cellar, and every run then has both scanners' reports
    # One scan writes both reports: the table for a quick view and JSON for the detailed one
    log_verbose "Scanning $(brew --prefix)/Cellar for vulnerabilities..."
    local grype_json_tmp="${security_json}.tmp"
    local grype_errors="${security_file}.err"
    # Exit code intentionally ignored - the reports show whether the scan worked
    # shellcheck disable=SC2015  # Using short-circuit OR for intentional non-critical behavior
    grype dir:"$(brew --prefix)/Cellar" --only-fixed -q \
        -o table="$security_file" -o json="$grype_json_tmp" > /dev/null 2> "$grype_errors" && true || true
    if [[ ! -s "$security_file" ]]; then
        log_verbose "grype failed: $(awk 'NR <= 3' "$grype_errors" 2>/dev/null || true)"
        rm -f "$security_file"
    fi
    rm -f "$grype_errors"

    if command -v jq &> /dev/null; then
        log_verbose "Generating detailed vulnerability report with file paths..."
        if [[ -s "$grype_json_tmp" ]]; then
            # Parse JSON to create detailed report with file paths
            {
                echo "VULNERABILITY REPORT WITH FILE PATHS"
                echo "Generated: $(date '+%Y-%m-%d %H:%M:%S')"
                echo "=================================================="
                echo ""

                jq -r '.matches[] |
                    select(.vulnerability.severity == "Critical" or
                           .vulnerability.severity == "High" or
                           .vulnerability.severity == "Medium") |
                    "PACKAGE: \(.artifact.name)
VERSION: \(.artifact.version)
CVE: \(.vulnerability.id)
SEVERITY: \(.vulnerability.severity)
FIXED IN: \(.vulnerability.fix.versions // ["No fix available"] | join(", "))
FILE PATH: \(.artifact.locations[0].path // "N/A")
HOMEBREW PACKAGE: \(.artifact.locations[0].path // "" | split("/") | .[4] // "Unknown")
---"' "$grype_json_tmp" 2>/dev/null
            } > "$security_detailed"

            # Move clean JSON to final location
            mv "$grype_json_tmp" "$security_json"
        else
            log_verbose "JSON security scan did not complete successfully"
            rm -f "$grype_json_tmp"
        fi
    else
        log_verbose "jq not found - detailed vulnerability report not generated"
        [[ -s "$grype_json_tmp" ]] && mv "$grype_json_tmp" "$security_json"
    fi

    # Count vulnerabilities found
    if [[ -f "$security_file" ]]; then
        # Count lines that match severity levels (excluding header and errors)
        # awk (not grep | wc -l): grep exits 1 when a clean scan matches nothing, which pipefail
        # + set -e would turn into a failed run
        vuln_count=$(awk '/Critical|High|Medium/ && !/^NAME/ && !/^error purl/ { n++ } END { print n + 0 }' \
            "$security_file" 2>/dev/null || echo 0)
        SECURITY_STATUS="completed"
        SECURITY_VULN_COUNT="$vuln_count"

        if [[ $vuln_count -gt 0 ]]; then
            local threshold
            threshold="$(severity_threshold)"
            log_warning "⚠️  Found $vuln_count known vulnerabilities with fixes available (Critical/High/Medium)"
            echo -e "  ${BLUE}Summary report: $(create_clickable_link "$security_file")${NC}"

            if [[ -f "$security_detailed" ]] && [[ -s "$security_detailed" ]] && [[ $(wc -l < "$security_detailed") -gt 5 ]]; then
                echo -e "  ${BLUE}Detailed report with file paths: $(create_clickable_link "$security_detailed")${NC}"
            fi

            # Show and LOG top vulnerabilities at or above SECURITY_SCAN_SEVERITY (filter out grype errors).
            # awk reads all of its input: piping a large report into `head` makes the writer
            # die of SIGPIPE, which pipefail + set -e turned into a failed run (exit 141).
            local top_vulns
            top_vulns=$(awk -v pattern="$(grype_severity_pattern "$threshold")" \
                '$0 ~ pattern && !/^NAME/ && !/^error purl/ && shown < 10 { print; shown++ }' \
                "$security_file" 2>/dev/null || true)

            if [[ -n "$top_vulns" ]]; then
                log_message "🔒 Top security vulnerabilities (${threshold} and above):"
                echo "$top_vulns" | while IFS= read -r line; do
                    log_message "  $line"
                done

                # Always show top 10 in console (even without verbose)
                echo -e "\n  ${YELLOW}Top vulnerabilities (${threshold} and above):${NC}"
                echo "$top_vulns" | while IFS= read -r line; do
                    echo -e "  $line"
                done
            else
                log_message "   None at ${threshold} or above (SECURITY_SCAN_SEVERITY=${SECURITY_SCAN_SEVERITY})"
            fi

            # Parse detailed report for actionable info if available
            if [[ -f "$security_detailed" ]]; then
                local package_summary
                # `|| true`: grep finding nothing is not an error (same SIGPIPE reasoning as above for awk)
                package_summary=$(grep "^HOMEBREW PACKAGE:" "$security_detailed" 2>/dev/null | sort -u | awk 'NR <= 5' || true)
                if [[ -n "$package_summary" ]]; then
                    log_message "📦 Affected Homebrew packages:"
                    echo "$package_summary" | while IFS= read -r line; do
                        log_message "  $line"
                    done
                fi
            fi

            # Suggest running brew upgrade
            echo -e "\n  ${GREEN}💡 Tip: Run 'brew upgrade' to update vulnerable packages${NC}"
            log_message "💡 Tip: Run 'brew upgrade' to update vulnerable packages"
        else
            log_success "✓ No known vulnerabilities with fixes available (Critical/High/Medium)"
            log_verbose "Full scan report: $security_file"
        fi
    else
        SECURITY_STATUS="failed"
        log_warning "Could not generate security report"
    fi

    # Return success - vulnerabilities are informational
    return $EXIT_SUCCESS
}

# Lowest level listed in SECURITY_SCAN_SEVERITY (e.g. "HIGH,CRITICAL" -> HIGH): findings at
# or above it are shown in the console and log; reports and counts keep everything
severity_threshold() {
    local level
    for level in LOW MEDIUM HIGH CRITICAL; do
        if [[ ",${SECURITY_SCAN_SEVERITY}," == *",${level},"* ]]; then
            echo "$level"
            return 0
        fi
    done
    echo "LOW"
}

# awk pattern matching grype's table severities at or above a level: HIGH -> "Critical|High"
grype_severity_pattern() {
    case "$1" in
        CRITICAL) echo "Critical" ;;
        HIGH) echo "Critical|High" ;;
        MEDIUM) echo "Critical|High|Medium" ;;
        *) echo "Critical|High|Medium|Low" ;;
    esac
}

# Why brew vulns can't run (the summary status), or nothing when it can
vulns_unavailable_reason() {
    if [[ "$SKIP_SECURITY_SCAN" == true ]]; then
        echo "skipped"
    elif [[ "$VULNS_SCAN_ENABLED" != true ]]; then
        echo "disabled"
    elif ! command -v jq >/dev/null 2>&1 || ! brew vulns --help >/dev/null 2>&1; then
        echo "unavailable"
    fi
}

# Run `brew vulns --json [formula ...]` into a file. It exits 1 when it finds anything, so
# success is judged by the report, not the exit status. Read-only (OSV.dev lookups only).
run_brew_vulns() {
    local out_file="$1"
    shift
    local tmp_file="${out_file}.tmp"
    local -a cmd=(brew vulns --json)
    [[ $# -gt 0 ]] && cmd+=("$@")

    if command -v gtimeout >/dev/null 2>&1; then
        cmd=(gtimeout "$TIMEOUT" "${cmd[@]}")
    elif command -v timeout >/dev/null 2>&1; then
        cmd=(timeout "$TIMEOUT" "${cmd[@]}")
    fi

    log_verbose "Running: ${cmd[*]}"
    HOMEBREW_NO_AUTO_UPDATE=1 "${cmd[@]}" > "$tmp_file" 2> "${tmp_file}.err" || true

    if jq -e 'has("findings")' "$tmp_file" >/dev/null 2>&1; then
        mv "$tmp_file" "$out_file"
        rm -f "${tmp_file}.err"
        return 0
    fi

    log_verbose "brew vulns failed: $(awk 'NR <= 3' "${tmp_file}.err" 2>/dev/null || true)"
    rm -f "$tmp_file" "${tmp_file}.err"
    return 1
}

# Before upgrading, report which outdated formulae have known vulnerabilities in the
# installed version. Advisory only: a finding is a reason to upgrade, not to hold back,
# and brew vulns can't tell whether the new version is affected until it is installed.
check_outdated_vulns() {
    [[ -z "$OUTDATED_FORMULAE" || -n "$(vulns_unavailable_reason)" ]] && return 0

    local report="${LOG_FILE%.log}.vulns-before.tmp"
    local -a names=()
    read -ra names <<< "$OUTDATED_FORMULAE"

    if ! run_brew_vulns "$report" "${names[@]}"; then
        log_verbose "Could not check outdated formulae with brew vulns"
        return 0
    fi

    VULNS_BEFORE_UPGRADE_JSON="$(jq -c '[.findings[] | select((.vulnerabilities | length) > 0)
        | {name: .formula, vulnerability_count: (.vulnerabilities | length)}]' "$report" 2>/dev/null || echo '[]')"
    rm -f "$report"

    local count
    count="$(jq 'length' <<< "$VULNS_BEFORE_UPGRADE_JSON")"
    if [[ "$count" -gt 0 ]]; then
        log_message "🔒 $count outdated formula(e) have known vulnerabilities in the installed version:"
        jq -r '.[] | "  - \(.name): \(.vulnerability_count)"' <<< "$VULNS_BEFORE_UPGRADE_JSON" | while IFS= read -r line; do
            log_message "$line"
        done
        if [[ "$DRY_RUN" == true ]]; then
            log_message "   Nothing is upgraded in this run"
        else
            log_message "   The scan after the upgrade shows which ones remain"
        fi
    else
        log_verbose "No known vulnerabilities in the installed versions of outdated formulae"
    fi
}

# Check installed formulae against OSV.dev with Homebrew's own scanner. Complements grype:
# brew vulns maps findings to the formula's source and version (not the files it ships),
# so it doesn't see bundled dependencies, and it skips formulae without a supported source
# URL and all casks.
run_vulns_scan() {
    VULNS_STATUS="$(vulns_unavailable_reason)"
    case "$VULNS_STATUS" in
        skipped)
            log_verbose "Skipping brew vulns scan (--skip-security-scan)"
            return $EXIT_SUCCESS
            ;;
        disabled)
            log_verbose "brew vulns scan disabled in configuration"
            return $EXIT_SUCCESS
            ;;
        unavailable)
            if ! command -v jq >/dev/null 2>&1; then
                log_warning "⚠️  jq not found, skipping brew vulns scan. Install with: brew install jq"
            else
                log_warning "⚠️  This Homebrew has no 'brew vulns' command, skipping. Run: brew update"
            fi
            return $EXIT_SUCCESS
            ;;
    esac

    log_message "🔒 Checking formulae against OSV.dev (brew vulns)..."
    local report="${LOG_FILE%.log}.vulns.json"

    if ! run_brew_vulns "$report"; then
        VULNS_STATUS="failed"
        log_warning "⚠️  brew vulns did not produce a report"
        return $EXIT_SUCCESS
    fi
    VULNS_STATUS="completed"

    # Patched findings (fixed by a patch in the formula) are left out of the counts
    local counts
    counts="$(jq -c '{
        finding_count: ([.findings[].vulnerabilities[]] | length),
        formula_count: ([.findings[] | select((.vulnerabilities | length) > 0)] | length),
        by_severity: (reduce (.findings[].vulnerabilities[].severity // "UNKNOWN" | ascii_downcase) as $s
            ({critical: 0, high: 0, medium: 0, low: 0, unknown: 0};
             .[if has($s) then $s else "unknown" end] += 1)),
        checked: (.checked // 0),
        skipped: ((.skipped_formulae // []) | length),
        complete: (.complete // false)
    }' "$report")"
    # The summary embeds these fields in its vulns object, so drop the outer braces
    VULNS_COUNTS_JSON="${counts#\{}"
    VULNS_COUNTS_JSON="${VULNS_COUNTS_JSON%\}}"

    local finding_count formula_count checked skipped
    read -r finding_count formula_count checked skipped < <(
        jq -r '[.finding_count, .formula_count, .checked, .skipped] | @tsv' <<< "$counts")
    log_verbose "brew vulns checked $checked formulae, skipped $skipped (no supported source URL)"

    if [[ "$finding_count" -eq 0 ]]; then
        log_success "✓ brew vulns: no known vulnerabilities ($checked formulae checked)"
        return $EXIT_SUCCESS
    fi

    log_warning "⚠️  brew vulns: $finding_count known vulnerabilities in $formula_count formula(e)"
    local threshold top_findings
    threshold="$(severity_threshold)"
    # awk (not head) so jq never dies of SIGPIPE under pipefail
    top_findings="$(jq -r --arg min "$threshold" '
        def rank: {"CRITICAL": 4, "HIGH": 3, "MEDIUM": 2, "LOW": 1}[.] // 0;
        .findings[] as $f | $f.vulnerabilities[]
        | select((.severity // "" | rank) >= ($min | rank))
        | "\($f.formula) \($f.version): \(.id) \(.severity) \(.summary // "")"' "$report" \
        | awk 'NR <= 10' || true)"

    if [[ -n "$top_findings" ]]; then
        log_message "🔒 brew vulns findings (${threshold} and above):"
        echo "$top_findings" | while IFS= read -r line; do
            log_message "  $line"
        done
    else
        log_message "   None at ${threshold} or above. Full report: $(create_clickable_link "$report")"
    fi

    return $EXIT_SUCCESS
}

# List installed formulae and casks Homebrew has deprecated or disabled, from
# `brew info --json=v2 --installed` rather than by reading brew doctor's text
check_deprecated_packages() {
    if ! command -v jq >/dev/null 2>&1; then
        DEPRECATIONS_STATUS="unavailable"
        log_verbose "jq not found - skipping deprecation check"
        return $EXIT_SUCCESS
    fi

    local result
    if ! result="$(HOMEBREW_NO_AUTO_UPDATE=1 brew info --json=v2 --installed 2>/dev/null | jq -c '
        def entry(name): {
            name: name,
            disabled: (.disabled // false),
            date: (if .disabled then .disable_date else .deprecation_date end),
            reason: (if .disabled then .disable_reason else .deprecation_reason end),
            replacement: (if .disabled
                then (.disable_replacement_formula // .disable_replacement_cask)
                else (.deprecation_replacement_formula // .deprecation_replacement_cask) end)
        };
        {
            formulae: [.formulae[] | select(.deprecated or .disabled) | entry(.full_name)],
            casks: [.casks[] | select(.deprecated or .disabled) | entry(.full_token // .token)]
        }')"; then
        DEPRECATIONS_STATUS="failed"
        log_warning "Could not check for deprecated packages"
        return $EXIT_SUCCESS
    fi
    DEPRECATIONS_STATUS="completed"
    DEPRECATIONS_JSON="$result"

    local count
    count="$(jq '(.formulae | length) + (.casks | length)' <<< "$result")"
    if [[ "$count" -eq 0 ]]; then
        log_verbose "✓ No deprecated or disabled packages installed"
        return $EXIT_SUCCESS
    fi

    log_warning "⚠️  $count installed package(s) are deprecated or disabled by Homebrew:"
    jq -r '(.formulae[], .casks[])
        | "  - \(.name): \(if .disabled then "disabled" else "deprecated" end)"
          + (if .reason then " (\(.reason))" else "" end)
          + (if .replacement then ", replacement: \(.replacement)" else "" end)' <<< "$result" \
        | while IFS= read -r line; do
            log_message "$line"
        done
    return $EXIT_SUCCESS
}

cleanup_homebrew() {
    if [[ "$SKIP_CLEANUP" == true ]]; then
        CLEANUP_STATUS="skipped"
        log_message "⏭️  Skipping cleanup (--skip-cleanup)"
        return $EXIT_SUCCESS
    fi

    # A check only reports pending upgrades; --dry-run still previews the cleanup
    if [[ "$CHECK_MODE" == true ]]; then
        CLEANUP_STATUS="skipped"
        log_message "⏭️  Skipping cleanup (check only)"
        return $EXIT_SUCCESS
    fi

    log_message "4️⃣  Cleaning up Homebrew..."

    if [[ "$DRY_RUN" == true ]]; then
        CLEANUP_STATUS="dry_run"
        log_message "🔍 DRY RUN: Would run cleanup"
        if ! brew cleanup --dry-run 2>/dev/null; then
            log_warning "Could not generate cleanup preview"
        fi
        return $EXIT_SUCCESS
    fi

    # Main cleanup
    if run_with_retry "brew cleanup --prune=all" "cleanup"; then
        CLEANUP_STATUS="completed"
        log_success "✓ Cleanup completed"
    else
        CLEANUP_STATUS="issues"
        log_warning "⚠️  Cleanup encountered issues"
    fi

    # Check for unused dependencies only once
    local autoremove_preview
    if autoremove_preview=$(brew autoremove --dry-run 2>/dev/null) && \
       grep -q "Would remove" <<< "$autoremove_preview"; then
        if confirm_action "🗑️  Remove unused dependencies?"; then
            if ! brew autoremove 2>/dev/null; then
                log_warning "⚠️  Autoremove failed"
            else
                log_success "✓ Unused dependencies removed"
            fi
        fi
    else
        log_verbose "No unused dependencies to remove"
    fi
}

###################
# Summary Functions
###################
show_system_info() {
    HOMEBREW_VERSION="$(brew --version 2>/dev/null | head -1 || true)"
    log_message "📊 System Information:"
    log_message "  Homebrew: $HOMEBREW_VERSION"

    if command -v sw_vers >/dev/null 2>&1; then
        log_message "  macOS: $(sw_vers -productVersion)"
    elif command -v lsb_release >/dev/null 2>&1; then
        log_message "  Linux: $(lsb_release -d | cut -f2)"
    else
        log_message "  OS: $(uname -s) $(uname -r)"
    fi

    local disk_info
    disk_info=$(df -h "$(brew --prefix)" | awk 'NR==2 {print $4 " available"}')
    log_message "  Disk space: $disk_info"
}

create_clickable_link() {
    local file_path="$1"
    local display_name="${2:-$(basename "$file_path")}"
    local is_directory="${3:-false}"

    # Check if we're in a terminal that supports clickable actions
    if [[ -n "${TERM_PROGRAM:-}" ]] && [[ -t 1 ]]; then
        case "${TERM_PROGRAM}" in
            "iTerm.app")
                # iTerm2 supports custom URL schemes and command execution
                if [[ "$is_directory" == "true" ]]; then
                    # For directories, use the file:// scheme which works better in iTerm2
                    echo -e "\033]8;;file://${file_path}\033\\${display_name}\033]8;;\033\\"
                else
                    # For files, create a command URL that opens the file
                    local encoded_path
                    encoded_path=$(printf '%s' "$file_path" | sed 's/ /%20/g')
                    echo -e "\033]8;;x-iterm2://run?command=open%20%22${encoded_path}%22\033\\${display_name}\033]8;;\033\\"
                fi
                ;;
            "vscode")
                # VS Code terminal supports vscode:// URLs
                echo -e "\033]8;;vscode://file${file_path}\033\\${display_name}\033]8;;\033\\"
                ;;
            "Apple_Terminal")
                # Terminal.app has limited hyperlink support, show path with instruction
                echo "${display_name} (⌘+double-click path: ${file_path})"
                ;;
            *)
                # For other terminals, show the path
                echo "${display_name} (${file_path})"
                ;;
        esac
    else
        # Non-interactive or unsupported terminal
        echo "${display_name} (${file_path})"
    fi
}

show_file_links() {
    echo -e "\n${BLUE}📁 Quick Access Files:${NC}"

    # Main log file
    echo -n "  📝 Main Log: "
    create_clickable_link "$LOG_FILE"

    # Upgrade log if it exists
    local upgrade_file="${LOG_FILE%.log}.upgrades.log"
    if [[ -f "$upgrade_file" ]]; then
        echo -n "  📦 Upgrade Details: "
        create_clickable_link "$upgrade_file"
    fi

    # Security reports if they exist
    local security_file="${LOG_FILE%.log}.security.log"
    local security_detailed="${LOG_FILE%.log}.security.detailed.log"
    if [[ -f "$security_file" ]]; then
        echo -n "  🔒 Security Scan: "
        create_clickable_link "$security_file"
    fi
    if [[ -f "$security_detailed" ]]; then
        echo -n "  🔍 Security Details: "
        create_clickable_link "$security_detailed"
    fi
    local vulns_file="${LOG_FILE%.log}.vulns.json"
    if [[ -f "$vulns_file" ]]; then
        echo -n "  🛡️  brew vulns Report: "
        create_clickable_link "$vulns_file"
    fi

    # Doctor report if it exists
    local doctor_file="${LOG_FILE%.log}.doctor.log"
    if [[ -f "$doctor_file" ]]; then
        echo -n "  🏥 Doctor Report: "
        create_clickable_link "$doctor_file"
    fi

    # Backup file
    if [[ "$BACKUP_CREATED" == true ]]; then
        echo -n "  💾 Backup: "
        create_clickable_link "$BACKUP_FILE"
    fi

    # Log directory
    echo -n "  📂 All Logs: "
    create_clickable_link "$LOG_DIR" "Open Log Directory" "true"

    # Backup directory
    echo -n "  📦 All Backups: "
    create_clickable_link "$BACKUP_DIR" "Open Backup Directory" "true"

    # Add interactive commands for quick access
    echo -e "\n${YELLOW}💡 Quick Commands (copy & paste):${NC}"
    echo -e "  ${GREEN}open \"$LOG_FILE\"${NC}  # Open main log"
    if [[ -f "$upgrade_file" ]]; then
        echo -e "  ${GREEN}open \"$upgrade_file\"${NC}  # Open upgrade details"
    fi
    if [[ -f "$security_detailed" ]]; then
        echo -e "  ${GREEN}open \"$security_detailed\"${NC}  # Open security details"
    fi
    if [[ -f "${LOG_FILE%.log}.doctor.log" ]]; then
        echo -e "  ${GREEN}open \"${LOG_FILE%.log}.doctor.log\"${NC}  # Open doctor report"
    fi
    if [[ "$BACKUP_CREATED" == true ]]; then
        echo -e "  ${GREEN}open \"$BACKUP_FILE\"${NC}  # Open backup file"
    fi
    echo -e "  ${GREEN}open \"$LOG_DIR\"${NC}  # Open log directory"
    echo -e "  ${GREEN}open \"$BACKUP_DIR\"${NC}  # Open backup directory"

    # Add real-time log viewing
    echo -e "\n${YELLOW}📊 Monitor Logs:${NC}"
    echo -e "  ${GREEN}tail -f \"$LOG_FILE\"${NC}  # Follow log in real-time"
    echo -e "  ${GREEN}less \"$LOG_FILE\"${NC}  # Browse log with search"
}

show_final_summary() {
    local end_time
    end_time=$(date '+%Y-%m-%d %H:%M:%S')

    # Only clear screen if in interactive mode and not redirected
    if [[ "$AUTO_YES" == false && -t 1 ]]; then
        clear
    fi

    print_header
    echo -e "${GREEN}📋 Update Summary${NC} ($end_time)"
    print_separator

    echo "  ✓ System checks completed"
    [[ "$BACKUP_CREATED" == true ]] && echo "  ✓ Backup created: $(basename "$BACKUP_FILE")"
    echo "  ✓ Homebrew updated"
    echo "  ✓ Package updates processed"
    echo "  ✓ Health checks completed"
    [[ "$SKIP_CLEANUP" == false && "$DRY_RUN" != true ]] && echo "  ✓ Cleanup performed"

    # Show clickable file links
    show_file_links

    print_separator
    echo -e "\n${GREEN}🎉 Brew Updates completed successfully!${NC}"
    echo -e "${BLUE}✨ Your system is now up to date and optimized.${NC}"

    # Only prompt if interactive and output is to terminal
    if [[ "$AUTO_YES" == false && -t 0 && -t 1 ]]; then
        echo -e "\n${YELLOW}📱 Press any key to close this window...${NC}"
        read -n 1 -s -r
        echo -e "\n${GREEN}Thank you for using Brew Updates! 🍺${NC}"
        sleep 1
    fi
}

###################
# Run Summary (machine-readable output for the UI)
###################
json_escape() {
    local s="$1"
    s=${s//\\/\\\\}
    s=${s//\"/\\\"}
    s=${s//$'\t'/\\t}
    s=${s//$'\r'/\\r}
    s=${s//$'\n'/\\n}
    printf '%s' "$s"
}

json_string() {
    printf '"%s"' "$(json_escape "$1")"
}

# JSON string or null for an optional file path
json_file() {
    if [[ -f "$1" ]]; then
        json_string "$1"
    else
        printf 'null'
    fi
}

# JSON array of strings from a space-separated list
json_names() {
    local out="" name
    for name in $1; do
        out+="${out:+,}$(json_string "$name")"
    done
    printf '[%s]' "$out"
}

# JSON array of {name, from, to} objects for the given names, using OUTDATED_DETAILS versions
json_packages() {
    local out="" name record installed available
    for name in $1; do
        record="$(awk -F'|' -v n="$name" '$1 == n { print; exit }' <<< "$OUTDATED_DETAILS")"
        IFS='|' read -r _ installed available <<< "$record"
        out+="${out:+,}{\"name\":$(json_string "$name"),\"from\":$(json_string "${installed:-}"),\"to\":$(json_string "${available:-}")}"
    done
    printf '[%s]' "$out"
}

# Epoch seconds -> ISO 8601 UTC (BSD date uses -r, GNU date uses -d @epoch)
iso_utc() {
    date -u -r "$1" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ
}

# Written from the EXIT trap so every run that held the lock leaves a summary, even on failure.
# Format documented in docs/run-summary-schema.md - bump SUMMARY_SCHEMA_VERSION on breaking changes.
write_run_summary() {
    local exit_code="$1"
    local end_epoch status
    end_epoch="$(date +%s)"

    if [[ $exit_code -eq 130 || $exit_code -eq 143 ]]; then
        status="cancelled"
    elif [[ "$RUN_COMPLETED" != true ]]; then
        status="failed"
    elif [[ $exit_code -ne 0 || -n "${FAILED_FORMULAE}${FAILED_CASKS}" ]]; then
        status="partial"
    else
        status="success"
    fi

    local base="${LOG_FILE%.log}"
    local tmp_file="${SUMMARY_FILE}.tmp"
    # Not a ${VAR:-default}: the default's braces would end the expansion early
    local vulns_counts="$VULNS_COUNTS_JSON"
    if [[ -z "$vulns_counts" ]]; then
        vulns_counts='"finding_count":0,"formula_count":0,"by_severity":{"critical":0,"high":0,"medium":0,"low":0,"unknown":0},"checked":0,"skipped":0,"complete":false'
    fi
    # The env var isn't validated like the config key, so map it to a JSON boolean here
    local notifications_enabled=false
    [[ "${ENABLE_NOTIFICATIONS:-false}" == "true" ]] && notifications_enabled=true

    cat > "$tmp_file" << EOF
{
  "schema_version": ${SUMMARY_SCHEMA_VERSION},
  "script_version": $(json_string "$SCRIPT_VERSION"),
  "run_id": $(json_string "$RUN_ID"),
  "trigger": $(json_string "${RUN_TRIGGER:-manual}"),
  "started_at": $(json_string "$(iso_utc "$RUN_START_EPOCH")"),
  "finished_at": $(json_string "$(iso_utc "$end_epoch")"),
  "duration_seconds": $((end_epoch - RUN_START_EPOCH)),
  "status": $(json_string "$status"),
  "exit_code": ${exit_code},
  "dry_run": ${DRY_RUN},
  "notifications_enabled": ${notifications_enabled},
  "will_retry": ${WILL_RETRY},
  "options": {
    "skip_casks": ${SKIP_CASKS},
    "skip_cleanup": ${SKIP_CLEANUP},
    "skip_security_scan": ${SKIP_SECURITY_SCAN},
    "check": ${CHECK_MODE},
    "packages": $(json_names "$REQUESTED_PACKAGES")
  },
  "homebrew_version": $(json_string "$HOMEBREW_VERSION"),
  "outdated": {
    "formulae": $(json_packages "$OUTDATED_FORMULAE"),
    "casks": $(json_packages "$OUTDATED_CASKS")
  },
  "upgraded": {
    "formulae": $(json_packages "$UPGRADED_FORMULAE"),
    "casks": $(json_packages "$UPGRADED_CASKS")
  },
  "failed": {
    "formulae": $(json_names "$FAILED_FORMULAE"),
    "casks": $(json_names "$FAILED_CASKS")
  },
  "skipped": {
    "excluded": $(json_names "$SKIPPED_EXCLUDED"),
    "self_update": $(json_names "$SKIPPED_SELF_UPDATE"),
    "pinned": $(json_names "$SKIPPED_PINNED"),
    "not_outdated": $(json_names "$SKIPPED_NOT_OUTDATED")
  },
  "backup": {
    "created": ${BACKUP_CREATED},
    "path": $(json_file "$BACKUP_FILE")
  },
  "doctor": { "status": $(json_string "$DOCTOR_STATUS") },
  "security": {
    "status": $(json_string "$SECURITY_STATUS"),
    "vulnerability_count": ${SECURITY_VULN_COUNT:-0}
  },
  "vulns": {
    "status": $(json_string "$VULNS_STATUS"),
    ${vulns_counts},
    "before_upgrade": ${VULNS_BEFORE_UPGRADE_JSON:-[]}
  },
  "deprecations": {
    "status": $(json_string "$DEPRECATIONS_STATUS"),
    "formulae": $(jq -c '.formulae' <<< "$DEPRECATIONS_JSON" 2>/dev/null || echo '[]'),
    "casks": $(jq -c '.casks' <<< "$DEPRECATIONS_JSON" 2>/dev/null || echo '[]')
  },
  "cleanup": { "status": $(json_string "$CLEANUP_STATUS") },
  "files": {
    "log": $(json_file "$LOG_FILE"),
    "upgrades_log": $(json_file "${base}.upgrades.log"),
    "doctor_log": $(json_file "${base}.doctor.log"),
    "security_log": $(json_file "${base}.security.log"),
    "security_detailed_log": $(json_file "${base}.security.detailed.log"),
    "security_json": $(json_file "${base}.security.json"),
    "vulns_json": $(json_file "${base}.vulns.json")
  }
}
EOF
    # Atomic rename so readers never see a partial file
    mv "$tmp_file" "$SUMMARY_FILE"
}

###################
# Main Function
###################
main() {
    local exit_code=$EXIT_SUCCESS

    # Parse command line arguments first (needed for setup)
    parse_arguments "$@"

    # A scheduled start that isn't due (or already ran today) leaves without a trace
    scheduled_gate_open || exit $EXIT_SUCCESS
    # Neither does one that is due but can't usefully run yet, apart from a line saying why
    if [[ -n "$SCHEDULE_GATE" ]]; then
        scheduled_run_ready || exit $EXIT_SUCCESS
    fi

    # Exit before touching any files if another run holds the lock
    acquire_lock || exit $?
    # Marked once the lock is ours, so a start that found a run in progress tries again
    [[ -n "$SCHEDULE_GATE_DAY" ]] && echo "$SCHEDULE_GATE_DAY" > "$SCHEDULE_MARKER"
    detect_trigger

    print_header
    setup_directories

    # Load configuration after directories are created, and before log cleanup so
    # LOG_RETENTION_DAYS from the config file is honored
    load_config
    cleanup_old_logs
    log_verbose "Run ${RUN_ID} (trigger: ${RUN_TRIGGER}, version: ${SCRIPT_VERSION})"
    [[ -n "$SCHEDULE_GATE" ]] && log_message "🔋 Scheduled start ($(describe_power_state))"
    [[ -n "$REQUESTED_PACKAGES" ]] && log_message "🎯 Limiting upgrade to: $REQUESTED_PACKAGES"

    # Pre-flight checks
    check_homebrew
    check_prerequisites
    show_system_info
    print_separator

    # System health checks with proper error handling
    local disk_status
    disk_status=0

    # Network check is non-fatal, log warning and continue
    # shellcheck disable=SC2015  # Using short-circuit OR for intentional non-critical behavior
    check_network && true || log_warning "🌐 Continuing despite network issues..."

    check_disk_space || {
        disk_status=$?
        if [[ $disk_status -eq $EXIT_DISK_SPACE_ERROR ]]; then
            # In CI environments or with --yes flag, warn but don't exit
            if [[ "$AUTO_YES" == true ]] || [[ -n "${CI:-}" ]] || [[ -n "${GITHUB_ACTIONS:-}" ]]; then
                log_warning "💾 Low disk space detected in automated environment, continuing..."
            else
                log_error "Insufficient disk space. Aborting to prevent system issues."
                exit $EXIT_DISK_SPACE_ERROR
            fi
        else
            log_warning "💾 Continuing despite disk space warnings..."
        fi
    }

    # Create backup
    create_backup
    print_separator

    # Update process (capture the status with || - inside `if ! cmd` $? is always 0)
    update_homebrew || {
        exit_code=$?
        log_error "Homebrew update failed"
        if ! network_reachable; then
            exit_code=$EXIT_NETWORK_ERROR
            log_error "The network is unreachable"
            release_scheduled_day
        fi
        exit "$exit_code"
    }

    # Check for updates and upgrade if available
    if check_outdated_packages; then
        check_outdated_vulns
        show_upgrade_preview
        upgrade_packages || {
            exit_code=$?
            log_warning "Some package upgrades failed (exit code: $exit_code)"
        }
    else
        log_verbose "No package updates needed, skipping upgrade phase"
    fi

    print_separator

    # Maintenance and Security
    run_doctor
    check_deprecated_packages
    run_security_scan
    run_vulns_scan
    if ! cleanup_homebrew; then
        log_warning "Cleanup encountered issues but continuing..."
    fi

    # Summary
    show_final_summary
    RUN_COMPLETED=true

    # The EXIT trap writes the summary and sends the notification
    exit "$exit_code"
}

# Run main function with all arguments
main "$@"
