#!/usr/bin/env bash

# Locate project directory
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

# Load configuration and functions
source "$PROJECT_DIR/config/monitor.conf"
source "$PROJECT_DIR/lib/common.sh"
source "$PROJECT_DIR/lib/checks_linux.sh"

# Run Linux health checks
check_disk_usage "disk_root" "/"
check_memory
check_load

# Run service checks
check_service "service_mssql" "mssql-server"
check_service "service_sshd" "sshd"

# Check SSH authentication failures
check_ssh_failures
