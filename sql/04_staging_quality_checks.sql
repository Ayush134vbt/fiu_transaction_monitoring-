
USE FIU_Monitoring;

-- Same Laundering Check from loading stage.
SELECT Is_Laundering, COUNT(*)
FROM stg.Transactions 
GROUP BY Is_Laundering;  -- Same check from stage 3 

-- Loading column name from Transactions table 
SELECT column_name
FROM information_schema.columns
WHERE table_name = 'Transactions' AND table_schema  = 'stg';
-- Result (9 Dec 2026): 11 columns, same as in stage 3.

-- Checking Dates
SELECT MIN(Txn_Timestamp), MAX(Txn_Timestamp) 
FROM stg.Transactions; 
-- Result (9 Dec 2026): 2022/09/01 00:00 to 2022/09/18 16:18. Kaggle states Sep 1-10.

--Checking Laundering Activity after 10th September 2022 
SELECT Count(*) as trans_after_10th_sept, 
SUM(CASE WHEN Is_Laundering = '1' THEN 1 ELSE 0 END) AS laundering_after_10th 
FROM stg.Transactions 
WHERE Txn_Timestamp >= '2022/09/11';
-- Result (9 Dec 2026): 1,108 rows after 10 Sep of which 655 laundering (~59%).

--  Checking for Missing Values 
SELECT 
SUM(CASE WHEN Txn_Timestamp IS NULL OR Txn_Timestamp = ' ' THEN 1 ELSE 0 END) AS time_stamp_missing, 
SUM(CASE WHEN From_Bank IS NULL OR From_Bank = ' ' THEN 1 ELSE 0 END) AS From_Bank_missing,
SUM(CASE WHEN From_Account IS NULL OR From_Account = ' ' THEN 1 ELSE 0 END) AS From_Account_missing,
SUM(CASE WHEN To_Bank IS NULL OR To_Bank = ' ' THEN 1 ELSE 0 END) AS To_Bank_missing,
SUM(CASE WHEN To_Account IS NULL OR To_Account = ' ' THEN 1 ELSE 0 END) AS To_Account_missing,
SUM(CASE WHEN Amount_Received IS NULL OR Amount_Received = ' ' THEN 1 ELSE 0 END) AS Amount_Received_missing,
SUM(CASE WHEN Receiving_Currency IS NULL OR Receiving_Currency = ' ' THEN 1 ELSE 0 END) AS Receiving_Currency_missing,
SUM(CASE WHEN Amount_Paid IS NULL OR Amount_Paid = ' ' THEN 1 ELSE 0 END) AS  Amount_Paid_missing,
SUM(CASE WHEN Payment_Currency IS NULL OR Payment_Currency  = ' ' THEN 1 ELSE 0 END) AS  Payment_Currency_missing,
SUM(CASE WHEN Payment_Format IS NULL OR Payment_Format  = ' ' THEN 1 ELSE 0 END) AS  Payment_Format_missing,
SUM(CASE WHEN Is_Laundering IS NULL OR Is_Laundering  = ' ' THEN 1 ELSE 0 END) AS  Is_Laundering_missing
FROM stg.Transactions;
--Result (9 Dec 2026): No missing values in any of the columns, 

-- Checking for Duplicates 
SELECT Bank_ID, Account_Number, COUNT(*) AS times_listed
FROM stg.Accounts 
GROUP BY Bank_ID, Account_Number
Having Count(*) > 1;
--Result (9 Dec 2026): No duplicate values in any of the columns, 

-- Comparing Character Length to Dictionary for Transactions Table
SELECT
MAX(LEN(Txn_Timestamp)) AS TimeStamp_Len,
MAX(LEN(From_bank)) AS From_bank_Len,
MAX(LEN(From_Account)) AS From_Account_Len,
MAX(LEN(To_Bank)) AS To_Bank_Len,
MAX(LEN(To_Account)) AS To_Account_Len,
MAX(LEN(Receiving_Currency)) AS Receiving_Currency_Len,
MAX(LEN(Payment_Currency)) AS Payment_Currency_Len,
MAX(LEN(Payment_Format)) AS Payment_Format_Len,
MAX(LEN(Amount_Paid)) AS Amount_Paid_Len,
MAX(LEN(Amount_Received)) AS Amount_Received_Len
FROM stg.Transactions;
-- Result (9 Dec 2026): All columns are within the character length




