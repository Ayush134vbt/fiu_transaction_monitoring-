-- Purpose: build core.Pattern_Attempts (one row per laundering attempt) and core.Pattern_Transactions
-- (one row per transaction line inside an attempt) from the raw lines in stg.Patterns_Raw.
-- Reads stg only; safe to rerun (DROP ... IF EXISTS guards, child table first).
-- Rerun 11 Dec 2026 after changing bank codes to INT: same results.

USE FIU_Monitoring;
GO

DROP TABLE IF EXISTS core.Pattern_Transactions;   -- child first: it points at Pattern_Attempts
DROP TABLE IF EXISTS core.Pattern_Attempts;       -- then the parent

-- ============================================================
-- Section 1: core.Pattern_Attempts (table and load)
-- ============================================================

-- One row per attempt. Begin_Line_No ties each attempt back to its BEGIN line in the raw file.
CREATE TABLE core.Pattern_Attempts (
    Attempt_ID      INT           NOT NULL PRIMARY KEY,
    Pattern_Type    VARCHAR(20)   NOT NULL,
    Pattern_Detail  VARCHAR(30)   NULL,        -- NULL when the header has no text after the type
    Begin_Line_No   INT           NOT NULL
);

-- Prefix length. LEN ignores trailing spaces, DATALENGTH does not.
-- Expecting LEN = 26 and DATALENGTH = 27, so the type starts at character 28.
SELECT LEN('BEGIN LAUNDERING ATTEMPT - ')        AS len_ignoring_trailing_space,
       DATALENGTH('BEGIN LAUNDERING ATTEMPT - ') AS length_with_trailing_space;
-- Result (10 Dec 2026): 26 and 27. The prefix is 27 characters (it ends with a space), so the type starts at 28.

-- Load one row per BEGIN line. The header is "<prefix><TYPE>:  <detail>", and some headers have no colon.
INSERT INTO core.Pattern_Attempts (Attempt_ID, Pattern_Type, Pattern_Detail, Begin_Line_No)
SELECT
    ROW_NUMBER() OVER (ORDER BY Line_No) AS Attempt_ID,
    LTRIM(RTRIM(SUBSTRING(Line_Text, 28, CHARINDEX(':', Line_Text + ':') - 28))) AS Pattern_Type,
    NULLIF(LTRIM(RTRIM(SUBSTRING(Line_Text, CHARINDEX(':', Line_Text + ':') + 1, LEN(Line_Text)))), '') AS Pattern_Detail,
    Line_No AS Begin_Line_No
FROM stg.Patterns_Raw
WHERE Line_Text LIKE 'BEGIN LAUNDERING ATTEMPT - %';

-- ------------------------------------------------------------
-- Attempts checks
-- ------------------------------------------------------------

-- Attempt Check 1: one row per BEGIN line. Expecting 370.
SELECT COUNT(*) AS attempts_count
FROM core.Pattern_Attempts;
-- Result (10 Dec 2026): 370, matches the 370 BEGIN lines in stg.Patterns_Raw.

-- Attempt Check 2: attempts per type. Expecting 8 types with BIPARTITE 49, CYCLE 54, FAN-IN 40, FAN-OUT 48,
-- GATHER-SCATTER 51, RANDOM 41, SCATTER-GATHER 44, STACK 43.
SELECT Pattern_Type, COUNT(*) AS attempts_count
FROM core.Pattern_Attempts
GROUP BY Pattern_Type
ORDER BY Pattern_Type;
-- Result (10 Dec 2026):
-- BIPARTITE: 49
-- CYCLE: 54
-- FAN-IN: 40
-- FAN-OUT: 48
-- GATHER-SCATTER: 51
-- RANDOM: 41
-- SCATTER-GATHER: 44
-- STACK: 43

-- Attempt Check 3: attempts with no detail text. Expecting 136 (BIPARTITE 49, SCATTER-GATHER 44, STACK 43).
SELECT Pattern_Type, COUNT(*) AS null_detail_count
FROM core.Pattern_Attempts
WHERE Pattern_Detail IS NULL
GROUP BY Pattern_Type
ORDER BY Pattern_Type;
-- Result (10 Dec 2026): 136 in total: 49 BIPARTITE, 44 SCATTER-GATHER, 43 STACK.

-- Attempt Check 4: do the column sizes fit? Expecting type <= 20 and detail <= 30.
SELECT MAX(LEN(Pattern_Type))   AS max_type_len,
       MAX(LEN(Pattern_Detail)) AS max_detail_len
FROM core.Pattern_Attempts;
-- Result (10 Dec 2026): Max type length = 14 and max detail length = 21

-- Attempt Check 5: file order is preserved. Expecting Attempt 1 = FAN-OUT at line 1 and Attempt 2 = CYCLE at line 20 (as in head -30 of the file).
SELECT TOP 2 Attempt_ID, Pattern_Type, Begin_Line_No
FROM core.Pattern_Attempts
ORDER BY Attempt_ID;
-- Result (10 Dec 2026): 1 = FAN-OUT at line 1, 2 = CYCLE at line 20

-- ============================================================
-- Section 2: core.Pattern_Transactions (table and load)
-- ============================================================

-- One row per transaction line inside an attempt. Line_No ties each row back to the raw file.
CREATE TABLE core.Pattern_Transactions (
    Line_No             INT            NOT NULL PRIMARY KEY,   -- the key: unique per raw line
    Attempt_ID          INT            NOT NULL REFERENCES core.Pattern_Attempts (Attempt_ID),  -- the link
    Txn_Timestamp       DATETIME2(0)   NOT NULL,
    From_Bank           INT     NOT NULL,
    From_Account        VARCHAR(9)     NOT NULL,
    To_Bank             INT     NOT NULL,
    To_Account          VARCHAR(9)     NOT NULL,
    Amount_Received     DECIMAL(22, 6) NOT NULL,
    Receiving_Currency  VARCHAR(17)    NOT NULL,
    Amount_Paid         DECIMAL(22, 6) NOT NULL,
    Payment_Currency    VARCHAR(17)    NOT NULL,
    Payment_Format      VARCHAR(12)    NOT NULL,
    Is_Laundering       BIT            NOT NULL
);

-- Compatibility level of the database. Expecting 160 (STRING_SPLIT with the ordinal argument needs 160).
SELECT compatibility_level FROM sys.databases WHERE name = 'FIU_Monitoring';
-- Result (10 Dec 2026): 160

-- Load. Expecting 3,209 rows, one per transaction line in stg.Patterns_Raw.
WITH numbered AS (
    -- Each line gets a running count of BEGIN lines seen so far, which equals its Attempt_ID.
    SELECT Line_No, Line_Text,
           SUM(CASE WHEN Line_Text LIKE 'BEGIN LAUNDERING ATTEMPT - %' THEN 1 ELSE 0 END)
               OVER (ORDER BY Line_No ROWS UNBOUNDED PRECEDING) AS Attempt_ID
    FROM stg.Patterns_Raw
),
fields AS (
    -- Split each transaction line at the commas, then turn the pieces back into columns.
    SELECT n.Line_No,
           n.Attempt_ID,
           MAX(CASE WHEN s.ordinal = 1  THEN s.value END) AS ts_text,
           MAX(CASE WHEN s.ordinal = 2  THEN s.value END) AS from_bank_text,
           MAX(CASE WHEN s.ordinal = 3  THEN s.value END) AS from_account_text,
           MAX(CASE WHEN s.ordinal = 4  THEN s.value END) AS to_bank_text,
           MAX(CASE WHEN s.ordinal = 5  THEN s.value END) AS to_account_text,
           MAX(CASE WHEN s.ordinal = 6  THEN s.value END) AS amount_received_text,
           MAX(CASE WHEN s.ordinal = 7  THEN s.value END) AS receiving_currency_text,
           MAX(CASE WHEN s.ordinal = 8  THEN s.value END) AS amount_paid_text,
           MAX(CASE WHEN s.ordinal = 9  THEN s.value END) AS payment_currency_text,
           MAX(CASE WHEN s.ordinal = 10 THEN s.value END) AS payment_format_text,
           MAX(CASE WHEN s.ordinal = 11 THEN s.value END) AS is_laundering_text
    FROM numbered AS n
    CROSS APPLY STRING_SPLIT(n.Line_Text, ',', 1) AS s     -- the 1 switches on the ordinal column
    WHERE n.Line_Text LIKE '2022/%'                        -- transaction lines only
    GROUP BY n.Line_No, n.Attempt_ID
)
INSERT INTO core.Pattern_Transactions
    (Line_No, Attempt_ID, Txn_Timestamp, From_Bank, From_Account, To_Bank, To_Account,
     Amount_Received, Receiving_Currency, Amount_Paid, Payment_Currency, Payment_Format, Is_Laundering)
SELECT Line_No,
       Attempt_ID,
       TRY_CONVERT(DATETIME2(0), REPLACE(ts_text, '/', '-')),   -- yyyy-mm-dd is read the same way on any server setting
       TRY_CAST(from_bank_text AS INT),
       from_account_text,
       TRY_CAST(to_bank_text AS INT),
       to_account_text,
       TRY_CAST(amount_received_text AS DECIMAL(22, 6)),
       receiving_currency_text,
       TRY_CAST(amount_paid_text AS DECIMAL(22, 6)),
       payment_currency_text,
       payment_format_text,
       TRY_CAST(is_laundering_text AS BIT)
FROM fields;
GO
-- Result (10 Dec 2026): 3209 rows affected

-- ------------------------------------------------------------
-- Transactions checks
-- ------------------------------------------------------------

-- Check 1: total rows. Expecting 3209 (the transaction lines in stg.Patterns_Raw).
SELECT COUNT(*) AS row_total
FROM core.Pattern_Transactions;
-- Result (10 Dec 2026): 3209

-- Check 2: every pattern row is labelled laundering. Expecting 0 rows with Is_Laundering = 0 and 3209 with Is_Laundering = 1.
SELECT COUNT(*) AS non_laundering_rows
FROM core.Pattern_Transactions
WHERE Is_Laundering = 0;
-- Result (10 Dec 2026): 0

SELECT COUNT(*) AS laundering_rows
FROM core.Pattern_Transactions
WHERE Is_Laundering = 1;
-- Result (10 Dec 2026): 3209

-- Check 3: attempts with no transaction rows. Expecting 0.
SELECT COUNT(*) AS attempts_without_transactions
FROM core.Pattern_Attempts AS a
LEFT JOIN core.Pattern_Transactions AS t ON a.Attempt_ID = t.Attempt_ID
WHERE t.Attempt_ID IS NULL;
-- Result (10 Dec 2026): 0

-- Check 4: transactions per pattern type. Expecting 8 type rows that add up to 3209;
-- ROLLUP adds a total row (type shown as NULL), placed last.
SELECT a.Pattern_Type, COUNT(*) AS transactions_per_pattern_type
FROM core.Pattern_Attempts AS a
INNER JOIN core.Pattern_Transactions AS t ON a.Attempt_ID = t.Attempt_ID
GROUP BY ROLLUP (a.Pattern_Type)
ORDER BY GROUPING(a.Pattern_Type), a.Pattern_Type;
-- Result (10 Dec 2026):
-- BIPARTITE: 263
-- CYCLE: 287
-- FAN-IN: 318
-- FAN-OUT: 342
-- GATHER-SCATTER: 716
-- RANDOM: 191
-- SCATTER-GATHER: 626
-- STACK: 466
-- Total: 3209

-- Check 4b: hand-check one attempt. Attempt 1 (FAN-OUT) has 16 transaction lines in the raw file
-- (lines 2 to 17, grep -c gives 16). Expecting 16.
SELECT COUNT(*) AS attempt_1_transactions
FROM core.Pattern_Transactions
WHERE Attempt_ID = 1;
-- Result (10 Dec 2026): 16

-- Check 5: each pattern transaction's nearest END line below it names the same type as its attempt.
-- First the END prefix length. Expecting 25, so the type starts at character 26.
SELECT DATALENGTH('END LAUNDERING ATTEMPT - ') AS end_prefix_length;
-- Result (10 Dec 2026): 25

-- Expecting transactions_checked = 3209 and type_mismatches = 0.
SELECT COUNT(*) AS transactions_checked,
       SUM(CASE WHEN LTRIM(RTRIM(SUBSTRING(e.Line_Text, 26, 100))) <> a.Pattern_Type THEN 1 ELSE 0 END) AS type_mismatches
FROM core.Pattern_Transactions AS t
INNER JOIN core.Pattern_Attempts AS a ON t.Attempt_ID = a.Attempt_ID
CROSS APPLY (
    SELECT TOP 1 r.Line_Text
    FROM stg.Patterns_Raw AS r
    WHERE r.Line_Text LIKE 'END LAUNDERING ATTEMPT - %'
      AND r.Line_No > t.Line_No                  -- an END line below the transaction
    ORDER BY r.Line_No                           -- ...the nearest one
) AS e;
-- Result (10 Dec 2026): 3209 transactions checked, 0 type mismatches

-- Check 6: value ranges. Expecting dates inside 2022-09-01 to 2022-09-18, amounts all positive, no zero or NULL.
SELECT MIN(Txn_Timestamp)    AS first_timestamp,
       MAX(Txn_Timestamp)    AS last_timestamp,
       MIN(Amount_Received)  AS min_amount_received,
       MAX(Amount_Received)  AS max_amount_received,
       MIN(Amount_Paid)      AS min_amount_paid,
       MAX(Amount_Paid)      AS max_amount_paid
FROM core.Pattern_Transactions;
-- Result (10 Dec 2026): first timestamp 2022-09-01, last 2022-09-18.
-- Amount received: min 0.370287, max 2,597,164,367.66. Amount paid: min 0.370287, max 2,597,164,367.66.
-- Dates fall inside the range from script 04, amounts are all positive, and received and paid match at both ends.

-- Check 7: where is the largest amount? Expecting one row; just recording it.
SELECT TOP 1 Line_No, Amount_Received, Receiving_Currency, Payment_Format
FROM core.Pattern_Transactions
ORDER BY Amount_Received DESC;
-- Result (10 Dec 2026): Line_No 2495, 2,597,164,367.66 Saudi Riyal via ACH.
-- A very large outlier among pattern rows (roughly 700 million US dollars at the pegged rate).
-- This is the maximum among the 3,209 pattern rows only, not the full transaction file.

-- Attempt ID for the outlier
 SELECT Attempt_ID FROM core.Pattern_Transactions WHERE Line_No = 2495;
 -- Result 216

-- Check 8: spot-check. Compare one raw line with its typed row. Expecting all 11 fields to match
-- by value (bank codes lose their leading zeros as INT).
SELECT Line_No, Line_Text FROM stg.Patterns_Raw WHERE Line_No = 2;
SELECT * FROM core.Pattern_Transactions WHERE Line_No = 2;
-- Result (11 Dec 2026): line 2 compared; all 11 values match.


