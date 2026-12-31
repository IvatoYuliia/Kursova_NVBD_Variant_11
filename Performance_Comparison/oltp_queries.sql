SET STATISTICS TIME ON;
GO

-- Зріз «Рік × Місто»
;WITH AccByCity AS (
    SELECT
        YEAR(a.accrual_date) AS [Рік],
        ISNULL(l.city, N'N/A') AS [Місто],
        SUM(a.gross_amount) AS GrossAmount,
        SUM(a.net_amount) AS NetAmount,
        COUNT(DISTINCT a.employee_id) AS UniqueEmployees
    FROM dbo.accruals AS a
    OUTER APPLY (
        SELECT TOP 1 asg.department_id
        FROM dbo.employment_history AS h
        INNER JOIN dbo.employee_assignments AS asg
            ON asg.employment_id = h.employment_id
        WHERE h.employee_id = a.employee_id
        ORDER BY
            CASE
                WHEN a.accrual_date >= asg.valid_from
                 AND (asg.valid_to IS NULL OR a.accrual_date <= asg.valid_to) THEN 0
                ELSE 1
            END,
            ABS(DATEDIFF(DAY, asg.valid_from, a.accrual_date))
    ) AS match_asg
    LEFT JOIN dbo.departments AS d
        ON d.department_id = match_asg.department_id
    LEFT JOIN dbo.locations AS l
        ON l.location_id = d.location_id
    GROUP BY YEAR(a.accrual_date), ISNULL(l.city, N'N/A')
),
WtByCity AS (
    SELECT
        YEAR(wt.work_date) AS [Рік],
        l.city AS [Місто],
        SUM(wt.overtime_hours) AS OvertimeHours
    FROM dbo.work_time AS wt
    INNER JOIN dbo.employment_history AS h
        ON h.employee_id = wt.employee_id
    INNER JOIN dbo.employee_assignments AS asg
        ON asg.employment_id = h.employment_id
       AND wt.work_date >= asg.valid_from
       AND (asg.valid_to IS NULL OR wt.work_date <= asg.valid_to)
    INNER JOIN dbo.departments AS d
        ON d.department_id = asg.department_id
    INNER JOIN dbo.locations AS l
        ON l.location_id = d.location_id
    GROUP BY YEAR(wt.work_date), l.city
)
SELECT
    a.[Рік],
    a.[Місто],
    a.GrossAmount,
    a.NetAmount,
    a.UniqueEmployees,
    w.OvertimeHours
FROM AccByCity AS a
LEFT JOIN WtByCity AS w
    ON w.[Рік] = a.[Рік] AND w.[Місто] = a.[Місто]
ORDER BY a.[Рік], a.[Місто];
GO

-- ТОП-10 посад
SELECT TOP 10
    p.position_name AS [Посада],
    SUM(wt.actual_hours) AS ActualHours,
    SUM(wt.overtime_hours) AS OvertimeHours,
    CAST(100.0 * SUM(wt.overtime_hours) / NULLIF(SUM(wt.actual_hours), 0) AS DECIMAL(5,2)) AS OvertimePct
FROM dbo.work_time AS wt
INNER JOIN dbo.employment_history AS h
    ON h.employee_id = wt.employee_id
INNER JOIN dbo.employee_assignments AS asg
    ON asg.employment_id = h.employment_id
   AND wt.work_date >= asg.valid_from
   AND (asg.valid_to IS NULL OR wt.work_date <= asg.valid_to)
INNER JOIN dbo.positions AS p
    ON p.position_id = asg.position_id
GROUP BY p.position_name
ORDER BY OvertimeHours DESC;
GO

-- Time Intelligence за 2025 рік
;WITH Monthly AS (
    SELECT
        YEAR(accrual_date) AS yr,
        MONTH(accrual_date) AS mth,
        SUM(gross_amount) AS GrossAmount
    FROM dbo.accruals
    WHERE YEAR(accrual_date) IN (2024, 2025)
    GROUP BY YEAR(accrual_date), MONTH(accrual_date)
),
WithYoY AS (
    SELECT
        yr,
        mth,
        GrossAmount,
        SUM(GrossAmount) OVER (PARTITION BY yr ORDER BY mth) AS YTD_Gross,
        LAG(GrossAmount, 12) OVER (ORDER BY yr, mth) AS PY_Gross
    FROM Monthly
)
SELECT
    yr AS [Рік],
    mth AS [Місяць],
    GrossAmount,
    YTD_Gross,
    CAST(100.0 * (GrossAmount - PY_Gross) / NULLIF(PY_Gross, 0) AS DECIMAL(6,2)) AS YoY_Pct
FROM WithYoY
WHERE yr = 2025
ORDER BY mth;
GO