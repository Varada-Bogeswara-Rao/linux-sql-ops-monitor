#!/usr/bin/env bash

load_sql_credentials() {

    if [[ ! -r "$SQL_CRED_FILE" ]]; then
        return 1
    fi

    if [[ "$(stat -c '%a' "$SQL_CRED_FILE")" != "600" ]]; then
        return 1
    fi

    source "$SQL_CRED_FILE" || return 1

    [[ -n "${SQLCMDPASSWORD:-}" ]] || return 1

    export SQLCMDPASSWORD
}


check_sql_connection() {

    local result

    if ! load_sql_credentials; then
        print_result "sql_connect" "CRIT" "UNKNOWN" "SQL credentials unavailable"
        return
    fi

    if result=$("$SQLCMD_PATH" \
        -S "$SQL_SERVER" \
        -U "$SQL_USER" \
        -C -b -h -1 -W \
        -Q "SET NOCOUNT ON; SELECT 1;" 2>/dev/null); then

        if [[ "$result" == "1" ]]; then
            print_result "sql_connect" "OK" "1" "SQL Server connection successful"
        else
            print_result "sql_connect" "CRIT" "UNKNOWN" "Unexpected SQL response"
        fi

    else
        print_result "sql_connect" "CRIT" "UNKNOWN" "SQL Server connection failed"
    fi
}

check_database_state() {

    local offline_count

    if ! load_sql_credentials; then
        print_result "database_state" "CRIT" "UNKNOWN" "SQL credentials unavailable"
        return
    fi

    if ! offline_count=$("$SQLCMD_PATH" \
        -S "$SQL_SERVER" \
        -U "$SQL_USER" \
        -C -b -h -1 -W \
        -Q "SET NOCOUNT ON;
            SELECT COUNT(*)
            FROM sys.databases
            WHERE database_id > 4
              AND state_desc <> 'ONLINE';" 2>/dev/null); then

        print_result "database_state" "CRIT" "UNKNOWN" "Could not retrieve database states"
        return
    fi

    offline_count=$(printf '%s' "$offline_count" | tr -d '[:space:]')

    if [[ ! "$offline_count" =~ ^[0-9]+$ ]]; then
        print_result "database_state" "CRIT" "UNKNOWN" "Invalid database state response"

    elif (( offline_count > 0 )); then
        print_result "database_state" "CRIT" "$offline_count" "$offline_count user database(s) are not ONLINE"

    else
        print_result "database_state" "OK" "0" "All user databases are ONLINE"
    fi
}

check_full_backup_age() {

    local backup_data db age
    local status="OK"
    local stale_count=0
    local checked_count=0
    local details=""
    local invalid_data=0

    if ! load_sql_credentials; then
        print_result "full_backup_age" "CRIT" "UNKNOWN" "SQL credentials unavailable"
        return
    fi

    if ! backup_data=$("$SQLCMD_PATH" \
        -S "$SQL_SERVER" \
        -U "$SQL_USER" \
        -C -b -h -1 -W -s "|" \
        -Q "SET NOCOUNT ON;

        SELECT
            d.name,
            CASE
                WHEN b.last_full_backup IS NULL THEN 'NONE'
                ELSE CAST(DATEDIFF(HOUR, b.last_full_backup, GETDATE()) AS VARCHAR(12))
            END
        FROM sys.databases AS d
        OUTER APPLY (
            SELECT MAX(backup_finish_date) AS last_full_backup
            FROM msdb.dbo.backupset
            WHERE database_name = d.name
              AND type = 'D'
              AND is_copy_only = 0
        ) AS b
        WHERE d.database_id > 4
          AND d.source_database_id IS NULL
        ORDER BY d.name;" 2>/dev/null); then

        print_result "full_backup_age" "CRIT" "UNKNOWN" "Could not retrieve full backup history"
        return
    fi

    while IFS='|' read -r db age; do

        [[ -z "$db" ]] && continue

        checked_count=$((checked_count + 1))

        if [[ "$age" == "NONE" ]]; then

            status="CRIT"
            stale_count=$((stale_count + 1))
            details+="$db has no recorded full backup; "

        elif [[ "$age" =~ ^[0-9]+$ ]]; then

            if (( age >= FULL_BACKUP_CRIT_HOURS )); then

                status="CRIT"
                stale_count=$((stale_count + 1))
                details+="$db full backup is ${age} hours old; "

            elif (( age >= FULL_BACKUP_WARN_HOURS )); then

                if [[ "$status" != "CRIT" ]]; then
                    status="WARN"
                fi

                stale_count=$((stale_count + 1))
                details+="$db full backup is ${age} hours old; "

            fi

        else
            invalid_data=1
        fi

    done <<< "$backup_data"

    if (( invalid_data == 1 || checked_count == 0 )); then
        print_result "full_backup_age" "CRIT" "UNKNOWN" "Invalid or missing backup history data"
        return
    fi

    if (( stale_count > 0 )); then
        details="${details%; }"
        print_result "full_backup_age" "$status" "$stale_count" "$details"
    else
        print_result "full_backup_age" "OK" "0" "All user databases have recent full backups"
    fi
}

check_log_backup_age() {

    local backup_data db age
    local status="OK"
    local issue_count=0
    local checked_count=0
    local details=""

    if ! load_sql_credentials; then
        print_result "log_backup_age" "CRIT" "UNKNOWN" "SQL credentials unavailable"
        return
    fi

    if ! backup_data=$("$SQLCMD_PATH" \
        -S "$SQL_SERVER" \
        -U "$SQL_USER" \
        -C -b -h -1 -W -s "|" \
        -Q "SET NOCOUNT ON;

        SELECT
            d.name,
            CASE
                WHEN b.last_log_backup IS NULL THEN 'NONE'
                ELSE CAST(DATEDIFF(MINUTE, b.last_log_backup, GETDATE()) AS VARCHAR(12))
            END
        FROM sys.databases AS d
        OUTER APPLY (
            SELECT MAX(backup_finish_date) AS last_log_backup
            FROM msdb.dbo.backupset
            WHERE database_name = d.name
              AND type = 'L'
              AND is_copy_only = 0
        ) AS b
        WHERE d.database_id > 4
          AND d.source_database_id IS NULL
          AND d.recovery_model_desc IN ('FULL', 'BULK_LOGGED')
        ORDER BY d.name;" 2>/dev/null); then

        print_result "log_backup_age" "CRIT" "UNKNOWN" "Could not retrieve log backup history"
        return
    fi

    while IFS='|' read -r db age; do

        [[ -z "$db" ]] && continue

        checked_count=$((checked_count + 1))

        if [[ "$age" == "NONE" ]]; then

            status="CRIT"
            issue_count=$((issue_count + 1))
            details+="$db has no recorded log backup; "

        elif [[ "$age" =~ ^[0-9]+$ ]]; then

            if (( age >= LOG_BACKUP_CRIT_MINUTES )); then

                status="CRIT"
                issue_count=$((issue_count + 1))
                details+="$db log backup is ${age} minutes old; "

            elif (( age >= LOG_BACKUP_WARN_MINUTES )); then

                if [[ "$status" != "CRIT" ]]; then
                    status="WARN"
                fi

                issue_count=$((issue_count + 1))
                details+="$db log backup is ${age} minutes old; "

            fi

        else
            print_result "log_backup_age" "CRIT" "UNKNOWN" "Invalid log backup history data"
            return
        fi

    done <<< "$backup_data"

    if (( checked_count == 0 )); then
        print_result "log_backup_age" "CRIT" "UNKNOWN" "No eligible databases found"
        return
    fi

    if (( issue_count > 0 )); then
        details="${details%; }"
        print_result "log_backup_age" "$status" "$issue_count" "$details"
    else
        print_result "log_backup_age" "OK" "0" "All eligible databases have recent log backups"
    fi
}

check_blocking_sessions() {

    local blocking_count

    if ! load_sql_credentials; then
        print_result "blocking_sessions" "CRIT" "UNKNOWN" "SQL credentials unavailable"
        return
    fi

    if ! blocking_count=$("$SQLCMD_PATH" \
        -S "$SQL_SERVER" \
        -U "$SQL_USER" \
        -C -b -h -1 -W \
        -Q "SET NOCOUNT ON;
            SELECT COUNT(*)
            FROM sys.dm_exec_requests
            WHERE blocking_session_id > 0;" 2>/dev/null); then

        print_result "blocking_sessions" "CRIT" "UNKNOWN" "Could not retrieve blocking information"
        return
    fi

    blocking_count=$(printf '%s' "$blocking_count" | tr -d '[:space:]')

    if [[ ! "$blocking_count" =~ ^[0-9]+$ ]]; then
        print_result "blocking_sessions" "CRIT" "UNKNOWN" "Invalid blocking information"

    elif (( blocking_count > 0 )); then
        print_result "blocking_sessions" "WARN" "$blocking_count" "$blocking_count request(s) currently blocked"

    else
        print_result "blocking_sessions" "OK" "0" "No blocking requests detected"
    fi
}
check_backup_verification() {

    local latest_log log_time now age_seconds age_hours

    # Find the latest restore-chain verification log
    latest_log=$(ls -t "$PROJECT1_DIR"/logs/restore_chain_test_*.log 2>/dev/null | head -n 1)

    if [[ -z "$latest_log" ]]; then
        print_result "backup_verification" "CRIT" "UNKNOWN" "No restore-chain verification log found"
        return
    fi

    # Check whether verification failed
    if grep -qx 'RESULT: FAILED' "$latest_log"; then
        print_result "backup_verification" "CRIT" "FAILED" "Latest restore-chain verification failed"
        return
    fi

    # Require an explicit success marker
    if ! grep -qx 'RESULT: SUCCESS' "$latest_log"; then
        print_result "backup_verification" "CRIT" "INCOMPLETE" "Latest restore-chain verification did not complete successfully"
        return
    fi

    # Calculate log age
    if ! log_time=$(stat -c '%Y' "$latest_log"); then
        print_result "backup_verification" "CRIT" "UNKNOWN" "Could not read verification log timestamp"
        return
    fi

    now=$(date +%s)

    if [[ ! "$log_time" =~ ^[0-9]+$ ]]; then
        print_result "backup_verification" "CRIT" "UNKNOWN" "Invalid verification log timestamp"
        return
    fi

    age_seconds=$((now - log_time))

    if (( age_seconds < 0 )); then
        print_result "backup_verification" "CRIT" "UNKNOWN" "Verification log has a future timestamp"
        return
    fi

    age_hours=$((age_seconds / 3600))

    # Check verification freshness
    if (( age_seconds >= VERIFY_MAX_AGE_HOURS * 3600 )); then

        print_result "backup_verification" "WARN" "$age_hours" \
            "Latest verification passed but is older than ${VERIFY_MAX_AGE_HOURS} hours"

    else

        print_result "backup_verification" "OK" "$age_hours" \
            "Latest restore-chain verification passed ${age_hours} hours ago"

    fi
}
