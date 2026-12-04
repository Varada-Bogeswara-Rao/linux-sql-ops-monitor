# Failure Drills

| Test | Expected Result | Actual Result | Status |
|---|---|---|---|
| Disk warning | WARN/CRIT | Both statuses detected using test thresholds | Passed |
| SQL Server stopped | CRIT | Service and connectivity checks detected outage; recovery verified | Passed |
| Database offline | CRIT | Scratch database detected offline; incident closed after recovery | Passed |
| Blocking session | WARN | One blocked request detected; incident closed after rollback | Passed |
| Stale full backup | WARN/CRIT | Temporary threshold detected stale backups; missing backup history produced CRIT | Passed |

## Incident Lifecycle

| Test | Result |
|---|---|
| Incident creation | Passed |
| Duplicate prevention | Passed |
| Severity escalation | Passed |
| Incident recovery | Passed |
| New incident after recovery | Passed |
