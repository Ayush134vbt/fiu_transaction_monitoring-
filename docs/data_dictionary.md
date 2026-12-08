# Data Dictionary 
## HI-Small_Trans.csv

One row = one transaction. 5,078,345 rows, 1–10 Sep 2022.

| # | CSV column | Staging name | Meaning | Core type | Quirks / checks |
|---|---|---|---|---|---|
| 1 | Timestamp | `Timestamp` | Date and time of the transaction | Date and time, minute precision (`DATETIME2(0)`) | Format `YYYY/MM/DD HH:MM`; no seconds or time zone. Rows not in time order. Check: min/max within 1–10 Sep 2022; no values fail to convert. |
| 2 | From Bank | `From_Bank` | Code of the sender's bank | Text (`VARCHAR`) | Leading zeros (`010`); the accounts file drops them (`10`), so joins need care. |
| 3 | Account | `From_Account` | Sender's account number | Text (`VARCHAR`) | Duplicate header name, so renamed. Hex-style (`8000EBD30`). Check: unique on its own, or only with the bank? |
| 4 | To Bank | `To_Bank` | Code of the receiver's bank | Text (`VARCHAR`) | Same as From Bank. |
| 5 | Account | `To_Account` | Receiver's account number | Text (`VARCHAR`) | Same as From Account. Same bank + account on both sides = self-transfer (e.g. Reinvestment). |
| 6 | Amount Received | `Amount_Received` | Amount the receiver got, in Receiving Currency | Exact decimal (`DECIMAL(20,6)`, provisional) | Not float: money needs exact values. Range 0.01 to millions. Bitcoin amounts may have more than 2 decimals (confirm). Check: max value and max decimal places after load; no negatives or blanks. |
| 7 | Receiving Currency | `Receiving_Currency` | Currency the receiver got | Text (`VARCHAR`) | Around 15 currencies incl. US Dollar, Euro, Yuan, Bitcoin (confirm list). Amounts aren't comparable across currencies; conversion is a design decision for the rules. |
| 8 | Amount Paid | `Amount_Paid` | Amount the sender paid, in Payment Currency | Exact decimal (same as row 6) | Usually equals Amount Received. Differs when the currencies differ (a currency exchange inside the transaction). Check: count rows where the currencies match but the amounts don't (should be 0). |
| 9 | Payment Currency | `Payment_Currency` | Currency the sender paid in | Text (`VARCHAR`) | Same list as row 7. Check: how many rows have Payment ≠ Receiving Currency? |
| 10 | Payment Format | `Payment_Format` | How the payment was made | Text (`VARCHAR`) | Expected: ACH, Cheque, Credit Card, Wire, Cash, Reinvestment, Bitcoin (confirm). Some formats matter for rules (e.g. Cash for structuring). |
| 11 | Is Laundering | `Is_Laundering` | Label: 1 = part of a laundering attempt, 0 = normal | Yes/no (`BIT`) | Ground truth from the simulator. Never used as input to the rules, only to score them. Check: only 0 or 1; about 0.10% are 1 (~5,177). |


## HI-Small_accounts.csv

One row = one account. Row count: 518,581 (excluding the header)

| # | CSV column | Staging name | Meaning | Core type | Quirks / checks |
|---|---|---|---|---|---|
| 1 | Bank Name | `Bank_Name` | Name of the bank holding the account | Text (`VARCHAR`) | Includes the country for some banks ("Portugal Bank #4507"); others don't ("National Bank of Laramie"). Country could be extracted later (optional). |
| 2 | Bank ID | `Bank_ID` | Code of the bank | Text (`VARCHAR`) | **No leading zeros** (`10`), while the transaction file has them (`010`). Joining on bank code needs both sides in the same form. |
| 3 | Account Number | `Account_Number` | The account's number | Text (`VARCHAR`) | Hex-style (`8000EBD30`). Matches From/To Account in the transaction file (confirmed for one account). Check: unique in this file? |
| 4 | Entity ID | `Entity_ID` | ID of the person or company that owns the account | Text (`VARCHAR`) | Hex-style. Check: can one entity own several accounts? If so, rules can work at entity level as well as account level. |
| 5 | Entity Name | `Entity_Name` | Name of the owning entity | Text (`VARCHAR`) | Synthetic labels showing the entity type ("Corporation #33520", "Sole Proprietorship #50438"). The type could be extracted as a category. |

## HI-Small_Patterns.txt

Not a plain CSV. It's a list of known laundering attempts, used as an **answer key** to score the detection rules. Never used as input to them.

**Structure:**
- Each attempt is a block:
  - Header line: `BEGIN LAUNDERING ATTEMPT - <TYPE>:  <parameter>` (e.g. `FAN-OUT:  Max 16-degree Fan-Out`, `CYCLE:  Max 10 hops`)
  - One or more transaction lines, in the **same 11-column format as HI-Small_Trans.csv**, all with Is Laundering = 1
  - Footer line: `END LAUNDERING ATTEMPT - <TYPE>`
- Blank lines separate the blocks.

**Fields to derive when loading:**

| Field | Meaning | Core type | Notes |
|---|---|---|---|
| `Attempt_ID` | Number of the attempt (1, 2, 3…), in file order | Whole number (`INT`) | Not in the file; must be generated so each transaction keeps its block. |
| `Pattern_Type` | Laundering scheme, e.g. FAN-OUT, CYCLE | Text (`VARCHAR`) | 8 types, 370 attempts: BIPARTITE 49, CYCLE 54, FAN-IN 40, FAN-OUT 48, GATHER-SCATTER 51, RANDOM 41, SCATTER-GATHER 44, STACK 43. Some header names end in :, others don't, so strip it when parsing. |
| `Pattern_Detail` | Parameter text, e.g. "Max 10 hops" | Text (`VARCHAR`) | Taken from the header line. |
| 11 transaction columns | As in HI-Small_Trans.csv | As above | Same quirks as the transaction file. |

**Quirks / checks:**
- A plain `BULK INSERT` can't keep the link between each transaction and its header line. The loading approach is still to be decided.
- Check: does every transaction here also appear in HI-Small_Trans.csv?
- Check: how many illicit transactions in the main file are *not* in any pattern block?
- BIPARTITE, SCATTER-GATHER and STACK headers have no parameter text (confirm by looking at one of each), so Pattern_Detail will be empty for them.