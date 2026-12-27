CREATE DATABASE PayrollDB;
GO

USE PayrollDB;
GO

CREATE TABLE dbo.employees (
    employee_id INT IDENTITY(1,1) NOT NULL,
    first_name NVARCHAR(100) NOT NULL,
    last_name NVARCHAR(100) NOT NULL,
    middle_name NVARCHAR(100) NULL,
    birth_date DATE NOT NULL,
    gender NVARCHAR(10) NOT NULL,
    tax_id VARCHAR(10) NOT NULL,

    CONSTRAINT PK_employees
        PRIMARY KEY (employee_id),

    CONSTRAINT UQ_employees_tax_id
        UNIQUE (tax_id),

    CONSTRAINT CK_employees_birth_date
		CHECK (birth_date <= DATEADD(YEAR, -14, CAST(GETDATE() AS DATE))),

	CONSTRAINT CK_employees_gender
		CHECK (gender IN (N'Чоловіча', N'Жіноча'))
);
GO

CREATE TABLE dbo.positions (
    position_id INT IDENTITY(1,1) NOT NULL,
    position_name NVARCHAR(100) NOT NULL,
    position_code VARCHAR(30) NOT NULL,
    description NVARCHAR(MAX) NULL,

    CONSTRAINT PK_positions
        PRIMARY KEY (position_id),

    CONSTRAINT UQ_positions_position_code
        UNIQUE (position_code)
);
GO

CREATE TABLE dbo.locations (
    location_id INT IDENTITY(1,1) NOT NULL,
    office_code INT NOT NULL,
    city NVARCHAR(100) NOT NULL,
    street NVARCHAR(150) NOT NULL,
    building NVARCHAR(100) NOT NULL,

    CONSTRAINT PK_locations
        PRIMARY KEY (location_id),

    CONSTRAINT UQ_locations_office_code
        UNIQUE (office_code)
);
GO

CREATE TABLE dbo.departments (
    department_id INT IDENTITY(1,1) NOT NULL,
    department_name NVARCHAR(100) NOT NULL,
    department_code VARCHAR(30) NOT NULL,
    description NVARCHAR(MAX) NULL,
    location_id INT NOT NULL,
    created_at DATETIME2(0) NOT NULL
        CONSTRAINT DF_departments_created_at
        DEFAULT SYSDATETIME(),

    CONSTRAINT PK_departments
        PRIMARY KEY (department_id),

    CONSTRAINT UQ_departments_department_code
        UNIQUE (department_code),

    CONSTRAINT FK_departments_locations
        FOREIGN KEY (location_id)
        REFERENCES dbo.locations(location_id)
);
GO

CREATE TABLE dbo.employment_history (
    employment_id INT IDENTITY(1,1) NOT NULL,
    employee_id INT NOT NULL,
    hire_date DATE NOT NULL,
    dismissal_date DATE NULL,
    payment_model NVARCHAR(20) NOT NULL,
    employment_type NVARCHAR(30) NOT NULL,

    CONSTRAINT PK_employment_history
        PRIMARY KEY (employment_id),

    CONSTRAINT FK_employment_history_employees
        FOREIGN KEY (employee_id)
        REFERENCES dbo.employees(employee_id),

    CONSTRAINT CK_employment_history_dates
        CHECK (
            dismissal_date IS NULL
            OR dismissal_date >= hire_date
        ),

    CONSTRAINT CK_employment_history_payment_model
        CHECK (
            payment_model IN (N'Місячна', N'Погодинна')
        ),

    CONSTRAINT CK_employment_history_employment_type
        CHECK (
            employment_type IN (
                 N'Штатний працівник',
				 N'Гіг-контракт'
            )
        )
);
GO

CREATE TABLE dbo.leaves (
    leave_id INT IDENTITY(1,1) NOT NULL,
    employee_id INT NOT NULL,
    start_date DATE NOT NULL,
    end_date DATE NOT NULL,
    duration_days AS (DATEDIFF(DAY, start_date, end_date) + 1),
    leave_type NVARCHAR(50) NOT NULL,
    approved_date DATE NULL,
    leave_status NVARCHAR(30) NOT NULL,

    CONSTRAINT PK_leaves
        PRIMARY KEY (leave_id),

    CONSTRAINT FK_leaves_employees
        FOREIGN KEY (employee_id)
        REFERENCES dbo.employees(employee_id),

    CONSTRAINT CK_leaves_dates
        CHECK (end_date >= start_date),

    CONSTRAINT CK_leaves_duration_days
        CHECK (duration_days > 0),

	CONSTRAINT CK_leaves_type
		CHECK (
			leave_type IN (
				N'Щорічна',
				N'За власний рахунок',
				N'Декретна',
				N'Навчальна',
				N'По догляду за дитиною до 3 років'
				)
		),

    CONSTRAINT CK_leaves_status
        CHECK (
            leave_status IN (
                N'Очікує підтвердження',
				N'Схвалено',
				N'Відхилено',
				N'Скасовано'
            )
        )
);
GO

CREATE TABLE dbo.work_time (
    work_time_id INT IDENTITY(1,1) NOT NULL,
    employee_id INT NOT NULL,
    work_date DATE NOT NULL,
    actual_hours DECIMAL(5,2) NOT NULL
        CONSTRAINT DF_work_time_actual_hours DEFAULT 0,
    overtime_hours DECIMAL(5,2) NOT NULL
        CONSTRAINT DF_work_time_overtime_hours DEFAULT 0,
    work_day_type NVARCHAR(30) NOT NULL,

    CONSTRAINT PK_work_time
        PRIMARY KEY (work_time_id),

    CONSTRAINT FK_work_time_employees
        FOREIGN KEY (employee_id)
        REFERENCES dbo.employees(employee_id),

    CONSTRAINT UQ_work_time_employee_date
        UNIQUE (employee_id, work_date),

    CONSTRAINT CK_work_time_actual_hours
        CHECK (actual_hours >= 0),

    CONSTRAINT CK_work_time_overtime_hours
        CHECK (overtime_hours >= 0),

    CONSTRAINT CK_work_time_day_type
        CHECK (
            work_day_type IN (
				N'Робочий день',
				N'Лікарняний',
				N'Відпустка'
            )
        ),

    CONSTRAINT CK_work_time_absence_hours
        CHECK (
            work_day_type = N'Робочий день'
            OR (
                actual_hours = 0
                AND overtime_hours = 0
            )
        )
);
GO

CREATE TABLE dbo.employee_salary (
    salary_record_id  INT IDENTITY(1,1) NOT NULL,
    employment_id INT NOT NULL,
    base_wage_rate DECIMAL(12,2) NOT NULL,
    valid_from DATE NOT NULL,
    valid_to DATE NULL,
    is_active NVARCHAR(3) NOT NULL
        CONSTRAINT DF_employee_salary_is_active
        DEFAULT N'Так',

    CONSTRAINT PK_employee_salary
        PRIMARY KEY (salary_record_id),

    CONSTRAINT FK_employee_salary_employment_history
        FOREIGN KEY (employment_id)
        REFERENCES dbo.employment_history(employment_id),

    CONSTRAINT CK_employee_salary_base_wage_rate
        CHECK (base_wage_rate > 0),

    CONSTRAINT CK_employee_salary_dates
        CHECK (
            valid_to IS NULL
            OR valid_to >= valid_from
        ),

    CONSTRAINT CK_employee_salary_is_active
        CHECK (is_active IN (N'Так', N'Ні'))
);
GO

CREATE TABLE dbo.accruals (
    accrual_id INT IDENTITY(1,1) NOT NULL,
    employee_id INT NOT NULL,
    accrual_date DATE NOT NULL,
    accrual_type NVARCHAR(50) NOT NULL,
    period_start DATE NULL,
    period_end DATE NULL,
    gross_amount DECIMAL(12,2) NOT NULL,

    pdfo_amount DECIMAL(12,2) NOT NULL
        CONSTRAINT DF_accruals_pdfo_amount
        DEFAULT 0,

    military_levy_amount DECIMAL(12,2) NOT NULL
        CONSTRAINT DF_accruals_military_levy_amount
        DEFAULT 0,

	net_amount AS (gross_amount - pdfo_amount - military_levy_amount) PERSISTED,

    CONSTRAINT PK_accruals
        PRIMARY KEY (accrual_id),

    CONSTRAINT FK_accruals_employees
        FOREIGN KEY (employee_id)
        REFERENCES dbo.employees(employee_id),

    CONSTRAINT CK_accruals_type
        CHECK (
            accrual_type IN (
                N'Основна зарплата',
				N'Зарплата за першу половину місяця',
                N'Бонус',
                N'Відпускні',
                N'Декретні виплати',
                N'Лікарняні'
            )
        ),

    CONSTRAINT CK_accruals_period
        CHECK (
            (period_start IS NULL AND period_end IS NULL)
            OR (
                period_start IS NOT NULL
                AND (
                    period_end IS NULL
                    OR period_end >= period_start
                )
            )
        ),

    CONSTRAINT CK_accruals_gross_amount
        CHECK (gross_amount >= 0),

    CONSTRAINT CK_accruals_pdfo_amount
        CHECK (
            pdfo_amount >= 0
            AND pdfo_amount <= gross_amount
        ),

    CONSTRAINT CK_accruals_military_levy_amount
        CHECK (
            military_levy_amount >= 0
            AND military_levy_amount <= gross_amount
        )
);
GO

ALTER TABLE dbo.accruals
ADD leave_id INT NULL;

ALTER TABLE dbo.accruals
ADD CONSTRAINT FK_accruals_leaves
    FOREIGN KEY (leave_id)
    REFERENCES dbo.leaves(leave_id);
GO

CREATE TABLE dbo.payments (
    payment_id INT IDENTITY(1,1) NOT NULL,
    employee_id INT NOT NULL,
    payment_date DATETIME2(0) NOT NULL,
    amount DECIMAL(12,2) NOT NULL,
    payment_status NVARCHAR(30) NOT NULL,
    payment_reference NVARCHAR(100) NULL,

    CONSTRAINT PK_payments
        PRIMARY KEY (payment_id),

    CONSTRAINT FK_payments_employees
        FOREIGN KEY (employee_id)
        REFERENCES dbo.employees(employee_id),

    CONSTRAINT CK_payments_amount
        CHECK (amount > 0),

    CONSTRAINT CK_payments_status
        CHECK (
            payment_status IN (
                N'Очікує оплати',
                N'Виконано',
                N'Відхилено',
                N'Скасовано'
            )
        )
);
GO

ALTER TABLE dbo.payments
ADD payment_type NVARCHAR(50) NULL;
GO

ALTER TABLE dbo.payments
ALTER COLUMN payment_type NVARCHAR(50) NOT NULL;
GO

ALTER TABLE dbo.payments
ADD CONSTRAINT CK_payments_payment_type
CHECK (
    payment_type IN (
        N'Зарплата',
        N'Аванс',
        N'Лікарняні',
        N'Відпускні'
    )
);
GO

CREATE TABLE dbo.payment_allocations (
    payment_allocation_id INT IDENTITY(1,1) NOT NULL,
    payment_id INT NOT NULL,
    accrual_id INT NOT NULL,
    allocated_amount DECIMAL(12,2) NOT NULL,

    CONSTRAINT PK_payment_allocations
        PRIMARY KEY (payment_allocation_id),

    CONSTRAINT FK_payment_allocations_payments
        FOREIGN KEY (payment_id)
        REFERENCES dbo.payments(payment_id),

    CONSTRAINT FK_payment_allocations_accruals
        FOREIGN KEY (accrual_id)
        REFERENCES dbo.accruals(accrual_id),

    CONSTRAINT UQ_payment_allocations_payment_accrual
        UNIQUE (payment_id, accrual_id),

    CONSTRAINT CK_payment_allocations_amount
        CHECK (allocated_amount > 0)
);
GO

CREATE TABLE dbo.employee_insurance_periods
(
    insurance_period_id INT IDENTITY(1,1) NOT NULL,
    employee_id INT NOT NULL,
    period_start DATE NOT NULL,
    period_end DATE NULL,
    source_description NVARCHAR(200) NULL,

    CONSTRAINT PK_employee_insurance_periods
        PRIMARY KEY (insurance_period_id),

    CONSTRAINT FK_employee_insurance_periods_employees
        FOREIGN KEY (employee_id)
        REFERENCES dbo.employees(employee_id),

    CONSTRAINT CK_employee_insurance_periods_dates
        CHECK (
            period_end IS NULL
            OR period_end >= period_start
        )
);
GO

CREATE TABLE dbo.employee_assignments (
    assignment_id INT IDENTITY(1,1) NOT NULL,
    employment_id INT NOT NULL,
    department_id INT NOT NULL,
    position_id   INT NOT NULL,
    valid_from    DATE NOT NULL,
    valid_to      DATE NULL,
    is_active     NVARCHAR(3) NOT NULL
        CONSTRAINT DF_employee_assignments_is_active
        DEFAULT N'Так',

    CONSTRAINT PK_employee_assignments
        PRIMARY KEY (assignment_id),

    CONSTRAINT FK_employee_assignments_employment_history
        FOREIGN KEY (employment_id)
        REFERENCES dbo.employment_history(employment_id),

    CONSTRAINT FK_employee_assignments_departments
        FOREIGN KEY (department_id)
        REFERENCES dbo.departments(department_id),

    CONSTRAINT FK_employee_assignments_positions
        FOREIGN KEY (position_id)
        REFERENCES dbo.positions(position_id),

    CONSTRAINT CK_employee_assignments_dates
        CHECK (
            valid_to IS NULL
            OR valid_to >= valid_from
        ),

    CONSTRAINT CK_employee_assignments_is_active
        CHECK (is_active IN (N'Так', N'Ні'))
);
GO


------------------------------------------------------

CREATE INDEX IX_employee_assignments_employment_valid_from
    ON dbo.employee_assignments(employment_id, valid_from);
GO


CREATE INDEX IX_employment_history_employee_hire_date
    ON dbo.employment_history(employee_id, hire_date);
GO

CREATE INDEX IX_employee_salary_employment_valid_from
    ON dbo.employee_salary(employment_id, valid_from);
GO

CREATE INDEX IX_accruals_employee_accrual_date
    ON dbo.accruals(employee_id, accrual_date);
GO

CREATE INDEX IX_payments_employee_payment_date
    ON dbo.payments(employee_id, payment_date);
GO

CREATE INDEX IX_payment_allocations_accrual_id
    ON dbo.payment_allocations(accrual_id);
GO

CREATE INDEX IX_employee_assignments_emp_dates 
ON dbo.employee_assignments(employment_id, valid_from, valid_to) 
INCLUDE (department_id, position_id, assignment_id); 

CREATE INDEX IX_leaves_emp_dates ON dbo.leaves(employee_id, start_date, end_date) 
INCLUDE (leave_type, leave_status); 

CREATE NONCLUSTERED INDEX IX_EmploymentHistory_EmpId
ON dbo.employment_history (employee_id, employment_id);

CREATE NONCLUSTERED INDEX IX_EmpAssignments_Cover
ON dbo.employee_assignments (employment_id, valid_from, valid_to)
INCLUDE (department_id, position_id);
GO

