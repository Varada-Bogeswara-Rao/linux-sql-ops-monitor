#!/usr/bin/env bash

# Locate project directory
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

# Load configuration and functions
source "$PROJECT_DIR/config/monitor.conf"
source "$PROJECT_DIR/lib/common.sh"
source "$PROJECT_DIR/lib/checks_linux.sh"
source "$PROJECT_DIR/lib/checks_sql.sh"


# Run a check, display its result and store it
run_check() {

    local result check_name status value message incident_action

    result=$("$@")

    printf '%s\n' "$result"

    IFS='|' read -r check_name status value message <<< "$result"

    if [[ -z "$check_name" || -z "$status" ]]; then
        echo "ERROR: Invalid check output" >&2
        return 1
    fi

    # Store monitoring result
    if ! store_result "$check_name" "$status" "$value" "$message"; then
        echo "ERROR: Could not store result for $check_name" >&2
    fi

    # Update incident and capture the action
    if incident_action=$(update_incident "$check_name" "$status" "$message"); then

        # Alert only when an incident opens or closes
        case "$incident_action" in
            OPENED|CLOSED)
                printf '%s | %s | %s | %s | %s\n' \
                    "$(date '+%Y-%m-%d %H:%M:%S')" \
                    "$incident_action" \
                    "$check_name" \
                    "$status" \
                    "$message" >> "$PROJECT_DIR/logs/alerts.log"
                ;;
        esac

    else
        echo "ERROR: Could not update incident for $check_name" >&2
    fi
}

# Linux health checks
run_check check_disk_usage "disk_root" "/"
run_check check_memory
run_check check_load
run_check check_service "service_mssql" "mssql-server"
run_check check_service "service_sshd" "sshd"
run_check check_ssh_failures

# SQL Server health checks
run_check check_sql_connection
run_check check_database_state
run_check check_full_backup_age
run_check check_log_backup_age
run_check check_blocking_sessions
run_check check_backup_verification
