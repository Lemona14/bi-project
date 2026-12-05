USE CreditRiskDW;
GO
DROP TABLE IF EXISTS stg.Credit_Raw;
GO
CREATE TABLE stg.Credit_Raw (
    ID NVARCHAR(100), Customer_ID NVARCHAR(100), [Month] NVARCHAR(100),
    Name NVARCHAR(100), Age NVARCHAR(100), SSN NVARCHAR(100),
    Occupation NVARCHAR(100), Annual_Income NVARCHAR(100),
    Monthly_Inhand_Salary NVARCHAR(100), Num_Bank_Accounts NVARCHAR(100),
    Num_Credit_Card NVARCHAR(100), Interest_Rate NVARCHAR(100),
    Num_of_Loan NVARCHAR(100), Type_of_Loan NVARCHAR(500),
    Delay_from_due_date NVARCHAR(100), Num_of_Delayed_Payment NVARCHAR(100),
    Changed_Credit_Limit NVARCHAR(100), Num_Credit_Inquiries NVARCHAR(100),
    Credit_Mix NVARCHAR(100), Outstanding_Debt NVARCHAR(100),
    Credit_Utilization_Ratio NVARCHAR(100), Credit_History_Age NVARCHAR(100),
    Payment_of_Min_Amount NVARCHAR(100), Total_EMI_per_month NVARCHAR(100),
    Amount_invested_monthly NVARCHAR(100), Payment_Behaviour NVARCHAR(100),
    Monthly_Balance NVARCHAR(100), Credit_Score NVARCHAR(100),
    Load_Date DATETIME NOT NULL DEFAULT GETDATE()
);

SELECT COUNT(*) FROM stg.Credit_Raw;
SELECT TOP 20 * FROM stg.Credit_Raw;




SELECT COUNT(*) AS Fact_Rows FROM dw.Fact_Credit_Monthly;
SELECT m.Month_Name, SUM(CAST(f.Is_Downgrade AS INT)) AS Downgrades
FROM dw.Fact_Credit_Monthly f JOIN dw.Dim_Month m ON m.Month_Num = f.Month_Num
GROUP BY m.Month_Num, m.Month_Name ORDER BY m.Month_Num;