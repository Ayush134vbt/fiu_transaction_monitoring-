-- Purpose: Rule 2, rapid in/out. Flag an account that receives a payment and
--           sends a similar amount on within a short time (a pass-through).

-- Rule inputs: core.Transactions only. Is_Laundering and the pattern tables are NEVER used in the view.
-- Design (v1): outbound within 24 hours of the inbound, outbound amount between
--              90% and 100% of the inbound, same currency, Reinvestment excluded, minimum 10,000.
-- Limitation: the 10,000 minimum is in each payment's own currency, so it means
--             very different sizes across the 15 currencies.
-- Expected: from thousands to a few hundred thousand pairs. If it reaches millions the rule is too loose.
-- Timings (16 Dec 2026): index build 1 min 20 s for both indexes (5,078,345 rows); candidate count on the view 5.0 s.
USE FIU_Monitoring;
GO

-- Indexes: both sides of the self-join look up an account, then a time range.
-- Equality columns first (bank, account), then the range column (timestamp).
DROP INDEX IF EXISTS IX_Txn_Receiver_Time ON core.Transactions;
DROP INDEX IF EXISTS IX_Txn_Sender_Time   ON core.Transactions;
GO
CREATE INDEX IX_Txn_Receiver_Time ON core.Transactions (To_Bank, To_Account, Txn_Timestamp)
    INCLUDE (Txn_ID, Amount_Received, Receiving_Currency, Payment_Format);
CREATE INDEX IX_Txn_Sender_Time   ON core.Transactions (From_Bank, From_Account, Txn_Timestamp)
    INCLUDE (Txn_ID, Amount_Paid, Payment_Currency, Payment_Format);
GO

DROP VIEW IF EXISTS rpt.Rapid_In_Out_Candidates;
GO
CREATE VIEW rpt.Rapid_In_Out_Candidates AS
SELECT
      i.To_Bank                         AS Account_Bank
    , i.To_Account                      AS Account_Number
    , i.Txn_ID                          AS In_Txn_ID
    , o.Txn_ID                          AS Out_Txn_ID
    , i.Txn_Timestamp                   AS In_Time
    , o.Txn_Timestamp                   AS Out_Time
    , DATEDIFF(MINUTE, i.Txn_Timestamp, o.Txn_Timestamp) AS Gap_Minutes
    , i.Receiving_Currency              AS Currency
    , i.Amount_Received                 AS In_Amount
    , o.Amount_Paid                     AS Out_Amount
FROM core.Transactions AS i
JOIN core.Transactions AS o
  ON  o.From_Bank = i.To_Bank AND o.From_Account = i.To_Account     -- out of the same account the money went into
  AND o.Txn_Timestamp >= i.Txn_Timestamp                            -- not before it arrived
  AND o.Txn_Timestamp <= DATEADD(HOUR, 24, i.Txn_Timestamp)         -- within the window
  AND o.Payment_Currency = i.Receiving_Currency                     -- same currency
  AND o.Amount_Paid BETWEEN 0.9 * i.Amount_Received AND i.Amount_Received
  AND o.Txn_ID <> i.Txn_ID
WHERE i.Payment_Format <> 'Reinvestment'
  AND o.Payment_Format <> 'Reinvestment'
  AND i.Amount_Received >= 10000;
GO

-- Expected: thousands to a few hundred thousand pairs (see the header).
SELECT COUNT(*) AS Candidate_Pairs FROM FIU_Monitoring.rpt.Rapid_In_Out_Candidates;
-- Result (16 Dec 2026): 56,234 candidate pairs.

-- Expected: fewer flagged payments than 2 x pairs, because one payment can sit in many pairs.
-- Score: flagged payments are the distinct In_ and Out_ legs. Is_Laundering is used here only to score.
DROP TABLE IF EXISTS #Flagged12;
SELECT DISTINCT t.Txn_ID, t.Is_Laundering
INTO #Flagged12
FROM FIU_Monitoring.core.Transactions AS t
WHERE t.Txn_ID IN (SELECT In_Txn_ID  FROM FIU_Monitoring.rpt.Rapid_In_Out_Candidates)
   OR t.Txn_ID IN (SELECT Out_Txn_ID FROM FIU_Monitoring.rpt.Rapid_In_Out_Candidates);

SELECT
      COUNT(*)                                                         AS Flagged_Txns
    , SUM(CASE WHEN Is_Laundering = 1 THEN 1 ELSE 0 END)               AS Flagged_Laundering
    , CAST(SUM(CASE WHEN Is_Laundering = 1 THEN 1 ELSE 0 END) AS DECIMAL(10,4))
        / COUNT(*)                                                     AS Precision_By_Txn
    , CAST(SUM(CASE WHEN Is_Laundering = 1 THEN 1 ELSE 0 END) AS DECIMAL(10,4))
        / 5177                                                         AS Recall_All_Laundering
FROM #Flagged12;
-- Result (16 Dec 2026): 81,395 flagged payments, 1,292 of them laundering; precision 1.59%,
--  recall 25.0% of all 5,177 laundering rows.

-- Expected: pattern recall is higher than non-pattern recall (pattern rows are almost all ACH moving through accounts).
-- Split the flagged laundering rows into pattern and non-pattern.
SELECT
      CASE WHEN m.Txn_ID IS NOT NULL THEN 'Pattern' ELSE 'Non-pattern' END   AS Laundering_Group
    , COUNT(*)                                                               AS Flagged_Laundering
    , CAST(COUNT(*) AS DECIMAL(10,4))
        / CASE WHEN m.Txn_ID IS NOT NULL THEN 3209 ELSE 1968 END             AS Recall_In_Group
FROM #Flagged12 AS f
LEFT JOIN FIU_Monitoring.core.Pattern_Matches AS m ON m.Txn_ID = f.Txn_ID
WHERE f.Is_Laundering = 1
GROUP BY CASE WHEN m.Txn_ID IS NOT NULL THEN 'Pattern' ELSE 'Non-pattern' END,
         CASE WHEN m.Txn_ID IS NOT NULL THEN 3209 ELSE 1968 END;
-- Result (16 Dec 2026): Pattern 1,282 of 3,209 flagged (recall 39.95%); non-pattern 10 of 1,968 flagged (recall 0.51%).

-- Expected: more than the 40% row recall, because one flagged row is enough to count an attempt.
SELECT
      COUNT(DISTINCT m.Attempt_ID)                         AS Attempts_Hit
    , CAST(COUNT(DISTINCT m.Attempt_ID) AS DECIMAL(10,4)) / 370 AS Recall_By_Attempt
FROM #Flagged12 AS f
JOIN FIU_Monitoring.core.Pattern_Matches AS m ON m.Txn_ID = f.Txn_ID;
-- Result (16 Dec 2026): 252 of 370 attempts have at least one flagged row (recall by attempt 68.1%).