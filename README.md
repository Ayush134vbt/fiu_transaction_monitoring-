# FIU Transaction Monitoring Pipeline (SQL Server / T-SQL)

> **Status: work in progress.** The database, the staging tables (transactions, accounts and the laundering patterns file), data loading and staging quality checks are done. The typed pattern tables in `core` are built and checked. The typed `core.Transactions` and `core.Accounts` tables, and the detection rules, come next.

## What this is

This is a transaction-monitoring pipeline built in SQL Server. It loads raw bank transactions, cleans them into typed tables, and runs T-SQL detection rules that flag suspicious money movements into an alerts table. A dashboard and a short analyst brief then summarise the alerts.

It's built in the style of the work a Financial Intelligence Unit (FIU) analyst does: finding patterns such as structuring, rapid in-and-out movement, fan-out and circular flows in large transaction datasets.

**All data is synthetic.** No real people, accounts or transactions are involved.

## Planned scope

| Phase | Content | Status |
|---|---|---|
| 1 | Environment setup, data download and exploration | Done |
| 2 | Staging and core tables; detection rules as views and stored procedures; indexing | In progress (staging loaded and checked; pattern tables built in core) |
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
- Rows that fail type or quality checks go to a rejected-rows table instead of being deleted.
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
- **Bank codes have leading zeros** in the transaction file (`010`, up to 7 characters), but the accounts file drops them (`10`, up to 6). Bank codes are stored as text, and joins have to account for this difference.
- Account numbers and entity IDs are **hexadecimal-style text** (`8000EBD30`), not numbers.
- Amounts come in **15 currencies**. US Dollar and Euro make up about 60% of transactions, so amounts aren't directly comparable without a decision on conversion.
- Amounts can be **very large**: up to over 2.5 billion in raw currency units (the largest seen so far among the 3,209 pattern rows is 2,597,164,367.66 Saudi Riyal, roughly 700 million US dollars at the pegged rate). The minimum is 0.370287. Amounts have **up to 6 decimal places**, so `core` uses `DECIMAL(22, 6)`. The full-file range will be measured when `core.Transactions` is loaded.
- **The date range runs past the documented one.** Kaggle states 1–10 Sep 2022, but transactions continue to 18 Sep. The 1,108 rows after 10 Sep are about 59% laundering, against 0.10% overall: laundering schemes that are still finishing. Rules shouldn't use date as a signal.
- **Laundering never changes currency in this data.** None of the 72,170 cross-currency transactions is laundering. Real launderers do convert currencies, so this is a limitation of the simulation, and the project has no cross-currency rule.
- Transactions are **not in time order**.
- Some rows are **self-transfers** (the same bank and account on both sides).
- The patterns file is **not a plain CSV**. Transactions sit inside `BEGIN LAUNDERING ATTEMPT … / END LAUNDERING ATTEMPT` blocks, each followed by a blank line. The BEGIN line gives the pattern type and, for some types, a short description such as the maximum fan-out degree or number of hops. The transaction rows use the same layout as the transactions file, all labelled laundering. The pattern transactions are now in `core.Pattern_Attempts` (370 rows) and `core.Pattern_Transactions` (3,209 rows), every pattern row labelled laundering.
- **There is no transaction ID** in either file, so a pattern row can only be matched to its transaction on a combination of columns (time, banks, accounts, amounts, currencies and payment format).
- **Not every laundering transaction is in a pattern.** 5,177 transactions are labelled as laundering, but the patterns file lists only 3,209 transaction rows (370 attempts, no repeated rows). If every pattern row matches a transaction, the other 1,968 belong to no listed attempt. This will be confirmed once `core.Transactions` is built; the cause is not yet known. Evaluation results will state which labels they are measured against.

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

## Repository layout

```
sql/            numbered T-SQL scripts
notebooks/      Python notebooks (optional ML comparison)
dashboard/      dashboard files and screenshots
docs/           data dictionary and analyst brief
data/           raw data (gitignored, not in the repo)
.devcontainer/  Codespaces / Docker configuration
```