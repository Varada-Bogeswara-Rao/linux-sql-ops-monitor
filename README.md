
# Linux & SQL Server Operations Monitor

A Bash-based monitoring tool for an RHEL 10 and SQL Server 2025 environment.

It runs 12 health checks, stores results in SQL Server, tracks incidents, generates alerts and produces a static HTML status report.

## Features

- Scheduled Linux and SQL Server health checks.
- Automatic monitoring-result storage.
- Incident creation, severity updates and recovery tracking.
- Local alert logging.
- HTML status report generation.
- Cron-based execution every five minutes.
- Protection against overlapping collector executions.

## Health Checks

### Linux

| Check | Method |
|---|---|
| Root filesystem usage | df |
| Memory usage | free |
| System load | /proc/loadavg and nproc |
| SQL Server service | systemctl |
| SSH service | systemctl |
| Failed SSH authentication | journalctl |

### SQL Server

| Check | Method |
|---|---|
| SQL connectivity | sqlcmd |
| Database availability | sys.databases |
| Full backup age | msdb.dbo.backupset |
| Transaction log backup age | msdb.dbo.backupset |
| Blocking requests | sys.dm_exec_requests |
| Project 1 restore verification | Restore-chain verification log |

The root and /var paths share a filesystem on the current VM, so disk usage is checked once.

## Project Structure

```text
linux-sql-ops-monitor/
├── bin/
│   ├── collector.sh
│   └── report.sh
├── config/
│   └── monitor.conf
├── lib/
│   ├── common.sh
│   ├── checks_linux.sh
│   └── checks_sql.sh
├── sql/
│   └── 01_schema.sql
├── logs/
├── reports/
├── docs/
│   └── drills.md
├── README.md
└── .gitignore
```

## Monitoring Output

Every check produces one line:

```text
NAME|STATUS|VALUE|MESSAGE
```

Possible statuses:

- OK: Check passed.
- WARN: Attention required.
- CRIT: Critical condition detected.

## Database Design

The OpsMonitor database contains two tables.

### check_results

Stores every monitoring result:

- result_id
- check_name
- status
- value
- message
- collected_at

### incidents

Tracks incident history:

- incident_id
- check_name
- opened_at
- closed_at
- severity
- notes

A filtered unique index prevents multiple open incidents for the same check.

## Incident Management

- WARN or CRIT opens a new incident.
- Repeated problems update the existing incident.
- Severity changes update the existing incident.
- OK closes an open incident.
- A new occurrence after recovery creates a new incident.

Alerts are written when incidents open or close, rather than on every monitoring run.

## Configuration

Thresholds are maintained in config/monitor.conf.

Initial thresholds:

| Check | Warning | Critical |
|---|---:|---:|
| Disk usage | 80% | 90% |
| Memory usage | 80% | 90% |
| Load per CPU | 0.70 | 1.00 |
| SSH failures | 5 | 10 |
| Full backup age | 192 hours | 216 hours |
| Log backup age | 90 minutes | 120 minutes |
| Restore verification age | 168 hours | - |

Database state and SQL connectivity failures are treated as critical.

Any detected blocking request produces a warning.

## Requirements

- RHEL 10
- Bash
- SQL Server 2025
- sqlcmd (mssql-tools18)
- systemd and journalctl
- cron and flock
- SQL Server login with the required monitoring permissions

SQL credentials are stored separately in:

```text
~/.ops_monitor_creds
```

The credential file must have permissions 600.

The current lab uses the existing labuser login. A restricted monitoring login should be configured before production use.

## Running the Project

Run all monitoring checks:

```bash
./bin/collector.sh
```

Generate the HTML report:

```bash
./bin/report.sh
```

The report is generated at:

```text
reports/status.html
```

Local alerts are recorded in:

```text
logs/alerts.log
```

Cron execution output is recorded in:

```text
logs/cron.log
```

## Scheduling

The collector and report generator run every five minutes.

An existing cron entry uses flock to prevent overlapping executions.

## Failure Testing

The project was tested using controlled scenarios:

1. Disk warning and critical thresholds.
2. SQL Server service outage and recovery.
3. Offline scratch database and recovery.
4. SQL Server blocking session and recovery.
5. Stale full-backup detection.

Incident creation, duplicate prevention, escalation, closure and reopening were also tested.

See docs/drills.md for test results.

## Limitations

- Results cannot be stored in SQL Server while SQL Server is unavailable.
- The local cron log captures scheduled execution output during SQL outages.
- Monitoring and monitored SQL Server run on the same host.
- Backup freshness checks use SQL Server backup history; they do not independently verify backup-file existence or restorability.
- The monitor detects backup coverage gaps but does not automatically create backups.

A separate monitoring host or local result buffer could address the SQL outage limitation.

## Future Improvements

- Dedicated least-privilege monitoring login.
- Backup coverage for all monitored databases.
- Separate monitoring host.
- Additional failure and recovery scenarios.

## Project Status

Completed five development phases covering Linux checks, SQL monitoring, result storage, incident tracking, alert logging, HTML reporting, scheduling and failure testing.

