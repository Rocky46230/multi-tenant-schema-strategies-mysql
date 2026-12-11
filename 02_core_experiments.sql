-- Run after 01_install.sql. Execute the whole file in one connection.
USE mt_lab;

CALL run_query_benchmark();
CALL run_mixed_benchmark();
CALL run_onboarding_benchmark();
CALL run_migration_benchmark();
CALL run_isolation_checks();

SELECT 'QUERY LATENCY' AS result_section;
SELECT scale_n,strategy,COUNT(*) AS runs,
       ROUND(AVG(elapsed_us),1) AS mean_us,
       MIN(elapsed_us) AS min_us,
       MAX(elapsed_us) AS max_us
FROM query_run WHERE batch_id=@query_batch
GROUP BY scale_n,strategy ORDER BY scale_n,strategy;

SELECT 'MIXED WORKLOAD' AS result_section;
SELECT scale_n,strategy,COUNT(*) AS runs,
       ROUND(AVG(elapsed_us),1) AS mean_us
FROM mixed_run WHERE batch_id=@mixed_batch
GROUP BY scale_n,strategy ORDER BY scale_n,strategy;

SELECT 'ONBOARDING TIME' AS result_section;
SELECT strategy,COUNT(*) AS runs,ROUND(AVG(elapsed_us),1) AS mean_us,
       MIN(elapsed_us) AS min_us,MAX(elapsed_us) AS max_us
FROM onboarding_run WHERE batch_id=@onboarding_batch
GROUP BY strategy ORDER BY strategy;

SELECT 'MIGRATION EFFORT' AS result_section;
SELECT destination,rows_moved,elapsed_us
FROM migration_run WHERE batch_id=@migration_batch ORDER BY destination;

SELECT 'ISOLATION CHECKS' AS result_section;
SELECT check_name,expected_value,observed_value,
       IF(passed,'PASS','FAIL') AS result
FROM isolation_check ORDER BY check_name;

SELECT 'SCALE AND STORAGE' AS result_section;
SELECT c.scale_n,COUNT(*) AS tenants,SUM(c.row_count) AS simulated_rows,
       ROUND(SUM(c.row_count)/COUNT(*),1) AS average_rows_per_tenant
FROM tenant_catalog c GROUP BY c.scale_n ORDER BY c.scale_n;

SELECT table_schema,
       ROUND(SUM(data_length+index_length)/1024,1) AS allocated_kib
FROM information_schema.tables
WHERE table_schema IN
('mt_shared','mt_schema_strategy','mt_db_t0001','mt_db_t0010')
GROUP BY table_schema ORDER BY table_schema;

