-- Purpose: compare laundering transactions in a pattern with those in none.
USE FIU_Monitoring;
GO

-- 1. By payment format. Columns should total 3,209 and 1,968.
SELECT t.Payment_Format,
       SUM(CASE WHEN m.Txn_ID IS NOT NULL THEN 1 ELSE 0 END) AS In_Pattern,
       SUM(CASE WHEN m.Txn_ID IS NULL THEN 1 ELSE 0 END) AS No_Pattern
FROM core.Transactions AS t
LEFT JOIN core.Pattern_Matches AS m
    ON t.Txn_ID = m.Txn_ID
WHERE t.Is_Laundering = 1
GROUP BY t.Payment_Format
ORDER BY No_Pattern DESC;

-- 2. By day. Same totals.
SELECT CAST(t.Txn_Timestamp AS DATE) AS Txn_Date,
       SUM(CASE WHEN m.Txn_ID IS NOT NULL THEN 1 ELSE 0 END) AS In_Pattern,
       SUM(CASE WHEN m.Txn_ID IS NULL THEN 1 ELSE 0 END) AS No_Pattern
FROM core.Transactions AS t
LEFT JOIN core.Pattern_Matches AS m
    ON t.Txn_ID = m.Txn_ID
WHERE t.Is_Laundering = 1
GROUP BY CAST(t.Txn_Timestamp AS DATE)
ORDER BY Txn_Date;

-- 3. Amounts paid, by currency and group.
SELECT t.Payment_Currency,
       CASE WHEN m.Txn_ID IS NULL THEN 'No pattern' ELSE 'In pattern' END AS Pattern_Group,
       COUNT(*) AS Txns,
       MIN(t.Amount_Paid) AS Min_Paid,
       AVG(t.Amount_Paid) AS Avg_Paid,
       MAX(t.Amount_Paid) AS Max_Paid
FROM core.Transactions AS t
LEFT JOIN core.Pattern_Matches AS m
    ON t.Txn_ID = m.Txn_ID
WHERE t.Is_Laundering = 1
GROUP BY t.Payment_Currency,
         CASE WHEN m.Txn_ID IS NULL THEN 'No pattern' ELSE 'In pattern' END
ORDER BY t.Payment_Currency, Pattern_Group;



-- 4. Unmatched rows touching an account that appears in a pattern (at most 1,968).
WITH Pattern_Accounts AS (
    SELECT From_Bank AS Bank_ID, From_Account AS Account_Number
    FROM core.Pattern_Transactions
    UNION
    SELECT To_Bank, To_Account
    FROM core.Pattern_Transactions
)
SELECT COUNT(*) AS Unmatched_Sharing_Account
FROM core.Transactions AS t
WHERE t.Is_Laundering = 1
  AND NOT EXISTS (SELECT 1 FROM core.Pattern_Matches AS m WHERE m.Txn_ID = t.Txn_ID)
  AND EXISTS (SELECT 1 FROM Pattern_Accounts AS a
              WHERE (a.Bank_ID = t.From_Bank AND a.Account_Number = t.From_Account)
                 OR (a.Bank_ID = t.To_Bank AND a.Account_Number = t.To_Account));
-- Result (14 Dec 2026): 42           