/* =========================================================
   Credit Risk Early-Warning System
   Script 02 - Tables used by the cleaning Data Flow
   Run in SSMS BEFORE building "DFT - Clean Data"
   ========================================================= */

USE CreditRiskDW;
GO

/* ---------------------------------------------------------
   PART A - Check the outlier thresholds on YOUR data first
   (run each query, look at where the "normal" values stop)
   --------------------------------------------------------- */
-- Example: frequency of Num_Bank_Accounts after removing '_'
SELECT TRY_CAST(REPLACE(Num_Bank_Accounts,'_','') AS FLOAT) AS Val, COUNT(*) AS Cnt
FROM stg.Credit_Raw
GROUP BY TRY_CAST(REPLACE(Num_Bank_Accounts,'_','') AS FLOAT)
ORDER BY Val;
-- Repeat by replacing the column name with:
-- Num_Credit_Card, Interest_Rate, Num_of_Loan,
-- Num_of_Delayed_Payment, Num_Credit_Inquiries, Age
-- The normal values form a dense block (counts in the thousands);
-- outliers appear as scattered values with counts of 1-5.
GO

/* ---------------------------------------------------------
   PART B - Month lookup (used by the Lookup transformation)
   --------------------------------------------------------- */
IF OBJECT_ID('dw.Dim_Month') IS NOT NULL DROP TABLE dw.Dim_Month;
GO
CREATE TABLE dw.Dim_Month (
    Month_Num     INT          NOT NULL PRIMARY KEY,
    Month_Name    NVARCHAR(20) NOT NULL,
    Month_Short   NVARCHAR(3)  NOT NULL,
    Quarter_Num   INT          NOT NULL,
    Quarter_Name  NVARCHAR(2)  NOT NULL
);
INSERT INTO dw.Dim_Month VALUES
 (1,'January','Jan',1,'Q1'), (2,'February','Feb',1,'Q1'),
 (3,'March','Mar',1,'Q1'),   (4,'April','Apr',2,'Q2'),
 (5,'May','May',2,'Q2'),     (6,'June','Jun',2,'Q2'),
 (7,'July','Jul',3,'Q3'),    (8,'August','Aug',3,'Q3');
GO

/* ---------------------------------------------------------
   PART C - Cleaned staging table (typed columns)
   Name and SSN are intentionally NOT kept (data privacy).
   --------------------------------------------------------- */
IF OBJECT_ID('stg.Credit_Clean') IS NOT NULL DROP TABLE stg.Credit_Clean;
GO
CREATE TABLE stg.Credit_Clean (
    ID                        NVARCHAR(50),
    Customer_ID               NVARCHAR(50),
    Month_Name                NVARCHAR(20),
    Month_Num                 INT,
    Age                       INT,
    Occupation                NVARCHAR(100),
    Annual_Income             FLOAT,
    Monthly_Inhand_Salary     FLOAT,
    Num_Bank_Accounts         INT,
    Num_Credit_Card           INT,
    Interest_Rate             INT,
    Num_of_Loan               INT,
    Type_of_Loan              NVARCHAR(500),
    Delay_from_due_date       INT,
    Num_of_Delayed_Payment    INT,
    Changed_Credit_Limit      FLOAT,
    Num_Credit_Inquiries      INT,
    Credit_Mix                NVARCHAR(50),
    Outstanding_Debt          FLOAT,
    Credit_Utilization_Ratio  FLOAT,
    Credit_History_Months     INT,
    Payment_of_Min_Amount     NVARCHAR(50),
    Total_EMI_per_month       FLOAT,
    Amount_invested_monthly   FLOAT,
    Payment_Behaviour         NVARCHAR(100),
    Monthly_Balance           FLOAT,
    Credit_Score              NVARCHAR(20)
);
GO

/* ---------------------------------------------------------
   PART D - Rejected rows (no Customer_ID or invalid target)
   --------------------------------------------------------- */
IF OBJECT_ID('stg.Credit_Rejected') IS NOT NULL DROP TABLE stg.Credit_Rejected;
GO
CREATE TABLE stg.Credit_Rejected (
    ID            NVARCHAR(50),
    Customer_ID   NVARCHAR(50),
    [Month]       NVARCHAR(50),
    Credit_Score  NVARCHAR(50),
    Reject_Date   DATETIME2 NOT NULL DEFAULT SYSDATETIME()
);
GO

/* ---------------------------------------------------------
   PART E - Checks to run AFTER the package finishes
   --------------------------------------------------------- */
-- SELECT COUNT(*) FROM stg.Credit_Clean;      -- clean + rejected must = 100000
-- SELECT COUNT(*) FROM stg.Credit_Rejected;
--
-- -- NULL count per column (these are filled in the next step)
-- SELECT
--   SUM(CASE WHEN Age IS NULL THEN 1 ELSE 0 END)                    AS Age_Nulls,
--   SUM(CASE WHEN Occupation IS NULL THEN 1 ELSE 0 END)             AS Occupation_Nulls,
--   SUM(CASE WHEN Monthly_Inhand_Salary IS NULL THEN 1 ELSE 0 END)  AS Salary_Nulls,
--   SUM(CASE WHEN Num_of_Loan IS NULL THEN 1 ELSE 0 END)            AS Loan_Nulls,
--   SUM(CASE WHEN Interest_Rate IS NULL THEN 1 ELSE 0 END)          AS Interest_Nulls,
--   SUM(CASE WHEN Num_of_Delayed_Payment IS NULL THEN 1 ELSE 0 END) AS Delayed_Nulls,
--   SUM(CASE WHEN Credit_Mix IS NULL THEN 1 ELSE 0 END)             AS CreditMix_Nulls,
--   SUM(CASE WHEN Credit_History_Months IS NULL THEN 1 ELSE 0 END)  AS History_Nulls,
--   SUM(CASE WHEN Payment_Behaviour IS NULL THEN 1 ELSE 0 END)      AS Behaviour_Nulls,
--   SUM(CASE WHEN Amount_invested_monthly IS NULL THEN 1 ELSE 0 END) AS Invest_Nulls,
--   SUM(CASE WHEN Monthly_Balance IS NULL THEN 1 ELSE 0 END)        AS Balance_Nulls
-- FROM stg.Credit_Clean;
--
-- SELECT MIN(Age), MAX(Age), MIN(Num_of_Loan), MAX(Num_of_Loan),
--        MIN(Interest_Rate), MAX(Interest_Rate) FROM stg.Credit_Clean;
SELECT name FROM sys.tables WHERE name IN ('Dim_Month','Credit_Clean','Credit_Rejected');