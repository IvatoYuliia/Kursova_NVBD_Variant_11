# Kursova_NVBD_Variant_11
Курсова робота з дисципліни **«Надвеликі бази даних»** на тему **«Розробка та аналіз надвеликої бази даних з використанням технологій Microsoft SQL Server»**.

* **Виконала:** Іватьо Юлія, група ПМ-42
* **Варіант:** 11
* **Предметна область:** Оплата праці
  
## Опис проєкту

Проєкт реалізує повний цикл побудови корпоративної BI-системи на стеку Microsoft SQL Server: від проєктування нормалізованої OLTP-бази даних та генерації великих обсягів історичних даних (2015–2026 рр.) до створення ETL-конвеєра, сховища даних (DWH), багатовимірного OLAP-куба й інтерактивних аналітичних звітів.

**Ключові обсяги даних:**
* **Період історії:** 2015 – 2026 року.
* **Працівники:** 10 834 особи (6 регіональних офісів, 96 підрозділів, 43 посади).
* **Облік робочого часу (`work_time`):** понад 13,2 млн записів.
* **Нарахування (`accruals`):** понад 1,35 млн записів.

## Технологічний стек
* **СКБД:** Microsoft SQL Server (OLTP `PayrollDB` та сховище `PayrollDWH`).
* **Генерація даних:** Redgate SQL Data Generator + власні T-SQL скрипти, функції та процедури.
* **ETL-процеси:** SQL Server Integration Services (SSIS).
* **OLAP-аналітика:** SQL Server Analysis Services (SSAS Multidimensional).
* **Звітність:** SQL Server Reporting Services (SSRS).
* **Середовища розробки:** SSMS, Visual Studio.

## Архітектура системи
1. База даних (PayrollDB)
Нормалізована реляційна модель (3НФ) із контрольованою денормалізацією обчислюваних стовпців. Містить 13 таблиць:
Організаційна структура: locations, departments, positions.
Кадровий облік та історія: employees, employment_history, employee_assignments, employee_salary, employee_insurance_periods.
Облік часу та відсутностей: leaves, work_time.
Фінанси: accruals, payments, payment_allocations.
Цілісність даних забезпечується обмеженнями (PK, FK, UNIQUE, CHECK, DEFAULT), індексами та AFTER INSERT, UPDATE тригерами.

2. Сховище даних (PayrollDWH) та ETL (SSIS)
Побудовано за схемою «зірка» із використанням сурогатних ключів та технічного запису -1 (NA) для уникнення NULL-посилань у фактах.
Виміри (7 шт.): Dim_Date, Dim_Employee (SCD Type 2 — збереження історії змін), Dim_Department, Dim_Position, Dim_Leave_Type, Dim_Accrual_Type, Dim_Payment_Type.
Таблиці фактів (4 шт.): Fact_Accruals, Fact_Payments, Fact_Payment_Allocations, Fact_Work_Time.
Журналювання та аудит (etl): ETL_Execution_Log, ETL_Error_Records, ETL_Audit_Config, ETL_Audit_Summary.
Оркестрація пакетів SSIS (DWH_SSIS):
Master_ETL.dtsx → Init_DimDate_and_Default_Rows.dtsx → Load_Dim_Types.dtsx → Load_Dim.dtsx → Load_Facts.dtsx → Audit_and_Report.dtsx.

3. Багатовимірний OLAP-куб (SSAS)
Реалізовано в режимі зберігання MOLAP із партиціонуванням, ієрархіями часу та організаційної структури, обчислюваними мірами на MDX та ключовими індикаторами ефективності KPI.

4. Аналітичні звіти (SSRS)
У проєкті DWH_SSRS реалізовано 7 .rdl-файлів (6 основних звітів і 1 вкладений підзвіт):
01_Department_Payroll_Sheet.rdl — Розрахункова відомість для відділу (табличний звіт із групуванням, сортуванням, навігаційною картою Document Map, каскадними параметрами).
02_Salary_Payment_Sheet.rdl — Відомість на виплату заробітної плати (перехресний матричний звіт Matrix із підсумками по працівниках і видах нарахувань).
03_Employee_Work_Time_Sheet.rdl — Відомість про роботу працівника (деталізований звіт із drill-down та переходом drillthrough).
04_Company_Salary_Debt.rdl — Борг підприємства перед працівниками (контроль несплачених нарахувань на вибрану дату зрізу).
05_Payroll_Fund_Dashboard.rdl — Дашборд «Аналіз фонду оплати праці» (KPI-картки, Indicator, Radial/Linear Gauges, матриця, комбінований графік і вкладений підзвіт).
06_HR_Compensation_Charts.rdl — Аналіз моделей зайнятості, посад та оплати праці (сітка 2×2: кругова, лінійна, горизонтальна та вертикальна стовпчикові діаграми).
07_Department_FOP_Sub.rdl — Деталізація ФОП за підрозділами (вкладений підзвіт із міні-графіками Sparklines).

## Інструкція з розгортання та запуску
**1. Операційна база даних (`PayrollDB`).** 
У SSMS послідовно виконайте скрипти створення структури з папки `Database/`: `CREATE_DATABASE.sql`, `CREATE_FUNCTIONS.sql`, `CREATE_PROCEDURES.sql` та `CREATE_TRIGGERS.sql`. Після цього згенеруйте базовий довідник працівників (`dbo.employees`) у Redgate SQL Data Generator і наповніть решту таблиць скриптами з папки `DataGeneration/` за порядком їхньої нумерації.

**2. Сховище даних (`PayrollDWH`) та ETL (`SSIS`).** 
Виконайте скрипт створення сховища з папки `DWH/`, відкрийте проєкт `SSIS_Projects/DWH_SSIS/` у Visual Studio, оновіть рядки підключення до локального SQL Server і запустіть головний пакет `Master_ETL.dtsx`. 
Хід виконання та автоматична звірка фіксуються в таблицях `etl.ETL_Execution_Log` і `etl.ETL_Audit_Summary`, а також у підсумковому CSV-звіті в папці `C:\ETL_Reports`.
<img width="296" height="538" alt="image" src="https://github.com/user-attachments/assets/7e248b7f-e427-4405-8b5b-0cd4adc93442" />

#### Журнал `etl.ETL_Execution_Log`
У журналі фіксується кожен етап ETL-конвеєра: статус завершення, час початку й закінчення, тривалість у секундах, кількість прочитаних, вставлених та оновлених рядків, а в разі збою — текст помилки. Нижче показано три показові сценарії запуску:

i. **Первинне повне завантаження (Initial Load, 28.11.2026).** Усі історичні дані з 2015 року перенесено в порожнє сховище: `13 224 277` рядків у `Fact_Work_Time`, `1 358 014` у `Fact_Accruals` та `Fact_Payment_Allocations`, `1 353 249` у `Fact_Payments` і `26 689` історичних версій працівників (SCD Type 2) у `Dim_Employee`. Загальна тривалість — `8982` с (~2,5 год).
<img width="1436" height="311" alt="ETL_Execution_Log — Initial Load" src="https://github.com/user-attachments/assets/f0ad828f-5223-4315-a239-d616cd4afdbc" />

ii. **Повторний запуск (перевірка ідемпотентності, 28.11.2026).** Запуск одразу після первинного завантаження відпрацював за `319` с: пакети перевірили актуальне вікно даних (`21 823` нарахування, `6 129` виплат, `21 881` розподіл), але `rows_inserted = 0` та `rows_updated = 0` — дублікати не створилися.
<img width="1447" height="307" alt="ETL_Execution_Log — Idempotency check" src="https://github.com/user-attachments/assets/bbaed897-57a1-41bc-9bcd-cb77bf255d7c" />

iii. **Інкрементальний запуск поза відкритим періодом (27.12.2026).** Оскільки історичні дані в `PayrollDB` закінчуються на початку листопада 2026 року, повний прогін `Master_ETL.dtsx` зайняв лише `90` с: `Fact_Work_Time` і `Fact_Payments` прочитали `0` рядків, а `Fact_Accruals` і `Fact_Payment_Allocations` перечитали лише записи з 1-го числа попереднього місяця (`5 816` і `5 875` рядків) без жодної повторної вставки чи оновлення.
<img width="1442" height="507" alt="ETL_Execution_Log — Incremental run" src="https://github.com/user-attachments/assets/710c0fcf-eede-41bb-b4e1-ab50c0285976" />

#### Звірка даних `etl.ETL_Audit_Summary`
Наприкінці кожного запуску пакет `Audit_and_Report.dtsx` автоматично звіряє кількість рядків між джерелом `PayrollDB` та сховищем `PayrollDWH`. Усі 10 таблиць мають статус `OK` або `OK_SCD2` і `0` відхилених записів (для довідників у `dwh_rows` на 1 рядок більше через технічний запис `-1` для коректної обробки відсутніх значень).
<img width="960" height="297" alt="ETL_Audit_Summary" src="https://github.com/user-attachments/assets/3d59a3c4-5a8d-46fa-b230-fc05b1a109fb" />

**3. Багатовимірний OLAP-куб (`SSAS`).** Відкрийте проєкт із папки `SSAS_Projects/` у Visual Studio, вкажіть свій екземпляр SQL Server у джерелі даних (`Payroll DWH.ds`) та у властивостях проєкту (цільова база — `PayrollDWH_OLAP`), після чого виконайте **Deploy** і **Process Full**.
<img width="1296" height="838" alt="OLAP-куб" src="https://github.com/user-attachments/assets/9fdf0fd5-97f6-4e2b-8553-e798d3dcb784" />

**4. Аналітичні звіти (`SSRS`).** У *Report Server Configuration Manager* сервер звітів працює в режимі **Native Mode**, а для розкладу підписок потрібна запущена служба **SQL Server Agent**. Відкрийте проєкт `SSRS_Projects/DWH_SSRS/` у Visual Studio, налаштуйте підключення в `DS_PayrollDWH_OLAP` і цільову папку `/Payroll_Reports` у властивостях проєкту та виконайте **Deploy**. Готові звіти відкриваються на вебпорталі `http://localhost/Reports`.

## Перевірка якості даних та порівняння продуктивності
Після наповнення `PayrollDWH` і розгортання куба `PayrollDWH_OLAP` можна звірити достовірність перенесених даних відносно операційної БД та порівняти швидкість виконання запитів. Для цього використовуються скрипти з папки `Performance_Comparison/`: `oltp_queries.sql` (у SSMS із `SET STATISTICS TIME ON`) та `olap_queries.mdx` (із контролем `Query End` у *SQL Server Profiler*).
