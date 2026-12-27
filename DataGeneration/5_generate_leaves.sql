-- Генерація відпусток працівників dbo.leaves
USE PayrollDB;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

BEGIN TRY
    BEGIN TRANSACTION;

    DECLARE
        @today DATE = CAST(GETDATE() AS DATE),

        @employee_id INT,
        @birth_date DATE,

        @employment_id INT,
        @employment_start DATE,
        @employment_end DATE,

        @work_year INT,
        @work_start DATE,
        @work_end DATE,
        @min_start DATE,
        @max_start DATE,

        @annual_days INT,
        @duration_days INT,

        @candidate_start DATE,
        @candidate_end DATE,
        @approval_date DATE,
        @approval_limit INT,

        @random BIGINT,
        @span INT,
        @attempt INT,
        @success BIT,

        @maternity_days INT,
        @care_months INT,
        @earliest_maternity_start DATE,
        @latest_maternity_start DATE,
        @maternity_start DATE,
        @maternity_end DATE,
        @care_start DATE,
        @care_end DATE,

        @rule_no INT,
        @leave_type NVARCHAR(50),
        @probability INT,
        @min_months INT,
        @duration_min INT,
        @duration_max INT;

    IF EXISTS (SELECT 1 FROM dbo.leaves)
    BEGIN
        THROW 51000,
            N'Таблиця dbo.leaves вже містить записи. Генерацію скасовано.',
            1;
    END;

    --ДЕКРЕТНІ ТА ВІДПУСТКИ ПО ДОГЛЯДУ ЗА ДИТИНОЮ
     
    DECLARE maternity_cursor CURSOR LOCAL FAST_FORWARD FOR
        SELECT
            employee_id,
            birth_date
        FROM dbo.employees
        WHERE gender = N'Жіноча'
          AND ABS(CONVERT(BIGINT,
                CHECKSUM(employee_id, N'MATERNITY')
              )) % 100 < 10;

    OPEN maternity_cursor;

    FETCH NEXT FROM maternity_cursor
    INTO @employee_id, @birth_date;

    WHILE @@FETCH_STATUS = 0
    BEGIN
        /* 5% випадків — 140 днів, решта — 126 */

        SET @random =
            ABS(CONVERT(BIGINT, CHECKSUM(NEWID())));

        SET @maternity_days =
            CASE
                WHEN @random % 100 < 5 THEN 140
                ELSE 126
            END;


        /* Тривалість догляду: від 6 до 36 місяців */

        SET @random =
            ABS(CONVERT(BIGINT, CHECKSUM(NEWID())));

        SET @care_months =
            CASE CONVERT(INT, @random % 7)
                WHEN 0 THEN 6
                WHEN 1 THEN 12
                WHEN 2 THEN 18
                WHEN 3 THEN 23
                WHEN 4 THEN 24
                WHEN 5 THEN 30
                WHEN 6 THEN 36
            END;


        SET @employment_id = NULL;
        SET @employment_start = NULL;
        SET @employment_end = NULL;

        SET @earliest_maternity_start = NULL;
        SET @latest_maternity_start = NULL;


        /*
          Мінімальний строк роботи перед декретною: 2 місяці після прийняття
          Вік працівниці — не менше 18 років
        */

        SELECT TOP (1)
            @employment_id = eh.employment_id,
            @employment_start = eh.hire_date,
            @employment_end = bound.max_end,

            @earliest_maternity_start =
                limits.earliest_start,

            @latest_maternity_start =
                CASE
                    WHEN limits.latest_start < @today
                    THEN limits.latest_start
                    ELSE @today
                END

        FROM dbo.employment_history AS eh

        CROSS APPLY (
            SELECT
                COALESCE(
                    eh.dismissal_date,
                    DATEADD(YEAR, 4, @today)
                ) AS max_end
        ) AS bound

        CROSS APPLY (
            SELECT
                CASE
                    WHEN DATEADD(YEAR, 18, @birth_date)
                         > DATEADD(MONTH, 2, eh.hire_date)
                    THEN DATEADD(YEAR, 18, @birth_date)
                    ELSE DATEADD(MONTH, 2, eh.hire_date)
                END AS earliest_start,

                DATEADD(
                    DAY,
                    -@maternity_days,
                    DATEADD(
                        MONTH,
                        -@care_months,
                        DATEADD(DAY, 1, bound.max_end)
                    )
                ) AS latest_start
        ) AS limits

        WHERE eh.employee_id = @employee_id
          AND eh.hire_date <= @today
          AND limits.latest_start >= limits.earliest_start
          AND
              CASE
                  WHEN limits.latest_start < @today
                  THEN limits.latest_start
                  ELSE @today
              END >= limits.earliest_start

        ORDER BY NEWID();


        IF @employment_id IS NOT NULL
        BEGIN
            -- Випадкова дата початку декретної
            SET @span =
                DATEDIFF(
                    DAY,
                    @earliest_maternity_start,
                    @latest_maternity_start
                ) + 1;

            SET @random =
                ABS(CONVERT(BIGINT, CHECKSUM(NEWID())));

            SET @maternity_start =
                DATEADD(
                    DAY,
                    CONVERT(INT, @random % @span),
                    @earliest_maternity_start
                );

            SET @maternity_end =
                DATEADD(
                    DAY,
                    @maternity_days - 1,
                    @maternity_start
                );


            -- Відпустка по догляду починається наступного дня
            SET @care_start =
                DATEADD(DAY, 1, @maternity_end);

            SET @care_end =
                DATEADD(
                    DAY,
                    -1,
                    DATEADD(MONTH, @care_months, @care_start)
                );

	        -- Дата підтвердження декретної
            SET @approval_limit =
                CASE
                    WHEN DATEDIFF(
                        DAY,
                        @employment_start,
                        @maternity_start
                    ) > 90
                    THEN 90
                    ELSE DATEDIFF(
                        DAY,
                        @employment_start,
                        @maternity_start
                    )
                END;

            SET @random =
                ABS(CONVERT(BIGINT, CHECKSUM(NEWID())));

            SET @approval_date =
                DATEADD(
                    DAY,
                    -(1 + CONVERT(INT, @random % @approval_limit)),
                    @maternity_start
                );


            INSERT INTO dbo.leaves
            (
                employee_id,
                start_date,
                end_date,
                leave_type,
                approved_date,
                leave_status
            )
            VALUES
            (
                @employee_id,
                @maternity_start,
                @maternity_end,
                N'Декретна',
                @approval_date,
                N'Схвалено'
            );


            -- Дата підтвердження відпустки по догляду
            SET @approval_limit =
                CASE
                    WHEN DATEDIFF(
                        DAY,
                        @employment_start,
                        @care_start
                    ) > 90
                    THEN 90
                    ELSE DATEDIFF(
                        DAY,
                        @employment_start,
                        @care_start
                    )
                END;

            SET @random =
                ABS(CONVERT(BIGINT, CHECKSUM(NEWID())));

            SET @approval_date =
                DATEADD(
                    DAY,
                    -(1 + CONVERT(INT, @random % @approval_limit)),
                    @care_start
                );


            INSERT INTO dbo.leaves
            (
                employee_id,
                start_date,
                end_date,
                leave_type,
                approved_date,
                leave_status
            )
            VALUES
            (
                @employee_id,
                @care_start,
                @care_end,
                N'По догляду за дитиною до 3 років',
                @approval_date,
                N'Схвалено'
            );
        END;


        FETCH NEXT FROM maternity_cursor
        INTO @employee_id, @birth_date;
    END;

    CLOSE maternity_cursor;
    DEALLOCATE maternity_cursor;


    -- ІНШІ ТИПИ ВІДПУСТОК
    DECLARE employment_cursor CURSOR LOCAL FAST_FORWARD FOR
        SELECT
            employment_id,
            employee_id,
            hire_date,
            CASE
                WHEN dismissal_date IS NULL
                     OR dismissal_date > @today
                THEN @today
                ELSE dismissal_date
            END AS effective_end
        FROM dbo.employment_history
        WHERE hire_date <= @today
        ORDER BY employee_id, hire_date;


    OPEN employment_cursor;

    FETCH NEXT FROM employment_cursor
    INTO
        @employment_id,
        @employee_id,
        @employment_start,
        @employment_end;


    WHILE @@FETCH_STATUS = 0
    BEGIN
        /*
          8% працівників умовно відносимо до категорії з трьома дітьми: 34 дні щорічної відпустки
          Для решти — 24 дні
        */

        SET @annual_days =
            CASE
                WHEN ABS(CONVERT(BIGINT,
                    CHECKSUM(@employee_id, N'THREE_CHILDREN')
                )) % 100 < 8
                THEN 34
                ELSE 24
            END;


        SET @work_year = 0;


        WHILE DATEADD(YEAR, @work_year, @employment_start)
              <= @employment_end
        BEGIN
            SET @work_start =
                DATEADD(YEAR, @work_year, @employment_start);

            SET @work_end =
                DATEADD(
                    DAY,
                    -1,
                    DATEADD(
                        YEAR,
                        @work_year + 1,
                        @employment_start
                    )
                );

            IF @work_end > @employment_end
                SET @work_end = @employment_end;

            /*
              Три типи відпусток за правилами:

              1. Щорічна:
                 - імовірність 100%
                 - 24 або 34 дні
                 - у першому році — не раніше ніж через 6 місяців

              2. За власний рахунок:
                 - імовірність 20%
                 - від 1 до 14 днів
                 - у першому році — не раніше ніж через 3 місяці

              3. Навчальна:
                 - імовірність 8%
                 - від 7 до 45 днів
                 - у першому році — не раніше ніж через 2 місяці
            */


            SET @rule_no = 1;

            WHILE @rule_no <= 3
            BEGIN

                IF @rule_no = 1
                BEGIN
                    SET @leave_type = N'Щорічна';
                    SET @probability = 100;
                    SET @min_months = 6;
                    SET @duration_min = @annual_days;
                    SET @duration_max = @annual_days;
                END;

                IF @rule_no = 2
                BEGIN
                    SET @leave_type = N'За власний рахунок';
                    SET @probability = 20;
                    SET @min_months = 3;
                    SET @duration_min = 1;
                    SET @duration_max = 14;
                END;

                IF @rule_no = 3
                BEGIN
                    SET @leave_type = N'Навчальна';
                    SET @probability = 8;
                    SET @min_months = 2;
                    SET @duration_min = 7;
                    SET @duration_max = 45;
                END;


                SET @random =
                    ABS(CONVERT(BIGINT, CHECKSUM(NEWID())));

                IF @random % 100 < @probability
                BEGIN

                    -- Визначаємо тривалість відпустки 
                    IF @duration_min = @duration_max
                    BEGIN
                        SET @duration_days = @duration_min;
                    END
                    ELSE
                    BEGIN
                        SET @duration_days =
                            @duration_min
                            + CONVERT(
                                INT,
                                @random % (
                                    @duration_max - @duration_min + 1
                                )
                            );
                    END;


                    IF @work_year = 0
                    BEGIN
                        SET @min_start =
                            DATEADD(
                                MONTH,
                                @min_months,
                                @employment_start
                            );

                        IF @min_start < DATEADD(DAY, 1, @work_start)
                        BEGIN
                            SET @min_start =
                                DATEADD(DAY, 1, @work_start);
                        END;
                    END
                    ELSE
                    BEGIN
                        SET @min_start =
                            DATEADD(DAY, 1, @work_start);
                    END;


                    -- Остання можлива дата початку
                    SET @max_start =
                        DATEADD(
                            DAY,
                            1 - @duration_days,
                            @work_end
                        );


                    SET @success = 0;
                    SET @attempt = 0;


                    IF @min_start <= @max_start
                    BEGIN
                        WHILE @success = 0 AND @attempt < 100
                        BEGIN
                            SET @attempt += 1;

                            SET @span =
                                DATEDIFF(
                                    DAY,
                                    @min_start,
                                    @max_start
                                ) + 1;

                            SET @random =
                                ABS(CONVERT(BIGINT, CHECKSUM(NEWID())));

                            SET @candidate_start =
                                DATEADD(
                                    DAY,
                                    CONVERT(INT, @random % @span),
                                    @min_start
                                );

                            SET @candidate_end =
                                DATEADD(
                                    DAY,
                                    @duration_days - 1,
                                    @candidate_start
                                );


                            -- Перевірка, що в працівника немає іншої відпустки в цей період

                            IF NOT EXISTS (
                                SELECT 1
                                FROM dbo.leaves AS l
                                WHERE l.employee_id = @employee_id
                                  AND l.start_date <= @candidate_end
                                  AND l.end_date >= @candidate_start
                            )
                            BEGIN

                                -- Дата підтвердження 

                                SET @approval_limit =
                                    CASE
                                        WHEN DATEDIFF(
                                            DAY,
                                            @employment_start,
                                            @candidate_start
                                        ) > 90
                                        THEN 90
                                        ELSE DATEDIFF(
                                            DAY,
                                            @employment_start,
                                            @candidate_start
                                        )
                                    END;

                                SET @random =
                                    ABS(CONVERT(BIGINT,
                                        CHECKSUM(NEWID())));

                                SET @approval_date =
                                    DATEADD(
                                        DAY,
                                        -(
                                            1 + CONVERT(
                                                INT,
                                                @random % @approval_limit
                                            )
                                        ),
                                        @candidate_start
                                    );


                                INSERT INTO dbo.leaves
                                (
                                    employee_id,
                                    start_date,
                                    end_date,
                                    leave_type,
                                    approved_date,
                                    leave_status
                                )
                                VALUES
                                (
                                    @employee_id,
                                    @candidate_start,
                                    @candidate_end,
                                    @leave_type,
                                    @approval_date,
                                    N'Схвалено'
                                );


                                SET @success = 1;
                            END;
                        END;
                    END;
                END;


                SET @rule_no += 1;
            END;


            SET @work_year += 1;
        END;


        FETCH NEXT FROM employment_cursor
        INTO
            @employment_id,
            @employee_id,
            @employment_start,
            @employment_end;
    END;


    CLOSE employment_cursor;
    DEALLOCATE employment_cursor;


    COMMIT TRANSACTION;

    PRINT N'Генерацію відпусток успішно завершено.';

END TRY
BEGIN CATCH

    IF CURSOR_STATUS('local', 'maternity_cursor') >= 0
        CLOSE maternity_cursor;

    IF CURSOR_STATUS('local', 'maternity_cursor') >= -1
        DEALLOCATE maternity_cursor;

    IF CURSOR_STATUS('local', 'employment_cursor') >= 0
        CLOSE employment_cursor;

    IF CURSOR_STATUS('local', 'employment_cursor') >= -1
        DEALLOCATE employment_cursor;

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;

END CATCH;
GO


SELECT
    leave_type,
    COUNT(*) AS leaves_count,
    COUNT(DISTINCT employee_id) AS employees_count,
    MIN(duration_days) AS min_duration_days,
    MAX(duration_days) AS max_duration_days,
    AVG(CAST(duration_days AS DECIMAL(10,2)))
        AS avg_duration_days
FROM dbo.leaves
GROUP BY leave_type
ORDER BY leave_type;


-- Загальна кількість відпусток
SELECT
    COUNT(*) AS total_leaves,
    COUNT(DISTINCT employee_id) AS employees_count,
    COUNT(CASE
        WHEN leave_status = N'Схвалено' THEN 1
    END) AS approved_leaves
FROM dbo.leaves;
GO

SELECT
    l1.employee_id,
    e.first_name,
    e.last_name,

    l1.leave_id AS leave_1_id,
    l1.leave_type AS leave_1_type,
    l1.start_date AS leave_1_start,
    l1.end_date AS leave_1_end,

    l2.leave_id AS leave_2_id,
    l2.leave_type AS leave_2_type,
    l2.start_date AS leave_2_start,
    l2.end_date AS leave_2_end

FROM dbo.leaves AS l1
INNER JOIN dbo.leaves AS l2
    ON l1.employee_id = l2.employee_id
   AND l1.leave_id < l2.leave_id
INNER JOIN dbo.employees AS e
    ON e.employee_id = l1.employee_id
WHERE l1.start_date <= l2.end_date
  AND l2.start_date <= l1.end_date
ORDER BY l1.employee_id, l1.start_date;
GO


SELECT
    l.leave_id,
    l.employee_id,
    l.leave_type,
    l.start_date,
    l.end_date,

    eh.employment_id,
    eh.hire_date,
    eh.dismissal_date
FROM dbo.leaves AS l
LEFT JOIN dbo.employment_history AS eh
    ON eh.employee_id = l.employee_id
   AND l.start_date >= eh.hire_date
   AND l.end_date <= ISNULL(
        eh.dismissal_date,
        '99991231'
   )
WHERE eh.employment_id IS NULL
ORDER BY l.employee_id, l.start_date;
GO


SELECT
    l.leave_id,
    l.employee_id,
    l.leave_type,
    l.start_date,
    l.end_date
FROM dbo.leaves AS l
WHERE NOT EXISTS (
    SELECT 1
    FROM dbo.employment_history AS eh
    WHERE eh.employee_id = l.employee_id
);
GO


SELECT
    leave_id,
    employee_id,
    leave_type,
    start_date,
    end_date,
    approved_date,
    leave_status
FROM dbo.leaves
WHERE leave_status <> N'Схвалено'
   OR approved_date IS NULL
   OR approved_date >= start_date
   OR approved_date < DATEADD(DAY, -90, start_date)
ORDER BY employee_id, start_date;
GO


SELECT
    leave_id,
    employee_id,
    leave_type,
    start_date,
    end_date,
    duration_days
FROM dbo.leaves
WHERE
    duration_days <> DATEDIFF(DAY, start_date, end_date) + 1
    OR duration_days <= 0
    OR (
        leave_type = N'Щорічна'
        AND duration_days NOT IN (24, 34)
    )
    OR (
        leave_type = N'За власний рахунок'
        AND duration_days NOT BETWEEN 1 AND 14
    )
    OR (
        leave_type = N'Навчальна'
        AND duration_days NOT BETWEEN 7 AND 45
    )
ORDER BY employee_id, start_date;
GO

