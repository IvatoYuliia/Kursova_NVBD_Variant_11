-- Генерація виплат dbo.payments та алокацій dbo.payment_allocations

USE PayrollDB;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

BEGIN TRY
    BEGIN TRANSACTION;

	-- Таблиця неоплачених нарахувань
    CREATE TABLE #ToPay (
        accrual_id INT NOT NULL PRIMARY KEY,
        employee_id INT NOT NULL,
        amount DECIMAL(12,2) NOT NULL,
        payment_date DATE NULL,
        payment_type NVARCHAR(50) NOT NULL
    );

	-- Перевірка типів нарахувань
    IF EXISTS (
        SELECT 1
        FROM dbo.accruals AS a
        WHERE a.accrual_type NOT IN (
            N'Основна зарплата',
            N'Зарплата за першу половину місяця',
            N'Бонус',
            N'Відпускні',
            N'Лікарняні',
            N'Декретні виплати'
        )
    )
    BEGIN
        THROW 50001,
            N'Виявлено невідомий тип нарахування.',
            1;
    END;
	
    -- Перевірка чистих сум неоплачених нарахувань
    IF EXISTS (
        SELECT 1
        FROM dbo.accruals AS a
        WHERE NOT EXISTS (
            SELECT 1
            FROM dbo.payment_allocations AS pa
            WHERE pa.accrual_id = a.accrual_id
        )
        AND (
            a.net_amount IS NULL
            OR a.net_amount <= 0
        )
    )
    BEGIN
        THROW 50002,
            N'Є неоплачені нарахування з некоректним net_amount.',
            1;
    END;

 
    -- Визначення дат і типів виплат
    ;WITH UnpaidAccruals AS (
        SELECT
            a.accrual_id,
            a.employee_id,
            a.net_amount,
            a.accrual_type,

            CASE
                -- Аванс: 20-го числа поточного місяця
                WHEN a.accrual_type =
                     N'Зарплата за першу половину місяця'
                THEN DATEFROMPARTS(
                    YEAR(COALESCE(a.period_end, a.accrual_date)),
                    MONTH(COALESCE(a.period_end, a.accrual_date)),
                    20
                )

                -- Основна зарплата та бонус: 5-го числа наступного місяця
                WHEN a.accrual_type IN (
                    N'Основна зарплата',
                    N'Бонус'
                )
                THEN DATEADD(
                    DAY,
                    4,
                    DATEADD(
                        MONTH,
                        1,
                        DATEFROMPARTS(
                            YEAR(COALESCE(a.period_end, a.accrual_date)),
                            MONTH(COALESCE(a.period_end, a.accrual_date)),
                            1
                        )
                    )
                )

                -- Інші нарахування: у день їх створення
                ELSE a.accrual_date
            END AS due_date,

            CASE
                WHEN a.accrual_type IN (
                    N'Основна зарплата',
                    N'Бонус'
                )
                THEN N'Зарплата'

                WHEN a.accrual_type =
                     N'Зарплата за першу половину місяця'
                THEN N'Аванс'

                WHEN a.accrual_type = N'Лікарняні'
                THEN N'Лікарняні'

                WHEN a.accrual_type IN (
                    N'Відпускні',
                    N'Декретні виплати'
                )
                THEN N'Відпускні'
            END AS payment_type

        FROM dbo.accruals AS a
        WHERE NOT EXISTS (
            SELECT 1
            FROM dbo.payment_allocations AS pa
            WHERE pa.accrual_id = a.accrual_id
        )
    )

    INSERT INTO #ToPay (
        accrual_id,
        employee_id,
        amount,
        payment_date,
        payment_type
    )
    SELECT
        u.accrual_id,
        u.employee_id,
        u.net_amount,

        CASE
            -- Для зарплати, бонусу й авансу шукаємо найближчий попередній робочий день
            WHEN u.accrual_type IN (
                N'Зарплата за першу половину місяця',
                N'Основна зарплата',
                N'Бонус'
            )
            THEN wd.work_date

            -- Для інших нарахувань залишаємо дату нарахування
            ELSE u.due_date
        END,

        u.payment_type

    FROM UnpaidAccruals AS u

    OUTER APPLY (
        SELECT TOP (1)
            DATEADD(DAY, -n.day_offset, u.due_date) AS work_date
        FROM (
            SELECT TOP (32)
                ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1
                    AS day_offset
            FROM sys.all_objects AS x
            CROSS JOIN sys.all_objects AS y
        ) AS n
        WHERE dbo.fn_count_workdays(
            DATEADD(DAY, -n.day_offset, u.due_date),
            DATEADD(DAY, -n.day_offset, u.due_date)
        ) = 1
        ORDER BY n.day_offset
    ) AS wd;

    -- Перевірка дат виплат

    IF EXISTS (
        SELECT 1
        FROM #ToPay
        WHERE payment_date IS NULL
    )
    BEGIN
        THROW 50003,
            N'Не вдалося визначити дату виплати для деяких нарахувань.',
            1;
    END;


    -- Групування нарахувань у спільні виплати
    CREATE TABLE #PaymentGroups (
        payment_group_id INT IDENTITY(1,1) PRIMARY KEY,
        employee_id INT NOT NULL,
        payment_date DATE NOT NULL,
        payment_type NVARCHAR(50) NOT NULL,
        amount DECIMAL(12,2) NOT NULL
    );

    INSERT INTO #PaymentGroups (
        employee_id,
        payment_date,
        payment_type,
        amount
    )
    SELECT
        employee_id,
        payment_date,
        payment_type,
        SUM(amount)
    FROM #ToPay
    GROUP BY
        employee_id,
        payment_date,
        payment_type;

    -- Створення виплат
    CREATE TABLE #PaymentMap (
        payment_group_id INT NOT NULL PRIMARY KEY,
        payment_id INT NOT NULL
    );

    MERGE INTO dbo.payments AS target
    USING #PaymentGroups AS source
        ON 1 = 0

    WHEN NOT MATCHED THEN
        INSERT (
            employee_id,
            payment_date,
            amount,
            payment_status,
            payment_reference,
            payment_type
        )
        VALUES (
            source.employee_id,
            CAST(source.payment_date AS DATETIME2(0)),
            source.amount,
            N'Виконано',
            N'PAY-' + CONVERT(NVARCHAR(20), source.payment_group_id),
            source.payment_type
        )

    OUTPUT
        source.payment_group_id,
        inserted.payment_id
    INTO #PaymentMap (
        payment_group_id,
        payment_id
    );

	-- Створення алокацій
	-- Одна виплата може відповідати кільком нарахуванням

    INSERT INTO dbo.payment_allocations (
        payment_id,
        accrual_id,
        allocated_amount
    )
    SELECT
        pm.payment_id,
        tp.accrual_id,
        tp.amount
    FROM #ToPay AS tp
    INNER JOIN #PaymentGroups AS pg
        ON pg.employee_id = tp.employee_id
        AND pg.payment_date = tp.payment_date
        AND pg.payment_type = tp.payment_type
    INNER JOIN #PaymentMap AS pm
        ON pm.payment_group_id = pg.payment_group_id;

   
    IF (
        SELECT COUNT(*)
        FROM #ToPay
    ) <> (
        SELECT COUNT(*)
        FROM dbo.payment_allocations AS pa
        INNER JOIN #ToPay AS tp
            ON tp.accrual_id = pa.accrual_id
    )
    BEGIN
        THROW 50004,
            N'Не для всіх нарахувань створено відповідні алокації.',
            1;
    END;

    IF (
        SELECT SUM(amount)
        FROM #PaymentGroups
    ) <> (
        SELECT SUM(amount)
        FROM #ToPay
    )
    BEGIN
        THROW 50005,
            N'Загальна сума виплат не відповідає сумі нарахувань.',
            1;
    END;

    COMMIT TRANSACTION;

    SELECT
        COUNT(*) AS Створено_виплат,
        SUM(amount) AS Загальна_сума_виплат
    FROM #PaymentGroups;

    SELECT
        p.payment_type AS Тип_виплати,
        p.payment_status AS Статус,
        COUNT(*) AS Кількість_виплат,
        SUM(p.amount) AS Загальна_сума
    FROM dbo.payments AS p
    INNER JOIN #PaymentMap AS pm
        ON pm.payment_id = p.payment_id
    GROUP BY
        p.payment_type,
        p.payment_status
    ORDER BY
        p.payment_type;

    SELECT
        COUNT(*) AS Створено_алокацій,
        SUM(pa.allocated_amount) AS Загальна_сума_алокацій
    FROM dbo.payment_allocations AS pa
    INNER JOIN #PaymentMap AS pm
        ON pm.payment_id = pa.payment_id;

END TRY

BEGIN CATCH

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;

END CATCH;
GO