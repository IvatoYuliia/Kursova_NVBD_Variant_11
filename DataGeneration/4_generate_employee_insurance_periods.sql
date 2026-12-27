-- Генерація періодів страхового стажу employee_insurance_periods
SET NOCOUNT ON;
SET XACT_ABORT ON;

BEGIN TRY
    BEGIN TRANSACTION;

    IF NOT EXISTS (SELECT 1 FROM dbo.employment_history)
        THROW 50001, N'Таблиця employment_history порожня.', 1;

    IF EXISTS (SELECT 1 FROM dbo.employee_insurance_periods)
        THROW 50002, N'Таблиця employee_insurance_periods вже містить записи.', 1;

    IF EXISTS (
        SELECT 1
        FROM dbo.employment_history a
        INNER JOIN dbo.employment_history b
            ON a.employee_id = b.employee_id
           AND a.employment_id < b.employment_id
           AND a.hire_date <= ISNULL(b.dismissal_date, '99991231')
           AND b.hire_date <= ISNULL(a.dismissal_date, '99991231')
    )
        THROW 50003, N'В employment_history знайдено перетини працевлаштувань одного працівника.', 1;


    -- Тимчасова таблиця для всіх страхових періодів 
    CREATE TABLE #InsurancePeriods
    (
        employee_id INT NOT NULL,
        period_start DATE NOT NULL,
        period_end DATE NULL,
        source_description NVARCHAR(200) NOT NULL
    );

    -- Переносимо всі працевлаштування з нашої компанії
    INSERT INTO #InsurancePeriods
    (
        employee_id,
        period_start,
        period_end,
        source_description
    )
    SELECT
        employee_id,
        hire_date,
        dismissal_date,
        N'Працевлаштування в компанії'
    FROM dbo.employment_history;


    --Генеруємо попередній страховий стаж
    DECLARE
        @employee_id INT,
        @first_hire_date DATE,
        @cutoff_date DATE,
        @next_start DATE,
        @previous_start DATE,
        @previous_end DATE,
        @wanted_count INT,
        @period_no INT,
        @duration_days INT,
        @gap_days INT;

    DECLARE insurance_cursor CURSOR LOCAL FAST_FORWARD FOR
        SELECT
            employee_id,
            MIN(hire_date) AS first_hire_date
        FROM dbo.employment_history
        GROUP BY employee_id;

    OPEN insurance_cursor;

    FETCH NEXT FROM insurance_cursor
    INTO @employee_id, @first_hire_date;

    WHILE @@FETCH_STATUS = 0
    BEGIN
        SET @cutoff_date = DATEADD(YEAR, -10, @first_hire_date);

        -- Випадково від 0 до 3 попередніх працевлаштувань 
        SET @wanted_count =
            ABS(CONVERT(BIGINT, CHECKSUM(@employee_id, N'insurance_count'))) % 4;

        SET @period_no = 1;
        SET @next_start = @first_hire_date;

        WHILE @period_no <= @wanted_count
        BEGIN
            -- Перерва між працевлаштуваннями: 1–5 років 

            SET @gap_days =
                365 + ABS(CONVERT(BIGINT,
                    CHECKSUM(@employee_id, @period_no, N'insurance_gap'))) % 1461;

            -- Тривалість попередньої роботи: приблизно 6 місяців – 5 років 

            SET @duration_days =
                180 + ABS(CONVERT(BIGINT,
                    CHECKSUM(@employee_id, @period_no, N'insurance_duration'))) % 1646;

            SET @previous_end = DATEADD(DAY, -@gap_days, @next_start);

            SET @previous_start =
                DATEADD(DAY, 1 - @duration_days, @previous_end);

            IF @previous_start < @cutoff_date
                BREAK;

            INSERT INTO #InsurancePeriods
            (
                employee_id,
                period_start,
                period_end,
                source_description
            )
            VALUES
            (
                @employee_id,
                @previous_start,
                @previous_end,
                N'Попереднє офіційне працевлаштування'
            );

            SET @next_start = @previous_start;
            SET @period_no += 1;
        END;

        FETCH NEXT FROM insurance_cursor
        INTO @employee_id, @first_hire_date;
    END;

    CLOSE insurance_cursor;
    DEALLOCATE insurance_cursor;


    -- Переносимо результат у постійну таблицю 
    INSERT INTO dbo.employee_insurance_periods
    (
        employee_id,
        period_start,
        period_end,
        source_description
    )
    SELECT
        employee_id,
        period_start,
        period_end,
        source_description
    FROM #InsurancePeriods;

    COMMIT TRANSACTION;

    PRINT N'Страхові періоди успішно згенеровано.';

END TRY
BEGIN CATCH

    IF CURSOR_STATUS('local', 'insurance_cursor') >= 0
        CLOSE insurance_cursor;

    IF CURSOR_STATUS('local', 'insurance_cursor') >= -1
        DEALLOCATE insurance_cursor;

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    PRINT ERROR_MESSAGE();
    THROW;

END CATCH;
GO


SELECT
    source_description,
    COUNT(*) AS periods_count,
    COUNT(DISTINCT employee_id) AS employees_count
FROM dbo.employee_insurance_periods
GROUP BY source_description;
GO

SELECT
    COUNT(*) AS total_periods,
    COUNT(DISTINCT employee_id) AS employees_count,
    MIN(period_start) AS earliest_period,
    MAX(period_start) AS latest_period
FROM dbo.employee_insurance_periods;
GO

SELECT
    a.employee_id,
    a.insurance_period_id AS period_1,
    a.period_start AS start_1,
    a.period_end AS end_1,
    b.insurance_period_id AS period_2,
    b.period_start AS start_2,
    b.period_end AS end_2
FROM dbo.employee_insurance_periods a
INNER JOIN dbo.employee_insurance_periods b
    ON a.employee_id = b.employee_id
   AND a.insurance_period_id < b.insurance_period_id
   AND a.period_start <= ISNULL(b.period_end, '99991231')
   AND b.period_start <= ISNULL(a.period_end, '99991231');
GO

-- Перевірка перетинів страхових періодів 
SELECT
    p1.employee_id,
    p1.insurance_period_id AS period_1_id,
    p1.period_start AS period_1_start,
    p1.period_end AS period_1_end,
    p2.insurance_period_id AS period_2_id,
    p2.period_start AS period_2_start,
    p2.period_end AS period_2_end
FROM dbo.employee_insurance_periods AS p1
INNER JOIN dbo.employee_insurance_periods AS p2
    ON p1.employee_id = p2.employee_id
   AND p1.insurance_period_id < p2.insurance_period_id
WHERE
    (p1.period_end IS NULL OR p2.period_start <= p1.period_end)
    AND
    (p2.period_end IS NULL OR p1.period_start <= p2.period_end);
GO

-- Перевірка точного збігу стажу в компанії з employment_history
SELECT
    p.employee_id,
    p.period_start,
    p.period_end,
    p.source_description
FROM dbo.employee_insurance_periods AS p
WHERE p.source_description = N'Працевлаштування в компанії'
  AND NOT EXISTS (
      SELECT 1
      FROM dbo.employment_history AS eh
      WHERE eh.employee_id = p.employee_id
        AND eh.hire_date = p.period_start
        AND (
            eh.dismissal_date = p.period_end
            OR (
                eh.dismissal_date IS NULL
                AND p.period_end IS NULL
            )
        )
  );
GO

-- Загальна перевірка NULL і некоректних дат 
SELECT
    COUNT(CASE WHEN period_start IS NULL THEN 1 END) AS null_start_dates,
    COUNT(CASE WHEN period_end < period_start THEN 1 END) AS invalid_dates,
    COUNT(CASE
        WHEN source_description = N'Попереднє офіційне працевлаштування'
         AND period_end IS NULL
        THEN 1
    END) AS previous_periods_without_end_date
FROM dbo.employee_insurance_periods;
GO