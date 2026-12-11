USE mt_lab;

SELECT 'LATEST QUERY BATCH' AS section_name;
WITH means AS (
  SELECT scale_n,strategy,COUNT(*) AS runs,AVG(elapsed_us) AS mean_us
  FROM query_run
  WHERE batch_id=(SELECT batch_id FROM query_run ORDER BY batch_id DESC LIMIT 1)
  GROUP BY scale_n,strategy
)
SELECT scale_n,strategy,runs,ROUND(mean_us,1) AS mean_us,
       REPEAT('#',GREATEST(1,ROUND(40*mean_us/
         NULLIF(MAX(mean_us) OVER (PARTITION BY scale_n),0)))) AS time_chart
FROM means ORDER BY scale_n,strategy;

SELECT 'LATEST MIXED-WORKLOAD BATCH' AS section_name;
SELECT scale_n,strategy,COUNT(*) AS runs,ROUND(AVG(elapsed_us),1) AS mean_us
FROM mixed_run
WHERE batch_id=(SELECT batch_id FROM mixed_run ORDER BY batch_id DESC LIMIT 1)
GROUP BY scale_n,strategy ORDER BY scale_n,strategy;

SELECT 'LATEST ONBOARDING BATCH' AS section_name;
SELECT strategy,ROUND(AVG(elapsed_us),1) AS mean_us
FROM onboarding_run
WHERE batch_id=(SELECT batch_id FROM onboarding_run ORDER BY batch_id DESC LIMIT 1)
GROUP BY strategy ORDER BY strategy;

SELECT 'LATEST MIGRATION BATCH' AS section_name;
SELECT destination,rows_moved,elapsed_us
FROM migration_run
WHERE batch_id=(SELECT batch_id FROM migration_run ORDER BY batch_id DESC LIMIT 1);

SELECT 'ISOLATION' AS section_name;
SELECT check_name,IF(passed,'PASS','FAIL') AS result FROM isolation_check;

SELECT 'NOISY NEIGHBOR, LATEST BASELINE AND LOAD RUNS' AS section_name;
SELECT run_mode,strategy,ROUND(AVG(elapsed_us),1) AS mean_us
FROM noisy_run
WHERE batch_id=(
  SELECT batch_id FROM noisy_run WHERE run_mode='baseline' ORDER BY batch_id DESC LIMIT 1
)
OR batch_id=(
  SELECT batch_id FROM noisy_run WHERE run_mode='under_load' ORDER BY batch_id DESC LIMIT 1
)
GROUP BY run_mode,strategy ORDER BY run_mode,strategy;

