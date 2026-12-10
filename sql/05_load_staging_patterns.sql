--  Loading the raw patterns files into the stg schema, via view and running checks for, nulls, blanks and reconciliation with original file.
USE FIU_Monitoring;

-- Drop existing table and view if they exist for repeat runs of the script.
DROP VIEW  IF EXISTS stg.vw_Patterns_Raw_Load;
DROP TABLE IF EXISTS stg.Patterns_Raw;

-- Creating the Patterns_Raw table for the raw patterns file. Col 1 will be the line number and col 2 holds the whole line.
CREATE TABLE stg.Patterns_Raw (
    Line_No   INT IDENTITY(1,1) NOT NULL,
    Line_Text VARCHAR(120) NULL
);
GO

-- Creating a view to only expose Line_Text column to the BULK INSERT command. It hides Line_No so a single value per line fits one column.
CREATE VIEW stg.vw_Patterns_Raw_Load AS
SELECT Line_Text FROM stg.Patterns_Raw;
GO

-- Clearing Table Rows; safeguard so the table is new on each run 
TRUNCATE TABLE stg.Patterns_Raw;

-- Reading the lines into table through the BULK INSERT command
BULK INSERT stg.vw_Patterns_Raw_Load
FROM '/data/HI-Small_Patterns.txt'
WITH (
    FIELDTERMINATOR = '\t',
    ROWTERMINATOR   = '0x0a'
);
-- The field terminator used doesn't appear in the file, this is to ensure there was no splitting. 

-- Checking if number of rows matches the number of lines in the file.
SELECT COUNT(*) AS lines_count FROM stg.Patterns_Raw;
-- Result (10 Dec 2026): 4319, matches the file line count compared using wc -l command in terminal. 

-- Checking Line Types in the Patterns_Raw table.

-- Counting the number of Begin lines, expecting 370 BEGIN lines because there were 370 attempts 
SELECT COUNT(*) AS begin_lines
FROM   stg.Patterns_Raw
WHERE  Line_Text LIKE 'BEGIN%';
-- Result (10 Dec 2026): 370, matches the number of attempts 


-- Counting the number of END lines
SELECT COUNT(*) AS end_lines
FROM   stg.Patterns_Raw
WHERE  Line_Text LIKE 'END%';
-- Result (10 Dec 2026): 370 END lines; matches the number of attempts.


-- Checking if order is preserved by comparing to results from the head -30 command in the terminal.
SELECT TOP 30 * FROM stg.Patterns_Raw
ORDER BY Line_No;
-- Result (10 Dec 2026): Matches the first 30 lines of the file as checked using head -30
-- 1 is BEGIN FAN-OUT, line 18 is END, line 20 is BEGIN CYCLE.

-- Checking NULL Lines
SELECT COUNT(*) AS null_lines  FROM stg.Patterns_Raw WHERE Line_Text IS NULL;
-- Result (10 Dec 2026): 370 

-- Checking Blank Lines
SELECT COUNT(*) AS empty_lines FROM stg.Patterns_Raw WHERE Line_Text = '';
-- Result (10 Dec 2026): 0
-- Blank lines load as NULL, not empty strings, so filter with IS NULL

-- Counting the number of TRANSACTION lines
SELECT COUNT(*) AS transactions_lines
FROM   stg.Patterns_Raw
WHERE  Line_Text LIKE '2022/%';
-- Result (10 Dec 2026): 3209  matches the grep -c '^20' check in the terminal. 


-- Reconciliation as a query: every line should be BEGIN, END, a transaction or NULL.
-- Expecting 4319 total lines and 0 unclassified.
WITH line_counts AS (
    SELECT COUNT(*) AS total_lines,
           (SELECT COUNT(*) FROM stg.Patterns_Raw WHERE Line_Text LIKE 'BEGIN%')  AS begin_lines,
           (SELECT COUNT(*) FROM stg.Patterns_Raw WHERE Line_Text LIKE 'END%')    AS end_lines,
           (SELECT COUNT(*) FROM stg.Patterns_Raw WHERE Line_Text LIKE '2022/%')  AS transactions_lines,
           (SELECT COUNT(*) FROM stg.Patterns_Raw WHERE Line_Text IS NULL)        AS null_lines
    FROM stg.Patterns_Raw
)
SELECT total_lines,
       total_lines - (begin_lines + end_lines + transactions_lines + null_lines) AS unclassified_lines
FROM   line_counts;
-- Result (10 Dec 2026):4319 total lines, 0 unclassified lines, matches the file line count.



