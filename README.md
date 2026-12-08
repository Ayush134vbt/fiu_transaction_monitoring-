# FIU Transaction Monitoring Pipeline (SQL Server / T-SQL)

> **Status: work in progress.** Environment and data exploration are done. The database, the staging tables and the detection rules come next.

## What this is

This is a transaction-monitoring pipeline built in SQL Server. It loads raw bank transactions, cleans them into typed tables, and runs T-SQL detection rules that flag suspicious money movements into an alerts table. A dashboard and a short analyst brief then summarise the alerts.

It's built in the style of the work a Financial Intelligence Unit (FIU) analyst does: finding patterns such as structuring, rapid in-and-out movement, fan-out and circular flows in large transaction datasets.

**All data is synthetic.** No real people, accounts or transactions are involved.

## Planned scope

| Phase | Content | Status |
|---|---|---|
| 1 | Environment setup, data download and exploration | In progress |
| 2 | Staging and core tables; detection rules as views and stored procedures; indexing | Not started |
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

**Source:** [IBM Transactions for Anti-Money Laundering (AML)](https://www.kaggle.com/datasets/ealtman2019/ibm-transactions-for-anti-money-laundering-aml) on Kaggle, **HI-Small** variant. This is synthetic data produced by IBM's multi-agent financial transaction simulator. (Reference: Altman et al., *Realistic Synthetic Financial Transactions for Anti-Money Laundering Models*, 2023.)

**Licence:** [Community Data License Agreement – Sharing, Version 1.0 (CDLA-Sharing-1.0)](https://cdla.dev/sharing-1-0/). The data files are **not** included in this repository. Download them from Kaggle and put them in `data/`.

| File | Size | Contents |
|---|---|---|
| `HI-Small_Trans.csv` | 475.66 MB | 5,078,345 transactions, 1–10 Sep 2022, each labelled laundering 0/1 |
| `HI-Small_accounts.csv` | 34.05 MB | Accounts with bank, entity ID and entity name |
| `HI-Small_Patterns.txt` | 323.84 kB | Known laundering attempts grouped by pattern type (e.g. fan-out, cycle); used later as an answer key to score the rules |

### Data quirks found during exploration

- The transaction file has **two columns both named `Account`** (sender and receiver), so staging renames them.
- **Bank codes have leading zeros** in the transaction file (`010`), but the accounts file drops them (`10`). Bank codes are stored as text, and joins have to account for this difference.
- Account numbers and entity IDs are **hexadecimal-style text** (`8000EBD30`), not numbers.
- Amounts come in **mixed currencies** (US Dollar, Euro, Bitcoin and others), so they aren't directly comparable without a decision on conversion.
- Amounts range from **0.01 to several million**.
- Transactions are **not in time order**.
- Some rows are **self-transfers** (the same bank and account on both sides).
- The patterns file is **not a plain CSV**. Transactions sit inside `BEGIN LAUNDERING ATTEMPT … / END LAUNDERING ATTEMPT` blocks, separated by blank lines.

A full data dictionary will be in `docs/data_dictionary.md`.

## Environment

- **SQL Server 2022 Developer** running in a Docker container inside **GitHub Codespaces**, defined in `.devcontainer/` (an `app` workspace service and a `db` SQL Server service).
- The repo's `data/` folder is mounted into the database container at `/data`, so `BULK INSERT` can read the CSVs directly.
- Client: **VS Code with the MSSQL extension**.
- Why Codespaces: local hardware (a 2017 MacBook on macOS Ventura) can't run current Docker Desktop or SQL Server, and Azure SQL Database's `BULK INSERT` only reads from Blob Storage.

### Running it

1. Open the repo in a GitHub Codespace; the dev container starts SQL Server automatically.
2. Download the three data files from Kaggle into `data/`.
3. Connect with the MSSQL extension to server `db`, port 1433, SQL login, with "trust server certificate" ticked. Credentials are in `.devcontainer/docker-compose.yml`. They're a local development password for synthetic data only.
4. Run the scripts in `sql/` in numbered order. (Only `00_test_connection.sql` exists so far.)

## Repository layout

```
sql/            numbered T-SQL scripts
notebooks/      Python notebooks (optional ML comparison)
dashboard/      dashboard files and screenshots
docs/           data dictionary and analyst brief
data/           raw data (gitignored, not in the repo)
.devcontainer/  Codespaces / Docker configuration
```