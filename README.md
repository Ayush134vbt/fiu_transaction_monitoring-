# FIU Transaction Monitoring Pipeline (SQL Server / T-SQL)

> **Status: work in progress.** Data is loaded and checked in staging, the typed `core` tables (accounts, transactions and laundering patterns) are built and checked, and every pattern row is matched to its transaction. The first two detection rules (structuring and rapid in/out) are built and scored; the alerts table is next.

## What this is

This is a transaction-monitoring pipeline built in SQL Server. It loads raw bank transactions, cleans them into typed tables, and runs T-SQL detection rules that flag suspicious money movements into an alerts table. A dashboard and a short analyst brief then summarise the alerts.

It's built in the style of the work a Financial Intelligence Unit (FIU) analyst does: finding patterns such as structuring, rapid in-and-out movement, fan-out and circular flows in large transaction datasets.

**All data is synthetic.** No real people, accounts or transactions are involved.

## Planned scope

| Phase | Content | Status |
|---|---|---|
| 1 | Environment setup, data download and exploration | Done |
| 2 | Staging and core tables; detection rules as views and stored procedures; indexing | In progress (staging and core tables built and checked, patterns matched; rules 1 and 2 (structuring, rapid in/out) built and scored, with indexes on `core.Transactions`; alerts table not started) |
| 3 | Dashboard (Qlik Cloud) | Not started |
| 4 | Optional: comparing rule-based alerts with a simple ML model (Python) | Not started |
| 5 | Analyst brief and final polish | Not started |

First milestone: two rules (**structuring** and **rapid in/out**), an alerts table and a basic dashboard.

## Architecture (ELT)

```
CSV files
  → stg.*   raw staging, every column loaded as text
  → core.*  typed, cleaned tables with keys and constraints
  → rpt.*   detection rules (views / stored procedures)
  → alerts table
  → dashboard + analyst brief
```

Design principles:
- Raw data is never overwritten; staging keeps the files as they arrived.
- Rows that fail type conversion go to a rejected-rows table instead of being deleted.
- `core` stays neutral (no rule logic), so it can be reused for other questions.
- SQL scripts are numbered, commented and safe to rerun.
- The pipeline is built for this dataset's layout, not as a general-purpose CSV loader.

## Data

**Source:** [IBM Transactions for Anti-Money Laundering (AML)](https://www.kaggle.com/datasets/ealtman2019/ibm-transactions-for-anti-money-laundering-aml) on Kaggle, **HI-Small** variant. This is synthetic data produced by IBM's multi-agent financial transaction simulator, released as a public benchmark for developing and comparing AML detection models. (Reference: Altman et al., *Realistic Synthetic Financial Transactions for Anti-Money Laundering Models*, 2023, arXiv:2306.16424. Uploader: ealtman2019 on Kaggle. See also IBM/AML-Data on GitHub.)

**Licence:** [Community Data License Agreement – Sharing, Version 1.0 (CDLA-Sharing-1.0)](https://cdla.dev/sharing-1-0/). The data files are **not** included in this repository. Download them from Kaggle and put them in `data/`.

| File | Size | Contents |
|---|---|---|
| `HI-Small_Trans.csv` | 475.66 MB | 5,078,345 transactions, 1–18 Sep 2022, each labelled laundering 0/1 (5,177 laundering, ~0.10%) |
| `HI-Small_accounts.csv` | 34.05 MB | 518,581 accounts with bank, entity ID and entity name |
| `HI-Small_Patterns.txt` | 323.84 kB | 370 known laundering attempts grouped by pattern type (e.g. fan-out, cycle), with 3,209 transaction rows in total; used later as an answer key to score the rules |

### Data quirks and findings

- The transaction file has **two columns both named `Account`** (sender and receiver), so staging renames them.
- **Bank codes are padded with leading zeros** in the transaction file but not in the accounts file, and 58 banks are written two different ways within the transaction file (bank 10 as `0010` and `010`). `core` stores bank codes as `INT`, after checking that every sender and receiver then matches an account.
- **Account numbers are not unique on their own:** 8 are listed twice, so an account is identified by bank + account number.
- **9 transactions have an exact copy** (none laundering). Both copies are kept.
- Account numbers and entity IDs are **hexadecimal-style text** (`8000EBD30`), not numbers.
- Amounts come in **15 currencies**. US Dollar and Euro make up about 60% of transactions, so amounts aren't directly comparable without a decision on conversion.
- Amounts range from **0.000001 to 1,046,302,363,293.48** in raw currency units. The largest is in Yen (roughly 7 billion US dollars at September 2022 rates) and is not laundering. The largest laundering-pattern row is 2,597,164,367.66 Saudi Riyal (roughly 700 million US dollars). Amounts have **up to 6 decimal places**, so `core` uses `DECIMAL(22, 6)`.
- **The date range runs past the documented one.** Kaggle states 1–10 Sep 2022, but transactions continue to 18 Sep. The 1,108 rows after 10 Sep are about 59% laundering, against 0.10% overall. All 655 laundering rows among them belong to a listed pattern, which suggests schemes that are still finishing. Rules shouldn't use date as a signal.
- **Laundering never changes currency in this data.** None of the 72,170 cross-currency transactions is laundering. Real launderers do convert currencies, so this is a limitation of the simulation, and the project has no cross-currency rule.
- Transactions are **not in time order**.
- Some rows are **self-transfers** (the same bank and account on both sides).
- The patterns file is **not a plain CSV**. Transactions sit inside `BEGIN LAUNDERING ATTEMPT … / END LAUNDERING ATTEMPT` blocks, each followed by a blank line. The BEGIN line gives the pattern type and, for some types, a short description such as the maximum fan-out degree or number of hops. The transaction rows use the same layout as the transactions file, all labelled laundering. The pattern transactions are now in `core.Pattern_Attempts` (370 rows) and `core.Pattern_Transactions` (3,209 rows), every pattern row labelled laundering.
- **There is no transaction ID** in either file. `core.Transactions` has a generated `Txn_ID`, and pattern rows are matched to it on all the other transaction columns, leaving out the laundering label so that it can be checked afterwards. All 3,209 pattern rows match exactly one transaction, no transaction is matched twice and every match is labelled laundering. The links are kept in `core.Pattern_Matches`.
- **Not every laundering transaction is in a pattern.** 3,209 of the 5,177 laundering transactions belong to a listed attempt and 1,968 belong to none. The cause is not known.

### Pattern and non-pattern laundering

| | In a pattern (3,209) | In no pattern (1,968) |
|---|---|---|
| ACH payments | 3,208 (all but one, which is Bitcoin) | 1,275 (65%); the rest are Cheque 324, Credit Card 206, Cash 108 and Bitcoin 55 |
| Dates | 1–18 Sep | 1–10 Sep only |

- Only **42** of the 1,968 non-pattern rows (about 2%) share a sending or receiving account with any pattern transaction.
- The smallest payment is lower in the non-pattern group in all 15 currencies. Average amounts show no consistent direction.

The two groups differ, so a rule that performs well on patterns may perform much worse on the rest.

## Detection rules

Rules are views in the `rpt` schema. They use only the `core` transaction columns. `Is_Laundering` and the pattern tables are used afterwards, to score them.

### Rule 1: structuring (`sql/11_rule_structuring.sql`, view `rpt.Structuring_Candidates`)

Structuring means splitting money into several payments kept just under a reporting limit. Version 1 flags a sending account (bank + account number) that makes **3 or more** Cash payments in US Dollar of **9,000 to just under 10,000** on the same calendar day.

| Measure | Result (16 Dec 2026) |
|---|---|
| Payments in the band (US Dollar, Cash) | 1,372 |
| Account-days flagged | 10 |
| Payments in those account-days | 174 (about 17 per account-day) |
| Flagged payments that are laundering | 0 |
| Precision, recall (all 5,177 laundering rows), recall (108 Cash laundering rows) | 0, 0, 0 |

**Finding: this dataset's Cash laundering does not look like structuring.** The 108 Cash laundering rows are spread over 14 currencies (US Dollar 39, Euro 23, the rest 6 or fewer each). Only 2 of them fall in the 9,000 to 9,999 band, both in Euro. The 39 US Dollar rows range from 2.60 to about 7.1 million and don't cluster below 10,000. Extending the rule to Euro would catch at most 2 of the 108, so the thresholds were **not** tuned to fit the answer key. No pattern row is Cash, so this rule could only ever be scored against the non-pattern laundering rows.

Limits of version 1: one currency only, a fixed band instead of per-currency limits, and a calendar-day window rather than a rolling one.

### Rule 2: rapid in/out (`sql/12_rule_rapid_in_out.sql`, view `rpt.Rapid_In_Out_Candidates`)

Rapid in/out looks for an account acting as a pass-through: money arrives and a similar amount leaves soon afterwards. Version 1 pairs an inbound payment (at least 10,000 in its own currency) with an outbound payment from the same account (bank + account number) that is **within 24 hours**, in the **same currency**, and **90% to 100%** of the inbound amount. `Reinvestment` payments are excluded. One row of the view is one inbound/outbound pair, one hop only (no chains or cycles yet).

The rule joins `core.Transactions` to itself, so the script first adds two indexes on `core.Transactions`: one on the receiving account and time, one on the sending account and time. Building both took 1 min 20 s. Counting the view's pairs then took about 5 s.

| Measure | Result (16 Dec 2026) |
|---|---|
| Candidate pairs | 56,234 |
| Distinct flagged payments (in and out legs) | 81,395 |
| Flagged payments that are laundering | 1,292 |
| Precision by transaction | 1.59% (base rate 0.10%, so about 16 times higher) |
| Recall by transaction, all 5,177 laundering rows | 25.0% |
| Recall, pattern rows (1,282 of 3,209) | 39.95% |
| Recall, non-pattern rows (10 of 1,968) | 0.51% |
| Recall by attempt (252 of 370 attempts with at least one flagged row) | 68.1% |

**Finding: rapid in/out finds pattern laundering, not the rest.** It flags about 40% of pattern rows and about two-thirds of the attempts, but only 10 of the 1,968 non-pattern rows. This fits the earlier finding that the non-pattern rows are spread across Cheque, Credit Card, Cash and Bitcoin as well as ACH, but the format split of the missed rows has not been checked.

**It is also noisy.** About 98 of every 100 flagged payments are not laundering, and 81,395 flagged payments (about 1.6% of all transactions) is far too many for an analyst to review one by one. The alerts table and a scoring step will need a way to rank or narrow them.

Limits of version 1: the 10,000 minimum is in each payment's own currency (very different sizes across the 15 currencies); the window, the 90% ratio and the minimum were set before scoring and no sensitivity test has been run; one hop only.

## Evaluation plan

`Is_Laundering` and the pattern tables are used only to **score** the rules, never as inputs to them. Recall will be reported two ways:

- **By transaction:** the share of all 5,177 laundering rows that are flagged, also split into pattern and non-pattern rows.
- **By attempt:** the share of the 370 attempts with at least one flagged row.

Full column definitions and quality-check results are in `docs/data_dictionary.md`.

## Environment

- **SQL Server 2022 Developer** running in a Docker container inside **GitHub Codespaces**, defined in `.devcontainer/` (an `app` workspace service and a `db` SQL Server service).
- The repo's `data/` folder is mounted into the database container at `/data`, so `BULK INSERT` can read the CSVs directly.
- Client: **VS Code with the MSSQL extension**.
- Why Codespaces: local hardware (a 2017 MacBook on macOS Ventura) can't run current Docker Desktop or SQL Server, and Azure SQL Database's `BULK INSERT` only reads from Blob Storage.

### Running it

1. Open the repo in a GitHub Codespace; the dev container starts SQL Server automatically.
2. Download the three data files from Kaggle into `data/`.
3. Connect with the MSSQL extension to server `db`, port 1433, SQL login, with "trust server certificate" ticked. Credentials are in `.devcontainer/docker-compose.yml`. They're a local development password for synthetic data only. After the first script has created the database, set the connection's database to `FIU_Monitoring`.
4. Run the scripts in `sql/` in numbered order:
   - `00_test_connection.sql`: checks the connection
   - `01_create_database.sql`: creates `FIU_Monitoring` and the `stg`, `core` and `rpt` schemas
   - `02_create_staging_tables.sql`: creates the text-only staging tables
   - `03_load_staging.sql`: bulk-loads both CSVs and reconciles the row counts
   - `04_staging_quality_checks.sql`: checks values, dates, missing values, duplicates, lengths, currencies and decimals
   - `05_load_staging_patterns.sql`: loads the raw lines of the patterns file into a staging table with a line number, then checks line counts, line types and file order
   - `06_load_core_patterns.sql`: parses the raw patterns lines into typed `core.Pattern_Attempts` (370 rows) and `core.Pattern_Transactions` (3,209 rows), then checks counts, types, value ranges and file order
   - `07_core_design_checks.sql`: read-only checks on staging that decide the keys and types of the core tables
   - `08_load_core_tables.sql`: builds `core.Accounts` (518,581 rows), `core.Transactions` (5,078,345 rows) and `core.Rejected_Transactions` (0 rows), then checks counts, labels, ranges and payment formats
   - `09_match_patterns.sql`: matches each pattern row to its transaction, checks the match is one-to-one and loads `core.Pattern_Matches` (3,209 rows). Run it again after rerunning `06` or `08`
   - `10_explore_unmatched.sql`: read-only comparison of pattern and non-pattern laundering by payment format, date, amount and shared accounts
   - `11_rule_structuring.sql`: rule 1, the structuring view `rpt.Structuring_Candidates`, scored against the labels (flags 10 account-days, none laundering), plus a check of where the Cash laundering sits
   - `12_rule_rapid_in_out.sql`: rule 2, adds two indexes on `core.Transactions`, builds the rapid in/out view `rpt.Rapid_In_Out_Candidates` and scores it (recall 25% by transaction, 68% by attempt)

## Repository layout

```
sql/            numbered T-SQL scripts
notebooks/      Python notebooks (optional ML comparison)
dashboard/      dashboard files and screenshots
docs/           data dictionary and analyst brief
data/           raw data (gitignored, not in the repo)
.devcontainer/  Codespaces / Docker configuration
```