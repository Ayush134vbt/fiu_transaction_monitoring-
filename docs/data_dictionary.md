# Data Dictionary

Source: IBM Transactions for Anti-Money Laundering (AML), HI-Small variant (synthetic data). Findings below come from `sql/04_staging_quality_checks.sql` (9 Dec 2026) and `sql/05_load_staging_patterns.sql` (10 Dec 2026). Items marked **Open** have not been checked yet.

## HI-Small_Trans.csv

One row = one transaction. 5,078,345 rows. Timestamps run from 2022/09/01 00:00 to 2022/09/18 16:18 (Kaggle states 1–10 Sep; see Known limitations). There is no transaction ID.

| # | CSV column | Staging name | Meaning | Core type | Quirks / checks |
|---|---|---|---|---|---|
| 1 | Timestamp | `Txn_Timestamp` | Date and time of the transaction | Date and time, minute precision (`DATETIME2(0)`) | Format `YYYY/MM/DD HH:MM`, max 16 characters; no seconds or time zone. Rows are not in time order. Range 2022/09/01 00:00 to 2022/09/18 16:18. 1,108 rows fall after 10 Sep and 655 of them are laundering (~59%). **Open:** no values fail to convert (test in core). |
| 2 | From Bank | `From_Bank` | Code of the sender's bank | Text (`VARCHAR(7)`) | Up to 7 characters, with leading zeros (`010`). The accounts file drops them (`10`, up to 6 characters), so joins need both sides in the same form. |
| 3 | Account | `From_Account` | Sender's account number | Text (`VARCHAR(9)`) | Duplicate header name, so renamed. Hex-style (`8000EBD30`), max 9 characters. **Open:** is it unique on its own, or only together with the bank? |
| 4 | To Bank | `To_Bank` | Code of the receiver's bank | Text (`VARCHAR(7)`) | Same as From Bank. |
| 5 | Account | `To_Account` | Receiver's account number | Text (`VARCHAR(9)`) | Same as From Account. Same bank + account on both sides = self-transfer (often "Reinvestment"). |
| 6 | Amount Received | `Amount_Received` | Amount the receiver got, in Receiving Currency | Exact decimal (`DECIMAL(22,6)`) | Not float: money needs exact values. Up to 6 decimal places and up to 16 characters. Range 0.01 to millions. **Open:** negatives, and whether Bitcoin rows are the ones with extra decimals. |
| 7 | Receiving Currency | `Receiving_Currency` | Currency the receiver got | Text (`VARCHAR(17)`) | 15 currencies, max 17 characters: US Dollar, Euro, Swiss Franc, Yuan, Shekel, Rupee, UK Pound, Ruble, Yen, Bitcoin, Canadian Dollar, Australian Dollar, Mexican Peso, Saudi Riyal, Brazil Real. Spelling is identical in both currency columns. US Dollar and Euro are about 60% of rows (~3.05M of 5.08M receiving rows). Amounts aren't comparable across currencies; conversion is a design decision for the rules. |
| 8 | Amount Paid | `Amount_Paid` | Amount the sender paid, in Payment Currency | Exact decimal (`DECIMAL(22,6)`) | Same limits as row 6. **Open:** count rows where the currencies match but the amounts don't (expected 0). |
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
  - Header line: `BEGIN LAUNDERING ATTEMPT - <TYPE>:  <free text>` (e.g. `FAN-OUT:  Max 16-degree Fan-Out`, `CYCLE:  Max 10 hops`). There are two spaces after the colon.
  - One or more transaction lines, in the **same 11-column format as HI-Small_Trans.csv**, all with Is Laundering = 1.
  - Footer line: `END LAUNDERING ATTEMPT - <TYPE>`
- A blank line follows each block.
- The file uses `\n` line endings only, has no tabs or pipes, and its longest line is 120 characters.
- Like the transaction file, it has no transaction ID, so a pattern row can only be matched to its transaction on a combination of columns.

**Staging**

`stg.Patterns_Raw` holds the raw lines: `Line_No INT IDENTITY(1,1)` and `Line_Text VARCHAR(120) NULL`. It is loaded through the view `stg.vw_Patterns_Raw_Load` (one visible column) with `BULK INSERT`. Parsing happens later in script 06 using `Line_No` (design Option B, strictly T-SQL). Blank lines load as NULL, not as empty strings, so filter them with `IS NULL`. File order is preserved in `Line_No`.

**Line counts (script 05, 10 Dec 2026):** 4,319 lines = 370 BEGIN + 370 END + 3,209 transaction lines + 370 blank lines, with 0 unclassified. This matches `wc -l`.

**Fields to derive when parsing (script 06)**

| Field | Meaning | Core type | Notes |
|---|---|---|---|
| `Line_No` | Position of the line in the file | Whole number (`INT`) | Already in staging. A transaction line belongs to the nearest BEGIN line above it. |
| `Attempt_ID` | Number of the attempt (1, 2, 3…), in file order | Whole number (`INT`) | Not in the file; generated from the BEGIN lines (identified by their `Line_No`) so each transaction keeps its block. |
| `Pattern_Type` | Laundering scheme, e.g. FAN-OUT, CYCLE | Text (`VARCHAR`) | 8 types, 370 attempts: BIPARTITE 49, CYCLE 54, FAN-IN 40, FAN-OUT 48, GATHER-SCATTER 51, RANDOM 41, SCATTER-GATHER 44, STACK 43. |
| `Pattern_Detail` | Free text after the colon, e.g. "Max 10 hops" | Text (`VARCHAR`) | Empty for BIPARTITE, SCATTER-GATHER and STACK, which have no text after the type. |
| 11 transaction columns | As in HI-Small_Trans.csv | As above | Same quirks as the transaction file. Split the comma-separated fields in script 06. |

**Checks**
- No transaction line is repeated (`sort | uniq -d` gives 0), so no identical row appears in two attempts.
- **Open:** does every pattern row also appear in HI-Small_Trans.csv? (Needs the core load and a matching rule on a combination of columns.)
- 5,177 laundering rows in the transaction file against 3,209 pattern rows means 1,968 (~38%) laundering rows sit in no attempt, **assuming every pattern row matches**. To be confirmed after the core load; the cause is unknown.

## Known limitations

- **Date tail:** Kaggle states 1–10 Sep, but transactions run to 18 Sep, and about 59% of the 1,108 late rows are laundering. These are schemes still finishing. Rules must not use date as a signal. The rows are kept.
- **No cross-currency laundering:** none of the 72,170 cross-currency transactions is labelled laundering, so the data can't test a cross-currency rule. Real launderers do convert currencies, so this is a limitation of the simulation.
- **No IDs:** neither the transaction file nor the patterns file has a transaction ID. Linking them relies on a combination of columns.
- **Labels outside the patterns file:** 1,968 laundering rows (~38%) appear to belong to no listed attempt. Evaluation results must state which labels they are measured against (all 5,177 labelled rows, the 3,209 pattern rows, or "at least one row of an attempt"). This is not decided yet.
- **Account count:** the accounts file has 518,581 rows against 515K on Kaggle. Not yet explained.