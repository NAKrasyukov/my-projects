USE DBADashDB;
GO

SET NOCOUNT ON;

DECLARE @DateFrom datetime2(0) = DATEADD(WEEK, -4, GETDATE());
DECLARE @DateTo   datetime2(0) = GETDATE();


/*
==========================================================================
 ПОЧАСОВАЯ СВОДКА НАГРУЗКИ SQL SERVER
 Последние 4 недели

 CPU
 RAM
 IOPS
 Transactions/sec
==========================================================================
*/


;WITH
/*========================================================================
 1. CPU
========================================================================*/

CPU_Hourly AS
(
    SELECT
        c.InstanceID,
        c.EventTime,

        CAST(
            c.SumTotalCPU * 1.0 /
            NULLIF(c.SampleCount, 0)
            AS decimal(10,2)
        ) AS AvgCPU,

        CAST(
            c.MaxTotalCPU
            AS decimal(10,2)
        ) AS MaxCPU

    FROM dbo.CPU_60MIN AS c

    WHERE c.EventTime >= @DateFrom
      AND c.EventTime <  @DateTo
),


/*========================================================================
 2. RAM
 CounterID = 3
 Available Physical Memory (KB)
========================================================================*/

RAM_Hourly AS
(
    SELECT
        p.InstanceID,
        p.SnapshotDate,

        CAST(
            (
                i.physical_memory_kb -
                (
                    p.Value_Total * 1.0 /
                    NULLIF(p.SampleCount, 0)
                )
            ) * 100.0 /
            NULLIF(i.physical_memory_kb, 0)
            AS decimal(10,2)
        ) AS RAMUsedPct

    FROM dbo.PerformanceCounters_60MIN AS p

    INNER JOIN dbo.Instances AS i
        ON i.InstanceID = p.InstanceID

    WHERE p.CounterID = 3
      AND p.SnapshotDate >= @DateFrom
      AND p.SnapshotDate <  @DateTo
      AND p.SampleCount > 0
      AND i.physical_memory_kb > 0

      -- Защита от некорректных значений
      AND p.Value_Total >= 0
      AND p.Value_Total <=
          i.physical_memory_kb * p.SampleCount
),


/*========================================================================
 3. TRANSACTIONS
 CounterID = 41
 Databases / Transactions/sec / _Total
========================================================================*/

Transactions_Hourly AS
(
    SELECT
        p.InstanceID,
        p.SnapshotDate,

        CAST(
            p.Value_Total * 1.0 /
            NULLIF(p.SampleCount, 0)
            AS decimal(19,2)
        ) AS TransactionsPerSec

    FROM dbo.PerformanceCounters_60MIN AS p

    WHERE p.CounterID = 41
      AND p.SnapshotDate >= @DateFrom
      AND p.SnapshotDate <  @DateTo
      AND p.SampleCount > 0
),


/*========================================================================
 4. IOPS

 DBIOStats_60MIN содержит данные:
 InstanceID + DatabaseID + Drive + FileID + SnapshotDate

 Поэтому агрегируем до:
 InstanceID + час

 Используем MAX(MaxIOPs), чтобы получить пиковый IOPS
 среди файлов/дисков сервера за данный час.
========================================================================*/

IOPS_Hourly AS
(
    SELECT
        d.InstanceID,
        d.SnapshotDate,

        CAST(
            MAX(d.MaxReadIOPs)
            AS decimal(19,2)
        ) AS MaxReadIOPS,

        CAST(
            MAX(d.MaxWriteIOPs)
            AS decimal(19,2)
        ) AS MaxWriteIOPS,

        CAST(
            MAX(d.MaxIOPs)
            AS decimal(19,2)
        ) AS MaxIOPS

    FROM dbo.DBIOStats_60MIN AS d

    WHERE d.SnapshotDate >= @DateFrom
      AND d.SnapshotDate <  @DateTo

    GROUP BY
        d.InstanceID,
        d.SnapshotDate
)


/*========================================================================
 5. FINAL REPORT
========================================================================*/

SELECT
    i.InstanceID,

    COALESCE(
        NULLIF(i.InstanceDisplayName, ''),
        NULLIF(i.ServerName, ''),
        i.Instance
    ) AS ServerName,

    i.MachineName,
    i.InstanceName,

    /*
    Дата и час
    */
    c.EventTime AS DateTimeHour,

    /*
    CPU
    */
    c.AvgCPU
        AS AvgCPU_Percent,

    c.MaxCPU
        AS MaxCPU_Percent,

    /*
    RAM
    */
    CAST(
        r.RAMUsedPct
        AS decimal(10,2)
    ) AS RAMUsed_Percent,

    /*
    IOPS
    */
    io.MaxReadIOPS,

    io.MaxWriteIOPS,

    io.MaxIOPS,

    /*
    TRANSACTIONS
    */
    t.TransactionsPerSec,

    /*
    Период отчета
    */
    @DateFrom AS ReportFrom,
    @DateTo   AS ReportTo

FROM CPU_Hourly AS c

INNER JOIN dbo.Instances AS i
    ON i.InstanceID = c.InstanceID

LEFT JOIN RAM_Hourly AS r
    ON r.InstanceID = c.InstanceID
   AND r.SnapshotDate = c.EventTime

LEFT JOIN IOPS_Hourly AS io
    ON io.InstanceID = c.InstanceID
   AND io.SnapshotDate = c.EventTime

LEFT JOIN Transactions_Hourly AS t
    ON t.InstanceID = c.InstanceID
   AND t.SnapshotDate = c.EventTime

WHERE i.IsActive = 1
  AND ISNULL(i.ShowInSummary, 1) = 1

ORDER BY
    ServerName,
    DateTimeHour;