#!/usr/bin/env bash

check_disk_usage() {

    local name="$1"
    local path="$2"
    local usage

    usage=$(df -P "$path" | awk 'NR==2 {gsub("%", "", $5); print $5}')

    if [[ -z "$usage" ]]; then
        print_result "$name" "CRIT" "UNKNOWN" "Could not read disk usage for $path"

    elif (( usage >= DISK_CRIT )); then
        print_result "$name" "CRIT" "$usage" "$path is critically full"

    elif (( usage >= DISK_WARN )); then
        print_result "$name" "WARN" "$usage" "$path is reaching capacity"

    else
        print_result "$name" "OK" "$usage" "$path is $usage% full"
    fi
}

check_memory() {

    local memory_info total available usage

    memory_info=$(free -m | awk '/^Mem:/ {print $2, $7}')

    read -r total available <<< "$memory_info"

    if [[ -z "$total" || -z "$available" ]] || (( total == 0 )); then
        print_result "memory" "CRIT" "UNKNOWN" "Could not read memory information"

    else
        usage=$(( (total - available) * 100 / total ))

        if (( usage >= MEMORY_CRIT )); then
            print_result "memory" "CRIT" "$usage" "Memory usage is critically high"

        elif (( usage >= MEMORY_WARN )); then
            print_result "memory" "WARN" "$usage" "Memory usage is high"

        else
            print_result "memory" "OK" "$usage" "Memory usage is $usage%"
        fi
    fi
}

check_load() {

    local load1 cpus load_scaled load_value

    read -r load1 _ < /proc/loadavg
    cpus=$(nproc)

    if [[ -z "$load1" || -z "$cpus" ]] || (( cpus == 0 )); then
        print_result "system_load" "CRIT" "UNKNOWN" "Could not read system load"
        return
    fi

    load_scaled=$(awk -v load_avg="$load1" -v cpu_count="$cpus" \
        'BEGIN {printf "%.0f", (load_avg / cpu_count) * 100}')

    if [[ ! "$load_scaled" =~ ^[0-9]+$ ]]; then
        print_result "system_load" "CRIT" "UNKNOWN" "Could not calculate system load"
        return
    fi

    load_value=$(printf '%d.%02d' \
        "$((load_scaled / 100))" "$((load_scaled % 100))")

    if (( load_scaled >= LOAD_CRIT )); then
        print_result "system_load" "CRIT" "$load_value" "System load per CPU is critically high"

    elif (( load_scaled >= LOAD_WARN )); then
        print_result "system_load" "WARN" "$load_value" "System load per CPU is high"

    else
        print_result "system_load" "OK" "$load_value" "Load per CPU is $load_value"
    fi
}

check_service() {

    local name="$1"
    local service="$2"
    local state

    if state=$(systemctl is-active "$service" 2>/dev/null); then
        print_result "$name" "OK" "$state" "$service is running"

    else
        state=${state:-unknown}
        print_result "$name" "CRIT" "$state" "$service is not active"
    fi
}

check_ssh_failures() {

    local log_output fail_count

    if ! log_output=$(journalctl -u sshd --since "1 hour ago" --no-pager 2>/dev/null); then
        print_result "ssh_failures" "CRIT" "UNKNOWN" "Could not read SSH journal"
        return
    fi

    fail_count=$(printf '%s\n' "$log_output" |
        grep -Eic 'Failed (password|publickey|keyboard-interactive/pam) for ' || true)

    if (( fail_count >= SSH_FAIL_CRIT )); then
        print_result "ssh_failures" "CRIT" "$fail_count" "Failed SSH authentication events are critically high"

    elif (( fail_count >= SSH_FAIL_WARN )); then
        print_result "ssh_failures" "WARN" "$fail_count" "Failed SSH authentication events are high"

    else
        print_result "ssh_failures" "OK" "$fail_count" "$fail_count failed SSH authentication events in the last hour"
    fi
}
