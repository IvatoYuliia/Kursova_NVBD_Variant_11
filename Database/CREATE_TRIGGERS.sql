USE PayrollDB;
GO

-- Контроль фінансового балансу розподілу платежів
CREATE OR ALTER TRIGGER dbo.trg_payment_allocations_validate_amounts
ON dbo.payment_allocations
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    -- Перевірка: розподілена сума не перевищує суму платежу
    IF EXISTS (
        SELECT 1
        FROM (
            SELECT DISTINCT payment_id
            FROM inserted
        ) AS i
        JOIN dbo.payments AS p
            ON p.payment_id = i.payment_id
        CROSS APPLY (
            SELECT SUM(pa.allocated_amount) AS total_allocated
            FROM dbo.payment_allocations AS pa
            WHERE pa.payment_id = p.payment_id
        ) AS a
        WHERE a.total_allocated > p.amount
    )
    BEGIN
        THROW 50001,
            N'Сума розподілених коштів перевищує суму платежу.',
            1;
    END;

    -- Перевірка: виплати не перевищують суму нарахування
    IF EXISTS (
        SELECT 1
        FROM (
            SELECT DISTINCT accrual_id
            FROM inserted
        ) AS i
        JOIN dbo.accruals AS a
            ON a.accrual_id = i.accrual_id
        CROSS APPLY (
            SELECT SUM(pa.allocated_amount) AS total_allocated
            FROM dbo.payment_allocations AS pa
            WHERE pa.accrual_id = a.accrual_id
        ) AS p
        WHERE p.total_allocated > a.net_amount
    )
    BEGIN
        THROW 50002,
            N'Сума виплат перевищує чисту суму нарахування.',
            1;
    END;
END;
GO

-- Заборона перетину періодів дії заробітних ставок
CREATE OR ALTER TRIGGER dbo.trg_employee_salary_validate_periods
ON dbo.employee_salary
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS (
        SELECT 1
        FROM dbo.employee_salary AS s
        INNER JOIN inserted AS i
            ON s.employment_id = i.employment_id
            AND s.salary_record_id <> i.salary_record_id
        WHERE
            (s.valid_to IS NULL OR i.valid_from <= s.valid_to)
            AND
            (i.valid_to IS NULL OR s.valid_from <= i.valid_to)
    )
    BEGIN
        THROW 50003,
            N'Періоди дії ставок одного працевлаштування не можуть перекриватися.',
            1;
    END;
END;
GO

-- Заборона перетину періодів працевлаштування
CREATE OR ALTER TRIGGER dbo.trg_employment_history_validate_periods
ON dbo.employment_history
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        INNER JOIN dbo.employment_history AS e
            ON e.employee_id = i.employee_id
            AND e.employment_id <> i.employment_id
        WHERE
            i.hire_date <= ISNULL(e.dismissal_date, '99991231')
            AND e.hire_date <= ISNULL(i.dismissal_date, '99991231')
    )
    BEGIN
        THROW 50004,
            N'Періоди працевлаштування одного працівника не можуть перетинатися.',
            1;
    END;
END;
GO

-- Перевірка наявності працевлаштування на період нарахування
CREATE OR ALTER TRIGGER dbo.trg_accruals_validate_employee
ON dbo.accruals
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        WHERE i.period_start IS NOT NULL
          AND NOT EXISTS (
              SELECT 1
              FROM dbo.employment_history AS e
              WHERE e.employee_id = i.employee_id
                AND e.hire_date <= ISNULL(
                    i.period_end,
                    i.period_start
                )
                AND (
                    e.dismissal_date IS NULL
                    OR e.dismissal_date >= i.period_start
                )
          )
    )
    BEGIN
        THROW 50005,
            N'Нарахування неможливе: працівник не мав працевлаштування протягом зазначеного періоду.',
            1;
    END;
END;
GO

-- Валідація періодів нарахування відпускних і лікарняних
CREATE OR ALTER TRIGGER dbo.trg_accruals_validate_period
ON dbo.accruals
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    -- Відпускні: період має збігатися зі схваленою відпусткою
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        WHERE i.accrual_type = N'Відпускні'
          AND (
              i.period_start IS NULL
              OR i.period_end IS NULL
              OR NOT EXISTS (
                  SELECT 1
                  FROM dbo.leaves AS l
                  WHERE l.employee_id = i.employee_id
                    AND l.start_date = i.period_start
                    AND l.end_date = i.period_end
                    AND l.leave_status = N'Схвалено'
              )
          )
    )
    BEGIN
        THROW 50010,
            N'Період нарахування відпускних має збігатися зі схваленою відпусткою працівника.',
            1;
    END;

    -- Лікарняні: кожен день періоду має бути позначений як лікарняний
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        WHERE i.accrual_type = N'Лікарняні'
          AND (
              i.period_start IS NULL
              OR i.period_end IS NULL
              OR (
                  SELECT COUNT(*)
                  FROM dbo.work_time AS w
                  WHERE w.employee_id = i.employee_id
                    AND w.work_date BETWEEN i.period_start AND i.period_end
                    AND w.work_day_type = N'Лікарняний'
              ) <> DATEDIFF(DAY, i.period_start, i.period_end) + 1
          )
    )
    BEGIN
        THROW 50011,
            N'Кожен день періоду нарахування лікарняних має бути позначений як лікарняний у work_time.',
            1;
    END;
END;
GO

-- Перевірка профільної сумісності посади та підрозділу
CREATE OR ALTER TRIGGER dbo.trg_validate_assignment_position_department
ON dbo.employee_assignments
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS (
        SELECT 1
        FROM inserted i
        INNER JOIN dbo.positions p
            ON p.position_id = i.position_id
        INNER JOIN dbo.departments d
            ON d.department_id = i.department_id
        WHERE
            (
                p.position_name IN (
                    N'DevOps Engineer',
                    N'Cloud Engineer'
                )
                AND d.department_name <> N'Cloud & DevOps'
            )
            OR
            (
                p.position_name IN (
                    N'Data Analyst',
                    N'Data Engineer',
                    N'Data Scientist',
                    N'Database Administrator',
                    N'Data Quality Engineer'
                )
                AND d.department_name <> N'Data & AI'
            )
            OR
            (
                p.position_name = N'Business Analyst'
                AND d.department_name <> N'Business Analysis'
            )
            OR
            (
                p.position_name IN (
                    N'HR Manager',
                    N'Recruiter'
                )
                AND d.department_name <> N'Human Resources'
            )
            OR
            (
                p.position_name = N'Resource Manager'
                AND d.department_name <> N'Resource Management'
            )
            OR
            (
                p.position_name IN (
                    N'Accountant',
                    N'Financial Analyst',
                    N'CFO'
                )
                AND d.department_name <> N'Finance & Accounting'
            )
            OR
            (
                p.position_name = N'Legal Counsel'
                AND d.department_name <> N'Legal & Compliance'
            )
            OR
            (
                p.position_name IN (
                    N'Marketing Manager',
                    N'Digital Marketing Specialist',
                    N'PR Specialist'
                )
                AND d.department_name <> N'Marketing & PR'
            )
            OR
            (
                p.position_name IN (
                    N'IT Support Specialist',
                    N'System Administrator'
                )
                AND d.department_name <> N'IT Support'
            )
            OR
            (
                p.position_name IN (
                    N'Software Developer',
                    N'Front-End Developer',
                    N'Back-End Developer',
                    N'Full-Stack Developer',
                    N'Mobile Developer',
                    N'Software Architect',
                    N'CTO',
                    N'UI/UX Designer'
                )
                AND d.department_name <> N'Software Development'
            )
            OR
            (
                p.position_name IN (
                    N'QA Engineer',
                    N'Test Automation Engineer'
                )
                AND d.department_name <> N'Quality Assurance'
            )
            OR
            (
                p.position_name IN (
                    N'Project Manager',
                    N'Product Manager'
                )
                AND d.department_name <> N'Project Management'
            )
            OR
            (
                p.position_name = N'Cybersecurity Specialist'
                AND d.department_name <> N'Cybersecurity'
            )
            OR
            (
                p.position_name IN (
                    N'Sales Manager',
                    N'Business Development Manager'
                )
                AND d.department_name <> N'Sales & Business Development'
            )
            OR
            (
                p.position_name IN (
                    N'Office Manager',
                    N'Facilities & Administrative Specialist',
                    N'Security Guard',
                    N'Cleaner'
                )
                AND d.department_name <> N'Facilities & Office Management'
            )
            OR
            (
                p.position_name IN (
                    N'CEO',
                    N'COO'
                )
                AND d.department_name <> N'Executive Management'
            )
            OR
            (
                p.position_name = N'Department Manager'
                AND d.department_name = N'Executive Management'
            )
    )
    BEGIN
        THROW 50001,
            N'Посада не відповідає вибраному відділу.',
            1;
    END;
END;
GO

-- Валідація періодів страхового стажу працівників
CREATE OR ALTER TRIGGER dbo.trg_insurance_periods_validate_employment
ON dbo.employee_insurance_periods
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    --  Перевірка працевлаштувань у компанії
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        WHERE i.source_description = N'Працевлаштування в компанії'
          AND NOT EXISTS (
              SELECT 1
              FROM dbo.employment_history AS e
              WHERE e.employee_id = i.employee_id
                AND e.hire_date = i.period_start
                AND (
                    e.dismissal_date = i.period_end
                    OR (
                        e.dismissal_date IS NULL
                        AND i.period_end IS NULL
                    )
                )
          )
    )
    BEGIN
        THROW 50012,
            N'Страховий період працевлаштування в компанії має точно збігатися з employment_history.',
            1;
    END;


    -- Перевірка попереднього офіційного працевлаштування 
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        WHERE i.source_description = N'Попереднє офіційне працевлаштування'
          AND (
              i.period_end IS NULL
              OR EXISTS (
                  SELECT 1
                  FROM dbo.employment_history AS e
                  WHERE e.employee_id = i.employee_id
                    AND i.period_start <= ISNULL(e.dismissal_date, '99991231')
                    AND e.hire_date <= i.period_end
              )
          )
    )
    BEGIN
        THROW 50014,
            N'Попередній страховий період не може перетинатися з працевлаштуванням у нашій компанії.',
            1;
    END;


    -- Заборона перетину будь-яких страхових періодів 
    IF EXISTS (
        SELECT 1
        FROM dbo.employee_insurance_periods AS p
        INNER JOIN inserted AS i
            ON p.employee_id = i.employee_id
           AND p.insurance_period_id <> i.insurance_period_id
        WHERE
            (p.period_end IS NULL OR i.period_start <= p.period_end)
            AND
            (i.period_end IS NULL OR p.period_start <= i.period_end)
    )
    BEGIN
        THROW 50013,
            N'Періоди страхового стажу одного працівника не можуть перетинатися.',
            1;
    END;


    --  Перевірка допустимих джерел 
    IF EXISTS (
        SELECT 1
        FROM inserted
        WHERE source_description IS NULL
           OR source_description NOT IN (
               N'Працевлаштування в компанії',
               N'Попереднє офіційне працевлаштування'
           )
    )
    BEGIN
        THROW 50015,
            N'Невідоме джерело страхового стажу.',
            1;
    END;
END;
GO