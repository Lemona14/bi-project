/* =========================================================
   Credit Risk Early-Warning System
   Script 04 - Star Schema (dw) + source views for SSIS
   Run once in SSMS before building the DW Data Flows.
   ========================================================= */
USE CreditRiskDW;
GO

/* ---------------------------------------------------------
   PART 0 - Quick check: is Total_EMI_per_month noisy?
   If MaxEMI is far above the 99th percentile (e.g. tens of
   thousands vs a few hundred), uncomment the line inside
   stg.usp_Impute_Customer_Values at the bottom of this script.
   --------------------------------------------------------- */
SELECT MAX(Total_EMI_per_month) AS MaxEMI,
       (SELECT DISTINCT PERCENTILE_DISC(0.99) WITHIN GROUP (ORDER BY Total_EMI_per_month) OVER ()
        FROM stg.Credit_Clean) AS P99_EMI
FROM stg.Credit_Clean;
GO

/* ---------------------------------------------------------
   PART 1 - Drop in dependency order (safe to re-run)
   --------------------------------------------------------- */
IF OBJECT_ID('dw.Fact_Credit_Monthly')      IS NOT NULL DROP TABLE dw.Fact_Credit_Monthly;
IF OBJECT_ID('dw.Bridge_Customer_LoanType') IS NOT NULL DROP TABLE dw.Bridge_Customer_LoanType;
IF OBJECT_ID('dw.Dim_Customer')             IS NOT NULL DROP TABLE dw.Dim_Customer;
IF OBJECT_ID('dw.Dim_Occupation')           IS NOT NULL DROP TABLE dw.Dim_Occupation;
IF OBJECT_ID('dw.Dim_Payment_Behaviour')    IS NOT NULL DROP TABLE dw.Dim_Payment_Behaviour;
IF OBJECT_ID('dw.Dim_Loan_Type')            IS NOT NULL DROP TABLE dw.Dim_Loan_Type;
IF OBJECT_ID('dw.Dim_Credit_Score')         IS NOT NULL DROP TABLE dw.Dim_Credit_Score;
GO

/* ---------------------------------------------------------
   PART 2 - Dimensions
   (dw.Dim_Month already exists from script 02)
   --------------------------------------------------------- */
CREATE TABLE dw.Dim_Credit_Score (
    Score_Key     INT          NOT NULL PRIMARY KEY,
    Credit_Score  NVARCHAR(20) NOT NULL UNIQUE,
    Score_Rank    INT          NOT NULL,   -- 1 = Poor, 2 = Standard, 3 = Good
    Risk_Level    NVARCHAR(20) NOT NULL
);
INSERT INTO dw.Dim_Credit_Score VALUES
 (1, 'Poor',     1, 'High Risk'),
 (2, 'Standard', 2, 'Medium Risk'),
 (3, 'Good',     3, 'Low Risk');
GO

CREATE TABLE dw.Dim_Customer (
    Customer_Key           INT IDENTITY(1,1) PRIMARY KEY,
    Customer_ID            NVARCHAR(50)  NOT NULL UNIQUE,
    Age                    INT,
    Age_Group              NVARCHAR(10),
    Annual_Income          DECIMAL(18,2),
    Monthly_Inhand_Salary  DECIMAL(18,2),
    Income_Band            NVARCHAR(20),
    Type_of_Loan           NVARCHAR(500)
);

CREATE TABLE dw.Dim_Occupation (
    Occupation_Key   INT IDENTITY(1,1) PRIMARY KEY,
    Occupation       NVARCHAR(100) NOT NULL UNIQUE,
    Occupation_Label NVARCHAR(100),
    Sector           NVARCHAR(100)
);

CREATE TABLE dw.Dim_Payment_Behaviour (
    Behaviour_Key     INT IDENTITY(1,1) PRIMARY KEY,
    Payment_Behaviour NVARCHAR(100) NOT NULL UNIQUE,
    Spending_Level    NVARCHAR(20),
    Payment_Size      NVARCHAR(20),
    Behaviour_Label   NVARCHAR(60)
);

CREATE TABLE dw.Dim_Loan_Type (
    Loan_Type_Key INT IDENTITY(1,1) PRIMARY KEY,
    Loan_Type     NVARCHAR(100) NOT NULL UNIQUE
);

/* Many-to-many: one customer can hold several loan types */
CREATE TABLE dw.Bridge_Customer_LoanType (
    Customer_Key  INT NOT NULL REFERENCES dw.Dim_Customer(Customer_Key),
    Loan_Type_Key INT NOT NULL REFERENCES dw.Dim_Loan_Type(Loan_Type_Key),
    Loan_Count    INT NOT NULL,
    PRIMARY KEY (Customer_Key, Loan_Type_Key)
);
GO

/* ---------------------------------------------------------
   PART 3 - Fact table (grain = one customer per month)
   --------------------------------------------------------- */
CREATE TABLE dw.Fact_Credit_Monthly (
    Fact_Key                 BIGINT IDENTITY(1,1) PRIMARY KEY,
    Customer_Key             INT NOT NULL REFERENCES dw.Dim_Customer(Customer_Key),
    Month_Num                INT NOT NULL REFERENCES dw.Dim_Month(Month_Num),
    Occupation_Key           INT NOT NULL REFERENCES dw.Dim_Occupation(Occupation_Key),
    Behaviour_Key            INT NOT NULL REFERENCES dw.Dim_Payment_Behaviour(Behaviour_Key),
    Score_Key                INT NOT NULL REFERENCES dw.Dim_Credit_Score(Score_Key),
    Record_ID                NVARCHAR(50),
    -- degenerate attributes
    Credit_Mix               NVARCHAR(50),
    Payment_of_Min_Amount    NVARCHAR(50),
    -- measures
    Num_Bank_Accounts        INT,
    Num_Credit_Card          INT,
    Interest_Rate            INT,
    Num_of_Loan              INT,
    Delay_from_due_date      INT,
    Num_of_Delayed_Payment   INT,
    Changed_Credit_Limit     DECIMAL(10,2),
    Num_Credit_Inquiries     INT,
    Outstanding_Debt         DECIMAL(18,2),
    Credit_Utilization_Ratio DECIMAL(6,2),
    Credit_History_Months    INT,
    Total_EMI_per_month      DECIMAL(18,2),
    Amount_invested_monthly  DECIMAL(18,2),
    Monthly_Balance          DECIMAL(18,2),
    -- early-warning columns
    Score_Rank               INT,
    Prev_Score_Rank          INT NULL,
    Score_Change             INT,
    Is_Downgrade             BIT,
    Is_Upgrade               BIT
);
GO

/* ---------------------------------------------------------
   PART 4 - Source views used by the SSIS Data Flows
   --------------------------------------------------------- */

-- Distinct occupations (left side of the Merge Join)
CREATE OR ALTER VIEW stg.vw_Occupation_Source AS
SELECT DISTINCT CAST(Occupation AS NVARCHAR(100)) AS Occupation
FROM stg.Credit_Clean;
GO

-- One row per customer (latest month)
CREATE OR ALTER VIEW stg.vw_Customer_Source AS
SELECT Customer_ID, Age,
       CAST(Annual_Income         AS DECIMAL(18,2)) AS Annual_Income,
       CAST(Monthly_Inhand_Salary AS DECIMAL(18,2)) AS Monthly_Inhand_Salary,
       Type_of_Loan
FROM (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY Customer_ID ORDER BY Month_Num DESC) AS rn
    FROM stg.Credit_Clean
) x
WHERE rn = 1;
GO

-- Distinct payment behaviours
CREATE OR ALTER VIEW stg.vw_Behaviour_Source AS
SELECT DISTINCT Payment_Behaviour
FROM stg.Credit_Clean;
GO

-- Fact source with month-over-month score change (early warning)
CREATE OR ALTER VIEW stg.vw_Fact_Source AS
WITH s AS (
    SELECT c.*,
           CASE c.Credit_Score WHEN 'Poor' THEN 1 WHEN 'Standard' THEN 2 WHEN 'Good' THEN 3 END AS Score_Rank
    FROM stg.Credit_Clean c
), l AS (
    SELECT s.*,
           LAG(Score_Rank) OVER (PARTITION BY Customer_ID ORDER BY Month_Num) AS Prev_Score_Rank
    FROM s
)
SELECT
    ID AS Record_ID, Customer_ID, Month_Num, Occupation, Payment_Behaviour, Credit_Score,
    Credit_Mix, Payment_of_Min_Amount,
    Num_Bank_Accounts, Num_Credit_Card, Interest_Rate, Num_of_Loan,
    Delay_from_due_date, Num_of_Delayed_Payment,
    CAST(Changed_Credit_Limit     AS DECIMAL(10,2)) AS Changed_Credit_Limit,
    Num_Credit_Inquiries,
    CAST(Outstanding_Debt         AS DECIMAL(18,2)) AS Outstanding_Debt,
    CAST(Credit_Utilization_Ratio AS DECIMAL(6,2))  AS Credit_Utilization_Ratio,
    Credit_History_Months,
    CAST(Total_EMI_per_month      AS DECIMAL(18,2)) AS Total_EMI_per_month,
    CAST(Amount_invested_monthly  AS DECIMAL(18,2)) AS Amount_invested_monthly,
    CAST(Monthly_Balance          AS DECIMAL(18,2)) AS Monthly_Balance,
    Score_Rank,
    Prev_Score_Rank,
    Score_Rank - ISNULL(Prev_Score_Rank, Score_Rank) AS Score_Change,
    CAST(CASE WHEN Prev_Score_Rank IS NOT NULL AND Score_Rank < Prev_Score_Rank THEN 1 ELSE 0 END AS BIT) AS Is_Downgrade,
    CAST(CASE WHEN Prev_Score_Rank IS NOT NULL AND Score_Rank > Prev_Score_Rank THEN 1 ELSE 0 END AS BIT) AS Is_Upgrade
FROM l;
GO

/* ---------------------------------------------------------
   PART 5 - Procedures called by SSIS
   --------------------------------------------------------- */

-- Empty the DW before each load (static dims Month / Credit_Score are kept)
CREATE OR ALTER PROCEDURE dw.usp_Reset_DW
AS
BEGIN
    SET NOCOUNT ON;
    TRUNCATE TABLE dw.Fact_Credit_Monthly;
    TRUNCATE TABLE dw.Bridge_Customer_LoanType;
    DELETE FROM dw.Dim_Customer;           DBCC CHECKIDENT ('dw.Dim_Customer', RESEED, 0) WITH NO_INFOMSGS;
    DELETE FROM dw.Dim_Occupation;         DBCC CHECKIDENT ('dw.Dim_Occupation', RESEED, 0) WITH NO_INFOMSGS;
    DELETE FROM dw.Dim_Payment_Behaviour;  DBCC CHECKIDENT ('dw.Dim_Payment_Behaviour', RESEED, 0) WITH NO_INFOMSGS;
    DELETE FROM dw.Dim_Loan_Type;          DBCC CHECKIDENT ('dw.Dim_Loan_Type', RESEED, 0) WITH NO_INFOMSGS;
END
GO

-- Split "Auto Loan, Payday Loan, and Home Equity Loan" into rows
CREATE OR ALTER PROCEDURE dw.usp_Load_LoanTypes
AS
BEGIN
    SET NOCOUNT ON;

    ;WITH split AS (
        SELECT c.Customer_Key,
               LTRIM(RTRIM(v.value)) AS Loan_Type
        FROM dw.Dim_Customer c
        CROSS APPLY STRING_SPLIT(REPLACE(c.Type_of_Loan, ' and ', ' '), ',') v
        WHERE LTRIM(RTRIM(v.value)) <> ''
    )
    SELECT * INTO #split FROM split;

    INSERT INTO dw.Dim_Loan_Type (Loan_Type)
    SELECT DISTINCT Loan_Type FROM #split;

    INSERT INTO dw.Bridge_Customer_LoanType (Customer_Key, Loan_Type_Key, Loan_Count)
    SELECT s.Customer_Key, t.Loan_Type_Key, COUNT(*)
    FROM #split s
    JOIN dw.Dim_Loan_Type t ON t.Loan_Type = s.Loan_Type
    GROUP BY s.Customer_Key, t.Loan_Type_Key;
END
GO

/* ---------------------------------------------------------
   PART 6 - Only if PART 0 showed noisy EMI values:
   open script 03, add this line to stg.usp_Impute_Customer_Values
   (section 1), re-run script 03, then re-run the package:
       EXEC stg.usp_FillMode 'Total_EMI_per_month', @OverwriteAll = 1;
   --------------------------------------------------------- */

/* ---------------------------------------------------------
   PART 7 - Checks after the full package run
   --------------------------------------------------------- */
SELECT 'Dim_Customer' AS T, COUNT(*) FROM dw.Dim_Customer           -- expect 12,500
 UNION ALL SELECT 'Dim_Occupation', COUNT(*) FROM dw.Dim_Occupation  -- expect 15
 UNION ALL SELECT 'Dim_Behaviour', COUNT(*) FROM dw.Dim_Payment_Behaviour  -- expect 6
 UNION ALL SELECT 'Dim_Loan_Type', COUNT(*) FROM dw.Dim_Loan_Type
 UNION ALL SELECT 'Bridge', COUNT(*) FROM dw.Bridge_Customer_LoanType
 UNION ALL SELECT 'Fact', COUNT(*) FROM dw.Fact_Credit_Monthly;      -- expect 100,000

 SELECT * FROM dw.Dim_Occupation;     -- every row must have a Sector
 SELECT * FROM dw.Dim_Loan_Type;

-- -- First early-warning insight:
SELECT m.Month_Name, SUM(CAST(f.Is_Downgrade AS INT)) AS Downgrades
FROM dw.Fact_Credit_Monthly f JOIN dw.Dim_Month m ON m.Month_Num = f.Month_Num
GROUP BY m.Month_Num, m.Month_Name ORDER BY m.Month_Num;


