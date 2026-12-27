-- Генерація початкових заробітних ставок dbo.employee_salary
SET XACT_ABORT ON;
BEGIN TRY
    BEGIN TRANSACTION;

    ;WITH EmploymentData AS
    (
        SELECT
            eh.employment_id,
            eh.hire_date,
            YEAR(eh.hire_date) AS hire_year,
            eh.payment_model,
            p.position_code
        FROM dbo.employment_history eh
        INNER JOIN dbo.positions p
            ON p.position_id = eh.position_id
    ),
    RandomData AS
    (
        SELECT
            e.*,
            r.level_random,
            v.salary_random
        FROM EmploymentData e
        CROSS APPLY
        (
            SELECT
                ABS(CONVERT(BIGINT, CHECKSUM(NEWID()))) % 10000
                / 10000.0 AS level_random
        ) r
        CROSS APPLY
        (
            SELECT
                ABS(CONVERT(BIGINT, CHECKSUM(NEWID()))) % 10000
                / 10000.0 AS salary_random
        ) v
    ),
    SalaryCalculation AS
    (
        SELECT
            r.*,

            CASE
                WHEN r.position_code IN
                (
                    'BACKEND_DEV',
                    'FRONTEND_DEV',
                    'FULLSTACK_DEV',
                    'MOBILE_DEV',
                    'SW_DEV'
                )
                THEN
                    CASE
                        WHEN r.level_random < 0.50 THEN N'Junior'
                        WHEN r.level_random < 0.85 THEN N'Middle'
                        ELSE N'Senior'
                    END
                ELSE N'Other'
            END AS generated_level,

            CASE
                WHEN r.hire_year <= 2020
                    THEN 15600.0
                         + (r.hire_year - 2015) * 1560.0
                ELSE 23400.0
                     + (r.hire_year - 2020) * 2340.0
            END AS junior_base,

            CASE
                WHEN r.hire_year <= 2020
                    THEN 29900.0
                         + (r.hire_year - 2015) * 3120.0
                ELSE 45500.0
                     + (r.hire_year - 2020) * 4420.0
            END AS middle_base,

            CASE
                WHEN r.hire_year <= 2020
                    THEN 46800.0
                         + (r.hire_year - 2015) * 4940.0
                ELSE 71500.0
                     + (r.hire_year - 2020) * 7020.0
            END AS senior_base

        FROM RandomData r
    ),
    FinalSalary AS
    (
        SELECT
            s.*,

            CASE
                WHEN s.generated_level = N'Junior'
                    THEN s.junior_base

                WHEN s.generated_level = N'Middle'
                    THEN s.middle_base

                WHEN s.generated_level = N'Senior'
                    THEN s.senior_base

                ELSE s.junior_base
            END AS base_salary,

            CASE
                WHEN s.generated_level = N'Other'
                    THEN 0.80 + s.salary_random * 0.40
                ELSE 0.90 + s.salary_random * 0.20
            END AS individual_factor,

            CASE s.position_code

                -- Software Development
                WHEN 'BACKEND_DEV' THEN 1.15
                WHEN 'FRONTEND_DEV' THEN 1.10
                WHEN 'FULLSTACK_DEV' THEN 1.20
                WHEN 'MOBILE_DEV' THEN 1.15
                WHEN 'SW_DEV' THEN 1.10
                WHEN 'SW_ARCH' THEN 1.40

                -- Data & AI
                WHEN 'DATA_ENG' THEN 1.20
                WHEN 'DATA_SCI' THEN 1.20
                WHEN 'DATA_ANALYST' THEN 1.00
                WHEN 'DQ_ENG' THEN 1.05
                WHEN 'DBA' THEN 1.10

                -- Cloud & DevOps
                WHEN 'DEVOPS_ENG' THEN 1.25
                WHEN 'CLOUD_ENG' THEN 1.25
                WHEN 'SYS_ADMIN' THEN 0.95

                -- QA
                WHEN 'QA_ENG' THEN 0.95
                WHEN 'TEST_AUTO_ENG' THEN 1.05

                -- Business / Project / Product
                WHEN 'BA' THEN 1.00
                WHEN 'PM' THEN 1.05
                WHEN 'PROD_MGR' THEN 1.20
                WHEN 'DEPT_MGR' THEN 1.35

                -- Cybersecurity
                WHEN 'CYBERSEC' THEN 1.20

                -- Design
                WHEN 'UI_UX_DESIGNER' THEN 0.95

                -- Marketing
                WHEN 'DIGITAL_MKT' THEN 0.90
                WHEN 'PR_SPEC' THEN 0.85
                WHEN 'MKT_MGR' THEN 1.10

                -- Finance
                WHEN 'ACCOUNTANT' THEN 0.85
                WHEN 'FIN_ANALYST' THEN 1.05
                WHEN 'CFO' THEN 2.00

                -- HR
                WHEN 'HR_MGR' THEN 1.00
                WHEN 'RECRUITER' THEN 0.80

                -- Legal
                WHEN 'LEGAL' THEN 1.10

                -- Sales
                WHEN 'SALES_MGR' THEN 1.00
                WHEN 'BD_MGR' THEN 1.05

                -- Support / Operations
                WHEN 'CUST_SUPPORT' THEN 0.75
                WHEN 'IT_SUPPORT' THEN 0.85
                WHEN 'RES_MGR' THEN 0.90
                WHEN 'FAC_ADMIN' THEN 0.85
                WHEN 'OFFICE_MGR' THEN 0.80
                WHEN 'CLEANER' THEN 0.55
                WHEN 'SEC_GUARD' THEN 0.60

                -- Executive Management
                WHEN 'CEO' THEN 2.50
                WHEN 'COO' THEN 2.00
                WHEN 'CTO' THEN 2.50

                ELSE 1.00
            END AS position_factor

        FROM SalaryCalculation s
    )
    INSERT INTO dbo.employee_salary
    (
        employment_id,
        base_wage_rate,
        valid_from,
        valid_to,
        is_active
    )
    SELECT
        employment_id,

        CAST(
            ROUND(
                base_salary
                * position_factor
                * individual_factor
                / CASE
                    WHEN payment_model = N'Погодинна' THEN 160.0
                    ELSE 1.0
                  END,
                2
            )
            AS DECIMAL(12,2)
        ),

        hire_date,
        NULL,
        N'Ні'

    FROM FinalSalary;

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;
END CATCH;
GO

-----------------------------------------

-- Генерація історії підвищень ставок
SET NOCOUNT ON;
SET XACT_ABORT ON;

BEGIN TRY
    BEGIN TRANSACTION;
	-- Перевірка початкових даних
 
    IF (SELECT COUNT(*) FROM dbo.employment_history) <>
       (SELECT COUNT(*) FROM dbo.employee_salary)
    BEGIN
        THROW 50001, N'Кількість записів у employment_history та employee_salary не збігається.', 1;
    END;

    IF EXISTS (
        SELECT eh.employment_id
        FROM dbo.employment_history eh
        LEFT JOIN dbo.employee_salary es
            ON es.employment_id = eh.employment_id
        GROUP BY eh.employment_id
        HAVING COUNT(es.salary_record_id) <> 1
    )
    BEGIN
        THROW 50002, N'Для кожного працевлаштування має бути рівно один початковий запис зарплати.', 1;
    END;

    IF EXISTS (
        SELECT 1
        FROM dbo.employee_salary
        WHERE is_active <> N'Ні'
           OR valid_to IS NOT NULL
    )
    BEGIN
        THROW 50003, N'Початкові записи мають бути неактивними та відкритими.', 1;
    END;

    -- Підготовка даних працівників
    DROP TABLE IF EXISTS #Emp;
    DROP TABLE IF EXISTS #RaiseSchedule;
    DROP TABLE IF EXISTS #Work;
    DROP TABLE IF EXISTS #RaiseResults;

    ;WITH EmployeeBase AS
    (
        SELECT
            eh.employment_id,
            eh.hire_date,
            eh.dismissal_date,
            COALESCE(eh.dismissal_date, CAST(GETDATE() AS DATE)) AS end_date,
            eh.payment_model,
            p.position_code,
            es.base_wage_rate,

            CASE
                WHEN p.position_code = 'BACKEND_DEV' THEN 1.15
                WHEN p.position_code = 'FRONTEND_DEV' THEN 1.10
                WHEN p.position_code = 'FULLSTACK_DEV' THEN 1.20
                WHEN p.position_code = 'MOBILE_DEV' THEN 1.15
                WHEN p.position_code = 'SW_DEV' THEN 1.10
                WHEN p.position_code = 'SW_ARCH' THEN 1.40

                WHEN p.position_code = 'DATA_ENG' THEN 1.20
                WHEN p.position_code = 'DATA_SCI' THEN 1.20
                WHEN p.position_code = 'DATA_ANALYST' THEN 1.00
                WHEN p.position_code = 'DQ_ENG' THEN 1.05
                WHEN p.position_code = 'DBA' THEN 1.10

                WHEN p.position_code = 'DEVOPS_ENG' THEN 1.25
                WHEN p.position_code = 'CLOUD_ENG' THEN 1.25
                WHEN p.position_code = 'SYS_ADMIN' THEN 0.95

                WHEN p.position_code = 'QA_ENG' THEN 0.95
                WHEN p.position_code = 'TEST_AUTO_ENG' THEN 1.05

                WHEN p.position_code = 'BA' THEN 1.00
                WHEN p.position_code = 'PM' THEN 1.05
                WHEN p.position_code = 'PROD_MGR' THEN 1.20
                WHEN p.position_code = 'DEPT_MGR' THEN 1.35

                WHEN p.position_code = 'CYBERSEC' THEN 1.20
                WHEN p.position_code = 'UI_UX_DESIGNER' THEN 0.95

                WHEN p.position_code = 'DIGITAL_MKT' THEN 0.90
                WHEN p.position_code = 'PR_SPEC' THEN 0.85
                WHEN p.position_code = 'MKT_MGR' THEN 1.10

                WHEN p.position_code = 'ACCOUNTANT' THEN 0.85
                WHEN p.position_code = 'FIN_ANALYST' THEN 1.05
                WHEN p.position_code = 'CFO' THEN 2.00

                WHEN p.position_code = 'HR_MGR' THEN 1.00
                WHEN p.position_code = 'RECRUITER' THEN 0.80
                WHEN p.position_code = 'LEGAL' THEN 1.10

                WHEN p.position_code = 'SALES_MGR' THEN 1.00
                WHEN p.position_code = 'BD_MGR' THEN 1.05

                WHEN p.position_code = 'CUST_SUPPORT' THEN 0.75
                WHEN p.position_code = 'IT_SUPPORT' THEN 0.85
                WHEN p.position_code = 'RES_MGR' THEN 0.90
                WHEN p.position_code = 'FAC_ADMIN' THEN 0.85
                WHEN p.position_code = 'OFFICE_MGR' THEN 0.80
                WHEN p.position_code = 'CLEANER' THEN 0.55
                WHEN p.position_code = 'SEC_GUARD' THEN 0.60

                WHEN p.position_code = 'CEO' THEN 2.50
                WHEN p.position_code = 'COO' THEN 2.00
                WHEN p.position_code = 'CTO' THEN 2.50

                ELSE 1.00
            END AS position_factor

        FROM dbo.employment_history eh
        INNER JOIN dbo.positions p
            ON p.position_id = eh.position_id
        INNER JOIN dbo.employee_salary es
            ON es.employment_id = eh.employment_id
    ),
    SalaryGrid AS
    (
        SELECT
            eb.*,

            CASE
                WHEN YEAR(hire_date) <= 2020
                    THEN 15600 + (YEAR(hire_date) - 2015) * 1560
                ELSE 23400 + (YEAR(hire_date) - 2020) * 2340
            END AS junior_base,

            CASE
                WHEN YEAR(hire_date) <= 2020
                    THEN 29900 + (YEAR(hire_date) - 2015) * 3120
                ELSE 45500 + (YEAR(hire_date) - 2020) * 4420
            END AS middle_base,

            CASE
                WHEN YEAR(hire_date) <= 2020
                    THEN 46800 + (YEAR(hire_date) - 2015) * 4940
                ELSE 71500 + (YEAR(hire_date) - 2020) * 7020
            END AS senior_base

        FROM EmployeeBase eb
    ),
    Classified AS
    (
        SELECT
            sg.*,

            sg.base_wage_rate *
                CASE
                    WHEN sg.payment_model = N'Погодинна'
                        THEN 160.0
                    ELSE 1.0
                END / sg.position_factor AS normalized_salary

        FROM SalaryGrid sg
    )
    SELECT
        employment_id,
        hire_date,
        dismissal_date,
        end_date,
        payment_model,
        position_code,
        position_factor,
        base_wage_rate,

        CASE
            WHEN position_code IN
                ('BACKEND_DEV', 'FRONTEND_DEV', 'FULLSTACK_DEV',
                 'MOBILE_DEV', 'SW_DEV')
            THEN
                CASE
                    WHEN normalized_salary < (junior_base + middle_base) / 2.0
                        THEN N'Junior'
                    WHEN normalized_salary < (middle_base + senior_base) / 2.0
                        THEN N'Middle'
                    ELSE N'Senior'
                END
            ELSE N'Other'
        END AS initial_level

    INTO #Emp
    FROM Classified;

    -- Формування дат підвищень
    ;WITH FirstRaise AS
    (
        SELECT
            employment_id,
            end_date,

            CASE
                WHEN end_date > DATEADD(MONTH, 18, hire_date)
                 AND end_date <= DATEADD(YEAR, 3, hire_date)
                    THEN DATEADD(MONTH, 18, hire_date)

                WHEN end_date > DATEADD(YEAR, 3, hire_date)
                    THEN DATEADD(YEAR, 3, hire_date)

                ELSE NULL
            END AS first_raise_date

        FROM #Emp
    ),
    RaiseSchedule AS
    (
        SELECT
            employment_id,
            1 AS raise_no,
            first_raise_date AS raise_date,
            end_date
        FROM FirstRaise
        WHERE first_raise_date IS NOT NULL

        UNION ALL

        SELECT
            employment_id,
            raise_no + 1,

            DATEADD(
                MONTH,
                24 + ABS(CONVERT(BIGINT,
                    CHECKSUM(employment_id, raise_no))) % 12,
                raise_date
            ),

            end_date

        FROM RaiseSchedule
        WHERE DATEADD(
                MONTH,
                24 + ABS(CONVERT(BIGINT,
                    CHECKSUM(employment_id, raise_no))) % 12,
                raise_date
              ) < end_date
    )
    SELECT
        employment_id,
        raise_no,
        raise_date
    INTO #RaiseSchedule
    FROM RaiseSchedule
    OPTION (MAXRECURSION 0);

    -- Початковий стан для розрахунку підвищень
    SELECT
        employment_id,
        base_wage_rate AS current_salary,
        initial_level AS current_level,
        position_code,
        position_factor,
        payment_model
    INTO #Work
    FROM #Emp;


    CREATE TABLE #RaiseResults
    (
        employment_id INT NOT NULL,
        raise_no INT NOT NULL,
        raise_date DATE NOT NULL,
        new_salary DECIMAL(12,2) NOT NULL,
        new_level NVARCHAR(20) NOT NULL,

        PRIMARY KEY (employment_id, raise_no)
    );

    -- Послідовний розрахунок кожного підвищення
    DECLARE @raise_no INT = 1;
    DECLARE @max_raise_no INT;

    SELECT @max_raise_no = ISNULL(MAX(raise_no), 0)
    FROM #RaiseSchedule;


    WHILE @raise_no <= @max_raise_no
    BEGIN

        INSERT INTO #RaiseResults
        (
            employment_id,
            raise_no,
            raise_date,
            new_salary,
            new_level
        )
        SELECT
            w.employment_id,
            rs.raise_no,
            rs.raise_date,

            ROUND(
                CASE
                    WHEN w.current_level = N'Other'
                        THEN w.current_salary * rf.raise_factor

                    ELSE
                        CASE
                            WHEN w.current_salary * rf.raise_factor > grid.target_salary
                                THEN w.current_salary * rf.raise_factor
                            ELSE grid.target_salary
                        END
                END,
                2
            ),

            nl.new_level

        FROM #RaiseSchedule rs
        INNER JOIN #Work w
            ON w.employment_id = rs.employment_id

        CROSS APPLY
        (
            SELECT
                CASE
                    WHEN w.current_level = N'Junior' THEN N'Middle'
                    WHEN w.current_level = N'Middle' THEN N'Senior'
                    WHEN w.current_level = N'Senior' THEN N'Senior'
                    ELSE N'Other'
                END AS new_level
        ) nl

        CROSS APPLY
        (
            SELECT
                CASE
                    WHEN w.current_level = N'Junior'
                        THEN 1.50 +
                            (ABS(CONVERT(BIGINT,
                                CHECKSUM(w.employment_id, rs.raise_no, 101))) % 4001)
                            / 10000.0

                    WHEN w.current_level = N'Middle'
                        THEN 1.30 +
                            (ABS(CONVERT(BIGINT,
                                CHECKSUM(w.employment_id, rs.raise_no, 202))) % 1901)
                            / 10000.0

                    WHEN w.current_level = N'Senior'
                        THEN 1.10 +
                            (ABS(CONVERT(BIGINT,
                                CHECKSUM(w.employment_id, rs.raise_no, 303))) % 1001)
                            / 10000.0

                    ELSE
                        1.08 +
                            (ABS(CONVERT(BIGINT,
                                CHECKSUM(w.employment_id, rs.raise_no, 404))) % 701)
                            / 10000.0
                END AS raise_factor
        ) rf

        CROSS APPLY
        (
            SELECT
                CASE nl.new_level

                    WHEN N'Middle' THEN
                        (
                            CASE
                                WHEN YEAR(rs.raise_date) <= 2020
                                    THEN 29900 + (YEAR(rs.raise_date) - 2015) * 3120
                                ELSE 45500 + (YEAR(rs.raise_date) - 2020) * 4420
                            END
                        ) * w.position_factor
                          / CASE
                                WHEN w.payment_model = N'Погодинна'
                                    THEN 160.0
                                ELSE 1.0
                            END

                    WHEN N'Senior' THEN
                        (
                            CASE
                                WHEN YEAR(rs.raise_date) <= 2020
                                    THEN 46800 + (YEAR(rs.raise_date) - 2015) * 4940
                                ELSE 71500 + (YEAR(rs.raise_date) - 2020) * 7020
                            END
                        ) * w.position_factor
                          / CASE
                                WHEN w.payment_model = N'Погодинна'
                                    THEN 160.0
                                ELSE 1.0
                            END

                    ELSE NULL

                END AS target_salary
        ) grid

        WHERE rs.raise_no = @raise_no;


        UPDATE w
        SET
            w.current_salary = rr.new_salary,
            w.current_level = rr.new_level

        FROM #Work w
        INNER JOIN #RaiseResults rr
            ON rr.employment_id = w.employment_id
           AND rr.raise_no = @raise_no;


        SET @raise_no = @raise_no + 1;

    END;

    SELECT
        raise_no,
        COUNT(*) AS raises_count
    FROM #RaiseSchedule
    GROUP BY raise_no
    ORDER BY raise_no;

    SELECT
        COUNT(*) AS total_raise_records,
        COUNT(DISTINCT employment_id) AS employees_with_raises
    FROM #RaiseResults;

    DECLARE @current_employment_id INT;
    DECLARE @current_raise_no INT;
    DECLARE @current_raise_date DATE;
    DECLARE @current_salary DECIMAL(12,2);

    DECLARE raise_cursor CURSOR LOCAL FAST_FORWARD FOR
    SELECT
        employment_id,
        raise_no,
        raise_date,
        new_salary
    FROM #RaiseResults
    ORDER BY employment_id, raise_no;


    OPEN raise_cursor;

    FETCH NEXT FROM raise_cursor
    INTO
        @current_employment_id,
        @current_raise_no,
        @current_raise_date,
        @current_salary;


    WHILE @@FETCH_STATUS = 0
    BEGIN

        -- Закриваємо попередній запис
        UPDATE dbo.employee_salary
        SET
            valid_to = DATEADD(DAY, -1, @current_raise_date),
            is_active = N'Ні'
        WHERE employment_id = @current_employment_id
          AND valid_to IS NULL;


        -- Відкриваємо новий запис
        INSERT INTO dbo.employee_salary
        (
            employment_id,
            base_wage_rate,
            valid_from,
            valid_to,
            is_active
        )
        VALUES
        (
            @current_employment_id,
            @current_salary,
            @current_raise_date,
            NULL,
            N'Ні'
        );


        FETCH NEXT FROM raise_cursor
        INTO
            @current_employment_id,
            @current_raise_no,
            @current_raise_date,
            @current_salary;

    END;


    CLOSE raise_cursor;
    DEALLOCATE raise_cursor;

	------------------
    UPDATE es
    SET
        es.valid_to =
            CASE
                WHEN eh.dismissal_date IS NOT NULL
                    THEN eh.dismissal_date
                ELSE NULL
            END,

        es.is_active =
            CASE
                WHEN eh.dismissal_date IS NULL
                    THEN N'Так'
                ELSE N'Ні'
            END

    FROM dbo.employee_salary es
    INNER JOIN dbo.employment_history eh
        ON eh.employment_id = es.employment_id
    WHERE es.valid_to IS NULL;

    COMMIT TRANSACTION;

    PRINT N'Історію зарплат успішно сформовано.';

END TRY

BEGIN CATCH

    IF CURSOR_STATUS('local', 'raise_cursor') >= 0
        CLOSE raise_cursor;

    IF CURSOR_STATUS('local', 'raise_cursor') >= -1
        DEALLOCATE raise_cursor;

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    PRINT N'Помилка! Усі зміни скасовано.';
    PRINT ERROR_MESSAGE();

    THROW;

END CATCH;
GO


------------------------------------------------------------

SELECT
    payment_model,
    COUNT(*) AS employees_count
FROM dbo.employment_history
GROUP BY payment_model
ORDER BY payment_model;
GO

SELECT
    COUNT(*) AS total_records,
    COUNT(DISTINCT employment_id) AS employees_count,
    MIN(base_wage_rate) AS min_salary,
    MAX(base_wage_rate) AS max_salary,
    CAST(AVG(base_wage_rate) AS DECIMAL(12,2)) AS avg_salary,
    CAST(
        SUM(base_wage_rate) / COUNT(*)
        AS DECIMAL(12,2)
    ) AS average_salary,
    SUM(CASE WHEN is_active = N'Так' THEN 1 ELSE 0 END) AS active_records,
    SUM(CASE WHEN is_active = N'Ні' THEN 1 ELSE 0 END) AS inactive_records
FROM dbo.employee_salary;
GO

SELECT
    eh.payment_model,
    COUNT(*) AS employees_count,
    CAST(MIN(es.base_wage_rate) AS DECIMAL(12,2)) AS min_salary,
    CAST(MAX(es.base_wage_rate) AS DECIMAL(12,2)) AS max_salary,
    CAST(AVG(es.base_wage_rate) AS DECIMAL(12,2)) AS avg_salary
FROM dbo.employee_salary es
INNER JOIN dbo.employment_history eh
    ON eh.employment_id = es.employment_id
GROUP BY eh.payment_model;
GO


SELECT
    YEAR(eh.hire_date) AS hire_year,
    COUNT(*) AS employees_count,
    CAST(AVG(es.base_wage_rate) AS DECIMAL(12,2)) AS avg_salary,
    CAST(MIN(es.base_wage_rate) AS DECIMAL(12,2)) AS min_salary,
    CAST(MAX(es.base_wage_rate) AS DECIMAL(12,2)) AS max_salary
FROM dbo.employee_salary es
INNER JOIN dbo.employment_history eh
    ON eh.employment_id = es.employment_id
GROUP BY YEAR(eh.hire_date)
ORDER BY hire_year;
GO


-- Загальна кількість записів 
SELECT
    COUNT(*) AS total_salary_records,
    COUNT(DISTINCT employment_id) AS employments_with_salary,
    COUNT(*) - COUNT(DISTINCT employment_id) AS raises_count,
    SUM(CASE WHEN is_active = N'Так' THEN 1 ELSE 0 END) AS active_salary_records,
    SUM(CASE WHEN is_active = N'Ні' THEN 1 ELSE 0 END) AS inactive_salary_records
FROM dbo.employee_salary;
GO

-- Працевлаштування без зарплати або з кількома початковими записами 
SELECT
    eh.employment_id,
    COUNT(es.salary_record_id) AS salary_records
FROM dbo.employment_history eh
LEFT JOIN dbo.employee_salary es
    ON es.employment_id = eh.employment_id
GROUP BY eh.employment_id
HAVING COUNT(es.salary_record_id) = 0;
GO

-- Перетин періодів дії зарплат 
SELECT
    a.employment_id,
    a.salary_record_id AS salary_record_1,
    a.valid_from AS start_1,
    a.valid_to AS end_1,
    b.salary_record_id AS salary_record_2,
    b.valid_from AS start_2,
    b.valid_to AS end_2
FROM dbo.employee_salary a
INNER JOIN dbo.employee_salary b
    ON a.employment_id = b.employment_id
   AND a.salary_record_id < b.salary_record_id
   AND a.valid_from <= ISNULL(b.valid_to, '9999-12-31')
   AND b.valid_from <= ISNULL(a.valid_to, '9999-12-31');
GO

-- Пропуски між періодами зарплат
WITH SalaryHistory AS (
    SELECT
        employment_id,
        salary_record_id,
        valid_from,
        valid_to,
        LAG(valid_to) OVER (
            PARTITION BY employment_id
            ORDER BY valid_from, salary_record_id
        ) AS previous_valid_to
    FROM dbo.employee_salary
)
SELECT *
FROM SalaryHistory
WHERE previous_valid_to IS NOT NULL
  AND DATEADD(DAY, 1, previous_valid_to) <> valid_from;
GO


-- Некоректні суми зарплат 
SELECT *
FROM dbo.employee_salary
WHERE base_wage_rate IS NULL
   OR base_wage_rate <= 0;
GO

SELECT COUNT(*) AS active_employments
FROM dbo.employment_history
WHERE dismissal_date IS NULL;

SELECT COUNT(*) AS active_salary_records
FROM dbo.employee_salary
WHERE is_active = N'Так';

SELECT COUNT(*) AS active_salary_records
FROM dbo.employee_salary
WHERE valid_to IS NULL;

