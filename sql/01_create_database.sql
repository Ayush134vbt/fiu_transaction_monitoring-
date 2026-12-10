
-- Purpose: Creating the data base on the SQL server and creating the three schemas
IF DB_ID('FIU_Monitoring') IS NULL
CREATE DATABASE FIU_Monitoring;
GO

USE FIU_Monitoring;


IF schema_id('stg') IS NULL
EXEC('create schema stg');


IF schema_id('core') IS NULL
EXEC('create schema core');

IF schema_id('stg') IS NULL
EXEC('create schema core');

GO

SELECT name 
FROM sys.schemas
WHERE name IN ('stg', 'core', 'rpt')
ORDER BY name;


