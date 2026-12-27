USE PayrollDB;
GO

-- Підрахунок кількості робочих днів у заданому діапазоні дат
CREATE OR ALTER FUNCTION dbo.fn_count_workdays
(
    @start_date DATE,
    @end_date DATE
)
RETURNS INT
AS
BEGIN
    IF @start_date IS NULL
       OR @end_date IS NULL
       OR @start_date > @end_date
        RETURN 0;

    DECLARE
        @workdays INT = 0,
        @current_date DATE = @start_date,
        @current_year INT,
        @month INT,
        @day INT,
        @is_holiday BIT;

    WHILE @current_date <= @end_date
    BEGIN
        SET @current_year = YEAR(@current_date);
        SET @month = MONTH(@current_date);
        SET @day = DAY(@current_date);
        SET @is_holiday = 0;

        -- Перевірка понеділка–п'ятниці.
        IF DATEDIFF(
            DAY,
            CONVERT(DATE, '19000101', 112),
            @current_date
        ) % 7 < 5
        BEGIN
            -- Державні свята до 24.02.2022.
            IF @current_date < '20220224'
            BEGIN
                IF
                    -- 1 січня — Новий рік
                    (@month = 1 AND @day = 1)

                    -- 7 січня — Різдво Христове
                    OR (@month = 1 AND @day = 7)

                    -- 8 березня — Міжнародний жіночий день
                    OR (@month = 3 AND @day = 8)

                    -- 1 травня — День праці
                    OR (@month = 5 AND @day = 1)

                    -- 2 травня — святковий день до 2017 року
                    OR (
                        @month = 5
                        AND @day = 2
                        AND @current_year <= 2017
                    )

                    -- 9 травня — День перемоги
                    OR (@month = 5 AND @day = 9)

                    -- 28 червня — День Конституції
                    OR (@month = 6 AND @day = 28)

                    -- 24 серпня — День незалежності
                    OR (@month = 8 AND @day = 24)

                    -- 14 жовтня — День захисника України
                    OR (
                        @month = 10
                        AND @day = 14
                        AND @current_year >= 2015
                    )

                    -- 25 грудня — Різдво Христове
                    OR (
                        @month = 12
                        AND @day = 25
                        AND @current_year >= 2017
                    )
                BEGIN
                    SET @is_holiday = 1;
                END;
            END;

            -- Зараховуємо робочий день, якщо він не є святковим.
            IF @is_holiday = 0
                SET @workdays += 1;
        END;

        SET @current_date = DATEADD(DAY, 1, @current_date);
    END;

    RETURN @workdays;
END;
GO

-- Визначення коефіцієнта оплати понаднормових годин
CREATE OR ALTER FUNCTION dbo.fn_overtime_multiplier
(
    @employment_type NVARCHAR(30)
)
RETURNS DECIMAL(4,2)
AS
BEGIN
    DECLARE @multiplier DECIMAL(4,2);

    SET @multiplier =
        CASE @employment_type
            WHEN N'Штатний працівник' THEN 2.0
            WHEN N'Гіг-контракт' THEN 1.0
            ELSE NULL
        END;

    RETURN @multiplier;
END;
GO

-- Отримання ставок ПДФО та військового збор
CREATE OR ALTER FUNCTION dbo.fn_get_accrual_tax_rates
(
    @employment_type NVARCHAR(30),
    @accrual_type NVARCHAR(50),
	@tax_date DATE
)
RETURNS TABLE
AS
RETURN
(
    SELECT
        CAST(
            CASE
                -- Декретні виплати: 0%
                WHEN @accrual_type = N'Декретні виплати'
                    THEN 0.00

                -- Лікарняні: 18% 
                WHEN @accrual_type IN (N'Лікарняні')
                    THEN 0.18
			
			    -- Відпускні
				WHEN @accrual_type = N'Відпускні' 
					AND @employment_type = N'Штатний працівник'
					THEN 0.05

				WHEN @accrual_type = N'Відпускні'
					AND @employment_type = N'Гіг-контракт'
					THEN 0.18

				-- Зарплата та бонус
				WHEN @accrual_type IN (
                    N'Основна зарплата',
                    N'Зарплата за першу половину місяця',
                    N'Бонус'
                )
				AND @employment_type IN (
                    N'Штатний працівник',
                    N'Гіг-контракт'
                )
                    THEN 0.05

                ELSE NULL
            END AS DECIMAL(5,4)
        ) AS pdfo_rate,

        CAST(
            CASE
                WHEN @accrual_type = N'Декретні виплати'
                    THEN 0.00

				-- Оподатковувані доходи до 01.12.2024: 1,5%
                WHEN @accrual_type IN (
                    N'Основна зарплата',
                    N'Зарплата за першу половину місяця',
                    N'Бонус',
                    N'Відпускні',
                    N'Лікарняні'
                )
                AND @tax_date < '20241201'
                    THEN 0.015

                -- Оподатковувані доходи з 01.12.2024: 5%
                WHEN @accrual_type IN (
                    N'Основна зарплата',
                    N'Зарплата за першу половину місяця',
                    N'Бонус',
                    N'Відпускні',
                    N'Лікарняні'
                )
                AND @tax_date >= '20241201'
                    THEN 0.05

                ELSE NULL
            END AS DECIMAL(5,4)
        ) AS military_levy_rate
);
GO

-- Отримання розміру мінімальної заробітної плати на задану дату
CREATE OR ALTER FUNCTION dbo.fn_get_min_wage
(
    @reference_date DATE
)
RETURNS DECIMAL(10,2)
AS
BEGIN
    DECLARE @min_wage DECIMAL(10,2);

    SET @min_wage =
        CASE
            WHEN @reference_date >= '20260101' THEN 8647.00
            WHEN @reference_date >= '20240401' THEN 8000.00
            WHEN @reference_date >= '20240101' THEN 7100.00
            WHEN @reference_date >= '20230101' THEN 6700.00
            WHEN @reference_date >= '20221001' THEN 6700.00
            WHEN @reference_date >= '20220101' THEN 6500.00
            WHEN @reference_date >= '20211201' THEN 6500.00
            WHEN @reference_date >= '20210101' THEN 6000.00
            WHEN @reference_date >= '20200901' THEN 5000.00
            WHEN @reference_date >= '20200101' THEN 4723.00
            WHEN @reference_date >= '20190101' THEN 4173.00
            WHEN @reference_date >= '20180101' THEN 3723.00
            WHEN @reference_date >= '20170101' THEN 3200.00
            WHEN @reference_date >= '20161201' THEN 1600.00
            WHEN @reference_date >= '20160501' THEN 1450.00
            WHEN @reference_date >= '20150901' THEN 1378.00
            ELSE 1218.00
        END;

    RETURN @min_wage;
END;
GO

-- Отримання максимальної бази нарахування ЄСВ на задану дату
CREATE OR ALTER FUNCTION dbo.fn_get_max_esv_base
(
    @reference_date DATE
)
RETURNS DECIMAL(12,2)
AS
BEGIN
    DECLARE @max_esv_base DECIMAL(12,2);

    SET @max_esv_base =
        CASE
            WHEN @reference_date >= '20260101' THEN 172940.00
            WHEN @reference_date >= '20250101' THEN 160000.00
            WHEN @reference_date >= '20240401' THEN 120000.00
            WHEN @reference_date >= '20240101' THEN 106500.00
            WHEN @reference_date >= '20230101' THEN 100500.00
            WHEN @reference_date >= '20221001' THEN 100500.00
            WHEN @reference_date >= '20211201' THEN 97500.00
            WHEN @reference_date >= '20210101' THEN 90000.00
            WHEN @reference_date >= '20200901' THEN 75000.00
            WHEN @reference_date >= '20200101' THEN 70845.00
            WHEN @reference_date >= '20190101' THEN 62595.00
            WHEN @reference_date >= '20180101' THEN 55845.00
            WHEN @reference_date >= '20171201' THEN 44050.00
            WHEN @reference_date >= '20170501' THEN 42100.00
            WHEN @reference_date >= '20161201' THEN 40000.00
            WHEN @reference_date >= '20160501' THEN 36250.00
            WHEN @reference_date >= '20150901' THEN 23426.00
            ELSE 20706.00
        END;

    RETURN @max_esv_base;
END;
GO