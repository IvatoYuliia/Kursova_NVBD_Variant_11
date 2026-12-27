IF DB_ID(N'PayrollDWH') IS NULL
BEGIN
    CREATE DATABASE PayrollDWH;
END;
GO

USE PayrollDWH;
GO

CREATE TABLE dbo.Dim_Employee (
    employee_surr_id INT IDENTITY(1,1) NOT NULL,

    first_name NVARCHAR(100) NULL,
    last_name NVARCHAR(100) NULL,
    middle_name NVARCHAR(100) NULL,
    birth_date DATE NULL,
    gender NVARCHAR(10) NOT NULL,
    tax_id VARCHAR(10) NOT NULL,

    hire_date DATE NOT NULL,
    employment_status NVARCHAR(30) NOT NULL,
    employment_type NVARCHAR(30) NOT NULL,
    payment_model NVARCHAR(30) NOT NULL,
    base_wage_rate DECIMAL(12,2) NOT NULL,

    valid_from DATE NOT NULL,
    valid_to DATE NOT NULL,
    is_active NVARCHAR(3) NOT NULL,

    employee_src_id INT NOT NULL,
    source_system NVARCHAR(50) NOT NULL,
    source_entity NVARCHAR(50) NOT NULL,
	inserted_at DATETIME2 NOT NULL DEFAULT SYSDATETIME(),

    CONSTRAINT PK_Dim_Employee
        PRIMARY KEY (employee_surr_id),

    CONSTRAINT UQ_Dim_Employee_Source
        UNIQUE (
            employee_src_id,
            source_system,
            source_entity,
            valid_from
        )
);
GO

CREATE TABLE dbo.Dim_Position (
    position_surr_id INT IDENTITY(1,1) NOT NULL,

    position_name NVARCHAR(100) NOT NULL,
    position_code VARCHAR(30) NOT NULL,
    description NVARCHAR(MAX) NULL,

    position_src_id INT NOT NULL,
    source_system NVARCHAR(50) NOT NULL,
    source_entity NVARCHAR(50) NOT NULL,
    inserted_at DATETIME2 NOT NULL DEFAULT SYSDATETIME(),
    updated_at DATETIME2 NULL,

    CONSTRAINT PK_Dim_Position
        PRIMARY KEY (position_surr_id),

    CONSTRAINT UQ_Dim_Position_Source
        UNIQUE (
            position_src_id,
            source_system,
            source_entity
        )
);
GO

CREATE TABLE dbo.Dim_Department (
    department_surr_id INT IDENTITY(1,1) NOT NULL,

    department_name NVARCHAR(100) NOT NULL,
    department_code VARCHAR(30) NOT NULL,
    description NVARCHAR(MAX) NULL,

    location_src_id INT NOT NULL,
    office_code INT NOT NULL,
    city NVARCHAR(100) NOT NULL,
    street NVARCHAR(150) NOT NULL,
    building NVARCHAR(100) NOT NULL,

    department_src_id INT NOT NULL,
    source_system NVARCHAR(50) NOT NULL,
    source_entity NVARCHAR(50) NOT NULL,
    inserted_at DATETIME2 NOT NULL DEFAULT SYSDATETIME(),
    updated_at DATETIME2 NULL,

    CONSTRAINT PK_Dim_Department
        PRIMARY KEY (department_surr_id),

    CONSTRAINT UQ_Dim_Department_Source
        UNIQUE (
            department_src_id,
            source_system,
            source_entity
        )
);
GO

CREATE TABLE dbo.Dim_Date (
    date_id INT NOT NULL,

    full_date DATE NOT NULL,
    [day] INT NOT NULL,
    [month] INT NOT NULL,
    month_name NVARCHAR(20) NOT NULL,
    [quarter] INT NOT NULL,
    [year] INT NOT NULL,
    day_of_week INT NOT NULL,
    day_name NVARCHAR(20) NOT NULL,
    is_working_day BIT NOT NULL,

    inserted_at DATETIME2 NOT NULL DEFAULT SYSDATETIME(),

    CONSTRAINT PK_Dim_Date
        PRIMARY KEY (date_id),

    CONSTRAINT UQ_Dim_Date_Full_Date
        UNIQUE (full_date)
);
GO

CREATE TABLE dbo.Dim_Leave_Type (
    leave_type_surr_id INT IDENTITY(1,1) NOT NULL,

    leave_type_name NVARCHAR(50) NOT NULL,

    source_system NVARCHAR(50) NOT NULL,
    source_entity NVARCHAR(50) NOT NULL,
    inserted_at DATETIME2 NOT NULL DEFAULT SYSDATETIME(),
    updated_at DATETIME2 NULL,

    CONSTRAINT PK_Dim_Leave_Type
        PRIMARY KEY (leave_type_surr_id),

    CONSTRAINT UQ_Dim_Leave_Type_Name
        UNIQUE (leave_type_name)
);
GO

CREATE TABLE dbo.Dim_Accrual_Type (
    accrual_type_surr_id INT IDENTITY(1,1) NOT NULL,

    accrual_type_name NVARCHAR(50) NOT NULL,

    source_system NVARCHAR(50) NOT NULL,
    source_entity NVARCHAR(50) NOT NULL,
    inserted_at DATETIME2 NOT NULL DEFAULT SYSDATETIME(),
    updated_at DATETIME2 NULL,

    CONSTRAINT PK_Dim_Accrual_Type
        PRIMARY KEY (accrual_type_surr_id),

    CONSTRAINT UQ_Dim_Accrual_Type_Name
        UNIQUE (accrual_type_name)
);
GO

CREATE TABLE dbo.Dim_Payment_Type (
    payment_type_surr_id INT IDENTITY(1,1) NOT NULL,

    payment_type_name NVARCHAR(50) NOT NULL,

    source_system NVARCHAR(50) NOT NULL,
    source_entity NVARCHAR(50) NOT NULL,
    inserted_at DATETIME2 NOT NULL DEFAULT SYSDATETIME(),
    updated_at DATETIME2 NULL,

    CONSTRAINT PK_Dim_Payment_Type
        PRIMARY KEY (payment_type_surr_id),

    CONSTRAINT UQ_Dim_Payment_Type_Name
        UNIQUE (payment_type_name)
);
GO

CREATE TABLE dbo.Fact_Accruals (
    accrual_surr_id BIGINT IDENTITY(1,1) NOT NULL,

    employee_surr_id INT NOT NULL,
    date_id INT NOT NULL,
    department_surr_id INT NOT NULL,
    position_surr_id INT NOT NULL,
    leave_type_surr_id INT NOT NULL,
    accrual_type_surr_id INT NOT NULL,

    period_start_date_id INT NULL,
    period_end_date_id INT NULL,

    gross_amount DECIMAL(12,2) NOT NULL,
    pdfo_amount DECIMAL(12,2) NOT NULL,
    military_levy_amount DECIMAL(12,2) NOT NULL,
    net_amount DECIMAL(12,2) NOT NULL,

    accrual_src_id INT NOT NULL,
    source_system NVARCHAR(50) NOT NULL,
    source_entity NVARCHAR(50) NOT NULL,
    inserted_at DATETIME2 NOT NULL DEFAULT SYSDATETIME(),
    updated_at DATETIME2 NULL,

    CONSTRAINT PK_Fact_Accruals
        PRIMARY KEY (accrual_surr_id),

    CONSTRAINT FK_Fact_Accruals_Dim_Employee
        FOREIGN KEY (employee_surr_id)
        REFERENCES dbo.Dim_Employee(employee_surr_id),

    CONSTRAINT FK_Fact_Accruals_Dim_Department
        FOREIGN KEY (department_surr_id)
        REFERENCES dbo.Dim_Department(department_surr_id),

    CONSTRAINT FK_Fact_Accruals_Dim_Position
        FOREIGN KEY (position_surr_id)
        REFERENCES dbo.Dim_Position(position_surr_id),

    CONSTRAINT FK_Fact_Accruals_Dim_Leave_Type
        FOREIGN KEY (leave_type_surr_id)
        REFERENCES dbo.Dim_Leave_Type(leave_type_surr_id),

    CONSTRAINT FK_Fact_Accruals_Dim_Accrual_Type
        FOREIGN KEY (accrual_type_surr_id)
        REFERENCES dbo.Dim_Accrual_Type(accrual_type_surr_id),

    CONSTRAINT UQ_Fact_Accruals_Source
        UNIQUE (
            accrual_src_id,
            source_system,
            source_entity
        )
);
GO

CREATE TABLE dbo.Fact_Payments (
    payment_surr_id BIGINT IDENTITY(1,1) NOT NULL,

    employee_surr_id INT NOT NULL,
    date_id INT NOT NULL,
    department_surr_id INT NOT NULL,
    payment_type_surr_id INT NOT NULL,

    amount DECIMAL(12,2) NOT NULL,
    payment_status NVARCHAR(30) NOT NULL,

    payment_src_id INT NOT NULL,
    source_system NVARCHAR(50) NOT NULL,
    source_entity NVARCHAR(50) NOT NULL,
    inserted_at DATETIME2 NOT NULL DEFAULT SYSDATETIME(),
    updated_at DATETIME2 NULL,

    CONSTRAINT PK_Fact_Payments
        PRIMARY KEY (payment_surr_id),

    CONSTRAINT FK_Fact_Payments_Dim_Employee
        FOREIGN KEY (employee_surr_id)
        REFERENCES dbo.Dim_Employee(employee_surr_id),

    CONSTRAINT FK_Fact_Payments_Dim_Department
        FOREIGN KEY (department_surr_id)
        REFERENCES dbo.Dim_Department(department_surr_id),

    CONSTRAINT FK_Fact_Payments_Dim_Payment_Type
        FOREIGN KEY (payment_type_surr_id)
        REFERENCES dbo.Dim_Payment_Type(payment_type_surr_id),

    CONSTRAINT UQ_Fact_Payments_Source
        UNIQUE (
            payment_src_id,
            source_system,
            source_entity
        )
);
GO

CREATE TABLE dbo.Fact_Payment_Allocations (
    accrual_surr_id BIGINT NOT NULL,
    payment_surr_id BIGINT NOT NULL,

    employee_surr_id INT NOT NULL,
    date_id INT NOT NULL,
    department_surr_id INT NOT NULL,

    allocated_amount DECIMAL(12,2) NOT NULL,

    payment_allocation_src_id INT NOT NULL,
    source_system NVARCHAR(50) NOT NULL,
    source_entity NVARCHAR(50) NOT NULL,
    inserted_at DATETIME2 NOT NULL DEFAULT SYSDATETIME(),

    CONSTRAINT PK_Fact_Payment_Allocations
        PRIMARY KEY (accrual_surr_id, payment_surr_id),

    CONSTRAINT FK_Fact_Payment_Allocations_Fact_Accruals
        FOREIGN KEY (accrual_surr_id)
        REFERENCES dbo.Fact_Accruals(accrual_surr_id),

    CONSTRAINT FK_Fact_Payment_Allocations_Fact_Payments
        FOREIGN KEY (payment_surr_id)
        REFERENCES dbo.Fact_Payments(payment_surr_id),

    CONSTRAINT FK_Fact_Payment_Allocations_Dim_Employee
        FOREIGN KEY (employee_surr_id)
        REFERENCES dbo.Dim_Employee(employee_surr_id),

    CONSTRAINT FK_Fact_Payment_Allocations_Dim_Department
        FOREIGN KEY (department_surr_id)
        REFERENCES dbo.Dim_Department(department_surr_id),

    CONSTRAINT UQ_Fact_Payment_Allocations_Source
        UNIQUE (
            payment_allocation_src_id,
            source_system,
            source_entity
        )
);
GO

CREATE TABLE dbo.Fact_Work_Time (
    work_time_surr_id BIGINT IDENTITY(1,1) NOT NULL,

    employee_surr_id INT NOT NULL,
    date_id INT NOT NULL,
    department_surr_id INT NOT NULL,
    position_surr_id INT NOT NULL,
    leave_type_surr_id INT NOT NULL,

    actual_hours DECIMAL(5,2) NOT NULL,
    overtime_hours DECIMAL(5,2) NOT NULL,

    work_day_type NVARCHAR(30) NOT NULL,

    work_time_src_id INT NOT NULL,
    source_system NVARCHAR(50) NOT NULL,
    source_entity NVARCHAR(50) NOT NULL,
    inserted_at DATETIME2 NOT NULL DEFAULT SYSDATETIME(),
    updated_at DATETIME2 NULL,

    CONSTRAINT PK_Fact_Work_Time
        PRIMARY KEY (work_time_surr_id),

    CONSTRAINT FK_Fact_Work_Time_Dim_Employee
        FOREIGN KEY (employee_surr_id)
        REFERENCES dbo.Dim_Employee(employee_surr_id),

    CONSTRAINT FK_Fact_Work_Time_Dim_Department
        FOREIGN KEY (department_surr_id)
        REFERENCES dbo.Dim_Department(department_surr_id),

    CONSTRAINT FK_Fact_Work_Time_Dim_Position
        FOREIGN KEY (position_surr_id)
        REFERENCES dbo.Dim_Position(position_surr_id),

    CONSTRAINT FK_Fact_Work_Time_Dim_Leave_Type
        FOREIGN KEY (leave_type_surr_id)
        REFERENCES dbo.Dim_Leave_Type(leave_type_surr_id),

    CONSTRAINT UQ_Fact_Work_Time_Source
        UNIQUE (
            work_time_src_id,
            source_system,
            source_entity
        )
);
GO


------------------------------------------

CREATE TABLE etl.ETL_Execution_Log (
    log_id BIGINT IDENTITY(1,1) NOT NULL,

    process_name NVARCHAR(100) NOT NULL,
    target_table NVARCHAR(100) NOT NULL,

    start_time DATETIME2 NOT NULL,
    end_time DATETIME2 NULL,
    duration_seconds INT NULL,

    status NVARCHAR(20) NOT NULL,

    rows_read INT NULL,
    rows_inserted INT NULL,
    rows_updated INT NULL,

    error_message NVARCHAR(MAX) NULL,

    inserted_at DATETIME2 NOT NULL DEFAULT SYSDATETIME(),
    updated_at DATETIME2 NULL,

    CONSTRAINT PK_ETL_Execution_Log
        PRIMARY KEY (log_id)
);
GO

IF COL_LENGTH('etl.ETL_Execution_Log', 'rows_rejected') IS NULL
BEGIN
    ALTER TABLE etl.ETL_Execution_Log
        ADD rows_rejected INT NULL;
END;
GO

ALTER TABLE etl.ETL_Execution_Log
ADD rows_rejected INT NOT NULL DEFAULT 0;
GO


------------------------------------------

CREATE TABLE etl.ETL_Error_Records (
    error_id       BIGINT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    process_name   NVARCHAR(100) NOT NULL,
    target_table   NVARCHAR(100) NOT NULL,
    source_key     NVARCHAR(100) NULL,
    error_reason   NVARCHAR(500) NOT NULL,
    raw_row_data   NVARCHAR(MAX) NULL,
    detected_at    DATETIME2     NOT NULL DEFAULT SYSDATETIME()
);
GO

CREATE TABLE etl.ETL_Audit_Summary (
    audit_id       BIGINT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    audit_run_time DATETIME2     NOT NULL DEFAULT SYSDATETIME(),
    table_name     NVARCHAR(100) NOT NULL,
    source_rows    INT           NULL,
    dwh_rows       INT           NULL,
    rejected_rows  INT           NOT NULL DEFAULT 0,
    audit_status   NVARCHAR(20)  NOT NULL
);
GO

CREATE TABLE etl.ETL_Audit_Config (
    ConfigID          INT IDENTITY(1,1) NOT NULL,
    EntityName        NVARCHAR(100)     NOT NULL,
    SourceTable       NVARCHAR(200)     NULL,
    SourceCountExpr   NVARCHAR(300)     NULL,
    SourceCountSql    NVARCHAR(MAX)     NULL,
    DwhTable          NVARCHAR(200)     NOT NULL,
    DefaultRowsCount  INT               NOT NULL
        CONSTRAINT DF_ETL_Audit_Config_DefaultRowsCount DEFAULT 0,
    IsScd2            BIT               NOT NULL
        CONSTRAINT DF_ETL_Audit_Config_IsScd2 DEFAULT 0,
    ErrorEntityFilter NVARCHAR(100)     NULL,

    CONSTRAINT PK_ETL_Audit_Config
        PRIMARY KEY (ConfigID),
    CONSTRAINT UQ_ETL_Audit_Config_EntityName
        UNIQUE (EntityName),
    CONSTRAINT CK_ETL_Audit_Config_DefaultRowsCount
        CHECK (DefaultRowsCount >= 0),
    CONSTRAINT CK_ETL_Audit_Config_CountDefinition
        CHECK (
            SourceCountSql IS NOT NULL
            OR (SourceTable IS NOT NULL AND SourceCountExpr IS NOT NULL)
        )
);
GO

INSERT INTO etl.ETL_Audit_Config (
    EntityName,
    SourceTable,
    SourceCountExpr,
    SourceCountSql,
    DwhTable,
    DefaultRowsCount,
    IsScd2,
    ErrorEntityFilter
)
VALUES
    (N'Dim_Accrual_Type',         N'PayrollDB.dbo.accruals',            N'COUNT(DISTINCT accrual_type)', NULL, N'PayrollDWH.dbo.Dim_Accrual_Type',         1, 0, N'Dim_Accrual_Type'),
    (N'Dim_Leave_Type',           N'PayrollDB.dbo.leaves',              N'COUNT(DISTINCT leave_type)',   NULL, N'PayrollDWH.dbo.Dim_Leave_Type',           1, 0, N'Dim_Leave_Type'),
    (N'Dim_Payment_Type',         N'PayrollDB.dbo.payments',            N'COUNT(DISTINCT payment_type)', NULL, N'PayrollDWH.dbo.Dim_Payment_Type',         1, 0, N'Dim_Payment_Type'),

    (N'Dim_Department',           N'PayrollDB.dbo.departments',         N'COUNT(*)',                     NULL, N'PayrollDWH.dbo.Dim_Department',           1, 0, N'Dim_Department'),
    (N'Dim_Position',             N'PayrollDB.dbo.positions',           N'COUNT(*)',                     NULL, N'PayrollDWH.dbo.Dim_Position',             1, 0, N'Dim_Position'),

    (
        N'Dim_Employee',
        NULL,
        NULL,
        N'WITH RawVersions AS (
            SELECT
                e.employee_id,
                eh.employment_id,
                eh.hire_date,
                COALESCE(es.valid_from, eh.hire_date) AS raw_valid_from,
                ISNULL(es.salary_record_id, 0)        AS salary_record_id,
                MIN(eh.hire_date) OVER (PARTITION BY e.employee_id) AS first_hire_date
            FROM PayrollDB.dbo.employees e
            INNER JOIN PayrollDB.dbo.employment_history eh
                ON eh.employee_id = e.employee_id
            LEFT JOIN PayrollDB.dbo.employee_salary es
                ON es.employment_id = eh.employment_id
            WHERE LTRIM(RTRIM(ISNULL(e.first_name, N''''))) <> N''''
              AND LTRIM(RTRIM(ISNULL(e.last_name, N''''))) <> N''''
              AND e.tax_id IS NOT NULL
              AND LEN(LTRIM(RTRIM(e.tax_id))) = 10
              AND eh.hire_date IS NOT NULL
              AND ISNULL(es.base_wage_rate, 0.00) >= 0
        ),
        DedupByDate AS (
            SELECT
                employee_id,
                raw_valid_from,
                ROW_NUMBER() OVER (
                    PARTITION BY employee_id, raw_valid_from
                    ORDER BY hire_date DESC, employment_id DESC, salary_record_id DESC
                ) AS rn_same_date
            FROM RawVersions
        )
        SELECT @Cnt = COUNT_BIG(*)
        FROM DedupByDate
        WHERE rn_same_date = 1;',
        N'PayrollDWH.dbo.Dim_Employee',
        1,
        1,
        N'Dim_Employee'
    ),

    (N'Fact_Accruals',            N'PayrollDB.dbo.accruals',            N'COUNT(*)',                     NULL, N'PayrollDWH.dbo.Fact_Accruals',            0, 0, N'Fact_Accruals'),
    (N'Fact_Payment_Allocations', N'PayrollDB.dbo.payment_allocations', N'COUNT(*)',                     NULL, N'PayrollDWH.dbo.Fact_Payment_Allocations', 0, 0, N'Fact_Payment_Allocations'),
    (N'Fact_Payments',            N'PayrollDB.dbo.payments',            N'COUNT(*)',                     NULL, N'PayrollDWH.dbo.Fact_Payments',            0, 0, N'Fact_Payments'),
    (N'Fact_Work_Time',           N'PayrollDB.dbo.work_time',           N'COUNT(*)',                     NULL, N'PayrollDWH.dbo.Fact_Work_Time',           0, 0, N'Fact_Work_Time');
GO

CREATE INDEX IX_Dim_Employee_SCD2_Lookup ON dbo.Dim_Employee(employee_src_id, valid_from, valid_to) 
INCLUDE (employee_surr_id);
GO

CREATE NONCLUSTERED INDEX IX_Fact_Payments_Status_SrcId
ON dbo.Fact_Payments (payment_status, payment_src_id);
GO

------------------------------------------

IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'staging')
    EXEC(N'CREATE SCHEMA staging');
GO

IF OBJECT_ID(N'staging.Stage_Work_Time', N'U') IS NOT NULL
    DROP TABLE staging.Stage_Work_Time;
GO

CREATE TABLE staging.Stage_Work_Time (
    log_id              BIGINT         NOT NULL,
    work_time_src_id    INT            NOT NULL,
    employee_surr_id    INT            NOT NULL,
    date_id             INT            NOT NULL,
    department_surr_id  INT            NOT NULL,
    position_surr_id    INT            NOT NULL,
    leave_type_surr_id  INT            NOT NULL,
    actual_hours        DECIMAL(5,2)   NOT NULL,
    overtime_hours      DECIMAL(5,2)   NOT NULL,
    work_day_type       NVARCHAR(30)   NOT NULL,
    source_system       NVARCHAR(50)   NOT NULL,
    source_entity       NVARCHAR(50)   NOT NULL,
    loaded_at           DATETIME2      NOT NULL DEFAULT SYSDATETIME()
);
GO

IF OBJECT_ID(N'staging.Stage_Payments', N'U') IS NOT NULL
    DROP TABLE staging.Stage_Payments;
GO

CREATE TABLE staging.Stage_Payments (
    log_id               BIGINT         NOT NULL,
    payment_src_id       INT            NOT NULL,
    employee_surr_id     INT            NOT NULL,
    date_id              INT            NOT NULL,
    department_surr_id   INT            NOT NULL,
    payment_type_surr_id INT            NOT NULL,
    amount               DECIMAL(12,2)  NOT NULL,
    payment_status       NVARCHAR(30)   NOT NULL,
    source_system        NVARCHAR(50)   NOT NULL,
    source_entity        NVARCHAR(50)   NOT NULL,
    loaded_at            DATETIME2      NOT NULL DEFAULT SYSDATETIME(),

    CONSTRAINT PK_stage_payments
        PRIMARY KEY (log_id, payment_src_id, source_system, source_entity)
);
GO


IF OBJECT_ID(N'staging.stage_accruals', N'U') IS NOT NULL
    DROP TABLE staging.stage_accruals;
GO

CREATE TABLE staging.Stage_Accruals (
    log_id               BIGINT        NOT NULL,
    accrual_src_id       INT           NOT NULL,
    employee_surr_id     INT           NOT NULL,
    date_id              INT           NOT NULL,
    department_surr_id   INT           NOT NULL,
    position_surr_id     INT           NOT NULL,
    leave_type_surr_id   INT           NOT NULL,
    accrual_type_surr_id INT           NOT NULL,
    period_start_date_id INT           NULL,
    period_end_date_id   INT           NULL,
    gross_amount         DECIMAL(12,2) NOT NULL,
    pdfo_amount          DECIMAL(12,2) NOT NULL,
    military_levy_amount DECIMAL(12,2) NOT NULL,
    net_amount           DECIMAL(12,2) NOT NULL,
    source_system        NVARCHAR(50)  NOT NULL,
    source_entity        NVARCHAR(50)  NOT NULL,
    loaded_at            DATETIME2     NOT NULL DEFAULT SYSDATETIME()
);
GO

CREATE INDEX IX_stage_accruals_log_id
    ON staging.stage_accruals (log_id);
GO


IF NOT EXISTS (
    SELECT 1
    FROM sys.key_constraints
    WHERE name = N'UQ_Fact_Payment_Allocations_Source'
      AND parent_object_id = OBJECT_ID(N'dbo.Fact_Payment_Allocations')
)
BEGIN
    ALTER TABLE dbo.Fact_Payment_Allocations
    ADD CONSTRAINT UQ_Fact_Payment_Allocations_Source
        UNIQUE (payment_allocation_src_id, source_system, source_entity);
END;
GO

IF OBJECT_ID(N'staging.Stage_Payment_Allocations', N'U') IS NOT NULL
    DROP TABLE staging.stage_payment_allocations;
GO

CREATE TABLE staging.Stage_Payment_Allocations (
    stage_id                  BIGINT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    log_id                    INT                  NOT NULL,
    accrual_surr_id           BIGINT               NOT NULL,
    payment_surr_id           BIGINT               NOT NULL,
    employee_surr_id          INT                  NOT NULL,
    date_id                   INT                  NOT NULL,
    department_surr_id        INT                  NOT NULL,
    allocated_amount          DECIMAL(12,2)        NOT NULL,
    payment_allocation_src_id INT                  NOT NULL,
    source_system             NVARCHAR(50)         NOT NULL,
    source_entity             NVARCHAR(50)         NOT NULL,
    loaded_at                 DATETIME2            NOT NULL DEFAULT SYSDATETIME()
);
GO

CREATE INDEX IX_stage_allocations_log_id
    ON staging.stage_payment_allocations (log_id)
    INCLUDE (
        payment_allocation_src_id, source_system, source_entity,
        accrual_surr_id, payment_surr_id, employee_surr_id, date_id, department_surr_id, allocated_amount
    );
GO