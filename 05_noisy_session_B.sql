-- NOISY-NEIGHBOR TEST, SESSION B
-- Start 04_noisy_session_A.sql, immediately switch here, then run this file.
USE mt_lab;
CALL run_noisy_benchmark('under_load');
SELECT strategy,COUNT(*) AS runs,ROUND(AVG(elapsed_us),1) AS mean_us
FROM noisy_run WHERE batch_id=@noisy_batch
GROUP BY strategy ORDER BY strategy;

