# Data Dictionary

Source: IBM Transactions for Anti-Money Laundering (AML), HI-Small variant (synthetic data). Findings below come from `sql/04_staging_quality_checks.sql` (9 Dec 2026), `sql/05_load_staging_patterns.sql` (10 Dec 2026) and `sql/06_load_core_patterns.sql` (10 Dec 2026, bank codes changed to `INT` on 11 Dec), `sql/07_core_design_checks.sql` and `sql/08_load_core_tables.sql` (11 Dec 2026), `sql/09_match_patterns.sql` and `sql/10_explore_unmatched.sql` (14 Dec 2026) `sql/11_rule_structuring.sql` and `sql/12_rule_rapid_in_out.sql` (16 Dec 2026). Items marked **Open** have not been checked yet.

## HI-Small_Trans.csv

One row = one transaction. 5,078,345 rows. Timestamps run from 2022/09/01 00:00 to 2022/09/18 16:18 (Kaggle states 1–10 Sep; see Known limitations). There is no transaction ID.

| # | CSV column | Staging name | Meaning | Core type | Quirks / checks |
|---|---|---|---|---|---|
| 1 | Timestamp | `Txn_Timestamp` | Date and time of the transaction | Date and time, minute precision (`DATETIME2(0)`) | Format `YYYY/MM/DD HH:MM`, max 16 characters; no seconds or time zone. Rows are not in time order. Range 2022/09/01 00:00 to 2022/09/18 16:18. 1,108 rows fall after 10 Sep and 655 of them are laundering (~59%), all belonging to a listed pattern. All values converted in core (0 rejected rows). |
| 2 | From Bank | `From_Bank` | Code of the sender's bank | Whole number (`INT`) | Up to 7 characters of text, with leading zeros. All values convert to `INT`. 58 bank numbers are written two ways in this file (e.g. bank 10 as `0010` and `010`); converting to `INT` joins them, supported by the checks under Bank ID below. |
| 3 | Account | `From_Account` | Sender's account number | Text (`VARCHAR(9)`) | Duplicate header name, so renamed. Hex-style (`8000EBD30`), max 9 characters. Not unique on its own: identify an account by bank + account number. |
| 4 | To Bank | `To_Bank` | Code of the receiver's bank | Whole number (`INT`) | Same as From Bank. |
| 5 | Account | `To_Account` | Receiver's account number | Text (`VARCHAR(9)`) | Same as From Account. Same bank + account on both sides = self-transfer (often "Reinvestment"). |
| 6 | Amount Received | `Amount_Received` | Amount the receiver got, in Receiving Currency | Exact decimal (`DECIMAL(22,6)`) | Not float: money needs exact values. Up to 6 decimal places and up to 16 characters. Among the 3,209 pattern rows the range is 0.370287 to 2,597,164,367.66 (Saudi Riyal via ACH, see Known limitations). Full file: 0.000001 to 1,046,302,363,293.48, so no zero or negative amounts. **Open:** whether Bitcoin rows are the ones with extra decimals. |
| 7 | Receiving Currency | `Receiving_Currency` | Currency the receiver got | Text (`VARCHAR(17)`) | 15 currencies, max 17 characters: US Dollar, Euro, Swiss Franc, Yuan, Shekel, Rupee, UK Pound, Ruble, Yen, Bitcoin, Canadian Dollar, Australian Dollar, Mexican Peso, Saudi Riyal, Brazil Real. Spelling is identical in both currency columns. US Dollar and Euro are about 60% of rows (~3.05M of 5.08M receiving rows). Amounts aren't comparable across currencies; conversion is a design decision for the rules. |
| 8 | Amount Paid | `Amount_Paid` | Amount the sender paid, in Payment Currency | Exact decimal (`DECIMAL(22,6)`) | Same limits and full-file range as row 6. Among the 3,209 pattern rows the range is identical to Amount Received at both ends (0.370287 and 2,597,164,367.66), which fits the "no cross-currency laundering" finding. **Open:** count rows where the currencies match but the amounts don't (expected 0). |
| 9 | Payment Currency | `Payment_Currency` | Currency the sender paid in | Text (`VARCHAR(17)`) | Same 15 currencies as row 7. 72,170 rows (~1.4%) have Payment ≠ Receiving Currency, and none of them is laundering. |
| 10 | Payment Format | `Payment_Format` | How the payment was made | Text (`VARCHAR(12)`) | Max 12 characters. 7 values: Cheque 1,864,331; Credit Card 1,323,324; ACH 600,797; Cash 490,891; Reinvestment 481,056; Wire 171,855; Bitcoin 146,091. Some formats matter for rules (e.g. Cash for structuring; see Rule 1 below). 108 laundering rows are Cash, none of them in a pattern. |
| 11 | Is Laundering | `Is_Laundering` | Label: 1 = laundering transaction, 0 = normal | Yes/no (`BIT`) | Ground truth from the simulator, held as text in staging. Only the values 0 and 1 occur: 0 = 5,073,168 and 1 = 5,177 (~0.10%). The unit is laundering **transactions**, not attempts (attempts belong to the patterns file). Never used as input to the rules, only to score them. |

**Whole table:** no NULL or empty values in any column. 9 rows have one exact copy each (all 11 columns equal, none laundering); both copies are kept.

## HI-Small_accounts.csv

One row = one account. 518,581 rows (excluding the header). Kaggle lists 515K accounts for HI-Small, so the count differs from the documentation.

| # | CSV column | Staging name | Meaning | Core type | Quirks / checks |
|---|---|---|---|---|---|
| 1 | Bank Name | `Bank_Name` | Name of the bank holding the account | Text (`VARCHAR(30)`) | Max 30 characters. Includes the country for some banks ("Portugal Bank #4507"); others don't ("National Bank of Laramie"). Country could be extracted later (optional). |
| 2 | Bank ID | `Bank_ID` | Code of the bank | Whole number (`INT`) | Max 6 characters, no leading zeros (`10`), while the transaction file has them. All values convert to `INT`, no two spellings give the same number, and each Bank ID has one bank name. After conversion, every bank + account used in the transaction file exists here (0 missing). |
| 3 | Account Number | `Account_Number` | The account's number | Text (`VARCHAR(9)`) | Hex-style (`8000EBD30`), max 9 characters. **Not unique on its own:** 8 numbers are listed twice (518,573 distinct numbers in 518,581 rows). Bank ID + Account Number is unique and is the key in core. |
| 4 | Entity ID | `Entity_ID` | ID of the person or company that owns the account | Text (`VARCHAR(9)`) | Hex-style, max 9 characters. **Open:** can one entity own several accounts? If so, rules can work at entity level as well as account level. |
| 5 | Entity Name | `Entity_Name` | Name of the owning entity | Text (`VARCHAR(26)`) | Max 26 characters. Synthetic labels showing the entity type ("Corporation #33520", "Sole Proprietorship #50438"). The type could be extracted as a category. |

**Whole table:** no NULL or empty values in any column.

## Core tables built from the two CSV files (script 08, 11 Dec 2026)

| Table | Rows | Keys and notes |
|---|---|---|
| `core.Accounts` | 518,581 | Primary key (`Bank_ID`, `Account_Number`). |
| `core.Transactions` | 5,078,345 | Primary key `Txn_ID`, generated with `ROW_NUMBER` ordered by all 11 staging columns, so a reload of the same file numbers rows the same way (exact copies are interchangeable). Foreign keys from sender and receiver to `core.Accounts`. Two extra indexes were added in script 12 (see Rule 2). |
| `core.Rejected_Transactions` | 0 | Rows that fail conversion, kept as the original text with a `Reject_Reason`. Text too long for its core column would stop the load instead (script 04 shows all values fit). |

**Confirmed checks**
- Core plus rejected rows equal the staging row count.
- Labels match staging: 0 = 5,073,168 and 1 = 5,177.
- Timestamps run from 2022-09-01 00:00 to 2022-09-18 16:18.
- Largest amount received: 1,046,302,363,293.48 Yen by ACH (`Txn_ID` 3129006, not laundering).
- One of the smallest: 0.000001 Bitcoin by ACH (`Txn_ID` 7459, not laundering).

## HI-Small_Patterns.txt

Not a plain CSV. It's a list of known laundering attempts (370 attempts, 3,209 transaction rows), used as an **answer key** to score the detection rules. Never used as input to them.

**File structure**
- Each attempt is a block:
  - Header line: `BEGIN LAUNDERING ATTEMPT - <TYPE>`, followed for some types by `:  <free text>` (e.g. `FAN-OUT:  Max 16-degree Fan-Out`, `CYCLE:  Max 10 hops`; two spaces after the colon). BIPARTITE, SCATTER-GATHER and STACK headers have no colon and no text: 136 lines (49 + 44 + 43).
  - One or more transaction lines, in the **same 11-column format as HI-Small_Trans.csv**, all with Is Laundering = 1.
  - Footer line: `END LAUNDERING ATTEMPT - <TYPE>`
- A blank line follows each block.
- The file uses `\n` line endings only, has no tabs or pipes, and its longest line is 120 characters.
- Like the transaction file, it has no transaction ID, so a pattern row can only be matched to its transaction on a combination of columns.

**Staging**

`stg.Patterns_Raw` holds the raw lines: `Line_No INT IDENTITY(1,1)` and `Line_Text VARCHAR(120) NULL`. It is loaded through the view `stg.vw_Patterns_Raw_Load` (one visible column) with `BULK INSERT`. Parsing happens in script 06 using `Line_No` (design Option B, strictly T-SQL). Blank lines load as NULL, not as empty strings, so filter them with `IS NULL`. File order is preserved in `Line_No`.

**Line counts (script 05, 10 Dec 2026):** 4,319 lines = 370 BEGIN + 370 END + 3,209 transaction lines + 370 blank lines, with 0 unclassified. This matches `wc -l`.

**Core tables built from the patterns file (script 06, 10 Dec 2026)**

`core.Pattern_Attempts` — one row per attempt, 370 rows:

| Column | Type | Notes |
|---|---|---|
| `Attempt_ID` | `INT` PRIMARY KEY | Generated 1, 2, 3… in file order via `ROW_NUMBER() OVER (ORDER BY Line_No)`. |
| `Pattern_Type` | `VARCHAR(20)` NOT NULL | Text between the prefix and the colon, or to the end of the line if there's no colon. 8 types, with measured max length 14 characters. Counts: BIPARTITE 49, CYCLE 54, FAN-IN 40, FAN-OUT 48, GATHER-SCATTER 51, RANDOM 41, SCATTER-GATHER 44, STACK 43. |
| `Pattern_Detail` | `VARCHAR(30)` NULL | Free text after the colon, trimmed; NULL when empty. Measured max length 21 characters. NULL for 136 attempts (49 BIPARTITE + 44 SCATTER-GATHER + 43 STACK). |
| `Begin_Line_No` | `INT` NOT NULL | The `Line_No` of this attempt's BEGIN line in `stg.Patterns_Raw`. |

`core.Pattern_Transactions` — one row per transaction line inside an attempt, 3,209 rows:

| Column | Type | Notes |
|---|---|---|
| `Line_No` | `INT` PRIMARY KEY | The raw `Line_No` from `stg.Patterns_Raw`. Unique per raw line. |
| `Attempt_ID` | `INT` NOT NULL FOREIGN KEY → `core.Pattern_Attempts(Attempt_ID)` | Found by a running count of BEGIN lines down the file, which equals the attempt number. |
| 11 transaction columns | As in HI-Small_Trans.csv | `Txn_Timestamp`, `From_Bank`, `From_Account`, `To_Bank`, `To_Account`, `Amount_Received`, `Receiving_Currency`, `Amount_Paid`, `Payment_Currency`, `Payment_Format`, `Is_Laundering`. Comma-separated fields split with `STRING_SPLIT(..., ',', 1)` (needs compatibility level 160); bank codes, amounts and the flag converted with `TRY_CAST` (bank codes are `INT`, as in `core.Transactions`). |

**Confirmed checks (script 06, 10 Dec 2026)**
- 370 attempts, 3,209 transactions; counts per type match the file.
- No transaction line is repeated (`sort | uniq -d` gives 0), so no identical row appears in two attempts.
- Every pattern row has `Is_Laundering = 1`; none has 0.
- Every attempt has at least one transaction row.
- Hand-check: attempt 1 (FAN-OUT) has 16 transaction lines in the raw file (lines 2 to 17) and 16 rows in the table.
- Transactions per pattern type (sum 3,209): BIPARTITE 263, CYCLE 287, FAN-IN 318, FAN-OUT 342, GATHER-SCATTER 716, RANDOM 191, SCATTER-GATHER 626, STACK 466.
- For each of the 3,209 transactions, the nearest END line below it names the same type as its attempt (0 mismatches). This proves "nearest BEGIN above" and "nearest END below" point at the same attempt type.
- Pattern timestamps fall inside 2022-09-01 to 2022-09-18 (inside the script 04 range, so the date tail past 10 Sep contains pattern rows too).
- Spot-check: raw line 2 vs its typed row — all 11 values match (bank codes lose their leading zeros as `INT`).

## Matching pattern rows to transactions (script 09, 14 Dec 2026)

`core.Pattern_Matches` links each pattern row to its transaction, 3,209 rows. It is derived from the answer key, so it is used only to score the rules.

| Column | Type | Notes |
|---|---|---|
| `Line_No` | `INT` PRIMARY KEY | The pattern row, as in `core.Pattern_Transactions`. |
| `Attempt_ID` | `INT` NOT NULL | The attempt the row belongs to. |
| `Txn_ID` | `INT` NOT NULL UNIQUE | The matching row in `core.Transactions`. |

The table has no foreign keys, so rerun script 09 after rerunning script 06 or 08.

**Match columns:** all transaction columns except `Is_Laundering`, compared between the two `core` tables. The label is left out so that it can be checked afterwards.

**Confirmed checks**
- 3,209 candidate matches.
- No pattern row matches more than one transaction, and none is left unmatched.
- No transaction is claimed by more than one pattern row.
- No match is to a non-laundering transaction.
- 1,968 laundering transactions (5,177 - 3,209) belong to no pattern.

## Pattern and non-pattern laundering (script 10, 14 Dec 2026)

| | In a pattern (3,209) | In no pattern (1,968) |
|---|---|---|
| ACH | 3,208 | 1,275 |
| Cheque | 0 | 324 |
| Credit Card | 0 | 206 |
| Cash | 0 | 108 |
| Bitcoin | 1 | 55 |
| Dates | 1-18 Sep | 1-10 Sep only |

- **Amounts:** the smallest payment is lower in the non-pattern group in all 15 currencies. Averages show no consistent direction and can be pulled up by very large payments.
- **Shared accounts:** 42 non-pattern rows (about 2%) share a sending or receiving account with a pattern transaction. An account here means bank + account number.

## Rule 1: structuring (script 11, 16 Dec 2026)

`rpt.Structuring_Candidates` is a view over `core.Transactions` (no rule input comes from `Is_Laundering` or the pattern tables). One row = one sending account on one day with at least 3 payments inside the band.

**Version 1 definition:** `Payment_Format = 'Cash'`, `Payment_Currency = 'US Dollar'`, `Amount_Paid >= 9000 AND Amount_Paid < 10000`, grouped by sending bank, sending account, currency, format and calendar day, kept when `COUNT(*) >= 3`. The upper limit is written as "below 10,000" because amounts have 6 decimals and `BETWEEN 9000 AND 9999` would miss 9,999.50.

| Column | Meaning |
|---|---|
| `From_Bank`, `From_Account` | The sending account (bank + account number). |
| `Payment_Currency`, `Payment_Format` | Always US Dollar and Cash in version 1; kept so the view can be extended. |
| `Txn_Date` | Calendar day (`DATE`) of the payments. |
| `Txn_Count` | Number of in-band payments by the account that day. |
| `Total_Paid`, `Min_Paid`, `Max_Paid` | Sum, smallest and largest `Amount_Paid` among them. |

**Confirmed checks and results**
- 1,372 US Dollar Cash payments fall in the band; the view flags 10 account-days containing 174 of them (about 13%).
- Scoring (the only place `Is_Laundering` is used): 0 of the 174 are laundering, so precision is 0, recall of all 5,177 laundering rows is 0 and recall of the 108 Cash laundering rows is 0.
- The 108 Cash laundering rows are in 14 currencies (Bitcoin has none): US Dollar 39, Euro 23, Canadian Dollar 6, UK Pound 5, Yen 5, Rupee 5, Saudi Riyal 5, Shekel 4, Swiss Franc 3, Mexican Peso 3, Ruble 3, Brazil Real 3, Australian Dollar 2, Yuan 2. Only 2 fall in the 9,000 to 9,999 band (both Euro). US Dollar Cash laundering runs from 2.60 to about 7.1 million.
- The scoring query joins the view back to `core.Transactions` on all grouping keys including the date, and repeats the band, so only the payments the rule counted are scored.

**Open:** why the 10 flagged account-days have about 17 in-band payments each (a few very busy accounts?); not yet examined.

## Rule 2: rapid in/out (script 12, 16 Dec 2026)

**Indexes added to `core.Transactions`** (script 12, build time 1 min 20 s for both): `IX_Txn_Receiver_Time` on (`To_Bank`, `To_Account`, `Txn_Timestamp`) and `IX_Txn_Sender_Time` on (`From_Bank`, `From_Account`, `Txn_Timestamp`), each including the amount, currency and payment format columns the rule reads. The account columns come first because the join looks up one account, then a time range. Rerunning script 12 drops and rebuilds them.

`rpt.Rapid_In_Out_Candidates` is a view over `core.Transactions` (no rule input comes from `Is_Laundering` or the pattern tables). One row = one inbound payment paired with one later outbound payment from the same account.

**Version 1 definition:** inbound payment `i` and outbound payment `o` where `o` is sent from the account `i` was received into (bank + account number); `o` is at or after `i` and within 24 hours; `o.Payment_Currency = i.Receiving_Currency`; `o.Amount_Paid` is between 0.9 x and 1.0 x `i.Amount_Received`; neither is a `Reinvestment` payment; `i.Amount_Received >= 10000` (in its own currency); and `o` is a different row from `i`. One inbound payment can pair with several outbound payments and the reverse.

| Column | Meaning |
|---|---|
| `Account_Bank`, `Account_Number` | The account that received and then sent the money. |
| `In_Txn_ID`, `Out_Txn_ID` | The two payments (keys into `core.Transactions`). |
| `In_Time`, `Out_Time`, `Gap_Minutes` | When each happened and the minutes between them (timestamps have minute precision). |
| `Currency` | The currency of both payments. |
| `In_Amount`, `Out_Amount` | `Amount_Received` of the inbound and `Amount_Paid` of the outbound. |

**Confirmed checks and results**
- 56,234 candidate pairs, containing 81,395 distinct payments (the in and out legs counted once each).
- Scoring (the only place `Is_Laundering` and the pattern tables are used): 1,292 of the 81,395 flagged payments are laundering, so precision is 1.59% against a base rate of 0.10%, and recall of all 5,177 laundering rows is 25.0%.
- Recall by group: pattern rows 1,282 of 3,209 (39.95%), non-pattern rows 10 of 1,968 (0.51%).
- Recall by attempt: 252 of 370 attempts have at least one flagged row (68.1%).
- The candidate count took about 5 s with both indexes in place.

**Open:** the format and currency of the 1,968 - 10 = 1,958 non-pattern laundering rows the rule misses; how results change with a shorter window, a different ratio or a different minimum (no sensitivity test run yet); whether a ranking of the 56,234 pairs could narrow the alerts.

## Known limitations

- **Date tail:** Kaggle states 1–10 Sep, but transactions run to 18 Sep, and about 59% of the 1,108 late rows are laundering. These are schemes still finishing. Rules must not use date as a signal. The rows are kept.
- **No cross-currency laundering:** none of the 72,170 cross-currency transactions is labelled laundering, so the data can't test a cross-currency rule. Real launderers do convert currencies, so this is a limitation of the simulation.
- **No IDs:** neither the transaction file nor the patterns file has a transaction ID. Linking them relies on a combination of columns.
- **Labels outside the patterns file:** 1,968 laundering rows (~38%) belong to no listed attempt, and the cause is not known. Recall will be reported by transaction (all 5,177 rows, also split into pattern and non-pattern rows) and by attempt (share of the 370 attempts with at least one flagged row).
- **Account count:** the accounts file has 518,581 rows (518,573 distinct account numbers) against 515K on Kaggle. Not yet explained.
- **Amount outliers:** the largest row in the full file is 1,046,302,363,293.48 Yen (not laundering), roughly US$7 billion at about 140 yen to the dollar (September 2022). The largest pattern row (line 2495, attempt 216) is 2,597,164,367.66 Saudi Riyal via ACH, roughly US$700 million at the pegged rate. Totals or averages of amounts can be dominated by single rows, so prefer medians, per-currency slices or capped values, and say which you used.
- **Odd currency and format pairs:** at least one Bitcoin amount is paid by ACH (`Txn_ID` 7459), an unlikely combination in real banking.
- **Structuring finds nothing here:** the version 1 structuring rule (US Dollar Cash, 9,000 to 9,999, 3 or more a day) flags 10 account-days and no laundering. Only 2 of the 108 Cash laundering rows are in that band, and the thresholds were not tuned to fit the labels. A fixed band is also not meaningful across 15 currencies.
- **Rapid in/out is noisy and misses non-pattern laundering:** version 1 flags 81,395 payments (about 1.6% of all transactions) with precision 1.59%, and finds 10 of the 1,968 non-pattern laundering rows. Its 10,000 minimum is in each payment's own currency, so it means very different sizes across the 15 currencies.