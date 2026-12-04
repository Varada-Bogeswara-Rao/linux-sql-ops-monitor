#!/usr/bin/env bash

# Locate project directory
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

# Load configuration and functions
source "$PROJECT_DIR/config/monitor.conf"
source "$PROJECT_DIR/lib/common.sh"
source "$PROJECT_DIR/lib/checks_linux.sh"
source "$PROJECT_DIR/lib/checks_sql.sh"

# Linux health checks
check_disk_usage "disk_root" "/"
check_memory
check_load
check_service "service_mssql" "mssql-server"
check_service "service_sshd" "sshd"
check_ssh_failures

# SQL Server health checks
check_sql_connection
check_database_state
check_full_backup_age
check_log_backup_age
check_blocking_sessions
check_backup_verification
