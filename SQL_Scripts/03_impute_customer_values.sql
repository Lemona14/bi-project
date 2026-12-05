
USE CreditRiskDW;
GO

-- Speeds up all the PARTITION BY Customer_ID work below
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'IX_Clean_Customer')
    CREATE NONCLUSTERED INDEX IX_Clean_Customer
    ON stg.Credit_Clean (Customer_ID, Month_Num);
GO

/* ---------------------------------------------------------
   Helper 1: fill a column with the customer's MODE
   @OverwriteAll = 1 -> replace every row (for noisy columns
                        whose bad values were not turned to NULL)
   --------------------------------------------------------- */
CREATE OR ALTER PROCEDURE stg.usp_FillMode
    @Col          SYSNAME,
    @OverwriteAll BIT = 0
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @c   NVARCHAR(300) = QUOTENAME(@Col);
    DECLARE @sql NVARCHAR(MAX) = N'
    ;WITH freq AS (
        SELECT Customer_ID, ' + @c + N' AS Val,
               ROW_NUMBER() OVER (PARTITION BY Customer_ID
                                  ORDER BY COUNT(*) DESC, ' + @c + N') AS rn
        FROM stg.Credit_Clean
        WHERE ' + @c + N' IS NOT NULL
        GROUP BY Customer_ID, ' + @c + N'
    )
    UPDATE c SET ' + @c + N' = f.Val
    FROM stg.Credit_Clean c
    JOIN freq f ON f.Customer_ID = c.Customer_ID AND f.rn = 1
    WHERE ' + CASE WHEN @OverwriteAll = 1
                   THEN N'(c.' + @c + N' IS NULL OR c.' + @c + N' <> f.Val)'
                   ELSE N'c.' + @c + N' IS NULL' END + N';

    -- fallback: global mode
    UPDATE stg.Credit_Clean
    SET ' + @c + N' = (SELECT TOP 1 ' + @c + N'
                       FROM stg.Credit_Clean
                       WHERE ' + @c + N' IS NOT NULL
                       GROUP BY ' + @c + N'
                       ORDER BY COUNT(*) DESC)
    WHERE ' + @c + N' IS NULL;';
    EXEC sp_executesql @sql;
END
GO

/* ---------------------------------------------------------
   Helper 2: fill NULLs with the customer's MEDIAN
   --------------------------------------------------------- */
CREATE OR ALTER PROCEDURE stg.usp_FillMedian
    @Col SYSNAME
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @c   NVARCHAR(300) = QUOTENAME(@Col);
    DECLARE @sql NVARCHAR(MAX) = N'
    ;WITH med AS (
        SELECT DISTINCT Customer_ID,
               PERCENTILE_DISC(0.5) WITHIN GROUP (ORDER BY ' + @c + N')
                   OVER (PARTITION BY Customer_ID) AS Val
        FROM stg.Credit_Clean
        WHERE ' + @c + N' IS NOT NULL
    )
    UPDATE c SET ' + @c + N' = m.Val
    FROM stg.Credit_Clean c
    JOIN med m ON m.Customer_ID = c.Customer_ID
    WHERE c.' + @c + N' IS NULL;

    -- fallback: global median
    UPDATE stg.Credit_Clean
    SET ' + @c + N' = (SELECT DISTINCT
                           PERCENTILE_DISC(0.5) WITHIN GROUP (ORDER BY ' + @c + N') OVER ()
                       FROM stg.Credit_Clean
                       WHERE ' + @c + N' IS NOT NULL)
    WHERE ' + @c + N' IS NULL;';
    EXEC sp_executesql @sql;
END
GO

/* ---------------------------------------------------------
   Main procedure - called by SSIS (Execute SQL Task)
   --------------------------------------------------------- */
CREATE OR ALTER PROCEDURE stg.usp_Impute_Customer_Values
AS
BEGIN
    SET NOCOUNT ON;

    /* 1) Stable customer attributes -> MODE */
    EXEC stg.usp_FillMode 'Annual_Income', @OverwriteAll = 1; -- noisy values exist (e.g. x1000)
    EXEC stg.usp_FillMode 'Age';
    EXEC stg.usp_FillMode 'Occupation';
    EXEC stg.usp_FillMode 'Monthly_Inhand_Salary';
    EXEC stg.usp_FillMode 'Num_Bank_Accounts';
    EXEC stg.usp_FillMode 'Num_Credit_Card';
    EXEC stg.usp_FillMode 'Interest_Rate';
    EXEC stg.usp_FillMode 'Num_of_Loan';
    EXEC stg.usp_FillMode 'Credit_Mix';
    EXEC stg.usp_FillMode 'Payment_Behaviour';

    /* 2) Monthly behaviour -> MEDIAN */
    EXEC stg.usp_FillMedian 'Num_of_Delayed_Payment';
    EXEC stg.usp_FillMedian 'Num_Credit_Inquiries';
    EXEC stg.usp_FillMedian 'Changed_Credit_Limit';
    EXEC stg.usp_FillMedian 'Amount_invested_monthly';
    EXEC stg.usp_FillMedian 'Monthly_Balance';

    /* 3) Credit history: grows by 1 month every month.
          Base = history - month number (constant per customer)
          Missing month = Base + its month number             */
    ;WITH b AS (
        SELECT Customer_ID,
               MIN(Credit_History_Months - Month_Num) AS Base
        FROM stg.Credit_Clean
        WHERE Credit_History_Months IS NOT NULL
        GROUP BY Customer_ID
    )
    UPDATE c
    SET Credit_History_Months = b.Base + c.Month_Num
    FROM stg.Credit_Clean c
    JOIN b ON b.Customer_ID = c.Customer_ID
    WHERE c.Credit_History_Months IS NULL;
END
GO

/* ---------------------------------------------------------
   Checks to run AFTER the SSIS package finishes
   --------------------------------------------------------- */






USE CreditRiskDW;

SELECT
  SUM(CASE WHEN Age IS NULL THEN 1 ELSE 0 END)                     AS Age_Nulls,
  SUM(CASE WHEN Occupation IS NULL THEN 1 ELSE 0 END)              AS Occupation_Nulls,
  SUM(CASE WHEN Monthly_Inhand_Salary IS NULL THEN 1 ELSE 0 END)   AS Salary_Nulls,
  SUM(CASE WHEN Num_of_Loan IS NULL THEN 1 ELSE 0 END)             AS Loan_Nulls,
  SUM(CASE WHEN Interest_Rate IS NULL THEN 1 ELSE 0 END)           AS Interest_Nulls,
  SUM(CASE WHEN Num_of_Delayed_Payment IS NULL THEN 1 ELSE 0 END)  AS Delayed_Nulls,
  SUM(CASE WHEN Credit_Mix IS NULL THEN 1 ELSE 0 END)              AS CreditMix_Nulls,
  SUM(CASE WHEN Credit_History_Months IS NULL THEN 1 ELSE 0 END)   AS History_Nulls,
  SUM(CASE WHEN Payment_Behaviour IS NULL THEN 1 ELSE 0 END)       AS Behaviour_Nulls,
  SUM(CASE WHEN Amount_invested_monthly IS NULL THEN 1 ELSE 0 END) AS Invest_Nulls,
  SUM(CASE WHEN Monthly_Balance IS NULL THEN 1 ELSE 0 END)         AS Balance_Nulls,
  SUM(CASE WHEN Num_Credit_Inquiries IS NULL THEN 1 ELSE 0 END)    AS Inquiries_Nulls,
  SUM(CASE WHEN Changed_Credit_Limit IS NULL THEN 1 ELSE 0 END)    AS Limit_Nulls
FROM stg.Credit_Clean;

SELECT COUNT(*) AS Customers_With_More_Than_One_Occupation
FROM (SELECT Customer_ID FROM stg.Credit_Clean
      GROUP BY Customer_ID HAVING COUNT(DISTINCT Occupation) > 1) x;

SELECT Customer_ID, Month_Num, Age, Occupation, Annual_Income,
       Monthly_Inhand_Salary, Num_of_Loan, Interest_Rate,
       Credit_History_Months, Credit_Mix, Credit_Score
FROM stg.Credit_Clean
WHERE Customer_ID = 'CUS_0x2a9f'
ORDER BY Month_Num;