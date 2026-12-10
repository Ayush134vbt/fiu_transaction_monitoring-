-- Purpose: Running Quality Checks for dates, missing values, duplicates, character legnths, currency types, decimal places.

USE FIU_Monitoring;

-- Same Laundering Check from loading stage.
SELECT Is_Laundering, COUNT(*) AS Txn_Count
FROM stg.Transactions 
GROUP BY Is_Laundering;  -- Same check from script 3 
-- Result (9 Dec 2026): 0 = 5,073,168, 1 = 5,177 (~0.10% laundering).

-- Listing column name from Transactions table 
SELECT column_name
FROM information_schema.columns
WHERE table_name = 'Transactions' AND table_schema  = 'stg';
-- Result (9 Dec 2026): 11 columns, same as in script 3.

-- Checking Dates
SELECT MIN(Txn_Timestamp) AS Min_Timestamp, MAX(Txn_Timestamp) AS Max_Timestamp
FROM stg.Transactions; 
-- Result (9 Dec 2026): 2022/09/01 00:00 to 2022/09/18 16:18. Kaggle states Sep 1-10.

-- Checking Laundering Activity after 10th September 2022 
SELECT Count(*) as trans_after_10th_sept, 
SUM(CASE WHEN Is_Laundering = '1' THEN 1 ELSE 0 END) AS laundering_after_10th 
FROM stg.Transactions 
WHERE Txn_Timestamp >= '2022/09/11';
-- Result (9 Dec 2026): 1,108 rows after 10 Sep of which 655 laundering (~59%).

--  Checking for Missing Values in Transactions Table
SELECT 
SUM(CASE WHEN Txn_Timestamp IS NULL OR Txn_Timestamp = '' THEN 1 ELSE 0 END) AS Time_Stamp_missing, 
SUM(CASE WHEN From_Bank IS NULL OR From_Bank = '' THEN 1 ELSE 0 END) AS From_Bank_missing,
SUM(CASE WHEN From_Account IS NULL OR From_Account = '' THEN 1 ELSE 0 END) AS From_Account_missing,
SUM(CASE WHEN To_Bank IS NULL OR To_Bank = '' THEN 1 ELSE 0 END) AS To_Bank_missing,
SUM(CASE WHEN To_Account IS NULL OR To_Account = '' THEN 1 ELSE 0 END) AS To_Account_missing,
SUM(CASE WHEN Amount_Received IS NULL OR Amount_Received = '' THEN 1 ELSE 0 END) AS Amount_Received_missing,
SUM(CASE WHEN Receiving_Currency IS NULL OR Receiving_Currency = '' THEN 1 ELSE 0 END) AS Receiving_Currency_missing,
SUM(CASE WHEN Amount_Paid IS NULL OR Amount_Paid = '' THEN 1 ELSE 0 END) AS  Amount_Paid_missing,
SUM(CASE WHEN Payment_Currency IS NULL OR Payment_Currency  = '' THEN 1 ELSE 0 END) AS  Payment_Currency_missing,
SUM(CASE WHEN Payment_Format IS NULL OR Payment_Format  = '' THEN 1 ELSE 0 END) AS  Payment_Format_missing,
SUM(CASE WHEN Is_Laundering IS NULL OR Is_Laundering  = '' THEN 1 ELSE 0 END) AS  Is_Laundering_missing
FROM stg.Transactions;
-- Result (9 Dec 2026): No missing values in any of the columns

-- Checking for Missing Values in Accounts Table
SELECT 
SUM(CASE WHEN Bank_Name IS NULL OR Bank_Name = '' THEN 1 ELSE 0 END) AS Bank_Name_missing,
SUM(CASE WHEN Account_Number IS NULL OR Account_Number = '' THEN 1 ELSE 0 END) AS Account_Number_missing,
SUM(CASE WHEN Bank_ID IS NULL OR Bank_ID = '' THEN 1 ELSE 0 END) AS Bank_ID_missing,
SUM(CASE WHEN Entity_ID IS NULL OR Entity_ID = '' THEN 1 ELSE 0 END) AS Entity_ID_missing,
SUM(CASE WHEN Entity_Name IS NULL OR Entity_Name = '' THEN 1 ELSE 0 END) AS Entity_Name_missing
FROM stg.Accounts;
--Result (9 Dec 2026): No missing values in any of the columns


-- Checking for Duplicate Bank_ID + Account_Number pairs in Accounts Table. 
SELECT Bank_ID, Account_Number, COUNT(*) AS times_listed
FROM stg.Accounts 
GROUP BY Bank_ID, Account_Number
Having Count(*) > 1;
-- Result (9 Dec 2026):No duplicate Bank_ID + Account_Number pairs. 

-- Comparing Character Length to Dictionary for Transactions Table
SELECT
MAX(LEN(Txn_Timestamp)) AS TimeStamp_Len,
MAX(LEN(From_Bank)) AS From_Bank_Len,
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
-- TimeStamp_Len = 16, From_Bank_Len = 7, From_Account_Len = 9, To_Bank_Len = 7,
-- To_Account_Len = 9, Receiving_Currency_Len = 17, Payment_Currency_Len = 17,
-- Payment_Format_Len = 12, Amount_Paid_Len = 16, Amount_Received_Len = 16
-- Bank IDs are 7 chars here vs 6 in Accounts: leading zeros (010 vs 10). Handle when joining in core.

-- Comparing Character Length to Dictionary for Accounts Table
SELECT 
MAX(LEN(Bank_Name)) AS Bank_Name_Len,
MAX(LEN(Bank_ID)) AS Bank_ID_Len,
MAX(LEN(Account_Number)) AS Account_Number_Len,
MAX(LEN(Entity_ID)) AS Entity_ID_Len,
MAX(LEN(Entity_Name)) AS Entity_Name_Len
FROM stg.Accounts;
-- Result (9 Dec 2026): All columns are within the character length
-- Bank_Name_Len = 30, Bank_ID_Len = 6, Account_Number_Len = 9, Entity_ID_Len = 9, Entity_Name_Len = 26

-- Distinct value counts for Receiving_Currency and Payment_Currency
SELECT COUNT(DISTINCT Receiving_Currency) AS Distinct_Receiving_Currency,
       COUNT(DISTINCT Payment_Currency) AS Distinct_Payment_Currency
FROM stg.Transactions;
-- Result (9 Dec 2026): 15 for both receiving, 15 for payment

-- Currency list: Receiving_Currency
SELECT Receiving_Currency, COUNT(*) AS Rece_Count
FROM stg.Transactions
GROUP BY Receiving_Currency
ORDER BY Rece_Count DESC;

-- Currency list: Payment_Currency
SELECT Payment_Currency, COUNT(*) AS Pay_Count
FROM stg.Transactions
GROUP BY Payment_Currency
ORDER BY Pay_Count DESC;
-- Result (9 Dec 2026): Both columns use the same 15 currencies, with identical spellings:
-- US Dollar, Euro, Swiss Franc, Yuan, Shekel, Rupee, UK Pound, Ruble, Yen, Bitcoin,
-- Canadian Dollar, Australian Dollar, Mexican Peso, Saudi Riyal, Brazil Real.
-- US Dollar and Euro dominate (~3.05M of 5.08M receiving rows, ~60%).
-- Counts differ between columns because of cross-currency transactions (see below).

-- Cross-currency transactions: rows where the two currencies differ
SELECT COUNT(*) AS Cross_Currency_Txns,
       SUM(CASE WHEN Is_Laundering = '1' THEN 1 ELSE 0 END) AS Cross_Currency_Laundering
FROM stg.Transactions
WHERE Receiving_Currency <> Payment_Currency;
-- Result (9 Dec 2026): 72,170 cross-currency transactions (~1.4%), 0 laundering.
-- Laundering in this synthetic data never changes currency, so there's no cross-currency rule; noted as a data limitation.

-- Max decimal places in amounts query
SELECT
    MAX(CASE WHEN CHARINDEX('.', Amount_Paid) = 0 THEN 0
             ELSE LEN(Amount_Paid) - CHARINDEX('.', Amount_Paid) END) AS Max_Decimals_Paid,
    MAX(CASE WHEN CHARINDEX('.', Amount_Received) = 0 THEN 0
             ELSE LEN(Amount_Received) - CHARINDEX('.', Amount_Received) END) AS Max_Decimals_Received
FROM stg.Transactions;
-- Result (9 Dec 2026): 6 max decimal places in both. Use DECIMAL(22, 6) in core.

