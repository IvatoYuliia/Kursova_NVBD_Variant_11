USE PayrollDB;
GO

CREATE OR ALTER PROCEDURE dbo.pr_generate_salary_accruals
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @data_cutoff DATE;

    SELECT @data_cutoff = MAX(work_date)
    FROM dbo.work_time;

    IF @data_cutoff IS NULL
    BEGIN
        THROW 50001,
            N'Неможливо створити нарахування: таблиця work_time порожня.',
            1;
    END;

    DECLARE
        @employee_id INT,
        @hire_date DATE,
        @dismissal_date DATE,

        @month_start DATE,
        @period_start DATE,
        @period_end DATE,

        @accrual_date DATE,
        @accrual_type NVARCHAR(50),

        @new_accrual_id INT,
        @created_count INT = 0;

    DECLARE employment_cursor CURSOR LOCAL FAST_FORWARD
    FOR
        SELECT
            employee_id,
            hire_date,
            dismissal_date
        FROM dbo.employment_history
        WHERE hire_date <= @data_cutoff
        ORDER BY employee_id, hire_date;

    OPEN employment_cursor;

    FETCH NEXT FROM employment_cursor
    INTO @employee_id, @hire_date, @dismissal_date;

    WHILE @@FETCH_STATUS = 0
    BEGIN
        SET @month_start =
            DATEFROMPARTS(YEAR(@hire_date), MONTH(@hire_date), 1);

        WHILE @month_start <=
            DATEFROMPARTS(YEAR(@data_cutoff), MONTH(@data_cutoff), 1)
        BEGIN

            -- Перша половина місяця: 1–15 число
            SET @period_start = @month_start;
            SET @period_end = DATEADD(DAY, 14, @month_start);

            SET @accrual_type = N'Зарплата за першу половину місяця';

            IF
                @hire_date <= @period_end
                AND (
                    @dismissal_date IS NULL
                    OR @dismissal_date >= @period_start
                )
            BEGIN
                IF NOT EXISTS (
                    SELECT 1
                    FROM dbo.accruals
                    WHERE employee_id = @employee_id
                      AND accrual_type = @accrual_type
                      AND period_start = @period_start
                      AND period_end = @period_end
                )
                BEGIN
                    -- Дата нарахування: наступний день після періоду
                    SET @accrual_date = DATEADD(DAY, 1, @period_end);

                    -- Перенесення на найближчий наступний робочий день
                    WHILE dbo.fn_count_workdays(
                        @accrual_date,
                        @accrual_date
                    ) = 0
                    BEGIN
                        SET @accrual_date =
                            DATEADD(DAY, 1, @accrual_date);
                    END;

                    SET @new_accrual_id = NULL;

                    EXEC dbo.pr_create_accrual
                        @employee_id = @employee_id,
                        @accrual_date = @accrual_date,
                        @accrual_type = @accrual_type,
                        @period_start = @period_start,
                        @period_end = @period_end,
                        @new_accrual_id = @new_accrual_id OUTPUT;

                    IF @new_accrual_id IS NOT NULL
                        SET @created_count += 1;
                END;
            END;


            -- Друга половина місяця: 16 число – останній день
            SET @period_start = DATEADD(DAY, 15, @month_start);
            SET @period_end = EOMONTH(@month_start);

            SET @accrual_type = N'Основна зарплата';

            IF
                @hire_date <= @period_end
                AND (
                    @dismissal_date IS NULL
                    OR @dismissal_date >= @period_start
                )
            BEGIN
                IF NOT EXISTS (
                    SELECT 1
                    FROM dbo.accruals
                    WHERE employee_id = @employee_id
                      AND accrual_type = @accrual_type
                      AND period_start = @period_start
                      AND period_end = @period_end
                )
                BEGIN
                    -- Дата нарахування: наступний день після періоду
                    SET @accrual_date = DATEADD(DAY, 1, @period_end);

                    -- Перенесення на найближчий наступний робочий день
                    WHILE dbo.fn_count_workdays(
                        @accrual_date,
                        @accrual_date
                    ) = 0
                    BEGIN
                        SET @accrual_date =
                            DATEADD(DAY, 1, @accrual_date);
                    END;

                    SET @new_accrual_id = NULL;

                    EXEC dbo.pr_create_accrual
                        @employee_id = @employee_id,
                        @accrual_date = @accrual_date,
                        @accrual_type = @accrual_type,
                        @period_start = @period_start,
                        @period_end = @period_end,
                        @new_accrual_id = @new_accrual_id OUTPUT;

                    IF @new_accrual_id IS NOT NULL
                        SET @created_count += 1;
                END;
            END;

            SET @month_start = DATEADD(MONTH, 1, @month_start);
        END;

        FETCH NEXT FROM employment_cursor
        INTO @employee_id, @hire_date, @dismissal_date;
    END;

    CLOSE employment_cursor;
    DEALLOCATE employment_cursor;

    SELECT
        @created_count AS created_accruals,
        @data_cutoff AS data_cutoff;
END;
GO

EXEC dbo.pr_generate_salary_accruals;
GO


SELECT
    accrual_type,
    COUNT(*) AS accrual_count
FROM dbo.accruals
GROUP BY accrual_type
ORDER BY accrual_type;
GO

SELECT
    COUNT(*) AS accrual_count,
    MIN(period_start) AS first_period,
    MAX(period_end) AS last_period,
    SUM(gross_amount) AS total_gross,
    SUM(pdfo_amount) AS total_pdfo,
    SUM(military_levy_amount) AS total_military_levy,
    SUM(net_amount) AS total_net
FROM dbo.accruals
WHERE accrual_type IN (
    N'Основна зарплата',
    N'Зарплата за першу половину місяця'
)
GROUP BY accrual_type;
GO

--------------Відпусні----------------------------------

USE PayrollDB;
GO

CREATE OR ALTER PROCEDURE dbo.pr_generate_vacation_accruals
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE
        @leave_id INT,
        @employee_id INT,
        @start_date DATE,
        @end_date DATE,
        @accrual_date DATE,
        @accrual_type NVARCHAR(50) = N'Відпускні',
        @new_accrual_id INT,
        @created_count INT = 0;

    DECLARE leave_cursor CURSOR LOCAL FAST_FORWARD
    FOR
        SELECT
            leave_id,
            employee_id,
            start_date,
            end_date
        FROM dbo.leaves
        WHERE leave_status = N'Схвалено'
          AND leave_type IN (
              N'Щорічна',
              N'Навчальна'
          )
        ORDER BY start_date, employee_id;

    OPEN leave_cursor;

    FETCH NEXT FROM leave_cursor
    INTO @leave_id, @employee_id, @start_date, @end_date;

    WHILE @@FETCH_STATUS = 0
    BEGIN
        -- Перевірка, чи вже існує нарахування за цю відпустку
        IF NOT EXISTS (
            SELECT 1
            FROM dbo.accruals
            WHERE employee_id = @employee_id
              AND accrual_type = @accrual_type
              AND period_start = @start_date
              AND period_end = @end_date
        )
        BEGIN
            -- Дата нарахування: один день перед початком відпустки
            SET @accrual_date = DATEADD(DAY, -1, @start_date);

            -- Перенесення на найближчий попередній робочий день
            WHILE dbo.fn_count_workdays(
                @accrual_date,
                @accrual_date
            ) = 0
            BEGIN
                SET @accrual_date = DATEADD(DAY, -1, @accrual_date);
            END;

            SET @new_accrual_id = NULL;

			BEGIN TRY
				EXEC dbo.pr_create_accrual
					@employee_id = @employee_id,
					@accrual_date = @accrual_date,
					@accrual_type = @accrual_type,
					@period_start = @start_date,
					@period_end = @end_date,
					@new_accrual_id = @new_accrual_id OUTPUT;
			END TRY
			BEGIN CATCH
				SELECT
					@leave_id AS leave_id,
					@employee_id AS employee_id,
					@start_date AS leave_start_date,
					@end_date AS leave_end_date,
					@accrual_date AS accrual_date,
					ERROR_MESSAGE() AS error_message;

				THROW;
			END CATCH;

            IF @new_accrual_id IS NOT NULL
                SET @created_count += 1;
        END;

        FETCH NEXT FROM leave_cursor
        INTO @leave_id, @employee_id, @start_date, @end_date;
    END;

    CLOSE leave_cursor;
    DEALLOCATE leave_cursor;

    SELECT
        @created_count AS created_accruals;
END;
GO

EXEC dbo.pr_generate_vacation_accruals;
GO


SELECT
    COUNT(*) AS vacation_accruals,
    MIN(accrual_date) AS first_accrual_date,
    MAX(accrual_date) AS last_accrual_date,
    SUM(gross_amount) AS total_gross
FROM dbo.accruals
WHERE accrual_type = N'Відпускні';
GO

SELECT
    l.leave_id,
    l.employee_id,
    l.start_date,
    l.end_date,
    p.calc_start,
    p.calc_end,
    COALESCE(SUM(a.gross_amount), 0) AS income_total
FROM dbo.leaves AS l
CROSS APPLY
(
    SELECT
        DATEADD(
            MONTH, -12,
            DATEFROMPARTS(YEAR(l.start_date), MONTH(l.start_date), 1)
        ) AS calc_start,
        DATEADD(
            DAY, -1,
            DATEFROMPARTS(YEAR(l.start_date), MONTH(l.start_date), 1)
        ) AS calc_end
) AS p
LEFT JOIN dbo.accruals AS a
    ON a.employee_id = l.employee_id
   AND COALESCE(a.period_end, a.accrual_date)
       BETWEEN p.calc_start AND p.calc_end
   AND a.accrual_type IN (
       N'Основна зарплата',
       N'Зарплата за першу половину місяця',
       N'Відпускні',
       N'Лікарняні'
   )
WHERE l.leave_status = N'Схвалено'
  AND l.leave_type IN (N'Щорічна', N'Навчальна')
  AND NOT EXISTS
  (
      SELECT 1
      FROM dbo.accruals AS existing
      WHERE existing.employee_id = l.employee_id
        AND existing.accrual_type = N'Відпускні'
        AND existing.period_start = l.start_date
        AND existing.period_end = l.end_date
  )
GROUP BY
    l.leave_id,
    l.employee_id,
    l.start_date,
    l.end_date,
    p.calc_start,
    p.calc_end
HAVING COALESCE(SUM(a.gross_amount), 0) <= 0
ORDER BY l.start_date, l.employee_id;
GO

SELECT
    YEAR(w.work_date) AS work_year,
    COUNT(*) AS total_records,
    SUM(CASE WHEN w.work_day_type = N'Робочий день'
             THEN 1 ELSE 0 END) AS working_days,
    SUM(CASE WHEN w.work_day_type = N'Робочий день'
             AND w.actual_hours = 0
             THEN 1 ELSE 0 END) AS zero_hour_days,
    SUM(w.actual_hours) AS total_hours
FROM dbo.work_time AS w
JOIN dbo.employment_history AS e
    ON e.employee_id = w.employee_id
WHERE e.payment_model = N'Погодинна'
  AND w.work_date BETWEEN e.hire_date
                      AND COALESCE(e.dismissal_date, '2026-10-30')
GROUP BY YEAR(w.work_date)
ORDER BY work_year;
GO

SELECT
    COUNT(*) AS accrual_count,
    MIN(period_start) AS first_period,
    MAX(period_end) AS last_period,
    SUM(gross_amount) AS total_gross,
    SUM(pdfo_amount) AS total_pdfo,
    SUM(military_levy_amount) AS total_military_levy,
    SUM(net_amount) AS total_net
FROM dbo.accruals
WHERE accrual_type IN (
    N'Відпускні'
)
GROUP BY accrual_type;
GO

SELECT COUNT(*) AS annual_leaves_count
FROM dbo.leaves
WHERE leave_type = N'Щорічна'
  AND leave_status = N'Схвалено';
GO


-------------Деkретні ------------------------------------

USE PayrollDB;
GO

CREATE OR ALTER PROCEDURE dbo.pr_generate_maternity_accruals
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE
        @employee_id INT,
        @start_date DATE,
        @end_date DATE,

        @accrual_date DATE,
        @accrual_type NVARCHAR(50) = N'Декретні виплати',

        @new_accrual_id INT,
        @created_count INT = 0;

    -- Вибираємо схвалені декретні відпустки
    DECLARE maternity_cursor CURSOR LOCAL FAST_FORWARD
    FOR
        SELECT
            employee_id,
            start_date,
            end_date
        FROM dbo.leaves
        WHERE leave_status = N'Схвалено'
          AND leave_type = N'Декретна'
        ORDER BY start_date, employee_id;

    OPEN maternity_cursor;

    FETCH NEXT FROM maternity_cursor
    INTO @employee_id, @start_date, @end_date;

    WHILE @@FETCH_STATUS = 0
    BEGIN

        -- Перевірка наявності такого нарахування
        IF NOT EXISTS (
            SELECT 1
            FROM dbo.accruals
            WHERE employee_id = @employee_id
              AND accrual_type = @accrual_type
              AND period_start = @start_date
              AND period_end = @end_date
        )
        BEGIN

            -- Дата нарахування: день перед початком декретної відпустки
            SET @accrual_date = DATEADD(DAY, -1, @start_date);

            -- Якщо вихідний або свято — переносимо назад
            -- до найближчого робочого дня
            WHILE dbo.fn_count_workdays(
                @accrual_date,
                @accrual_date
            ) = 0
            BEGIN
                SET @accrual_date =
                    DATEADD(DAY, -1, @accrual_date);
            END;

            SET @new_accrual_id = NULL;

            EXEC dbo.pr_create_accrual
                @employee_id = @employee_id,
                @accrual_date = @accrual_date,
                @accrual_type = @accrual_type,
                @period_start = @start_date,
                @period_end = @end_date,
                @new_accrual_id = @new_accrual_id OUTPUT;

            IF @new_accrual_id IS NOT NULL
                SET @created_count += 1;
        END;

        FETCH NEXT FROM maternity_cursor
        INTO @employee_id, @start_date, @end_date;
    END;

    CLOSE maternity_cursor;
    DEALLOCATE maternity_cursor;

    SELECT
        @created_count AS created_accruals;
END;
GO

EXEC dbo.pr_generate_maternity_accruals;
GO


-------------Ліkарняні----------------------------------

CREATE OR ALTER PROCEDURE dbo.pr_generate_sick_accruals
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE
        @employee_id INT,
        @period_start DATE,
        @period_end DATE,

        @accrual_date DATE,
        @accrual_type NVARCHAR(50) = N'Лікарняні',

        @new_accrual_id INT,
        @created_count INT = 0;

    -- Об'єднуємо послідовні дні лікарняного в окремі періоди
    DECLARE sick_cursor CURSOR LOCAL FAST_FORWARD
    FOR
        WITH SickDays AS (
            SELECT
                employee_id,
                work_date,
                DATEADD(
                    DAY,
                    -CONVERT(INT, ROW_NUMBER() OVER (
                        PARTITION BY employee_id
                        ORDER BY work_date
                    )),
                    work_date
                ) AS period_group
            FROM dbo.work_time
            WHERE work_day_type = N'Лікарняний'
        ),
        SickPeriods AS (
            SELECT
                employee_id,
                MIN(work_date) AS period_start,
                MAX(work_date) AS period_end
            FROM SickDays
            GROUP BY
                employee_id,
                period_group
        )
        SELECT
            employee_id,
            period_start,
            period_end
        FROM SickPeriods
        ORDER BY
            period_start,
            employee_id;

    OPEN sick_cursor;

    FETCH NEXT FROM sick_cursor
    INTO @employee_id, @period_start, @period_end;

    WHILE @@FETCH_STATUS = 0
    BEGIN

        -- Перевірка, чи вже існує нарахування за цей період
        IF NOT EXISTS (
            SELECT 1
            FROM dbo.accruals
            WHERE employee_id = @employee_id
              AND accrual_type = @accrual_type
              AND period_start = @period_start
              AND period_end = @period_end
        )
        BEGIN

            -- Дата нарахування: наступний день після лікарняного
            SET @accrual_date = DATEADD(DAY, 1, @period_end);

            -- Перенесення на найближчий наступний робочий день
            WHILE dbo.fn_count_workdays(
                @accrual_date,
                @accrual_date
            ) = 0
            BEGIN
                SET @accrual_date =
                    DATEADD(DAY, 1, @accrual_date);
            END;

            SET @new_accrual_id = NULL;

            EXEC dbo.pr_create_accrual
                @employee_id = @employee_id,
                @accrual_date = @accrual_date,
                @accrual_type = @accrual_type,
                @period_start = @period_start,
                @period_end = @period_end,
                @new_accrual_id = @new_accrual_id OUTPUT;

            IF @new_accrual_id IS NOT NULL
                SET @created_count += 1;
        END;

        FETCH NEXT FROM sick_cursor
        INTO @employee_id, @period_start, @period_end;
    END;

    CLOSE sick_cursor;
    DEALLOCATE sick_cursor;

    SELECT
        @created_count AS created_accruals;
END;
GO

EXEC dbo.pr_generate_sick_accruals;
GO

SELECT
    COUNT(*) AS sick_accruals_count
FROM dbo.accruals
WHERE accrual_type = N'Лікарняні';
GO

SELECT
    YEAR(accrual_date) AS accrual_year,
    COUNT(*) AS sick_accruals_count,
    SUM(gross_amount) AS total_gross_amount
FROM dbo.accruals
WHERE accrual_type = N'Лікарняні'
GROUP BY YEAR(accrual_date)
ORDER BY accrual_year;
GO

WITH SickDays AS
(
    SELECT
        employee_id,
        work_date,
        DATEADD(
            DAY,
            -CONVERT(INT, ROW_NUMBER() OVER (
                PARTITION BY employee_id
                ORDER BY work_date
            )),
            work_date
        ) AS period_group
    FROM dbo.work_time
    WHERE work_day_type = N'Лікарняний'
),
SickPeriods AS
(
    SELECT
        employee_id,
        MIN(work_date) AS period_start,
        MAX(work_date) AS period_end
    FROM SickDays
    GROUP BY employee_id, period_group
)
SELECT
    s.employee_id,
    e.first_name,
    e.last_name,
    s.period_start,
    s.period_end,
    COUNT(d.calendar_date) AS insurance_days
FROM SickPeriods s
JOIN dbo.employees e
    ON e.employee_id = s.employee_id
LEFT JOIN dbo.CalendarDates d
    ON d.calendar_date BETWEEN '19000101' AND s.period_start
   AND EXISTS
   (
       SELECT 1
       FROM dbo.employee_insurance_periods ip
       WHERE ip.employee_id = s.employee_id
         AND ip.period_start <= d.calendar_date
         AND (
             ip.period_end IS NULL
             OR ip.period_end >= d.calendar_date
         )
   )
GROUP BY
    s.employee_id,
    e.first_name,
    e.last_name,
    s.period_start,
    s.period_end
ORDER BY insurance_days, s.period_start;
GO


----------Бонуси------------------

SET NOCOUNT ON;

--  План генерації бонусів
DECLARE @BonusPlan TABLE
(
    work_year INT PRIMARY KEY,
    bonus_count INT,
    min_amount DECIMAL(12,2),
    max_amount DECIMAL(12,2)
);

INSERT INTO @BonusPlan
VALUES
(2015, 200, 1000, 3000),
(2016, 250, 1100, 3200),
(2017, 300, 1300, 3500),
(2018, 350, 1500, 3800),
(2019, 375, 1700, 4200),
(2020, 400, 2000, 4700),
(2021, 425, 2300, 5200),
(2022, 450, 2600, 5800),
(2023, 500, 3000, 6500),
(2024, 550, 3500, 7200),
(2025, 650, 4000, 8000),
(2026, 550, 4200, 8500);

-- Тимчасова таблиця для бонусів
CREATE TABLE #BonusQueue
(
    bonus_no INT IDENTITY(1,1) PRIMARY KEY,
    employee_id INT NOT NULL,
    accrual_date DATE NOT NULL,
    bonus_amount DECIMAL(12,2) NOT NULL
);

-- Випадковий вибір працівників, дат і сум
DECLARE
    @year INT,
    @target_count INT,
    @needed INT,
    @min_amount DECIMAL(12,2),
    @max_amount DECIMAL(12,2),
    @year_start DATE,
    @year_end DATE,
    @existing_count INT,
    @inserted_count INT;

DECLARE bonus_year_cursor CURSOR LOCAL FAST_FORWARD
FOR
SELECT work_year, bonus_count, min_amount, max_amount
FROM @BonusPlan
ORDER BY work_year;

OPEN bonus_year_cursor;

FETCH NEXT FROM bonus_year_cursor
INTO @year, @target_count, @min_amount, @max_amount;

WHILE @@FETCH_STATUS = 0
BEGIN
    SET @year_start = DATEFROMPARTS(@year, 1, 1);

    SET @year_end =
        CASE
            WHEN @year = 2026 THEN '20261030'
            ELSE DATEFROMPARTS(@year, 12, 31)
        END;

    -- Скільки бонусів за цей рік уже існує
    SELECT @existing_count = COUNT(*)
    FROM dbo.accruals
    WHERE accrual_type = N'Бонус'
      AND accrual_date >= @year_start
      AND accrual_date <= @year_end;

    -- Додаємо лише відсутню кількість
    SET @needed = @target_count - @existing_count;

    IF @needed > 0
    BEGIN
        ;WITH EligibleEmployees AS
        (
            SELECT
                eh.employee_id,
                eh.hire_date,
                eh.dismissal_date,
                ROW_NUMBER() OVER
                (
                    PARTITION BY eh.employee_id
                    ORDER BY eh.hire_date DESC, eh.employment_id DESC
                ) AS rn
            FROM dbo.employment_history AS eh
            WHERE eh.hire_date <= @year_end
              AND (
                    eh.dismissal_date IS NULL
                    OR eh.dismissal_date >= @year_start
                  )
              AND NOT EXISTS
              (
                  SELECT 1
                  FROM dbo.accruals AS a
                  WHERE a.employee_id = eh.employee_id
                    AND a.accrual_type = N'Бонус'
                    AND a.accrual_date >= @year_start
                    AND a.accrual_date <= @year_end
              )
        )
        INSERT INTO #BonusQueue
        (
            employee_id,
            accrual_date,
            bonus_amount
        )
        SELECT TOP (@needed)
            e.employee_id,
            d.accrual_date,
            CAST(
                @min_amount +
                (
                    ABS(CONVERT(BIGINT, CHECKSUM(NEWID())))
                    % (CONVERT(BIGINT, @max_amount - @min_amount) + 1)
                )
                AS DECIMAL(12,2)
            )
        FROM EligibleEmployees AS e

        CROSS APPLY
        (
            SELECT
                CASE
                    WHEN e.hire_date > @year_start
                        THEN e.hire_date
                    ELSE @year_start
                END AS eligible_from,

                CASE
                    WHEN e.dismissal_date IS NOT NULL
                     AND e.dismissal_date < @year_end
                        THEN e.dismissal_date
                    ELSE @year_end
                END AS eligible_to
        ) AS bounds

        CROSS APPLY
        (
            SELECT DATEADD(
                DAY,
                CONVERT(INT,
                    ABS(CONVERT(BIGINT, CHECKSUM(NEWID())))
                    % (DATEDIFF(DAY, bounds.eligible_from,
                                bounds.eligible_to) + 1)
                ),
                bounds.eligible_from
            ) AS accrual_date
        ) AS d

        WHERE e.rn = 1

        ORDER BY NEWID();

        SET @inserted_count = @@ROWCOUNT;

        IF @inserted_count < @needed
        BEGIN
            THROW 50050,
                N'Недостатньо працівників для генерації запланованої кількості бонусів.',
                1;
        END;
    END;

    FETCH NEXT FROM bonus_year_cursor
    INTO @year, @target_count, @min_amount, @max_amount;
END;

CLOSE bonus_year_cursor;
DEALLOCATE bonus_year_cursor;
-- Створення бонусних нарахувань через процедуру
DECLARE
    @i INT = 1,
    @total INT,
    @employee_id INT,
    @accrual_date DATE,
    @bonus_amount DECIMAL(12,2),
    @new_accrual_id INT;

SELECT @total = COUNT(*)
FROM #BonusQueue;

BEGIN TRY
    BEGIN TRANSACTION;

    WHILE @i <= @total
    BEGIN
        SELECT
            @employee_id = employee_id,
            @accrual_date = accrual_date,
            @bonus_amount = bonus_amount
        FROM #BonusQueue
        WHERE bonus_no = @i;

        EXEC dbo.pr_create_bonus_accrual
            @employee_id = @employee_id,
            @accrual_date = @accrual_date,
            @bonus_amount = @bonus_amount,
            @period_start = NULL,
            @period_end = NULL,
            @new_accrual_id = @new_accrual_id OUTPUT;

        SET @i += 1;
    END;

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;

    THROW;
END CATCH;

SELECT
    YEAR(accrual_date) AS work_year,
    COUNT(*) AS bonuses_count,
    MIN(gross_amount) AS min_bonus,
    MAX(gross_amount) AS max_bonus,
    CAST(AVG(gross_amount) AS DECIMAL(12,2)) AS avg_bonus,
    SUM(gross_amount) AS total_bonus_amount
FROM dbo.accruals
WHERE accrual_type = N'Бонус'
GROUP BY YEAR(accrual_date)
ORDER BY work_year;

DROP TABLE #BonusQueue;
GO
