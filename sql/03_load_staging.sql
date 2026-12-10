-- Purpose: Writing data into the staging tables 

-- Writing Data Into Transactions table in stg schema. 
USE FIU_Monitoring;
TRUNCATE TABLE stg.Transactions;
BULK INSERT stg.Transactions
FROM '/data/HI-Small_Trans.csv'
WITH (
    FIRSTROW = 2, 
    FIELDTERMINATOR = ',',
    ROWTERMINATOR = '0x0a',
    TABLOCK);

SELECT Is_Laundering, COUNT(*)
 FROM stg.Transactions 
 GROUP BY Is_Laundering;  -- expect 5,078345 in total -- just a reconciliation check


 TRUNCATE TABLE stg.Accounts; 
 BULK INSERT stg.Accounts
 from '/data/HI-Small_accounts.csv'
 WITH (
    FIRSTROW = 2, 
    FIELDTERMINATOR = ',',
    ROWTERMINATOR = '0x0a',
    TABLOCK);

SELECT COUNT(*) as row_count
FROM stg.Accounts; -- expecting 518,581 for reconciliation 
