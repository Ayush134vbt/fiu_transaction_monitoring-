-- Purpose: Rule 1, structuring. Flag sender accounts that make several
--          similar-sized payments just under a limit within one day.
-- Rule inputs: core.Transactions only. Is_Laundering is NEVER used in the view.
-- Design (v1): Cash only, US Dollar only, 9,000 to just under 10,000,
--              3 or more payments by the same sending account on the same day.
-- Expected: a small number of account-days; scored separately against Is_Laundering.
USE FIU_Monitoring;
GO

DROP VIEW IF EXISTS rpt.Structuring_Candidates;
GO

CREATE VIEW rpt.Structuring_Candidates AS
SELECT
      From_Bank
    , From_Account
    , Payment_Currency
    , Payment_Format
    , CAST(Txn_Timestamp AS DATE)           AS Txn_Date
    , COUNT(*)                              AS Txn_Count
    , SUM(Amount_Paid)                      AS Total_Paid
    , MIN(Amount_Paid)                      AS Min_Paid
    , MAX(Amount_Paid)                      AS Max_Paid
FROM core.Transactions
WHERE Payment_Format   = 'Cash'
  AND Payment_Currency = 'US Dollar'
  AND Amount_Paid >= 9000
  AND Amount_Paid <  10000
GROUP BY
      From_Bank
    , From_Account
    , Payment_Currency
    , Payment_Format
    , CAST(Txn_Timestamp AS DATE)
HAVING COUNT(*) >= 3;
GO

-- Expected: a small number of account-days (under about 50).
SELECT COUNT(*) AS Flagged_Account_Days
FROM FIU_Monitoring.rpt.Structuring_Candidates;
-- Result (16 Dec 2026): 10

-- Expected: at least 30 (10 account-days, each needs 3 or more payments in the band).
-- Count all US Dollar Cash payments in the band, then compare with the rows the view flagged.
SELECT COUNT(*) AS Band_Payments
FROM FIU_Monitoring.core.Transactions
WHERE Payment_Format = 'Cash' AND Payment_Currency = 'US Dollar'
  AND Amount_Paid >= 9000 AND Amount_Paid < 10000;
-- Result (16 Dec 2026): 1,372 band payments; the view flags 174 of them (~13%) in 10 account-days.

-- Expected: at least 30, and no more than Band_Payments (1,372).
-- Collect the payments that made the flagged account-days.
DROP TABLE IF EXISTS #Flagged;

SELECT t.Txn_ID, t.Is_Laundering
INTO #Flagged
FROM FIU_Monitoring.core.Transactions AS t
JOIN FIU_Monitoring.rpt.Structuring_Candidates AS c
  ON  t.From_Bank = c.From_Bank
  AND t.From_Account = c.From_Account
  AND t.Payment_Currency = c.Payment_Currency
  AND t.Payment_Format = c.Payment_Format
  AND CAST(t.Txn_Timestamp AS DATE) = c.Txn_Date
WHERE t.Amount_Paid >= 9000 AND t.Amount_Paid < 10000;  -- repeat the band so only counted payments are kept
SELECT COUNT(*) AS Flagged_Txns FROM #Flagged;
-- Result (16 Dec 2026): 174 (about 17 per account-day, far above the minimum of 3).

-- Expected: precision is low, because only 108 Cash laundering rows exist in 5 million.
-- Score the rule. Is_Laundering is used here only to score, never inside the view.
SELECT
      COUNT(*)                                            AS Flagged_Txns
    , SUM(CASE WHEN Is_Laundering = 1 THEN 1 ELSE 0 END)  AS Flagged_Laundering
    , CAST(SUM(CASE WHEN Is_Laundering = 1 THEN 1 ELSE 0 END) AS DECIMAL(10,4))
        / COUNT(*)                                        AS Precision_By_Txn
    , CAST(SUM(CASE WHEN Is_Laundering = 1 THEN 1 ELSE 0 END) AS DECIMAL(10,4))
        / 5177                                            AS Recall_All_Laundering
    , CAST(SUM(CASE WHEN Is_Laundering = 1 THEN 1 ELSE 0 END) AS DECIMAL(10,4))
        / 108                                             AS Recall_Cash_Laundering
FROM #Flagged;
-- Result (16 Dec 2026): 174 flagged; 0 laundering; precision 0; recall 0 (all) and 0 (Cash).

-- Expected: some Cash laundering exists, but little of it inside the 9,000 to 9,999 band.
-- Why zero? Where do the 108 Cash laundering rows sit, by currency and by band?
SELECT
      Payment_Currency
    , COUNT(*)                                                         AS Cash_Laundering_Txns
    , SUM(CASE WHEN Amount_Paid >= 9000 AND Amount_Paid < 10000
               THEN 1 ELSE 0 END)                                      AS In_Band
    , MIN(Amount_Paid)                                                 AS Min_Paid
    , MAX(Amount_Paid)                                                 AS Max_Paid
FROM FIU_Monitoring.core.Transactions
WHERE Payment_Format = 'Cash' AND Is_Laundering = 1
GROUP BY Payment_Currency
ORDER BY Cash_Laundering_Txns DESC;
-- Result (16 Dec 2026): 108 Cash laundering rows in 14 currencies (US Dollar 39, Euro 23,
--   Canadian Dollar 6, four currencies with 5 each, and so on). Only 2 are in the band, both
--   Euro. US Dollar has 0 in band, with amounts from 2.60 to about 7.1 million, so they don't
--   cluster below 10,000. Conclusion: Cash laundering here is not structured under a limit.
--   v1 catches 0 of 108. Extending to Euro would catch at most 2, so I'm not tuning the rule.