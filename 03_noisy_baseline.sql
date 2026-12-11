-- Run this first in a normal Workbench tab.
USE mt_lab;
CALL run_noisy_benchmark('baseline');
SELECT strategy,COUNT(*) AS runs,ROUND(AVG(elapsed_us),1) AS mean_us
FROM noisy_run WHERE batch_id=@noisy_batch
GROUP BY strategy ORDER BY strategy;

