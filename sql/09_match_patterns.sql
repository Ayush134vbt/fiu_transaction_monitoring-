-- Purpose: link each pattern row to its transaction in core.Transactions.
USE FIU_Monitoring;
GO

DROP TABLE IF EXISTS core.Pattern_Matches;
DROP TABLE IF EXISTS #Matches;
GO

-- Every candidate match, on all transaction columns except the label (checked in Check 3).
-- Expect 3,209 rows.
SELECT p.Line_No, p.Attempt_ID, t.Txn_ID, t.Is_Laundering
INTO #Matches
FROM core.Pattern_Transactions AS p
INNER JOIN core.Transactions AS t
    ON  p.Txn_Timestamp      = t.Txn_Timestamp
    AND p.From_Bank          = t.From_Bank
    AND p.From_Account       = t.From_Account
    AND p.To_Bank            = t.To_Bank
    AND p.To_Account         = t.To_Account
    AND p.Amount_Received    = t.Amount_Received
    AND p.Receiving_Currency = t.Receiving_Currency
    AND p.Amount_Paid        = t.Amount_Paid
    AND p.Payment_Currency   = t.Payment_Currency
    AND p.Payment_Format     = t.Payment_Format;

SELECT COUNT(*) AS Candidate_Matches
FROM #Matches;
-- Result (14 Dec 2026): 3209 rows

-- Check 1: pattern rows matching more than one transaction. Expect 0.
SELECT COUNT(*) AS Multi_Match_Rows
FROM (
    SELECT Line_No
    FROM #Matches
    GROUP BY Line_No
    HAVING COUNT(*) > 1
) AS d;
-- Result (14 Dec 2026): 0 

-- Check 2: transactions claimed by more than one pattern row. Expect 0.
SELECT COUNT(*) AS Shared_Transactions
FROM (
    SELECT Txn_ID
    FROM #Matches
    GROUP BY Txn_ID
    HAVING COUNT(*) > 1
) AS d;
-- Result (14 Dec 2026): 0 

-- Check 3: matches to non-laundering transactions. Expect 0.
SELECT COUNT(*) AS Matched_Not_Laundering
FROM #Matches
WHERE Is_Laundering = 0;
-- Result (14 Dec 2026): 0 

-- Check 4 (pile X): pattern rows with no match. Expect 0.
SELECT COUNT(*) AS Unmatched_Pattern_Rows
FROM core.Pattern_Transactions AS p
WHERE NOT EXISTS (SELECT 1 FROM #Matches AS m WHERE m.Line_No = p.Line_No);
-- Result (14 Dec 2026): 0

-- Check 5 (pile Y): laundering transactions in no pattern.
-- Expect 1,968 (5,177 - 3,209) if Checks 1 to 4 pass.
SELECT COUNT(*) AS Laundering_No_Pattern
FROM core.Transactions AS t
WHERE t.Is_Laundering = 1
  AND NOT EXISTS (SELECT 1 FROM #Matches AS m WHERE m.Txn_ID = t.Txn_ID);
-- Result (14 Dec 2026):1968
GO

-- Keep the link for scoring. One row per pattern line, and no transaction used twice.
CREATE TABLE core.Pattern_Matches (
    Line_No    INT NOT NULL,
    Attempt_ID INT NOT NULL,
    Txn_ID     INT NOT NULL,
    CONSTRAINT PK_Pattern_Matches PRIMARY KEY (Line_No),
    CONSTRAINT UQ_Pattern_Matches UNIQUE (Txn_ID)
);

INSERT INTO core.Pattern_Matches (Line_No, Attempt_ID, Txn_ID)
SELECT Line_No, Attempt_ID, Txn_ID
FROM #Matches;

-- Expect 3,209 rows.
SELECT COUNT(*) AS Pattern_Matches_Loaded
FROM core.Pattern_Matches;
-- Result (14 Dec 2026): 3209
