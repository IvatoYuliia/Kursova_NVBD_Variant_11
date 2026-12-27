# Kursova_NVBD_Variant_11
Курсова робота з дисципліни **«Надвеликі бази даних»** на тему **««Розробка та аналіз надвеликої бази даних з використанням технологій Microsoft SQL Server»**.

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

Архітектура системи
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
