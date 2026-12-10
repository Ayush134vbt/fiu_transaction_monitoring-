# Data Dictionary

Source: IBM Transactions for Anti-Money Laundering (AML), HI-Small variant (synthetic data). Findings below come from `sql/04_staging_quality_checks.sql` (9 Dec 2026), `sql/05_load_staging_patterns.sql` (10 Dec 2026) and `sql/06_load_core_patterns.sql` (10 Dec 2026). Items marked **Open** have not been checked yet.

## HI-Small_Trans.csv

One row = one transaction. 5,078,345 rows. Timestamps run from 2022/09/01 00:00 to 2022/09/18 16:18 (Kaggle states 1–10 Sep; see Known limitations). There is no transaction ID.

| # | CSV column | Staging name | Meaning | Core type | Quirks / checks |
|---|---|---|---|---|---|
| 1 | Timestamp | `Txn_Timestamp` | Date and time of the transaction | Date and time, minute precision (`DATETIME2(0)`) | Format `YYYY/MM/DD HH:MM`, max 16 characters; no seconds or time zone. Rows are not in time order. Range 2022/09/01 00:00 to 2022/09/18 16:18. 1,108 rows fall after 10 Sep and 655 of them are laundering (~59%). **Open:** no values fail to convert (test in core). |
| 2 | From Bank | `From_Bank` | Code of the sender's bank | Text (`VARCHAR(7)`) | Up to 7 characters, with leading zeros (`010`). The accounts file drops them (`10`, up to 6 characters), so joins need both sides in the same form. |
| 3 | Account | `From_Account` | Sender's account number | Text (`VARCHAR(9)`) | Duplicate header name, so renamed. Hex-style (`8000EBD30`), max 9 characters. **Open:** is it unique on its own, or only together with the bank? |
| 4 | To Bank | `To_Bank` | Code of the receiver's bank | Text (`VARCHAR(7)`) | Same as From Bank. |
| 5 | Account | `To_Account` | Receiver's account number | Text (`VARCHAR(9)`) | Same as From Account. Same bank + account on both sides = self-transfer (often "Reinvestment"). |
| 6 | Amount Received | `Amount_Received` | Amount the receiver got, in Receiving Currency | Exact decimal (`DECIMAL(22,6)`) | Not float: money needs exact values. Up to 6 decimal places and up to 16 characters. Among the 3,209 pattern rows the range is 0.370287 to 2,597,164,367.66 (Saudi Riyal via ACH, see Known limitations). **Open:** full-file range, negatives, and whether Bitcoin rows are the ones with extra decimals. |
| 7 | Receiving Currency | `Receiving_Currency` | Currency the receiver got | Text (`VARCHAR(17)`) | 15 currencies, max 17 characters: US Dollar, Euro, Swiss Franc, Yuan, Shekel, Rupee, UK Pound, Ruble, Yen, Bitcoin, Canadian Dollar, Australian Dollar, Mexican Peso, Saudi Riyal, Brazil Real. Spelling is identical in both currency columns. US Dollar and Euro are about 60% of rows (~3.05M of 5.08M receiving rows). Amounts aren't comparable across currencies; conversion is a design decision for the rules. |
| 8 | Amount Paid | `Amount_Paid` | Amount the sender paid, in Payment Currency | Exact decimal (`DECIMAL(22,6)`) | Same limits as row 6. Among the 3,209 pattern rows the range is identical to Amount Received at both ends (0.370287 and 2,597,164,367.66), which fits the "no cross-currency laundering" finding. **Open:** count rows where the currencies match but the amounts don't (expected 0). |
| 9 | Payment Currency | `Payment_Currency` | Currency the sender paid in | Text (`VARCHAR(17)`) | Same 15 currencies as row 7. 72,170 rows (~1.4%) have Payment ≠ Receiving Currency, and none of them is laundering. |
| 10 | Payment Format | `Payment_Format` | How the payment was made | Text (`VARCHAR(12)`) | Max 12 characters. **Open:** list the distinct values (expected ACH, Cheque, Credit Card, Wire, Cash, Reinvestment, Bitcoin). Some formats matter for rules (e.g. Cash for structuring). |
| 11 | Is Laundering | `Is_Laundering` | Label: 1 = laundering transaction, 0 = normal | Yes/no (`BIT`) | Ground truth from the simulator, held as text in staging. Only the values 0 and 1 occur: 0 = 5,073,168 and 1 = 5,177 (~0.10%). The unit is laundering **transactions**, not attempts (attempts belong to the patterns file). Never used as input to the rules, only to score them. |

**Whole table:** no NULL or empty values in any column.

## HI-Small_accounts.csv

One row = one account. 518,581 rows (excluding the header). Kaggle lists 515K accounts for HI-Small, so the count differs from the documentation.

| # | CSV column | Staging name | Meaning | Core type | Quirks / checks |
|---|---|---|---|---|---|
| 1 | Bank Name | `Bank_Name` | Name of the bank holding the account | Text (`VARCHAR(30)`) | Max 30 characters. Includes the country for some banks ("Portugal Bank #4507"); others don't ("National Bank of Laramie"). Country could be extracted later (optional). |
| 2 | Bank ID | `Bank_ID` | Code of the bank | Text (`VARCHAR(6)`) | Max 6 characters, **no leading zeros** (`10`), while the transaction file has them (`010`). Joining on bank code needs both sides in the same form. |
| 3 | Account Number | `Account_Number` | The account's number | Text (`VARCHAR(9)`) | Hex-style (`8000EBD30`), max 9 characters. Matches From/To Account in the transaction file (confirmed for one account). No duplicate Bank_ID + Account_Number pairs. **Open:** is Account_Number unique on its own? A third-party paper using HI-Small reports 518,573 unique accounts among 518,581 records (unverified); test in core. |
| 4 | Entity ID | `Entity_ID` | ID of the person or company that owns the account | Text (`VARCHAR(9)`) | Hex-style, max 9 characters. **Open:** can one entity own several accounts? If so, rules can work at entity level as well as account level. |
| 5 | Entity Name | `Entity_Name` | Name of the owning entity | Text (`VARCHAR(26)`) | Max 26 characters. Synthetic labels showing the entity type ("Corporation #33520", "Sole Proprietorship #50438"). The type could be extracted as a category. |

**Whole table:** no NULL or empty values in any column.

## HI-Small_Patterns.txt

Not a plain CSV. It's a list of known laundering attempts (370 attempts, 3,209 transaction rows), used as an **answer key** to score the detection rules. Never used as input to them.

**File structure**
- Each attempt is a block:
  - Header line: `BEGIN LAUNDERING ATTEMPT - <TYPE>:  <free text>` (e.g. `FAN-OUT:  Max 16-degree Fan-Out`, `CYCLE:  Max 10 hops`). There are two spaces after the colon. For BIPARTITE, SCATTER-GATHER and STACK the colon is still present but no text follows it (confirmed in script 06: 136 attempts have an empty `Pattern_Detail` — 49 BIPARTITE, 44 SCATTER-GATHER, 43 STACK).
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
| `Pattern_Type` | `VARCHAR(20)` NOT NULL | Text between the prefix and the colon. 8 types, with measured max length 14 characters. Counts: BIPARTITE 49, CYCLE 54, FAN-IN 40, FAN-OUT 48, GATHER-SCATTER 51, RANDOM 41, SCATTER-GATHER 44, STACK 43. |
| `Pattern_Detail` | `VARCHAR(30)` NULL | Free text after the colon, trimmed; NULL when empty. Measured max length 21 characters. NULL for 136 attempts (49 BIPARTITE + 44 SCATTER-GATHER + 43 STACK). |
| `Begin_Line_No` | `INT` NOT NULL | The `Line_No` of this attempt's BEGIN line in `stg.Patterns_Raw`. |

`core.Pattern_Transactions` — one row per transaction line inside an attempt, 3,209 rows:

| Column | Type | Notes |
|---|---|---|
| `Line_No` | `INT` PRIMARY KEY | The raw `Line_No` from `stg.Patterns_Raw`. Unique per raw line. |
| `Attempt_ID` | `INT` NOT NULL FOREIGN KEY → `core.Pattern_Attempts(Attempt_ID)` | Found by a running count of BEGIN lines down the file, which equals the attempt number. |
| 11 transaction columns | As in HI-Small_Trans.csv | `Txn_Timestamp`, `From_Bank`, `From_Account`, `To_Bank`, `To_Account`, `Amount_Received`, `Receiving_Currency`, `Amount_Paid`, `Payment_Currency`, `Payment_Format`, `Is_Laundering`. Comma-separated fields split with `STRING_SPLIT(..., ',', 1)` (needs compatibility level 160); amounts and the flag converted with `TRY_CAST`. |

**Confirmed checks (script 06, 10 Dec 2026)**
- 370 attempts, 3,209 transactions; counts per type match the file.
- No transaction line is repeated (`sort | uniq -d` gives 0), so no identical row appears in two attempts.
- Every pattern row has `Is_Laundering = 1`; none has 0.
- Every attempt has at least one transaction row.
- Hand-check: attempt 1 (FAN-OUT) has 16 transaction lines in the raw file (lines 2 to 17) and 16 rows in the table.
- Transactions per pattern type (sum 3,209): BIPARTITE 263, CYCLE 287, FAN-IN 318, FAN-OUT 342, GATHER-SCATTER 716, RANDOM 191, SCATTER-GATHER 626, STACK 466.
- For each of the 3,209 transactions, the nearest END line below it names the same type as its attempt (0 mismatches). This proves "nearest BEGIN above" and "nearest END below" point at the same attempt type.
- Pattern timestamps fall inside 2022-09-01 to 2022-09-18 (inside the script 04 range, so the date tail past 10 Sep contains pattern rows too).
- Spot-check: raw line 2 vs its typed row — all 11 fields match.

**Open checks**
- Does every pattern row also appear in HI-Small_Trans.csv? (Needs `core.Transactions` and a matching rule on a combination of columns.)
- 5,177 laundering rows in the transaction file against 3,209 pattern rows means 1,968 (~38%) laundering rows sit in no attempt, **assuming every pattern row matches**. To be confirmed after `core.Transactions` is built; the cause is unknown.

## Known limitations

- **Date tail:** Kaggle states 1–10 Sep, but transactions run to 18 Sep, and about 59% of the 1,108 late rows are laundering. These are schemes still finishing. Rules must not use date as a signal. The rows are kept.
- **No cross-currency laundering:** none of the 72,170 cross-currency transactions is labelled laundering, so the data can't test a cross-currency rule. Real launderers do convert currencies, so this is a limitation of the simulation.
- **No IDs:** neither the transaction file nor the patterns file has a transaction ID. Linking them relies on a combination of columns.
- **Labels outside the patterns file:** 1,968 laundering rows (~38%) appear to belong to no listed attempt. Evaluation results must state which labels they are measured against (all 5,177 labelled rows, the 3,209 pattern rows, or "at least one row of an attempt"). This is not decided yet.
- **Account count:** the accounts file has 518,581 rows against 515K on Kaggle. Not yet explained.
- **Amount outliers:** a single pattern transaction (line 2495, Attempt_ID matching the running count, Attempt_ID 216) is 2,597,164,367.66 Saudi Riyal via ACH, roughly 700 million US dollars at the pegged rate. Rules or dashboard totals that sum or average amounts can be dominated by one row, so prefer medians, per-currency slices, or capped values, and say which you used. The full-file maximum will be measured when `core.Transactions` is loaded.