-- Purpose: build core.Accounts and core.Transactions from staging.
-- Reads stg only; safe to rerun.

USE FIU_Monitoring;
GO

-- Drop order: Transactions first, because its foreign keys point at Accounts.
DROP TABLE IF EXISTS core.Transactions;
DROP TABLE IF EXISTS core.Accounts;
DROP TABLE IF EXISTS core.Rejected_Transactions;

-- One row per account (bank + account number).
CREATE TABLE core.Accounts (
    Bank_ID         INT          NOT NULL,
    Account_Number  VARCHAR(9)   NOT NULL,
    Bank_Name       VARCHAR(30)  NOT NULL,
    Entity_ID       VARCHAR(9)   NOT NULL,
    Entity_Name     VARCHAR(26)  NOT NULL,
    CONSTRAINT PK_Accounts PRIMARY KEY (Bank_ID, Account_Number)
);

-- One row per transaction.
CREATE TABLE core.Transactions (
    Txn_ID              INT            NOT NULL PRIMARY KEY,
    Txn_Timestamp       DATETIME2(0)   NOT NULL,
    From_Bank           INT            NOT NULL,
    From_Account        VARCHAR(9)     NOT NULL,
    To_Bank             INT            NOT NULL,
    To_Account          VARCHAR(9)     NOT NULL,
    Amount_Received     DECIMAL(22,6)  NOT NULL,
    Receiving_Currency  VARCHAR(17)    NOT NULL,
    Amount_Paid         DECIMAL(22,6)  NOT NULL,
    Payment_Currency    VARCHAR(17)    NOT NULL,
    Payment_Format      VARCHAR(12)    NOT NULL,
    Is_Laundering       BIT            NOT NULL,
    CONSTRAINT FK_Txn_Sender FOREIGN KEY (From_Bank, From_Account)
        REFERENCES core.Accounts (Bank_ID, Account_Number),
    CONSTRAINT FK_Txn_Receiver FOREIGN KEY (To_Bank, To_Account)
        REFERENCES core.Accounts (Bank_ID, Account_Number)
);

-- Rows that fail conversion are kept as text, with the same sizes as stg.Transactions.
CREATE TABLE core.Rejected_Transactions (
    Txn_ID              INT          NOT NULL PRIMARY KEY,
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
    Is_Laundering       VARCHAR(10)  NULL,
    Reject_Reason       VARCHAR(50)  NOT NULL
);

-- Load core.Accounts. Bank_ID becomes INT (script 07: 0 conversion failures).
INSERT INTO core.Accounts (Bank_ID, Account_Number, Bank_Name, Entity_ID, Entity_Name)
SELECT TRY_CAST(Bank_ID AS INT),
       Account_Number,
       Bank_Name,
       Entity_ID,
       Entity_Name
FROM stg.Accounts;

-- Expecting 518,581 (every staging row).
SELECT COUNT(*) AS accounts_loaded
FROM core.Accounts;
-- Result (11 Dec 2026): 518581

-- Number every staging row once and note why it can't be typed (NULL = good row).
DROP TABLE IF EXISTS #numbered;

SELECT
    ROW_NUMBER() OVER (ORDER BY Txn_Timestamp, From_Bank, From_Account, To_Bank, To_Account,
        Amount_Received, Receiving_Currency, Amount_Paid, Payment_Currency,
        Payment_Format, Is_Laundering) AS Txn_ID,
    *,
    CASE
        WHEN TRY_CONVERT(DATETIME2(0), REPLACE(NULLIF(Txn_Timestamp, ''), '/', '-')) IS NULL THEN 'BAD_TIMESTAMP'
        WHEN TRY_CAST(NULLIF(From_Bank, '') AS INT) IS NULL
          OR TRY_CAST(NULLIF(To_Bank, '') AS INT) IS NULL THEN 'BAD_BANK'
        WHEN TRY_CAST(Amount_Received AS DECIMAL(22,6)) IS NULL
          OR TRY_CAST(Amount_Paid AS DECIMAL(22,6)) IS NULL THEN 'BAD_AMOUNT'
        WHEN Is_Laundering IS NULL OR Is_Laundering NOT IN ('0', '1') THEN 'BAD_LABEL'
        WHEN From_Account IS NULL OR To_Account IS NULL OR Receiving_Currency IS NULL
          OR Payment_Currency IS NULL OR Payment_Format IS NULL THEN 'MISSING_TEXT'
    END AS Reject_Reason
INTO #numbered
FROM stg.Transactions;

-- Good rows, converted to core types.
INSERT INTO core.Transactions
    (Txn_ID, Txn_Timestamp, From_Bank, From_Account, To_Bank, To_Account,
     Amount_Received, Receiving_Currency, Amount_Paid, Payment_Currency, Payment_Format, Is_Laundering)
SELECT Txn_ID,
       TRY_CONVERT(DATETIME2(0), REPLACE(Txn_Timestamp, '/', '-')),
       TRY_CAST(From_Bank AS INT),
       From_Account,
       TRY_CAST(To_Bank AS INT),
       To_Account,
       TRY_CAST(Amount_Received AS DECIMAL(22,6)),
       Receiving_Currency,
       TRY_CAST(Amount_Paid AS DECIMAL(22,6)),
       Payment_Currency,
       Payment_Format,
       TRY_CAST(Is_Laundering AS BIT)
FROM #numbered
WHERE Reject_Reason IS NULL;

-- Bad rows, kept as the original text.
INSERT INTO core.Rejected_Transactions
    (Txn_ID, Txn_Timestamp, From_Bank, From_Account, To_Bank, To_Account,
     Amount_Received, Receiving_Currency, Amount_Paid, Payment_Currency, Payment_Format,
     Is_Laundering, Reject_Reason)
SELECT Txn_ID, Txn_Timestamp, From_Bank, From_Account, To_Bank, To_Account,
       Amount_Received, Receiving_Currency, Amount_Paid, Payment_Currency, Payment_Format,
       Is_Laundering, Reject_Reason
FROM #numbered
WHERE Reject_Reason IS NOT NULL;

-- Check 1:  Transactions Count: Expecting 5,078,345
SELECT COUNT(*) AS Transactions_loaded
FROM core.Transactions;
-- Result (11 Dec 2026): 5,078,345


-- Check 2: rejected rows. Expecting 0.
SELECT COUNT(*) AS rejected_rows
FROM core.Rejected_Transactions;
-- Result (11 Dec 2026): 0

-- Check 3: rows per label. Expecting 0 = 5,073,168 and 1 = 5,177.
SELECT Is_Laundering, COUNT(*) AS txn_count
FROM core.Transactions
GROUP BY Is_Laundering
ORDER BY Is_Laundering;
-- Result (11 Dec 2026): Rows Reconcile: 0 = 5,073,168 and 1 = 5,177.

-- Check 4: date range. Expecting 2022-09-01 00:00 to 2022-09-18 16:18, as in script 04.
SELECT MIN(Txn_Timestamp) AS first_timestamp,
       MAX(Txn_Timestamp) AS last_timestamp
FROM core.Transactions;
-- Result (11 Dec 2026): 2022-09-01 00:00:00 and 2022-09-18 16:18:00 as expected.

-- Check 5: amount ranges. Expecting all amounts above 0.
SELECT MIN(Amount_Received) AS min_amount_received,
       MAX(Amount_Received) AS max_amount_received,
       MIN(Amount_Paid)     AS min_amount_paid,
       MAX(Amount_Paid)     AS max_amount_paid
FROM core.Transactions;
-- Result (11 Dec 2026): received and paid both run from 0.000001 to 1,046,302,363,293.48.

-- Check 6a: the largest amount received. Recording its currency, format and label.
SELECT TOP 1 Txn_ID, Amount_Received, Receiving_Currency, Payment_Format, Is_Laundering
FROM FIU_Monitoring.core.Transactions
ORDER BY Amount_Received DESC, Txn_ID;
-- Result (11 Dec 2026): Amount Received: 1046302363293.480000 , Currency: Yen, Format: ACH, Txn_ID: 3129006, Is Laundering = 0.

-- Check 6b: one of the smallest amounts received
SELECT TOP 1 Txn_ID, Amount_Received, Receiving_Currency, Payment_Format, Is_Laundering
FROM core.Transactions
ORDER BY Amount_Received, Txn_ID;
-- Result (11 Dec 2026): One row: Txn_ID: 7459, Amount Received 0.000001, Currency: Bitcoin, Format: ACH, Is Laundering = 0

-- Check 7: payment formats. Expecting ACH, Cheque, Credit Card, Wire, Cash, Reinvestment, Bitcoin.
SELECT Payment_Format, COUNT(*) AS txn_count
FROM core.Transactions
GROUP BY Payment_Format
ORDER BY txn_count DESC;
-- Result (11 Dec 2026): 
-- Cheque: 1864331 
-- Credit Card: 1323324
-- ACH: 600797
-- Cash: 490891
-- Reinvestment: 481056
-- Wire: 171855
-- Bitcoin: 146091

