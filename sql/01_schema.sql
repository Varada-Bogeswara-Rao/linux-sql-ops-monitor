USE OpsMonitor;
GO

SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET QUOTED_IDENTIFIER ON;
SET NUMERIC_ROUNDABORT OFF;
GO


SET NOCOUNT ON;
GO

-- Store every monitoring result
IF OBJECT_ID('dbo.check_results', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.check_results
    (
        result_id BIGINT IDENTITY(1,1) PRIMARY KEY,
        check_name NVARCHAR(64) NOT NULL,
        status VARCHAR(8) NOT NULL
            CHECK (status IN ('OK', 'WARN', 'CRIT')),
        value NVARCHAR(100) NOT NULL,
        message NVARCHAR(1000) NOT NULL,
        collected_at DATETIME2(0) NOT NULL
            DEFAULT SYSDATETIME()
    );
END;
GO

-- Track incidents and their recovery
IF OBJECT_ID('dbo.incidents', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.incidents
    (
        incident_id BIGINT IDENTITY(1,1) PRIMARY KEY,
        check_name NVARCHAR(64) NOT NULL,
        opened_at DATETIME2(0) NOT NULL
            DEFAULT SYSDATETIME(),
        closed_at DATETIME2(0) NULL,
        severity VARCHAR(8) NOT NULL
            CHECK (severity IN ('WARN', 'CRIT')),
        notes NVARCHAR(1000) NOT NULL
    );
END;
GO

-- Allow only one open incident per check
IF NOT EXISTS
(
    SELECT 1
    FROM sys.indexes
    WHERE name = 'UX_incidents_one_open_per_check'
      AND object_id = OBJECT_ID('dbo.incidents')
)
BEGIN
    CREATE UNIQUE INDEX UX_incidents_one_open_per_check
    ON dbo.incidents(check_name)
    WHERE closed_at IS NULL;
END;
GO
