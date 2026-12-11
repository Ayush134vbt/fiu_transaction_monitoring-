-- Purpose: read-only checks on staging that settle the design of the core tables.

USE FIU_Monitoring;
GO

-- Check 1: is Account_Number unique on its own? Expecting no rows if it is.
SELECT Account_Number, COUNT(*) AS times_listed
FROM stg.Accounts
GROUP BY Account_Number
HAVING COUNT(*) > 1;
-- Result (11 Dec 2026): 8 account numbers, each listed twice. So 518,581 rows hold 518,573 distinct numbers.
-- The key for core.Accounts is Bank_ID + Account_Number.

-- Check 2a to 2c: bank codes that fail to convert to INT. Expecting 0 for each.
SELECT COUNT(*) AS failed_account_bank_ids
FROM stg.Accounts
WHERE TRY_CAST(Bank_ID AS INT) IS NULL;
-- Result (11 Dec 2026): 0

SELECT COUNT(*) AS failed_from_banks
FROM stg.Transactions
WHERE TRY_CAST(From_Bank AS INT) IS NULL;
-- Result (11 Dec 2026): 0

SELECT COUNT(*) AS failed_to_banks
FROM stg.Transactions
WHERE TRY_CAST(To_Bank AS INT) IS NULL;
-- Result (11 Dec 2026): 0

-- Check 2d: different spellings in Transactions that become the same number. Expecting no rows.
WITH codes AS (
    SELECT From_Bank AS code FROM stg.Transactions
    UNION                      -- removes repeats, so each spelling appears once
    SELECT To_Bank FROM stg.Transactions
)
SELECT TRY_CAST(code AS INT) AS bank_number, COUNT(*) AS spellings
FROM codes
GROUP BY TRY_CAST(code AS INT)
HAVING COUNT(*) > 1;
-- Result (11 Dec 2026): Found 58 rows, all with 2 spellings.


-- Check 2e: the same for Accounts. Expecting no rows.
SELECT TRY_CAST(Bank_ID AS INT) AS bank_number, COUNT(DISTINCT Bank_ID) AS spellings
FROM stg.Accounts
GROUP BY TRY_CAST(Bank_ID AS INT)
HAVING COUNT(DISTINCT Bank_ID) > 1;
-- Result (11 Dec 2026): No rows.

-- Check 2f: Seeing the spellings, expecting 58 rows to match 2d
WITH codes AS (
    SELECT From_Bank AS code FROM stg.Transactions
    UNION
    SELECT To_Bank FROM stg.Transactions
)
SELECT TRY_CAST(code AS INT) AS bank_number,
       MIN(code) AS first_spelling,
       MAX(code) AS second_spelling
FROM codes
GROUP BY TRY_CAST(code AS INT)
HAVING COUNT(*) > 1
ORDER BY bank_number;
-- Result (11 Dec 2026): Found 58 rows. 
-- Example row pairs: 
-- Row 1 | 10 | 0010 | 010



-- Check 2g: Bank_IDs with more than one bank name. Expecting 0 rows, hoping no two banks have been merged under one ID.
SELECT Bank_ID, COUNT(DISTINCT Bank_Name) AS bank_names
FROM stg.Accounts
GROUP BY Bank_ID
HAVING COUNT(DISTINCT Bank_Name) > 1;
-- Result (11 Dec 2026):Found 0 rows 



-- Check 2h: Deciding Test: Missing Pairs, expecting 0. 
WITH used AS (
    SELECT TRY_CAST(From_Bank AS INT) AS bank_number, From_Account AS account_number
    FROM stg.Transactions
    UNION
    SELECT TRY_CAST(To_Bank AS INT) AS bank_number, To_Account AS account_number
    FROM stg.Transactions
)
SELECT COUNT(*) AS missing_pairs
FROM used AS u
WHERE NOT EXISTS (
    SELECT 1
    FROM stg.Accounts AS a
    WHERE TRY_CAST(a.Bank_ID AS INT) = u.bank_number
      AND a.Account_Number = u.account_number
);
-- Result (11 Dec 2026): 0 missing pairs
-- 0 missing pairs, so the design is settled. Every bank and account used in Transactions 
-- is listed in Accounts. Together with 2g, that supports treating each pair of spellings as one bank.


-- Check 3a: exact duplicate transactions (all 11 columns the same).
-- No duplicates would show as repeated_groups = 0 and extra_rows = NULL.
WITH repeats AS (
    SELECT COUNT(*) AS copies
    FROM stg.Transactions
    GROUP BY Txn_Timestamp, From_Bank, From_Account, To_Bank, To_Account,
             Amount_Received, Receiving_Currency, Amount_Paid, Payment_Currency,
             Payment_Format, Is_Laundering
    HAVING COUNT(*) > 1
)
SELECT COUNT(*) AS repeated_groups,
       SUM(copies - 1) AS extra_rows
FROM repeats;
-- Result (11 Dec 2026): 9 repeated groups, 9 extra rows.


-- Check 3b: how many repeated groups are laundering? Expecting group counts that add up to 9.
WITH repeats AS (
    SELECT Is_Laundering, COUNT(*) AS copies
    FROM stg.Transactions
    GROUP BY Txn_Timestamp, From_Bank, From_Account, To_Bank, To_Account,
             Amount_Received, Receiving_Currency, Amount_Paid, Payment_Currency,
             Payment_Format, Is_Laundering
    HAVING COUNT(*) > 1
)
SELECT Is_Laundering, COUNT(*) AS repeated_groups
FROM repeats
GROUP BY Is_Laundering;
-- Result (11 Dec 2026): 9 repeated groups, 0 Is_laundering. 