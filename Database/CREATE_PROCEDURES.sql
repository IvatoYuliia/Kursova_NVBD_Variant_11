USE PayrollDB;
GO

-- Таблиця виробничого календаря
DROP TABLE IF EXISTS dbo.CalendarDates;
GO

CREATE TABLE dbo.CalendarDates
(
    calendar_date DATE NOT NULL,
    is_working_day BIT NOT NULL,

    CONSTRAINT PK_CalendarDates
        PRIMARY KEY CLUSTERED (calendar_date)
);
GO

;WITH Numbers AS
(
    SELECT TOP (
        DATEDIFF(DAY, '19000101', '21001231') + 1
    )
        ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 AS n
    FROM sys.all_objects AS a
    CROSS JOIN sys.all_objects AS b
),
Dates AS
(
    SELECT
        DATEADD(
            DAY,
            CONVERT(INT, n),
            CONVERT(DATE, '19000101', 112)
        ) AS calendar_date
    FROM Numbers
)
INSERT INTO dbo.CalendarDates
(
    calendar_date,
    is_working_day
)
SELECT
    calendar_date,
    CASE
        -- Субота та неділя
        WHEN DATEDIFF(
            DAY,
            CONVERT(DATE, '19000101', 112),
            calendar_date
        ) % 7 >= 5
            THEN 0

        -- Після 24.02.2022 святкові дні не виключаємо
        WHEN calendar_date >= '20220224'
            THEN 1

        -- Державні свята до 24.02.2022
        WHEN
            (MONTH(calendar_date) = 1 AND DAY(calendar_date) = 1)
            OR (MONTH(calendar_date) = 1 AND DAY(calendar_date) = 7)
            OR (MONTH(calendar_date) = 3 AND DAY(calendar_date) = 8)
            OR (MONTH(calendar_date) = 5 AND DAY(calendar_date) = 1)
            OR (
                MONTH(calendar_date) = 5
                AND DAY(calendar_date) = 2
                AND YEAR(calendar_date) <= 2017
            )
            OR (MONTH(calendar_date) = 5 AND DAY(calendar_date) = 9)
            OR (MONTH(calendar_date) = 6 AND DAY(calendar_date) = 28)
            OR (MONTH(calendar_date) = 8 AND DAY(calendar_date) = 24)
            OR (
                MONTH(calendar_date) = 10
                AND DAY(calendar_date) = 14
                AND YEAR(calendar_date) >= 2015
            )
            OR (
                MONTH(calendar_date) = 12
                AND DAY(calendar_date) = 25
                AND YEAR(calendar_date) >= 2017
            )
                THEN 0

        ELSE 1
    END
FROM Dates;
GO

SELECT
    COUNT(*) AS total_dates,
    MIN(calendar_date) AS first_date,
    MAX(calendar_date) AS last_date,
    SUM(CASE WHEN is_working_day = 1 THEN 1 ELSE 0 END) AS working_days,
    SUM(CASE WHEN is_working_day = 0 THEN 1 ELSE 0 END) AS non_working_days
FROM dbo.CalendarDates;
GO

------------------------------------------

-- Таблиця місячних норм робочого часу
IF OBJECT_ID(N'dbo.CalendarMonthNorms', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.CalendarMonthNorms
    (
        month_start DATE NOT NULL,
        working_days INT NOT NULL,
        norm_hours INT NOT NULL,

        CONSTRAINT PK_CalendarMonthNorms
            PRIMARY KEY CLUSTERED (month_start)
    );
END;
GO

INSERT INTO dbo.CalendarMonthNorms
(
    month_start,
    working_days,
    norm_hours
)
SELECT
    DATEFROMPARTS(
        YEAR(calendar_date),
        MONTH(calendar_date),
        1
    ) AS month_start,

    COUNT(*) AS working_days,
    COUNT(*) * 8 AS norm_hours
FROM dbo.CalendarDates
WHERE is_working_day = 1
GROUP BY
    YEAR(calendar_date),
    MONTH(calendar_date);
GO

-------------------------

-- Процедура розрахунку та створення нарахувань
CREATE OR ALTER PROCEDURE dbo.pr_create_accrual
    @employee_id INT,
    @accrual_date DATE,
    @accrual_type NVARCHAR(50),
    @period_start DATE = NULL,
    @period_end DATE = NULL,
    @new_accrual_id INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE
        @employment_id INT,
        @employment_type NVARCHAR(50),
        @payment_model NVARCHAR(50),
        @base_wage_rate DECIMAL(18,2),
		@hire_date DATE,

        @gross_amount DECIMAL(18,2) = 0,
        @pdfo_amount DECIMAL(18,2) = 0,
        @military_levy_amount DECIMAL(18,2) = 0,

        @actual_hours DECIMAL(10,2) = 0,
        @overtime_hours DECIMAL(10,2) = 0,
        @norm_hours INT = 0,
        @overtime_multiplier DECIMAL(5,2) = 1,

        @leave_days INT = 0,
        @reference_date DATE,

        @calc_month_start DATE,
        @calc_start DATE,
        @calc_end DATE,

        -- Відпускні
        @vacation_income_total DECIMAL(18,2) = 0,
        @vacation_counted_days INT = 0,
        @vacation_avg_daily DECIMAL(18,6) = 0,

        -- Декретні
        @maternity_month_start DATE,
        @maternity_calc_start DATE,
        @maternity_calc_end DATE,
        @maternity_income_total DECIMAL(18,2) = 0,
        @maternity_counted_days INT = 0,
        @maternity_avg_daily DECIMAL(18,6) = 0,
        @maternity_insurance_days_12m INT = 0,
        @maternity_min_wage DECIMAL(12,2) = 0,
        @maternity_daily_cap DECIMAL(12,6) = NULL,
		@maternity_max_esv_base DECIMAL(12,2) = 0,

        -- Лікарняні
        @sick_income_total DECIMAL(18,2) = 0,
        @sick_counted_days INT = 0,
        @sick_avg_daily DECIMAL(18,6) = 0,
        @sick_history_start DATE,
        @sick_insurance_days INT = 0,
        @sick_insurance_days_12m INT = 0,
        @sick_coefficient DECIMAL(5,4) = 0,
        @sick_min_wage DECIMAL(12,2) = 0,
        @sick_max_esv_base DECIMAL(12,2) = 0,
        @sick_daily_cap DECIMAL(12,6) = NULL,
	
		@tax_date DATE,
		
		-- Розподіл військового збору для перехідного періоду
        @days_before INT,
        @days_after INT,
        @total_days INT,

        @gross_before DECIMAL(18,2),
        @gross_after DECIMAL(18,2),

        @military_levy_before DECIMAL(18,2),
        @military_levy_after DECIMAL(18,2),
		@skip_salary_accrual BIT = 0;

    SET @new_accrual_id = NULL;


    -- Перевірка вхідних параметрів
    IF @employee_id IS NULL
       OR @accrual_date IS NULL
       OR @accrual_type IS NULL
    BEGIN
        THROW 50001,
            N'Необхідно вказати працівника, дату та тип нарахування.',
            1;
    END;

    IF @accrual_type NOT IN (
        N'Основна зарплата',
		N'Зарплата за першу половину місяця',
        N'Відпускні',
        N'Декретні виплати',
        N'Лікарняні'
    )
    BEGIN
        THROW 50002,
            N'Непідтримуваний тип нарахування.',
            1;
    END;

    IF @accrual_type IN (
        N'Основна зарплата',
		N'Зарплата за першу половину місяця',
        N'Відпускні',
        N'Декретні виплати',
        N'Лікарняні'
    )
    AND (
        @period_start IS NULL
        OR @period_end IS NULL
        OR @period_end < @period_start
    )
    BEGIN
        THROW 50003,
            N'Для цього типу нарахування потрібно вказати коректний розрахунковий період.',
            1;
    END;

    SET @reference_date = COALESCE(@period_start, @accrual_date);

   
   ----------------------------------------------------------------
    -- Спільні розрахункові дати для відпускних і лікарняних
 
    IF @accrual_type IN (N'Відпускні', N'Лікарняні')
    BEGIN
        SET @calc_month_start =
            DATEFROMPARTS(YEAR(@period_start), MONTH(@period_start), 1);

        SET @calc_start =
            DATEADD(MONTH, -12, @calc_month_start);

        SET @calc_end =
            DATEADD(DAY, -1, @calc_month_start);
    END;

    ------------------------------------------------------------------
    -- Знаходимо працевлаштування працівника
  
	IF @accrual_type IN (
		N'Основна зарплата',
		N'Зарплата за першу половину місяця'
	)
	BEGIN
		SELECT TOP (1)
			@employment_id = eh.employment_id,
			@employment_type = eh.employment_type,
			@payment_model = eh.payment_model,
			@hire_date = eh.hire_date
		FROM dbo.employment_history AS eh
		WHERE eh.employee_id = @employee_id
		  AND eh.hire_date <= @period_end
		  AND (
			  eh.dismissal_date IS NULL
			  OR eh.dismissal_date >= @period_start
		  )
		ORDER BY eh.hire_date DESC;

		IF @employment_id IS NOT NULL
		BEGIN
			SET @reference_date =
				CASE
					WHEN @hire_date > @period_start THEN @hire_date
					ELSE @period_start
				END;
		END;
	END;
	ELSE
	BEGIN
		SELECT TOP (1)
			@employment_id = eh.employment_id,
			@employment_type = eh.employment_type,
			@payment_model = eh.payment_model,
			@hire_date = eh.hire_date
		FROM dbo.employment_history AS eh
		WHERE eh.employee_id = @employee_id
		  AND eh.hire_date <= @reference_date
		  AND (
			  eh.dismissal_date IS NULL
			  OR eh.dismissal_date >= @reference_date
		  )
		ORDER BY eh.hire_date DESC;
	END;

	IF @employment_id IS NULL
	BEGIN
		THROW 50004,
			N'Не знайдено працевлаштування працівника на відповідну дату.',
			1;
	END;

    ----------------------------------------------------------------
    --  Знаходимо ставку, чинну на початок періоду
    
	SELECT TOP (1)
        @base_wage_rate = es.base_wage_rate
    FROM dbo.employee_salary AS es
    WHERE es.employment_id = @employment_id
      AND es.valid_from <= @reference_date
      AND (
          es.valid_to IS NULL
          OR es.valid_to >= @reference_date
      )
    ORDER BY es.valid_from DESC;

    IF @base_wage_rate IS NULL
    BEGIN
        THROW 50005,
            N'Не знайдено чинної ставки працівника на відповідну дату.',
            1;
    END;

	
	----------------------------------------------------------------
	-- Основна зарплата та зарплата за першу половину місяця

	IF @accrual_type IN (
		N'Основна зарплата',
		N'Зарплата за першу половину місяця'
	)
	BEGIN
		DECLARE
			@month_start DATE,
			@month_end DATE,
			@work_period_start DATE,
			@work_period_end DATE;

		-- Визначаємо межі календарного місяця
		SET @month_start =
			DATEFROMPARTS(YEAR(@period_start), MONTH(@period_start), 1);

		SET @month_end = EOMONTH(@period_start);

		-- Перевіряємо відповідність розрахункового періоду типу нарахування
		IF @accrual_type = N'Зарплата за першу половину місяця'
		BEGIN
			SET @work_period_start = @month_start;
			SET @work_period_end = DATEADD(DAY, 14, @month_start);
		END;
		ELSE
		BEGIN
			SET @work_period_start = DATEADD(DAY, 15, @month_start);
			SET @work_period_end = @month_end;
		END;

		IF @period_start <> @work_period_start
		   OR @period_end <> @work_period_end
		BEGIN
			THROW 50037,
				N'Розрахунковий період не відповідає типу нарахування.',
				1;
		END;

		-- Фактично відпрацьовані та понаднормові години за відповідну половину місяця
		SELECT
			@actual_hours = COALESCE(SUM(wt.actual_hours), 0),
			@overtime_hours = COALESCE(SUM(wt.overtime_hours), 0)
		FROM dbo.work_time AS wt
		WHERE wt.employee_id = @employee_id
		  AND wt.work_date BETWEEN @work_period_start AND @work_period_end
		  AND wt.work_day_type = N'Робочий день';

		  IF @actual_hours = 0
			AND @overtime_hours = 0
		  BEGIN
			SET @skip_salary_accrual = 1;
		  END;


		-- Загальна норма годин за весь календарний місяць
	
		SELECT
			@norm_hours = cmn.norm_hours
		FROM dbo.CalendarMonthNorms AS cmn
		WHERE cmn.month_start = @month_start;

		IF @norm_hours IS NULL
		BEGIN
			THROW 50039,
				N'Не знайдено місячної норми робочих годин у календарі.',
				1;
		END;

		IF @payment_model = N'Місячна'
		BEGIN
			IF @norm_hours > 0
			BEGIN
				SET @gross_amount =
					ROUND(
						@base_wage_rate * @actual_hours / @norm_hours,
						2
					);
			END;
		END;
		ELSE IF @payment_model = N'Погодинна'
		BEGIN
			SET @gross_amount =
				ROUND(@base_wage_rate * @actual_hours, 2);
		END;
		ELSE
		BEGIN
			THROW 50006,
				N'Невідома модель оплати праці.',
				1;
		END;

		-- Доплата за понаднормові години
		SET @overtime_multiplier =
			dbo.fn_overtime_multiplier(@employment_type);

		IF @overtime_multiplier IS NULL
		BEGIN
			THROW 50038,
				N'Не вдалося визначити коефіцієнт оплати понаднормових годин.',
				1;
		END;

		IF @norm_hours > 0 OR @payment_model = N'Погодинна'
		BEGIN
			SET @gross_amount =
				@gross_amount
				+ ROUND(
					CASE
						WHEN @payment_model = N'Місячна'
							THEN (@base_wage_rate / @norm_hours)
								 * @overtime_hours
								 * @overtime_multiplier

						WHEN @payment_model = N'Погодинна'
							THEN @base_wage_rate
								 * @overtime_hours
								 * @overtime_multiplier
					END,
					2
				);
		END;
	END;

    ----------------------------------------------------------------
    -- Відпускні
    
    ELSE IF @accrual_type = N'Відпускні'
    BEGIN
        SELECT @leave_days = MAX(l.duration_days)
        FROM dbo.leaves AS l
        WHERE l.employee_id = @employee_id
          AND l.start_date = @period_start
          AND l.end_date = @period_end
          AND l.leave_status = N'Схвалено'
          AND l.leave_type IN (N'Щорічна', N'Навчальна');

        IF COALESCE(@leave_days, 0) = 0
        BEGIN
            THROW 50028,
                N'Не знайдено схваленої оплачуваної відпустки.',
                1;
        END;

        SELECT
            @vacation_income_total = COALESCE(SUM(a.gross_amount), 0)
        FROM dbo.accruals AS a
        WHERE a.employee_id = @employee_id
          AND COALESCE(a.period_end, a.accrual_date)
              BETWEEN @calc_start AND @calc_end
          AND a.accrual_type IN (
              N'Основна зарплата',
			  N'Зарплата за першу половину місяця',
              N'Відпускні',
              N'Лікарняні'
          );

        IF @vacation_income_total <= 0
        BEGIN
            THROW 50033,
                N'Немає доходу для розрахунку відпускних за розрахунковий період.',
                1;
        END;
		       
        IF COALESCE(@vacation_counted_days, 0) = 0
        BEGIN
            THROW 50034,
                N'Немає календарних днів для розрахунку відпускних.',
                1;
        END;

        SET @vacation_avg_daily =
            @vacation_income_total / @vacation_counted_days;

        SET @gross_amount =
            ROUND(@vacation_avg_daily * @leave_days, 2);
    END;

    ----------------------------------------------------------------
    -- Декретні виплати

    ELSE IF @accrual_type = N'Декретні виплати'
    BEGIN
        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.leaves AS l
            WHERE l.employee_id = @employee_id
              AND l.start_date = @period_start
              AND l.end_date = @period_end
              AND l.leave_type = N'Декретна'
              AND l.leave_status = N'Схвалено'
        )
        BEGIN
            THROW 50029,
                N'Не знайдено схваленої декретної відпустки.',
                1;
        END;

        -- 12 повних календарних місяців перед місяцем початку декрету
        SET @maternity_month_start =
            DATEFROMPARTS(YEAR(@period_start), MONTH(@period_start), 1);

        SET @maternity_calc_start =
            DATEADD(MONTH, -12, @maternity_month_start);

        SET @maternity_calc_end =
            DATEADD(DAY, -1, @maternity_month_start);

        SET @leave_days =
            DATEDIFF(DAY, @period_start, @period_end) + 1;

        -- Враховуємо нарахування зарплати, відпускних і лікарняних
        SELECT
            @maternity_income_total = COALESCE(SUM(a.gross_amount), 0)
        FROM dbo.accruals AS a
        WHERE a.employee_id = @employee_id
          AND COALESCE(a.period_end, a.accrual_date)
              BETWEEN @maternity_calc_start AND @maternity_calc_end
          AND a.accrual_type IN (
              N'Основна зарплата',
			  N'Зарплата за першу половину місяця',
              N'Відпускні',
              N'Лікарняні'
          );

		SELECT @maternity_counted_days = COUNT(*)
		FROM dbo.CalendarDates AS d
		WHERE d.calendar_date BETWEEN @maternity_calc_start AND @maternity_calc_end
		  AND EXISTS
		  (
			  SELECT 1
			  FROM dbo.employment_history AS eh
			  WHERE eh.employee_id = @employee_id
				AND eh.hire_date <= d.calendar_date
				AND (
					eh.dismissal_date IS NULL
					OR eh.dismissal_date >= d.calendar_date
				)
		  )
		  AND NOT EXISTS
		  (
			  SELECT 1
			  FROM dbo.leaves AS l
			  WHERE l.employee_id = @employee_id
				AND l.leave_status = N'Схвалено'
				AND l.leave_type IN (
					N'За власний рахунок',
					N'Декретна',
					N'По догляду за дитиною до 3 років'
				)
				AND d.calendar_date BETWEEN l.start_date AND l.end_date
		  )
		  AND NOT EXISTS
		  (
			  SELECT 1
			  FROM dbo.accruals AS a
			  WHERE a.employee_id = @employee_id
				AND a.accrual_type = N'Лікарняні'
				AND d.calendar_date BETWEEN
					COALESCE(a.period_start, a.accrual_date)
					AND COALESCE(a.period_end, a.accrual_date)
		  );

        IF COALESCE(@maternity_counted_days, 0) = 0
        BEGIN
            THROW 50030,
                N'Немає календарних днів для розрахунку декретних виплат.',
                1;
        END;

        IF @maternity_income_total <= 0
        BEGIN
            THROW 50031,
                N'Недостатньо даних про заробіток за розрахунковий період.',
                1;
        END;

        SET @maternity_avg_daily =
            @maternity_income_total / @maternity_counted_days;

    
        -- Страховий стаж за попередні 12 місяців.
		SELECT @maternity_insurance_days_12m = COUNT(*)
		FROM dbo.CalendarDates AS d
		WHERE d.calendar_date BETWEEN @maternity_calc_start AND @maternity_calc_end
		  AND EXISTS
		  (
			  SELECT 1
			  FROM dbo.employee_insurance_periods AS ip
			  WHERE ip.employee_id = @employee_id
				AND ip.period_start <= d.calendar_date
				AND ip.period_end >= d.calendar_date
		  );
		  		   		
		SET @maternity_max_esv_base = dbo.fn_get_max_esv_base(@maternity_calc_end);

		-- Обмеження середньоденного заробітку максимальною базою ЄСВ.
		SET @maternity_daily_cap = @maternity_max_esv_base / 30.44;

		IF @maternity_avg_daily > @maternity_daily_cap
			SET @maternity_avg_daily = @maternity_daily_cap;
		   
        SET @maternity_min_wage = dbo.fn_get_min_wage(@period_start);

        -- За страхового стажу менше 6 місяців протягом 12 місяців застосовується обмеження 2 × мінімальна зарплата / 30,44
        IF @maternity_insurance_days_12m < 183
        BEGIN
            SET @maternity_daily_cap =
                (2 * @maternity_min_wage) / 30.44;

            IF @maternity_avg_daily > @maternity_daily_cap
                SET @maternity_avg_daily = @maternity_daily_cap;
        END;

        SET @gross_amount =
            ROUND(@maternity_avg_daily * @leave_days, 2);
    END;

    ----------------------------------------------------------------
    -- Лікарняні

	ELSE IF @accrual_type = N'Лікарняні'
	BEGIN
		DECLARE
			@sick_payment_model NVARCHAR(20),
			@sick_base_wage_rate DECIMAL(12,2);

		SET @leave_days =
			DATEDIFF(DAY, @period_start, @period_end) + 1;

		-- Доходи за попередні 12 повних календарних місяців. Бонуси не враховуються
		SELECT
			@sick_income_total = COALESCE(SUM(a.gross_amount), 0)
		FROM dbo.accruals AS a
		WHERE a.employee_id = @employee_id
		  AND COALESCE(a.period_end, a.accrual_date)
			  BETWEEN @calc_start AND @calc_end
		  AND a.accrual_type IN (
			  N'Основна зарплата',
			  N'Зарплата за першу половину місяця',
			  N'Відпускні'
		  );

		-- Кількість зарахованих днів розрахункового періоду.
		SELECT
			@sick_counted_days = COUNT(*)
		FROM dbo.CalendarDates AS d
		WHERE d.calendar_date BETWEEN @calc_start AND @calc_end
		  AND EXISTS
		  (
			  SELECT 1
			  FROM dbo.employment_history AS eh
			  WHERE eh.employee_id = @employee_id
				AND eh.hire_date <= d.calendar_date
				AND (
					eh.dismissal_date IS NULL
					OR eh.dismissal_date >= d.calendar_date
				)
		  )
		  AND NOT EXISTS
		  (
			  SELECT 1
			  FROM dbo.leaves AS l
			  WHERE l.employee_id = @employee_id
				AND l.leave_status = N'Схвалено'
				AND l.leave_type IN (
					N'За власний рахунок',
					N'Декретна',
					N'По догляду за дитиною до 3 років'
				)
				AND d.calendar_date BETWEEN l.start_date AND l.end_date
		  )
		  AND NOT EXISTS
		  (
			  SELECT 1
			  FROM dbo.accruals AS a
			  WHERE a.employee_id = @employee_id
				AND a.accrual_type IN (
					N'Лікарняні',
					N'Декретні виплати'
				)
				AND d.calendar_date BETWEEN
					COALESCE(a.period_start, a.accrual_date)
					AND COALESCE(a.period_end, a.accrual_date)
		  );

		-- Визначення середньоденного заробітку.
		IF COALESCE(@sick_counted_days, 0) > 0
		   AND COALESCE(@sick_income_total, 0) > 0
		BEGIN
			SET @sick_avg_daily =
				@sick_income_total / @sick_counted_days;
		END
		ELSE
		BEGIN
			SET @sick_payment_model = NULL;
			SET @sick_base_wage_rate = NULL;

			SELECT TOP (1)
				@sick_payment_model = eh.payment_model,
				@sick_base_wage_rate = es.base_wage_rate
			FROM dbo.employment_history AS eh
			INNER JOIN dbo.employee_salary AS es
				ON es.employment_id = eh.employment_id
			WHERE eh.employee_id = @employee_id
			  AND eh.hire_date <= @period_start
			  AND (
				  eh.dismissal_date IS NULL
				  OR eh.dismissal_date >= @period_start
			  )
			  AND es.valid_from <= @period_start
			  AND (
				  es.valid_to IS NULL
				  OR es.valid_to >= @period_start
			  )
			ORDER BY
				eh.hire_date DESC,
				es.valid_from DESC;

			IF @sick_base_wage_rate IS NULL
			BEGIN
				THROW 50037,
					N'Не знайдено ставку працівника на дату початку лікарняного.',
					1;
			END;


			IF @sick_payment_model = N'Місячна'
			BEGIN
				SET @sick_avg_daily =
					@sick_base_wage_rate / 30.44;
			END
		
			ELSE IF @sick_payment_model = N'Погодинна'
			BEGIN
				SET @sick_avg_daily =
					@sick_base_wage_rate * 8.0 / 30.44;
			END
			ELSE
			BEGIN
				THROW 50038,
					N'Невідома модель оплати праці для розрахунку лікарняних.',
					1;
			END;
		END;


		-- Страховий стаж за весь період до початку лікарняного	
		SELECT
			@sick_history_start = MIN(ip.period_start)
		FROM dbo.employee_insurance_periods AS ip
		WHERE ip.employee_id = @employee_id;

		IF @sick_history_start IS NULL
		BEGIN
			SET @sick_insurance_days = 0;
		END
		ELSE
		BEGIN
			SELECT
				@sick_insurance_days = COUNT(*)
			FROM dbo.CalendarDates AS d
			WHERE d.calendar_date BETWEEN
				@sick_history_start AND DATEADD(DAY, -1, @period_start)
			  AND EXISTS
			  (
				  SELECT 1
				  FROM dbo.employee_insurance_periods AS ip
				  WHERE ip.employee_id = @employee_id
					AND ip.period_start <= d.calendar_date
					AND (
						ip.period_end >= d.calendar_date
						OR ip.period_end IS NULL
					)
			  );
		END;

		-- Страховий стаж за останні 12 місяців.
		SELECT
			@sick_insurance_days_12m = COUNT(*)
		FROM dbo.CalendarDates AS d
		WHERE d.calendar_date BETWEEN @calc_start AND @calc_end
		  AND EXISTS
		  (
			  SELECT 1
			  FROM dbo.employee_insurance_periods AS ip
			  WHERE ip.employee_id = @employee_id
				AND ip.period_start <= d.calendar_date
				AND (
					ip.period_end >= d.calendar_date
					OR ip.period_end IS NULL
				)
		  );

		-- Коефіцієнт залежно від типу працевлаштування та страхового стажу
		IF @employment_type = N'Гіг-контракт'
		BEGIN
			SET @sick_coefficient = 1.0;
		END
		ELSE IF @employment_type = N'Штатний працівник'
		BEGIN
			IF @sick_insurance_days >= 8 * 365
				SET @sick_coefficient = 1.0;
			ELSE IF @sick_insurance_days >= 5 * 365
				SET @sick_coefficient = 0.7;
			ELSE IF @sick_insurance_days >= 3 * 365
				SET @sick_coefficient = 0.6;
			ELSE
				SET @sick_coefficient = 0.5;
		END
		ELSE
		BEGIN
			THROW 50036,
				N'Невідомий тип працевлаштування для розрахунку лікарняних.',
				1;
		END;

		-- Обмеження максимальною базою ЄСВ
		SET @sick_max_esv_base =
			dbo.fn_get_max_esv_base(@calc_end);

		SET @sick_daily_cap =
			@sick_max_esv_base / 30.44;

		IF @sick_avg_daily > @sick_daily_cap
			SET @sick_avg_daily = @sick_daily_cap;

		-- Обмеження мінімальною зарплатою, якщо страховий стаж за останні 12 місяців менше 183 днів
		SET @sick_min_wage =
			dbo.fn_get_min_wage(@period_start);

		IF @sick_insurance_days_12m < 183
		BEGIN
			SET @sick_daily_cap =
				@sick_min_wage / 30.44;

			IF @sick_avg_daily > @sick_daily_cap
				SET @sick_avg_daily = @sick_daily_cap;
		END;

		-- Остаточна сума лікарняних
		SET @gross_amount =
			ROUND(
				@sick_avg_daily
				* @sick_coefficient
				* @leave_days,
				2
			);
	END;

	----------------------------------------------------------------
	-- Податки
	IF @skip_salary_accrual = 0
	BEGIN
		SET @tax_date = COALESCE(@period_end, @accrual_date);

		-- Стандартний розрахунок податків
		SELECT
			@pdfo_amount = ROUND(
				@gross_amount * tax.pdfo_rate,
				2
			),
			@military_levy_amount = ROUND(
				@gross_amount * tax.military_levy_rate,
				2
			)
		FROM dbo.fn_get_accrual_tax_rates(
			@employment_type,
			@accrual_type,
			@tax_date
		) AS tax;

		-- Якщо лікарняний або відпустка перетинає 01.12.2024,
		-- розподіляємо суму за календарними днями між двома ставками
		IF @accrual_type IN (N'Відпускні', N'Лікарняні')
		   AND @period_start < '20241201'
		   AND @period_end >= '20241201'
		BEGIN
			-- Кількість календарних днів до та після 01.12.2024
			SET @days_before =
				DATEDIFF(DAY, @period_start, '20241130') + 1;
			SET @days_after =
				DATEDIFF(DAY, '20241201', @period_end) + 1;
			SET @total_days = @days_before + @days_after;

			-- Розподіл загальної суми пропорційно календарним дням
			SET @gross_before =
				ROUND(
					@gross_amount * @days_before / @total_days,
					2
				);

			-- Решта суми припадає на період з 01.12.2024
			SET @gross_after = @gross_amount - @gross_before;

			-- Військовий збір 1,5% за період до 01.12.2024
			SELECT
				@military_levy_before = ROUND(
					@gross_before * tax.military_levy_rate,
					2
				)
			FROM dbo.fn_get_accrual_tax_rates(
				@employment_type,
				@accrual_type,
				'20241130'
			) AS tax;

			-- Військовий збір 5% за період з 01.12.2024
			SELECT
				@military_levy_after = ROUND(
					@gross_after * tax.military_levy_rate,
					2
				)
			FROM dbo.fn_get_accrual_tax_rates(
				@employment_type,
				@accrual_type,
				'20241201'
			) AS tax;

			-- Загальна сума військового збору
			SET @military_levy_amount =
				@military_levy_before + @military_levy_after;
		END;

		-- Запис нарахування
		INSERT INTO dbo.accruals
		(
			employee_id,
			accrual_date,
			accrual_type,
			period_start,
			period_end,
			gross_amount,
			pdfo_amount,
			military_levy_amount
		)
		VALUES
		(
			@employee_id,
			@accrual_date,
			@accrual_type,
			@period_start,
			@period_end,
			@gross_amount,
			@pdfo_amount,
			@military_levy_amount
		);

		SET @new_accrual_id = CONVERT(INT, SCOPE_IDENTITY());
	END;
END;
GO

-- Індекс для прискорення розрахунку страхового стажу працівників
CREATE NONCLUSTERED INDEX IX_employee_insurance_periods_employee_dates
ON dbo.employee_insurance_periods
(
    employee_id,
    period_start,
    period_end
);
GO

-----------------------------

-- Процедура нарахування бонусів
CREATE OR ALTER PROCEDURE dbo.pr_create_bonus_accrual
    @employee_id INT,
    @accrual_date DATE,
    @bonus_amount DECIMAL(12,2),
    @period_start DATE = NULL,
    @period_end DATE = NULL,
    @new_accrual_id INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE
        @employment_type NVARCHAR(50),
        @pdfo_amount DECIMAL(12,2),
        @military_levy_amount DECIMAL(12,2);

    SET @new_accrual_id = NULL;

    ------------------------------------------------------------
    -- Перевірка вхідних параметрів

    IF @employee_id IS NULL
       OR @accrual_date IS NULL
       OR @bonus_amount IS NULL
       OR @bonus_amount <= 0
    BEGIN
        THROW 50040,
            N'Необхідно вказати працівника, дату та додатну суму бонусу.',
            1;
    END;

    ------------------------------------------------------------
    -- Перевірка розрахункового періоду--

    IF (
        @period_start IS NULL
        AND @period_end IS NOT NULL
    )
    OR (
        @period_start IS NOT NULL
        AND @period_end IS NULL
    )
    OR (
        @period_start IS NOT NULL
        AND @period_end < @period_start
    )
    BEGIN
        THROW 50042,
            N'Якщо вказується розрахунковий період, необхідно вказати обидві коректні дати.',
            1;
    END;

    ------------------------------------------------------------
    -- Визначення типу працевлаштування

    SELECT TOP (1)
        @employment_type = eh.employment_type
    FROM dbo.employment_history AS eh
    WHERE eh.employee_id = @employee_id
      AND eh.hire_date <= @accrual_date
      AND (
          eh.dismissal_date IS NULL
          OR eh.dismissal_date >= @accrual_date
      )
    ORDER BY eh.hire_date DESC;

    IF @employment_type IS NULL
    BEGIN
        THROW 50041,
            N'Не знайдено працевлаштування працівника на дату нарахування бонусу.',
            1;
    END;

    ------------------------------------------------------------
    -- Розрахунок податків

    SELECT
        @pdfo_amount = ROUND(
            @bonus_amount * tax.pdfo_rate,
            2
        ),
        @military_levy_amount = ROUND(
            @bonus_amount * tax.military_levy_rate,
            2
        )
    FROM dbo.fn_get_accrual_tax_rates(
        @employment_type,
        N'Бонус',
		@accrual_date
    ) AS tax;

    IF @pdfo_amount IS NULL
       OR @military_levy_amount IS NULL
    BEGIN
        THROW 50043,
            N'Не вдалося визначити податкові ставки для бонусу.',
            1;
    END;

    ------------------------------------------------------------
    -- Запис бонусу

    INSERT INTO dbo.accruals
    (
        employee_id,
        accrual_date,
        accrual_type,
        period_start,
        period_end,
        gross_amount,
        pdfo_amount,
        military_levy_amount
    )
    VALUES
    (
        @employee_id,
        @accrual_date,
        N'Бонус',
        @period_start,
        @period_end,
        @bonus_amount,
        @pdfo_amount,
        @military_levy_amount
    );

    SET @new_accrual_id = CONVERT(INT, SCOPE_IDENTITY());
END;
GO
