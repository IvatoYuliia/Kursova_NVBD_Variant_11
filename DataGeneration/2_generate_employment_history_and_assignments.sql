-- Первинний розподіл посад у dbo.employment_history
SET NOCOUNT ON;
SET XACT_ABORT ON;

BEGIN TRY
    BEGIN TRANSACTION;
    -- Відбираємо Department Manager
    CREATE TABLE #ManagerAssignments (
        employment_id INT PRIMARY KEY,
        position_code VARCHAR(30)
    );

    INSERT INTO #ManagerAssignments (employment_id, position_code)
    SELECT employment_id, 'DEPT_MGR'
    FROM (
        SELECT TOP (90) employment_id
        FROM dbo.employment_history
        WHERE dismissal_date IS NULL
        ORDER BY NEWID()
    ) AS ActiveManagers

    UNION ALL

    SELECT employment_id, 'DEPT_MGR'
    FROM (
        SELECT TOP (90) employment_id
        FROM dbo.employment_history
        WHERE dismissal_date IS NOT NULL
        ORDER BY NEWID()
    ) AS FormerManagers;

    IF (SELECT COUNT(*) FROM #ManagerAssignments) <> 180
        THROW 50003, N'Недостатньо активних або звільнених працівників для призначення 180 Department Manager.', 1;

    UPDATE eh
    SET eh.position_id = p.position_id
    FROM dbo.employment_history eh
    INNER JOIN #ManagerAssignments ma
        ON ma.employment_id = eh.employment_id
    INNER JOIN dbo.positions p
        ON p.position_code = ma.position_code;

    -- Кількість працівників за всіма іншими посадами
    CREATE TABLE #RoleCounts (
        sort_order INT IDENTITY(1,1),
        position_code VARCHAR(30),
        employee_count INT
    );

    INSERT INTO #RoleCounts (position_code, employee_count)
    VALUES
    -- Development & Engineering: 6 500
    ('BACKEND_DEV', 1897),
    ('FRONTEND_DEV', 1303),
    ('FULLSTACK_DEV', 797),
    ('MOBILE_DEV', 653),
    ('SW_DEV', 386),
    ('SW_ARCH', 97),
    ('DATA_ENG', 347),
    ('DATA_SCI', 253),
    ('DATA_ANALYST', 198),
    ('DBA', 103),
    ('DEVOPS_ENG', 247),
    ('CLOUD_ENG', 101),
    ('CYBERSEC', 18),
    ('DQ_ENG', 100),

    -- QA & Testing: 758
    ('QA_ENG', 453),
    ('TEST_AUTO_ENG', 305),

    -- Product / Project Management: 867
    ('PM', 365),
    ('PROD_MGR', 251),
    ('BA', 251),

    -- Design: 433
    ('UI_UX_DESIGNER', 433),

    -- Sales & Marketing: 1 083
    ('SALES_MGR', 330),
    ('BD_MGR', 250),
    ('MKT_MGR', 170),
    ('DIGITAL_MKT', 230),
    ('PR_SPEC', 103),

    -- Support & Operations: 542
    ('CUST_SUPPORT', 250),
    ('IT_SUPPORT', 150),
    ('SYS_ADMIN', 142),

    -- Administration & Back-office: 651
    ('HR_MGR', 45),
    ('RECRUITER', 70),
    ('RES_MGR', 45),
    ('ACCOUNTANT', 52),
    ('FIN_ANALYST', 28),
    ('LEGAL', 40),
    ('OFFICE_MGR', 35),
    ('FAC_ADMIN', 55),
    ('SEC_GUARD', 45),
    ('CLEANER', 52),
    ('CEO', 1),
    ('COO', 1),
    ('CFO', 1),
    ('CTO', 1);

    IF (SELECT SUM(employee_count) FROM #RoleCounts) <> 10654
        THROW 50004, N'Сума розподілу інших посад не дорівнює 10654.', 1;

    -- Випадково розподіляємо решту працівників
    ;WITH RankedEmployees AS (
        SELECT
            employment_id,
            ROW_NUMBER() OVER (ORDER BY NEWID()) AS rn
        FROM dbo.employment_history
        WHERE employment_id NOT IN (
            SELECT employment_id
            FROM #ManagerAssignments
        )
    ),
    PositionRanges AS (
        SELECT
            position_code,
            employee_count,
            SUM(employee_count) OVER (
                ORDER BY sort_order
                ROWS UNBOUNDED PRECEDING
            ) AS end_rn
        FROM #RoleCounts
    ),
    FinalRanges AS (
        SELECT
            position_code,
            end_rn - employee_count + 1 AS start_rn,
            end_rn
        FROM PositionRanges
    )
    UPDATE eh
    SET eh.position_id = p.position_id
    FROM dbo.employment_history eh
    INNER JOIN RankedEmployees re
        ON re.employment_id = eh.employment_id
    INNER JOIN FinalRanges fr
        ON re.rn BETWEEN fr.start_rn AND fr.end_rn
    INNER JOIN dbo.positions p
        ON p.position_code = fr.position_code;


    IF EXISTS (
        SELECT 1
        FROM dbo.employment_history
        WHERE position_id IS NULL
    )
        THROW 50005, N'Є працівники без призначеної посади.', 1;

    COMMIT TRANSACTION;

    PRINT N'Посади успішно призначено.';

END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;
END CATCH;
GO

SELECT
    eh.employment_id,
	eh.dismissal_date,
    p.position_name,
    p.position_code,
    d.department_id,
    d.department_name,
    d.department_code,
    l.city
FROM dbo.employment_history eh
INNER JOIN dbo.positions p
    ON p.position_id = eh.position_id
LEFT JOIN dbo.departments d
    ON d.department_id = eh.department_id
LEFT JOIN dbo.locations l
    ON l.location_id = d.location_id
WHERE
    d.department_id IS NULL

    OR (p.position_code IN ('DEVOPS_ENG', 'CLOUD_ENG')
        AND d.department_name <> N'Cloud & DevOps')

    OR (p.position_code IN ('DATA_ANALYST', 'DATA_ENG', 'DATA_SCI', 'DBA', 'DQ_ENG')
        AND d.department_name <> N'Data & AI')

    OR (p.position_code = 'BA'
        AND d.department_name <> N'Business Analysis')

    OR (p.position_code IN ('HR_MGR', 'RECRUITER')
        AND d.department_name <> N'Human Resources')

    OR (p.position_code = 'RES_MGR'
        AND d.department_name <> N'Resource Management')

    OR (p.position_code IN ('ACCOUNTANT', 'FIN_ANALYST')
        AND d.department_name <> N'Finance & Accounting')

    OR (p.position_code = 'LEGAL'
        AND d.department_name <> N'Legal & Compliance')

    OR (p.position_code IN ('MKT_MGR', 'DIGITAL_MKT', 'PR_SPEC')
        AND d.department_name <> N'Marketing & PR')

    OR (p.position_code IN ('IT_SUPPORT', 'SYS_ADMIN')
        AND d.department_name <> N'IT Support')

    OR (p.position_code IN (
        'SW_ARCH', 'SW_DEV', 'FRONTEND_DEV',
        'BACKEND_DEV', 'FULLSTACK_DEV', 'MOBILE_DEV',
        'UI_UX_DESIGNER'
    ) AND d.department_name <> N'Software Development')

    OR (p.position_code IN ('QA_ENG', 'TEST_AUTO_ENG')
        AND d.department_name <> N'Quality Assurance')

    OR (p.position_code IN ('PM', 'PROD_MGR')
        AND d.department_name <> N'Project Management')

    OR (p.position_code = 'CYBERSEC'
        AND d.department_name <> N'Cybersecurity')

    OR (p.position_code IN ('SALES_MGR', 'BD_MGR', 'CUST_SUPPORT')
        AND d.department_name <> N'Sales & Business Development')

    OR (p.position_code IN ('OFFICE_MGR', 'FAC_ADMIN', 'SEC_GUARD', 'CLEANER')
        AND d.department_name <> N'Facilities & Office Management')

    OR (p.position_code IN ('CEO', 'COO', 'CTO', 'CFO')
        AND d.department_name <> N'Executive Management')

    OR (p.position_code = 'DEPT_MGR'
        AND d.department_name = N'Executive Management')

ORDER BY
    p.position_code,
    l.city;
GO

SELECT
    COUNT(*) AS total_active_managers,
    COUNT(DISTINCT eh.department_id) AS departments_with_managers,
    SUM(CASE
        WHEN d.department_name = N'Executive Management' THEN 1
        ELSE 0
    END) AS managers_in_exec
FROM dbo.employment_history eh
JOIN dbo.positions p
    ON p.position_id = eh.position_id
JOIN dbo.departments d
    ON d.department_id = eh.department_id
WHERE p.position_code = 'DEPT_MGR'
  AND eh.dismissal_date IS NULL;
GO


-----------------------------------
-- Наповнення історії призначень dbo.employee_assignments
INSERT INTO dbo.employee_assignments (
    employment_id,
    department_id,
    position_id,
    valid_from,
    valid_to,
    is_active
)
SELECT
    eh.employment_id,
    eh.department_id,
    eh.position_id,
    eh.hire_date,
    eh.dismissal_date,
    CASE
        WHEN eh.dismissal_date IS NULL THEN N'Так'
        ELSE N'Ні'
    END AS is_active
FROM dbo.employment_history eh;
GO

SELECT
    (SELECT COUNT(*) FROM dbo.employment_history)   AS employment_rows,
    (SELECT COUNT(*) FROM dbo.employee_assignments) AS assignment_rows;
GO

-- Генерація історичних переведень і підвищень
SET NOCOUNT ON;

DECLARE @CareerPaths TABLE (
    old_pos_name  NVARCHAR(100) NOT NULL PRIMARY KEY,
    new_pos_name  NVARCHAR(100) NOT NULL,
    new_dept_name NVARCHAR(100) NOT NULL,
    max_people    INT NOT NULL
);

INSERT INTO @CareerPaths (old_pos_name, new_pos_name, new_dept_name, max_people)
VALUES
    (N'Software Developer',           N'Back-End Developer',           N'Software Development',         2),
    (N'Front-End Developer',          N'Full-Stack Developer',         N'Software Development',         1),
    (N'Back-End Developer',           N'Software Architect',           N'Software Development',         1),
    (N'QA Engineer',                  N'Test Automation Engineer',     N'Quality Assurance',            2),
    (N'Data Quality Engineer',        N'Data Engineer',                N'Data & AI',                    1),
    (N'Data Analyst',                 N'Data Scientist',               N'Data & AI',                    1),
    (N'IT Support Specialist',        N'System Administrator',         N'IT Support',                   1),
    (N'DevOps Engineer',              N'Cloud Engineer',               N'Cloud & DevOps',               1),
    (N'Recruiter',                    N'HR Manager',                   N'Human Resources',              1),
    (N'Accountant',                   N'Financial Analyst',            N'Finance & Accounting',         1),
    (N'Digital Marketing Specialist', N'Marketing Manager',            N'Marketing & PR',               1),
    (N'Sales Manager',                N'Business Development Manager', N'Sales & Business Development', 1),
    (N'System Administrator',         N'DevOps Engineer',              N'Cloud & DevOps',               1),
    (N'Business Analyst',             N'Product Manager',              N'Project Management',           1);

DECLARE @Selected TABLE (
    assignment_id     INT NOT NULL,
    employment_id     INT NOT NULL,
    employee_id       INT NOT NULL,
    old_department_id INT NOT NULL,
    old_position_id   INT NOT NULL,
    new_department_id INT NOT NULL,
    new_position_id   INT NOT NULL,
    old_valid_from    DATE NOT NULL,
    old_valid_to      DATE NULL,
    old_is_active     NVARCHAR(3) NOT NULL,
    change_date       DATE NOT NULL,
    prev_rate         DECIMAL(12,2) NOT NULL,
    new_rate          DECIMAL(12,2) NOT NULL
);

WITH SingleAssignment AS (
    SELECT employment_id
    FROM dbo.employee_assignments
    GROUP BY employment_id
    HAVING COUNT(*) = 1
),
SalaryWithPrev AS (
    SELECT
        es.employment_id,
        es.valid_from AS change_date,
        es.base_wage_rate AS new_rate,
        LAG(es.base_wage_rate) OVER (
            PARTITION BY es.employment_id
            ORDER BY es.valid_from ASC, es.salary_record_id ASC
        ) AS prev_rate
    FROM dbo.employee_salary es
),
SalaryRaises AS (
    SELECT
        ea.assignment_id,
        ea.employment_id,
        eh.employee_id,
        ea.department_id AS old_department_id,
        ea.position_id   AS old_position_id,
        ea.valid_from    AS old_valid_from,
        ea.valid_to      AS old_valid_to,
        ea.is_active     AS old_is_active,
        sp.change_date,
        sp.prev_rate,
        sp.new_rate,
        ROW_NUMBER() OVER (
            PARTITION BY ea.employment_id
            ORDER BY (sp.new_rate - sp.prev_rate) DESC, sp.change_date DESC
        ) AS rn_raise
    FROM dbo.employee_assignments ea
    INNER JOIN SingleAssignment sa
        ON sa.employment_id = ea.employment_id
    INNER JOIN dbo.employment_history eh
        ON eh.employment_id = ea.employment_id
    INNER JOIN SalaryWithPrev sp
        ON sp.employment_id = ea.employment_id
       AND sp.prev_rate IS NOT NULL
       AND sp.new_rate > sp.prev_rate
       AND DATEDIFF(DAY, ea.valid_from, sp.change_date) >= 30
       AND (ea.valid_to IS NULL OR DATEDIFF(DAY, sp.change_date, ea.valid_to) >= 30)
),
RankedCandidates AS (
    SELECT
        sr.assignment_id,
        sr.employment_id,
        sr.employee_id,
        sr.old_department_id,
        sr.old_position_id,
        CASE
            WHEN d_old.department_name = cp.new_dept_name THEN sr.old_department_id
            ELSE d_new.department_id
        END AS new_department_id,
        p_new.position_id AS new_position_id,
        sr.old_valid_from,
        sr.old_valid_to,
        sr.old_is_active,
        sr.change_date,
        sr.prev_rate,
        sr.new_rate,
        cp.max_people,
        ROW_NUMBER() OVER (
            PARTITION BY cp.old_pos_name
            ORDER BY (sr.new_rate - sr.prev_rate) DESC, sr.employment_id ASC
        ) AS rn_path
    FROM SalaryRaises sr
    INNER JOIN dbo.positions p_old
        ON p_old.position_id = sr.old_position_id
    INNER JOIN dbo.departments d_old
        ON d_old.department_id = sr.old_department_id
    INNER JOIN @CareerPaths cp
        ON cp.old_pos_name = p_old.position_name
    OUTER APPLY (
        SELECT TOP 1 p.position_id
        FROM dbo.positions p
        WHERE p.position_name = cp.new_pos_name
        ORDER BY p.position_id
    ) p_new
    OUTER APPLY (
        SELECT TOP 1 d.department_id
        FROM dbo.departments d
        WHERE d.department_name = cp.new_dept_name
        ORDER BY CASE WHEN d.location_id = d_old.location_id THEN 0 ELSE 1 END, d.department_id
    ) d_new
    WHERE sr.rn_raise = 1
      AND p_new.position_id IS NOT NULL
      AND (d_old.department_name = cp.new_dept_name OR d_new.department_id IS NOT NULL)
)
INSERT INTO @Selected (
    assignment_id, employment_id, employee_id,
    old_department_id, old_position_id,
    new_department_id, new_position_id,
    old_valid_from, old_valid_to, old_is_active,
    change_date, prev_rate, new_rate
)
SELECT
    assignment_id, employment_id, employee_id,
    old_department_id, old_position_id,
    new_department_id, new_position_id,
    old_valid_from, old_valid_to, old_is_active,
    change_date, prev_rate, new_rate
FROM RankedCandidates
WHERE rn_path <= max_people;

BEGIN TRY
    BEGIN TRANSACTION;

    -- Закриваємо попереднє призначення днем перед підвищенням
    UPDATE ea
    SET
        ea.valid_to  = DATEADD(DAY, -1, s.change_date),
        ea.is_active = N'Ні'
    FROM dbo.employee_assignments ea
    INNER JOIN @Selected s
        ON s.assignment_id = ea.assignment_id;

    -- Додаємо нове призначення з дати підвищення ставки
    INSERT INTO dbo.employee_assignments (
        employment_id,
        department_id,
        position_id,
        valid_from,
        valid_to,
        is_active
    )
    SELECT
        s.employment_id,
        s.new_department_id,
        s.new_position_id,
        s.change_date,
        s.old_valid_to,
        s.old_is_active
    FROM @Selected s;

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO

SELECT
    e.employee_id,
    e.last_name + N' ' + e.first_name AS employee_name,
    d_old.department_name AS old_department,
    p_old.position_name   AS old_position,
    N'→'                  AS [move],
    d_new.department_name AS new_department,
    p_new.position_name   AS new_position,
    s.change_date,
    s.prev_rate,
    s.new_rate
FROM @Selected s
INNER JOIN dbo.employees e       ON e.employee_id    = s.employee_id
INNER JOIN dbo.departments d_old ON d_old.department_id = s.old_department_id
INNER JOIN dbo.positions p_old   ON p_old.position_id   = s.old_position_id
INNER JOIN dbo.departments d_new ON d_new.department_id = s.new_department_id
INNER JOIN dbo.positions p_new   ON p_new.position_id   = s.new_position_id
ORDER BY s.change_date;
GO