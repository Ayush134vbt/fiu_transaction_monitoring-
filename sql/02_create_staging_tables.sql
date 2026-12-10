
-- Purpose: Creating the staging tables for data from the CSVs to be loaded onto
USE FIU_Monitoring;
GO

-- Creating the Transactions table --- (11 columns)
DROP TABLE IF EXISTS stg.Transactions;
CREATE TABLE stg.Transactions (
    Txn_Timestamp       VARCHAR(30)  NULL,
    From_Bank           VARCHAR(20)  NULL,
    From_Account        VARCHAR(30)  NULL,
    To_Bank             VARCHAR(20)  NULL,
    To_Account          VARCHAR(30)  NULL,
    Amount_Received     VARCHAR(40)  NULL,
    Receiving_Currency  VARCHAR(50)  NULL,
    Amount_Paid         VARCHAR(40)  NULL,
    Payment_Currency    VARCHAR(50)  NULL,
    Payment_Format      VARCHAR(50)  NULL,
    Is_Laundering       VARCHAR(10)  NULL
);

 -- Creating Accounts table (5 columns)
DROP TABLE IF EXISTS stg.Accounts;
CREATE TABLE stg.Accounts (
    Bank_Name           VARCHAR(100) NULL,
    Bank_ID             VARCHAR(20)  NULL,
    Account_Number      VARCHAR(30)  NULL,
    Entity_ID           VARCHAR(30)  NULL,
    Entity_Name         VARCHAR(100) NULL
);
GO

SELECT TABLE_SCHEMA, TABLE_NAME, COLUMN_NAME, DATA_TYPE, CHARACTER_MAXIMUM_LENGTH
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA = 'stg'
ORDER BY TABLE_NAME, ORDINAL_POSITION;