#!/usr/bin/env bash

# Locate project directory
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

# Load configuration and SQL functions
source "$PROJECT_DIR/config/monitor.conf"
source "$PROJECT_DIR/lib/common.sh"
source "$PROJECT_DIR/lib/checks_sql.sh"

# Load SQL credentials
if ! load_sql_credentials; then
    echo "ERROR: SQL credentials unavailable" >&2
    exit 1
fi

# Retrieve latest monitoring result per check
check_data=$("$SQLCMD_PATH" \
    -S "$SQL_SERVER" -U "$SQL_USER" \
    -d OpsMonitor -C -b -h -1 -W -s "|" \
    -Q "SET NOCOUNT ON;

    WITH latest AS (
        SELECT *,
            ROW_NUMBER() OVER (
                PARTITION BY check_name
                ORDER BY collected_at DESC, result_id DESC
            ) AS rn
        FROM dbo.check_results
    )
    SELECT
        check_name,
        status,
        value,
        REPLACE(REPLACE(message, CHAR(13), ' '), CHAR(10), ' '),
        CONVERT(VARCHAR(19), collected_at, 120)
    FROM latest
    WHERE rn = 1
    ORDER BY check_name;") || exit 1

# Retrieve open incidents
incident_data=$("$SQLCMD_PATH" \
    -S "$SQL_SERVER" -U "$SQL_USER" \
    -d OpsMonitor -C -b -h -1 -W -s "|" \
    -Q "SET NOCOUNT ON;

    SELECT
        check_name,
        severity,
        CONVERT(VARCHAR(19), opened_at, 120),
        REPLACE(REPLACE(notes, CHAR(13), ' '), CHAR(10), ' ')
    FROM dbo.incidents
    WHERE closed_at IS NULL
    ORDER BY opened_at;") || exit 1

# Escape HTML special characters
html_escape() {

    local value="$1"

    value=${value//&/\&amp;}
    value=${value//</\&lt;}
    value=${value//>/\&gt;}
    value=${value//\"/\&quot;}
    value=${value//\'/\&#39;}

    printf '%s' "$value"
}

# Prepare report directory and files
REPORT_DIR="$PROJECT_DIR/reports"
REPORT_FILE="$REPORT_DIR/status.html"
TEMP_FILE="$REPORT_FILE.tmp"

mkdir -p "$REPORT_DIR"

# Generate HTML report
{

cat <<'HTML'
<!DOCTYPE html>
<html>
<head>
    <meta charset="UTF-8">
    <title>Linux SQL Operations Monitor</title>

    <style>
        body {
            font-family: Arial, sans-serif;
            margin: 30px;
        }

        table {
            border-collapse: collapse;
            width: 100%;
            margin-bottom: 30px;
        }

        th, td {
            border: 1px solid #ccc;
            padding: 10px;
            text-align: left;
        }

        th {
            background: #eee;
        }

        .OK {
            color: green;
            font-weight: bold;
        }

        .WARN {
            color: orange;
            font-weight: bold;
        }

        .CRIT {
            color: red;
            font-weight: bold;
        }
    </style>
</head>

<body>

<h1>Linux &amp; SQL Server Operations Monitor</h1>

HTML

printf '<p>Report generated: %s</p>\n' "$(date)"

printf '<h2>Latest Health Checks</h2>\n'

cat <<'HTML'
<table>
<tr>
    <th>Check</th>
    <th>Status</th>
    <th>Value</th>
    <th>Message</th>
    <th>Collected At</th>
</tr>
HTML

while IFS='|' read -r name status value message collected; do

    [[ -z "$name" ]] && continue

    printf '<tr><td>%s</td><td class="%s">%s</td><td>%s</td><td>%s</td><td>%s</td></tr>\n' \
        "$(html_escape "$name")" \
        "$(html_escape "$status")" \
        "$(html_escape "$status")" \
        "$(html_escape "$value")" \
        "$(html_escape "$message")" \
        "$(html_escape "$collected")"

done <<< "$check_data"

printf '</table>\n'
printf '<h2>Open Incidents</h2>\n'

cat <<'HTML'
<table>
<tr>
    <th>Check</th>
    <th>Severity</th>
    <th>Opened At</th>
    <th>Notes</th>
</tr>
HTML

while IFS='|' read -r name severity opened notes; do

    [[ -z "$name" ]] && continue

    printf '<tr><td>%s</td><td class="%s">%s</td><td>%s</td><td>%s</td></tr>\n' \
        "$(html_escape "$name")" \
        "$(html_escape "$severity")" \
        "$(html_escape "$severity")" \
        "$(html_escape "$opened")" \
        "$(html_escape "$notes")"

done <<< "$incident_data"

cat <<'HTML'
</table>
</body>
</html>
HTML

} > "$TEMP_FILE"

# Publish completed report
mv "$TEMP_FILE" "$REPORT_FILE"

echo "Report generated: $REPORT_FILE"
