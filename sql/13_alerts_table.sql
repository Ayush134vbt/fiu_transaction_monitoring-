-- Purpose: build rpt.Alerts, one row per flagged payment per rule, from the two rule views, then score each rule and the combination by transaction.

USE FIU_Monitoring;
GO

-- Expected: 174 structuring alerts (script 11) + 81,395 rapid in/out alerts (script 12) = 81,569 rows.
DROP TABLE IF EXISTS rpt.Alerts;
GO

CREATE TABLE rpt.Alerts (
    Alert_ID      INT IDENTITY(1,1) PRIMARY KEY,
    Rule_Name     VARCHAR(30)  NOT NULL,
    Txn_ID        BIGINT       NOT NULL,
    From_Bank     INT          NOT NULL,
    From_Account  VARCHAR(9)   NOT NULL,
    Alert_Time    DATETIME2(0) NOT NULL,   -- the payment's own timestamp
    Reason        VARCHAR(200) NOT NULL,
    CONSTRAINT UQ_Alerts_Rule_Txn UNIQUE (Rule_Name, Txn_ID)
);
GO

-- Rule 1: structuring. The view has one row per account-day, so join back to the payments.
INSERT INTO rpt.Alerts (Rule_Name, Txn_ID, From_Bank, From_Account, Alert_Time, Reason)
SELECT 'Structuring',
       t.Txn_ID, t.From_Bank, t.From_Account, t.Txn_Timestamp,
       '3 or more cash payments of 9,000 to 9,999 US dollars from one account in one day'
FROM core.Transactions AS t
JOIN rpt.Structuring_Candidates AS c
  ON t.From_Bank    = c.From_Bank
 AND t.From_Account = c.From_Account
 AND CAST(t.Txn_Timestamp AS DATE) = c.Txn_Date
WHERE t.Payment_Format   = 'Cash'
  AND t.Payment_Currency = 'US Dollar'
  AND t.Amount_Paid >= 9000 AND t.Amount_Paid < 10000;
GO

-- Rule 2: rapid in/out. Alert on both payments in each pair (inbound and outbound).
-- UNION removes a payment that appears in many pairs, so each payment gets one alert.
INSERT INTO rpt.Alerts (Rule_Name, Txn_ID, From_Bank, From_Account, Alert_Time, Reason)
SELECT 'Rapid In/Out', t.Txn_ID, t.From_Bank, t.From_Account, t.Txn_Timestamp,
       'In a rapid in/out pair: 10,000+ received, then 90-100% sent on within 24 hours'
FROM rpt.Rapid_In_Out_Candidates AS r
JOIN core.Transactions AS t ON t.Txn_ID = r.In_Txn_ID
UNION
SELECT 'Rapid In/Out', t.Txn_ID, t.From_Bank, t.From_Account, t.Txn_Timestamp,
       'In a rapid in/out pair: 10,000+ received, then 90-100% sent on within 24 hours'
FROM rpt.Rapid_In_Out_Candidates AS r
JOIN core.Transactions AS t ON t.Txn_ID = r.Out_Txn_ID;
GO

-- Check 1: counts per rule reconcile to scripts 11 and 12.
-- Expected: Structuring 174; Rapid In/Out 81,395 (the counts from scripts 11 and 12).
SELECT Rule_Name, COUNT(*) AS Alerts FROM rpt.Alerts GROUP BY Rule_Name;
-- Result (16 Dec 2026): Rapid In/Out 81,395; Structuring 174. Both match.

-- Check 2: payments flagged by both rules.
-- Expected: no guess was written before running.
SELECT COUNT(*) AS Flagged_By_Both
FROM (SELECT Txn_ID FROM rpt.Alerts GROUP BY Txn_ID HAVING COUNT(DISTINCT Rule_Name) = 2) AS x;
-- Result (16 Dec 2026): 0. The two rules flag different payments. Not guaranteed by design,
-- since a rapid in/out outbound payment can fall in the 9,000 to 9,999 band.

-- Check 3: precision, recall and lift per rule and combined, by transaction.
-- Expected: Rapid In/Out matches script 12 (1,292 laundering, 1.59% precision, 25.0% recall).
-- No guess was written before running for Structuring or Combined.
WITH Flagged AS (
    SELECT a.Rule_Name,
           a.Txn_ID,
           CAST(t.Is_Laundering AS INT) AS Is_Laundering   -- BIT can't be summed, so cast to INT
    FROM rpt.Alerts AS a
    JOIN core.Transactions AS t ON t.Txn_ID = a.Txn_ID
),
Combined AS (
    SELECT DISTINCT Txn_ID, Is_Laundering                  -- each payment once, even if flagged by both rules
    FROM Flagged
),
Per_Rule AS (
    SELECT Rule_Name,
           COUNT(*)           AS Flagged,
           SUM(Is_Laundering) AS Laundering_Flagged
    FROM Flagged
    GROUP BY Rule_Name
    UNION ALL
    SELECT 'Combined', COUNT(*), SUM(Is_Laundering)
    FROM Combined
)
SELECT Rule_Name,
       Flagged,
       Laundering_Flagged,
       CAST(100.0 * Laundering_Flagged / NULLIF(Flagged, 0) AS DECIMAL(6,2)) AS Precision_Pct,
       CAST(100.0 * Laundering_Flagged / 5177               AS DECIMAL(6,2)) AS Recall_Pct,
       CAST((1.0 * Laundering_Flagged / NULLIF(Flagged, 0)) / (5177.0 / 5078345) AS DECIMAL(6,1)) AS Lift
FROM Per_Rule
ORDER BY Rule_Name;
-- Result (16 Dec 2026), by transaction (5,177 laundering rows, base rate about 0.10%):
--   Combined     81,569 flagged, 1,292 laundering, precision 1.58%, recall 24.96%, lift 15.5
--   Rapid In/Out 81,395 flagged, 1,292 laundering, precision 1.59%, recall 24.96%, lift 15.6
--   Structuring     174 flagged,     0 laundering, precision 0.00%, recall  0.00%, lift  0.0
-- Rapid In/Out matches script 12 (25.0% recall). Adding structuring adds 174 alerts and no
-- laundering, so the combined precision is slightly lower than rapid in/out alone.