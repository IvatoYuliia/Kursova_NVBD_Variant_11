USE PayrollDB;
GO

--dbo.work_time
-- Заповнення робочих днів зі статусом «Відпустка»
SET NOCOUNT ON;
SET XACT_ABORT ON;

BEGIN TRY
    BEGIN TRANSACTION;

    DECLARE @date_to DATE = '20261030';

    ;WITH Numbers AS
    (
        SELECT TOP (DATEDIFF(DAY, '20150101', @date_to) + 1)
            ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 AS n
        FROM sys.all_objects AS a
        CROSS JOIN sys.all_objects AS b
    ),
    LeaveDays AS
    (
        SELECT
            l.employee_id,
            DATEADD(DAY, n.n, l.start_date) AS work_date
        FROM dbo.leaves AS l
        INNER JOIN dbo.employment_history AS eh
            ON eh.employee_id = l.employee_id
           AND l.start_date >= eh.hire_date
           AND l.end_date <= ISNULL(
                eh.dismissal_date,
                CONVERT(DATE, '99991231', 112)
           )
        CROSS JOIN Numbers AS n
        WHERE l.leave_status = N'Схвалено'
          AND l.start_date <= @date_to
          AND DATEADD(DAY, n.n, l.start_date)
                <= CASE
                    WHEN l.end_date > @date_to THEN @date_to
                    ELSE l.end_date
                   END
          AND dbo.fn_count_workdays(
                DATEADD(DAY, n.n, l.start_date),
                DATEADD(DAY, n.n, l.start_date)
              ) = 1
    )
    INSERT INTO dbo.work_time
    (
        employee_id,
        work_date,
        actual_hours,
        overtime_hours,
        work_day_type
    )
    SELECT
        ld.employee_id,
        ld.work_date,
        0,
        0,
        N'Відпустка'
    FROM LeaveDays AS ld
    WHERE NOT EXISTS
    (
        SELECT 1
        FROM dbo.work_time AS wt
        WHERE wt.employee_id = ld.employee_id
          AND wt.work_date = ld.work_date
    );

    DECLARE @inserted_rows INT = @@ROWCOUNT;

    COMMIT TRANSACTION;

    SELECT @inserted_rows AS inserted_leave_records;

END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;
END CATCH;
GO


-- Генерація та запис лікарняних у табель
SET NOCOUNT ON;
SET XACT_ABORT ON;

BEGIN TRY
    BEGIN TRANSACTION;

    DECLARE
        @date_to DATE = '20261030',
        @employment_id INT,
        @employee_id INT,
        @hire_date DATE,
        @dismissal_date DATE,
        @employment_end DATE,

        @period_start DATE,
        @period_end DATE,

        @case_count INT,
        @case_number INT,
        @duration INT,
        @candidate_start DATE,
        @candidate_end DATE,
        @attempt INT,

        @inserted_rows INT = 0;

    CREATE TABLE #SickPeriods
    (
        employee_id INT NOT NULL,
        employment_id INT NOT NULL,
        start_date DATE NOT NULL,
        end_date DATE NOT NULL
    );

    DECLARE employment_cursor CURSOR LOCAL FAST_FORWARD FOR
        SELECT
            employment_id,
            employee_id,
            hire_date,
            dismissal_date
        FROM dbo.employment_history
        WHERE hire_date <= @date_to
        ORDER BY employee_id, hire_date;

    OPEN employment_cursor;

    FETCH NEXT FROM employment_cursor
    INTO
        @employment_id,
        @employee_id,
        @hire_date,
        @dismissal_date;

    WHILE @@FETCH_STATUS = 0
    BEGIN
        SET @employment_end =
            CASE
                WHEN @dismissal_date IS NULL
                  OR @dismissal_date > @date_to
                    THEN @date_to
                ELSE @dismissal_date
            END;

        SET @period_start = @hire_date;

        -- Кожен рік працевлаштування окремо
        WHILE @period_start <= @employment_end
        BEGIN
            SET @period_end =
                DATEADD(DAY, -1, DATEADD(YEAR, 1, @period_start));

            IF @period_end > @employment_end
                SET @period_end = @employment_end;

            -- Приблизно 90% ймовірності отримати лікарняний
            IF ABS(CONVERT(BIGINT,
                CHECKSUM(NEWID()))) % 100 < 90
            BEGIN
                -- Один або два випадки
                SET @case_count =
                    1 + ABS(CONVERT(BIGINT,
                        CHECKSUM(NEWID()))) % 2;

                SET @case_number = 1;

                WHILE @case_number <= @case_count
                BEGIN
                    SET @attempt = 0;

                    WHILE @attempt < 100
                    BEGIN
                        SET @attempt += 1;

                        -- Тривалість: 3–10 календарних днів
                        SET @duration =
                            3 + ABS(CONVERT(BIGINT,
                                CHECKSUM(NEWID()))) % 8;

                        IF DATEDIFF(
                            DAY,
                            @period_start,
                            @period_end
                        ) + 1 < @duration
                            BREAK;

                        -- Випадкова дата початку
                        SET @candidate_start =
                            DATEADD(
                                DAY,
                                ABS(CONVERT(BIGINT,
                                    CHECKSUM(NEWID())))
                                % (
                                    DATEDIFF(
                                        DAY,
                                        @period_start,
                                        @period_end
                                    ) - @duration + 2
                                ),
                                @period_start
                            );

                        SET @candidate_end =
                            DATEADD(
                                DAY,
                                @duration - 1,
                                @candidate_start
                            );

                        -- Перевірка перетину з відпустками
                        IF EXISTS
                        (
                            SELECT 1
                            FROM dbo.leaves AS l
                            WHERE l.employee_id = @employee_id
                              AND l.leave_status = N'Схвалено'
                              AND l.start_date <= @candidate_end
                              AND l.end_date >= @candidate_start
                        )
                            CONTINUE;

                        -- Перевірка перетину з лікарняними,
                        -- згенерованими в цьому запуску
                        IF EXISTS
                        (
                            SELECT 1
                            FROM #SickPeriods AS sp
                            WHERE sp.employee_id = @employee_id
                              AND sp.start_date <= @candidate_end
                              AND sp.end_date >= @candidate_start
                        )
                            CONTINUE;

                        -- Захист від повторної генерації
                        IF EXISTS
                        (
                            SELECT 1
                            FROM dbo.work_time AS wt
                            WHERE wt.employee_id = @employee_id
                              AND wt.work_day_type = N'Лікарняний'
                              AND wt.work_date BETWEEN
                                  @candidate_start AND @candidate_end
                        )
                            CONTINUE;

  
                        INSERT INTO #SickPeriods
                        (
                            employee_id,
                            employment_id,
                            start_date,
                            end_date
                        )
                        VALUES
                        (
                            @employee_id,
                            @employment_id,
                            @candidate_start,
                            @candidate_end
                        );

                        BREAK;
                    END;

                    SET @case_number += 1;
                END;
            END;

            SET @period_start = DATEADD(DAY, 1, @period_end);
        END;

        FETCH NEXT FROM employment_cursor
        INTO
            @employment_id,
            @employee_id,
            @hire_date,
            @dismissal_date;
    END;

    CLOSE employment_cursor;
    DEALLOCATE employment_cursor;

    -- Створення записів лише за робочі дні лікарняних
    ;WITH Numbers AS
    (
        SELECT
            ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 AS n
        FROM sys.all_objects AS a
        CROSS JOIN sys.all_objects AS b
    ),
    SickDays AS
    (
        SELECT
            sp.employee_id,
            DATEADD(DAY, n.n, sp.start_date) AS work_date
        FROM #SickPeriods AS sp
        CROSS JOIN Numbers AS n
        WHERE n.n <= DATEDIFF(
            DAY,
            sp.start_date,
            sp.end_date
        )
    )
    INSERT INTO dbo.work_time
    (
        employee_id,
        work_date,
        actual_hours,
        overtime_hours,
        work_day_type
    )
    SELECT
        sd.employee_id,
        sd.work_date,
        0,
        0,
        N'Лікарняний'
    FROM SickDays AS sd
    WHERE dbo.fn_count_workdays(
        sd.work_date,
        sd.work_date
    ) = 1
      AND NOT EXISTS
      (
          SELECT 1
          FROM dbo.work_time AS wt
          WHERE wt.employee_id = sd.employee_id
            AND wt.work_date = sd.work_date
      );

    SET @inserted_rows = @@ROWCOUNT;

    COMMIT TRANSACTION;

    SELECT
        @inserted_rows AS inserted_sick_records,
        (SELECT COUNT(*) FROM #SickPeriods) AS generated_sick_periods,
        (SELECT COUNT(DISTINCT employee_id)
         FROM #SickPeriods) AS employees_with_sick_leave;

    DROP TABLE #SickPeriods;

END TRY
BEGIN CATCH
    IF CURSOR_STATUS('local', 'employment_cursor') >= 0
        CLOSE employment_cursor;

    IF CURSOR_STATUS('local', 'employment_cursor') >= -1
        DEALLOCATE employment_cursor;

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;
END CATCH;
GO

-- Процедура генерації робочих днів
CREATE OR ALTER PROCEDURE dbo.pr_generate_work_time
    @work_year INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE
        @date_from DATE = DATEFROMPARTS(@work_year, 1, 1),
        @date_to DATE,
        @inserted_rows INT;

    SET @date_to =
        CASE
            WHEN @work_year = 2026 THEN '20261030'
            ELSE DATEFROMPARTS(@work_year, 12, 31)
        END;

    BEGIN TRY
        BEGIN TRANSACTION;

        -- Перевіряємо моделі оплати
        IF EXISTS
        (
            SELECT 1
            FROM dbo.employment_history
            WHERE hire_date <= @date_to
              AND (
                    dismissal_date IS NULL
                    OR dismissal_date >= @date_from
                  )
              AND (
                    payment_model IS NULL
                    OR payment_model NOT IN ('Місячна', 'Погодинна')
                  )
        )
        BEGIN
            THROW 51001,
                N'Знайдено невідому модель оплати. Перевір payment_model.',
                1;
        END;

        -- Формуємо календар робочих дат на один рік
        CREATE TABLE #WorkDates
        (
            work_date DATE PRIMARY KEY
        );

        ;WITH Numbers AS
        (
            SELECT TOP (
                DATEDIFF(DAY, @date_from, @date_to) + 1
            )
                ROW_NUMBER() OVER (
                    ORDER BY (SELECT NULL)
                ) - 1 AS n
            FROM sys.all_objects AS a
            CROSS JOIN sys.all_objects AS b
        ),
        Calendar AS
        (
            SELECT DATEADD(DAY, n, @date_from) AS work_date
            FROM Numbers
        )
        INSERT INTO #WorkDates (work_date)
        SELECT work_date
        FROM Calendar
        WHERE dbo.fn_count_workdays(work_date, work_date) = 1;

        -- Генеруємо робочі записи для працівників
        ;WITH EmploymentDays AS
        (
            SELECT
                eh.employment_id,
                eh.employee_id,
                eh.payment_model,
                wd.work_date,
                ROW_NUMBER() OVER
                (
                    PARTITION BY eh.employee_id, wd.work_date
                    ORDER BY eh.hire_date DESC, eh.employment_id DESC
                ) AS rn
            FROM dbo.employment_history AS eh
            INNER JOIN #WorkDates AS wd
                ON wd.work_date >= eh.hire_date
               AND (
                    eh.dismissal_date IS NULL
                    OR wd.work_date <= eh.dismissal_date
               )
        )
        INSERT INTO dbo.work_time
        (
            employee_id,
            work_date,
            actual_hours,
            overtime_hours,
            work_day_type
        )
        SELECT
            ed.employee_id,
            ed.work_date,

            -- Години залежно від моделі оплати
            CASE
                WHEN ed.payment_model = 'Місячна' THEN 8

                WHEN ed.payment_model = 'Погодинна' THEN
                    CASE
                        WHEN rnd.rnd_hours % 100 < 65 THEN 8
                        WHEN rnd.rnd_hours % 100 < 80 THEN 7
                        WHEN rnd.rnd_hours % 100 < 90 THEN 6
                        WHEN rnd.rnd_hours % 100 < 97 THEN 5
                        ELSE 4
                    END
            END,

            -- Понаднормові години приблизно у 5% випадків
            CASE
                WHEN rnd.rnd_overtime % 100 < 5
                    THEN 1 + rnd.rnd_extra % 2
                ELSE 0
            END,

            N'Робочий день'

        FROM EmploymentDays AS ed

        CROSS APPLY
        (
            SELECT
                ABS(CONVERT(BIGINT, CHECKSUM(NEWID()))) AS rnd_hours,
                ABS(CONVERT(BIGINT, CHECKSUM(NEWID()))) AS rnd_overtime,
                ABS(CONVERT(BIGINT, CHECKSUM(NEWID()))) AS rnd_extra
        ) AS rnd

        WHERE ed.rn = 1

          -- Не перезаписуємо відпустки, лікарняні та вже створені робочі дні
          AND NOT EXISTS
          (
              SELECT 1
              FROM dbo.work_time AS wt
              WHERE wt.employee_id = ed.employee_id
                AND wt.work_date = ed.work_date
          );

        SET @inserted_rows = @@ROWCOUNT;

        COMMIT TRANSACTION;

        DROP TABLE #WorkDates;

        SELECT
            @work_year AS generated_year,
            @inserted_rows AS inserted_records;

    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        THROW;
    END CATCH;
END;
GO

-- Виклики процедури для 2015–2026 років
EXEC dbo.pr_generate_work_time @work_year = 2015;
EXEC dbo.pr_generate_work_time @work_year = 2016;
EXEC dbo.pr_generate_work_time @work_year = 2017;
EXEC dbo.pr_generate_work_time @work_year = 2018;
EXEC dbo.pr_generate_work_time @work_year = 2019;
EXEC dbo.pr_generate_work_time @work_year = 2020;
EXEC dbo.pr_generate_work_time @work_year = 2021;
EXEC dbo.pr_generate_work_time @work_year = 2022;
EXEC dbo.pr_generate_work_time @work_year = 2023;
EXEC dbo.pr_generate_work_time @work_year = 2024;
EXEC dbo.pr_generate_work_time @work_year = 2025;
EXEC dbo.pr_generate_work_time @work_year = 2026;
GO

---------------------

SELECT
    COUNT(*) AS total_leave_workdays,
    COUNT(DISTINCT employee_id) AS employees_count,
    MIN(work_date) AS first_date,
    MAX(work_date) AS last_date
FROM dbo.work_time
WHERE work_day_type = N'Відпустка';
GO

SELECT
    YEAR(work_date) AS work_year,
    COUNT(*) AS leave_workdays,
    COUNT(DISTINCT employee_id) AS employees_count
FROM dbo.work_time
WHERE work_day_type = N'Відпустка'
GROUP BY YEAR(work_date)
ORDER BY work_year;
GO

----


SELECT
    COUNT(*) AS sick_workdays,
    COUNT(DISTINCT employee_id) AS employees_count,
    MIN(work_date) AS first_date,
    MAX(work_date) AS last_date
FROM dbo.work_time
WHERE work_day_type = N'Лікарняний';
GO

SELECT
    YEAR(work_date) AS work_year,
    COUNT(*) AS sick_workdays,
    COUNT(DISTINCT employee_id) AS employees_count
FROM dbo.work_time
WHERE work_day_type = N'Лікарняний'
GROUP BY YEAR(work_date)
ORDER BY work_year;
GO

-----


SELECT
    YEAR(work_date) AS work_year,
    COUNT(*) AS work_records,
    COUNT(DISTINCT employee_id) AS employees_count,
    MIN(work_date) AS first_date,
    MAX(work_date) AS last_date
FROM dbo.work_time
WHERE work_day_type = N'Робочий день'
GROUP BY YEAR(work_date)
ORDER BY work_year;
GO

SELECT
    YEAR(work_date) AS work_year,
    COUNT(*) AS work_records,
    COUNT(DISTINCT employee_id) AS employees_count,
    MIN(work_date) AS first_date,
    MAX(work_date) AS last_date
FROM dbo.work_time
GROUP BY YEAR(work_date)
ORDER BY work_year;
GO

SELECT
    YEAR(work_date) AS work_year,

    SUM(CASE
        WHEN work_day_type = N'Робочий день' THEN 1
        ELSE 0
    END) AS work_days,

    SUM(CASE
        WHEN work_day_type = N'Лікарняний' THEN 1
        ELSE 0
    END) AS sick_days,

    SUM(CASE
        WHEN work_day_type = N'Відпустка' THEN 1
        ELSE 0
    END) AS vacation_days,

    COUNT(*) AS total_records

FROM dbo.work_time
GROUP BY YEAR(work_date)
ORDER BY work_year;
GO

SELECT
    COUNT(DISTINCT employee_id) AS employees_count,
    COUNT(*) AS total_records,
    MIN(work_date) AS first_work_date,
    MAX(work_date) AS last_work_date,
    SUM(actual_hours) AS total_actual_hours,
    SUM(overtime_hours) AS total_overtime_hours
FROM dbo.work_time
WHERE work_date >= '20150101'
  AND work_date <= '20151231'
  AND work_day_type = N'Робочий день';
GO


SELECT
    COUNT(DISTINCT employee_id) AS employees_count,
    COUNT(*) AS employment_records
FROM dbo.employment_history
WHERE hire_date <= '20151231'
  AND (
        dismissal_date IS NULL
        OR dismissal_date >= '20150101'
      );

	  SELECT
    SUM(
        DATEDIFF(
            DAY,
            CASE
                WHEN hire_date < '20150101' THEN '20150101'
                ELSE hire_date
            END,
            DATEADD(
                DAY,
                1,
                CASE
                    WHEN dismissal_date IS NULL
                      OR dismissal_date > '20151231'
                        THEN '20151231'
                    ELSE dismissal_date
                END
            )
        )
    ) AS total_employment_days_2015
FROM dbo.employment_history
WHERE hire_date <= '20151231'
  AND (
        dismissal_date IS NULL
        OR dismissal_date >= '20150101'
      );
GO

SELECT
    SUM(
        dbo.fn_count_workdays(
            CASE
                WHEN hire_date < '20150101'
                    THEN '20150101'
                ELSE hire_date
            END,
            CASE
                WHEN dismissal_date IS NULL
                  OR dismissal_date > '20151231'
                    THEN '20151231'
                ELSE dismissal_date
            END
        )
    ) AS expected_workdays_2015
FROM dbo.employment_history
WHERE hire_date <= '20151231'
  AND (
        dismissal_date IS NULL
        OR dismissal_date >= '20150101'
      );
GO

SELECT
    work_day_type,
    COUNT(*) AS records_count,
    COUNT(DISTINCT employee_id) AS employees_count
FROM dbo.work_time
WHERE work_date >= '20150101'
  AND work_date < '20160101'
GROUP BY work_day_type
ORDER BY work_day_type;
GO

