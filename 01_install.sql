-- Team 24: Multi-Tenant Schema Strategies for SaaS Applications
-- MySQL 8.0+ only. Run the whole file once.

CREATE DATABASE mt_lab CHARACTER SET utf8mb4;
CREATE DATABASE mt_shared CHARACTER SET utf8mb4;
CREATE DATABASE mt_schema_strategy CHARACTER SET utf8mb4;
CREATE DATABASE mt_db_t0001 CHARACTER SET utf8mb4;
CREATE DATABASE mt_db_t0010 CHARACTER SET utf8mb4;

USE mt_lab;

CREATE TABLE digit (n TINYINT PRIMARY KEY);
INSERT INTO digit VALUES (0),(1),(2),(3),(4),(5),(6),(7),(8),(9);

CREATE VIEW seq_1000 AS
SELECT 1 + a.n + 10*b.n + 100*c.n AS n
FROM digit a CROSS JOIN digit b CROSS JOIN digit c;

CREATE VIEW seq_500 AS
SELECT n FROM seq_1000 WHERE n <= 500;

CREATE TABLE tenant_catalog (
  scale_n SMALLINT NOT NULL,
  tenant_id SMALLINT NOT NULL,
  tenant_size ENUM('small','medium','large') NOT NULL,
  row_count SMALLINT NOT NULL,
  PRIMARY KEY (scale_n, tenant_id)
) ENGINE=InnoDB;

-- Uneven sizes: 70% small (20 rows), 20% medium (100), 10% large (500).
INSERT INTO tenant_catalog
SELECT scale_n, s.n,
       CASE WHEN MOD(s.n,10)=0 THEN 'large'
            WHEN MOD(s.n,10) IN (8,9) THEN 'medium'
            ELSE 'small' END,
       CASE WHEN MOD(s.n,10)=0 THEN 500
            WHEN MOD(s.n,10) IN (8,9) THEN 100
            ELSE 20 END
FROM (SELECT 10 AS scale_n UNION ALL SELECT 100 UNION ALL SELECT 1000) scales
JOIN seq_1000 s ON s.n <= scale_n;

CREATE TABLE query_run (
  batch_id CHAR(36) NOT NULL,
  scale_n SMALLINT NOT NULL,
  trial_no TINYINT NOT NULL,
  strategy ENUM('shared','schema','database') NOT NULL,
  elapsed_us BIGINT NOT NULL,
  rows_returned INT NOT NULL,
  PRIMARY KEY (batch_id, scale_n, trial_no, strategy)
) ENGINE=InnoDB;

CREATE TABLE mixed_run (
  batch_id CHAR(36) NOT NULL,
  scale_n SMALLINT NOT NULL,
  trial_no TINYINT NOT NULL,
  strategy ENUM('shared','schema','database') NOT NULL,
  elapsed_us BIGINT NOT NULL,
  PRIMARY KEY (batch_id, scale_n, trial_no, strategy)
) ENGINE=InnoDB;

CREATE TABLE onboarding_run (
  batch_id CHAR(36) NOT NULL,
  trial_no TINYINT NOT NULL,
  strategy ENUM('shared','schema','database') NOT NULL,
  elapsed_us BIGINT NOT NULL,
  PRIMARY KEY (batch_id, trial_no, strategy)
) ENGINE=InnoDB;

CREATE TABLE migration_run (
  batch_id CHAR(36) NOT NULL,
  destination ENUM('schema','database') NOT NULL,
  rows_moved INT NOT NULL,
  elapsed_us BIGINT NOT NULL,
  PRIMARY KEY (batch_id, destination)
) ENGINE=InnoDB;

CREATE TABLE isolation_check (
  check_name VARCHAR(80) PRIMARY KEY,
  expected_value BIGINT NOT NULL,
  observed_value BIGINT NOT NULL,
  passed BOOLEAN NOT NULL
) ENGINE=InnoDB;

CREATE TABLE noisy_run (
  batch_id CHAR(36) NOT NULL,
  run_mode ENUM('baseline','under_load') NOT NULL,
  trial_no TINYINT NOT NULL,
  strategy ENUM('shared','schema','database') NOT NULL,
  elapsed_us BIGINT NOT NULL,
  PRIMARY KEY (batch_id, run_mode, trial_no, strategy)
) ENGINE=InnoDB;

USE mt_shared;

CREATE TABLE tenant (
  tenant_id SMALLINT PRIMARY KEY,
  tenant_name VARCHAR(40) NOT NULL
) ENGINE=InnoDB;

INSERT INTO tenant
SELECT n, CONCAT('Tenant-',LPAD(n,4,'0')) FROM mt_lab.seq_1000;

CREATE TABLE assessment (
  scale_n SMALLINT NOT NULL,
  tenant_id SMALLINT NOT NULL,
  item_id SMALLINT NOT NULL,
  score TINYINT UNSIGNED NOT NULL,
  status ENUM('active','reviewed') NOT NULL DEFAULT 'active',
  updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (scale_n, tenant_id, item_id),
  KEY ix_tenant_score (scale_n, tenant_id, score, item_id),
  CONSTRAINT fk_shared_tenant FOREIGN KEY (tenant_id) REFERENCES tenant(tenant_id)
) ENGINE=InnoDB;

INSERT INTO assessment (scale_n,tenant_id,item_id,score)
SELECT c.scale_n, c.tenant_id, n.n,
       MOD(c.tenant_id*13 + n.n*7 + c.scale_n,100)
FROM mt_lab.tenant_catalog c
JOIN mt_lab.seq_500 n ON n.n <= c.row_count;

CREATE VIEW tenant_1_view AS
SELECT scale_n,tenant_id,item_id,score,status,updated_at
FROM assessment WHERE tenant_id=1;

USE mt_schema_strategy;

-- MySQL treats SCHEMA and DATABASE as synonyms. To keep a distinct
-- schema-per-tenant experiment on one MySQL server, this strategy uses
-- a separate tenant-named table inside one database namespace.
CREATE TABLE tenant_0001_assessment (
  item_id SMALLINT PRIMARY KEY,
  score TINYINT UNSIGNED NOT NULL,
  status ENUM('active','reviewed') NOT NULL DEFAULT 'active',
  updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  KEY ix_score (score,item_id)
) ENGINE=InnoDB;

CREATE TABLE tenant_0010_assessment LIKE tenant_0001_assessment;

INSERT INTO tenant_0001_assessment
SELECT item_id,score,status,updated_at
FROM mt_shared.assessment WHERE scale_n=1000 AND tenant_id=1;

INSERT INTO tenant_0010_assessment
SELECT item_id,score,status,updated_at
FROM mt_shared.assessment WHERE scale_n=1000 AND tenant_id=10;

CREATE TABLE migration_target LIKE tenant_0001_assessment;

USE mt_db_t0001;
CREATE TABLE assessment LIKE mt_schema_strategy.tenant_0001_assessment;
INSERT INTO assessment SELECT * FROM mt_schema_strategy.tenant_0001_assessment;

USE mt_db_t0010;
CREATE TABLE assessment LIKE mt_schema_strategy.tenant_0010_assessment;
INSERT INTO assessment SELECT * FROM mt_schema_strategy.tenant_0010_assessment;

USE mt_lab;

DELIMITER $$

CREATE PROCEDURE measure_query(
  IN p_batch CHAR(36), IN p_scale SMALLINT, IN p_trial TINYINT,
  IN p_strategy VARCHAR(12)
)
BEGIN
  DECLARE v_start DATETIME(6);
  DECLARE v_rows INT;
  DECLARE v_checksum BIGINT;

  SET v_start=SYSDATE(6);
  IF p_strategy='shared' THEN
    SELECT COUNT(*),COALESCE(SUM(score),0) INTO v_rows,v_checksum FROM (
      SELECT score FROM mt_shared.assessment
      WHERE scale_n=p_scale AND tenant_id=1
      ORDER BY score,item_id LIMIT 10
    ) q;
  ELSEIF p_strategy='schema' THEN
    SELECT COUNT(*),COALESCE(SUM(score),0) INTO v_rows,v_checksum FROM (
      SELECT score FROM mt_schema_strategy.tenant_0001_assessment
      ORDER BY score,item_id LIMIT 10
    ) q;
  ELSE
    SELECT COUNT(*),COALESCE(SUM(score),0) INTO v_rows,v_checksum FROM (
      SELECT score FROM mt_db_t0001.assessment
      ORDER BY score,item_id LIMIT 10
    ) q;
  END IF;

  INSERT INTO query_run
  VALUES (p_batch,p_scale,p_trial,p_strategy,
          TIMESTAMPDIFF(MICROSECOND,v_start,SYSDATE(6)),v_rows);
END$$

CREATE PROCEDURE run_query_benchmark()
BEGIN
  DECLARE v_batch CHAR(36) DEFAULT UUID();
  DECLARE v_scale SMALLINT;
  DECLARE v_s TINYINT DEFAULT 1;
  DECLARE v_trial TINYINT;

  WHILE v_s<=3 DO
    SET v_scale=CASE v_s WHEN 1 THEN 10 WHEN 2 THEN 100 ELSE 1000 END;

    -- Warm-up calls are removed from the saved results.
    CALL measure_query(v_batch,v_scale,0,'shared');
    CALL measure_query(v_batch,v_scale,0,'schema');
    CALL measure_query(v_batch,v_scale,0,'database');
    DELETE FROM query_run WHERE batch_id=v_batch AND scale_n=v_scale AND trial_no=0;

    SET v_trial=1;
    WHILE v_trial<=10 DO
      IF MOD(v_trial,2)=1 THEN
        CALL measure_query(v_batch,v_scale,v_trial,'shared');
        CALL measure_query(v_batch,v_scale,v_trial,'schema');
        CALL measure_query(v_batch,v_scale,v_trial,'database');
      ELSE
        CALL measure_query(v_batch,v_scale,v_trial,'database');
        CALL measure_query(v_batch,v_scale,v_trial,'schema');
        CALL measure_query(v_batch,v_scale,v_trial,'shared');
      END IF;
      SET v_trial=v_trial+1;
    END WHILE;
    SET v_s=v_s+1;
  END WHILE;
  SET @query_batch=v_batch;
END$$

CREATE PROCEDURE measure_mixed(
  IN p_batch CHAR(36), IN p_scale SMALLINT, IN p_trial TINYINT,
  IN p_strategy VARCHAR(12)
)
BEGIN
  DECLARE v_start DATETIME(6);
  DECLARE v_count INT;
  DECLARE v_sum BIGINT;
  DECLARE v_elapsed BIGINT;

  START TRANSACTION;
  SET v_start=SYSDATE(6);
  IF p_strategy='shared' THEN
    SELECT COUNT(*),SUM(score) INTO v_count,v_sum
    FROM mt_shared.assessment WHERE scale_n=p_scale AND tenant_id=1;
    UPDATE mt_shared.assessment SET status='reviewed'
    WHERE scale_n=p_scale AND tenant_id=1 AND item_id=1;
    SELECT SUM(score) INTO v_sum FROM (
      SELECT score FROM mt_shared.assessment
      WHERE scale_n=p_scale AND tenant_id=1
      ORDER BY score,item_id LIMIT 10
    ) q;
  ELSEIF p_strategy='schema' THEN
    SELECT COUNT(*),SUM(score) INTO v_count,v_sum
    FROM mt_schema_strategy.tenant_0001_assessment;
    UPDATE mt_schema_strategy.tenant_0001_assessment SET status='reviewed' WHERE item_id=1;
    SELECT SUM(score) INTO v_sum FROM (
      SELECT score FROM mt_schema_strategy.tenant_0001_assessment
      ORDER BY score,item_id LIMIT 10
    ) q;
  ELSE
    SELECT COUNT(*),SUM(score) INTO v_count,v_sum FROM mt_db_t0001.assessment;
    UPDATE mt_db_t0001.assessment SET status='reviewed' WHERE item_id=1;
    SELECT SUM(score) INTO v_sum FROM (
      SELECT score FROM mt_db_t0001.assessment
      ORDER BY score,item_id LIMIT 10
    ) q;
  END IF;

  SET v_elapsed=TIMESTAMPDIFF(MICROSECOND,v_start,SYSDATE(6));
  ROLLBACK;
  INSERT INTO mixed_run
  VALUES (p_batch,p_scale,p_trial,p_strategy,v_elapsed);
END$$

CREATE PROCEDURE run_mixed_benchmark()
BEGIN
  DECLARE v_batch CHAR(36) DEFAULT UUID();
  DECLARE v_scale SMALLINT;
  DECLARE v_s TINYINT DEFAULT 1;
  DECLARE v_trial TINYINT;
  WHILE v_s<=3 DO
    SET v_scale=CASE v_s WHEN 1 THEN 10 WHEN 2 THEN 100 ELSE 1000 END;
    SET v_trial=1;
    WHILE v_trial<=5 DO
      CALL measure_mixed(v_batch,v_scale,v_trial,'shared');
      CALL measure_mixed(v_batch,v_scale,v_trial,'schema');
      CALL measure_mixed(v_batch,v_scale,v_trial,'database');
      SET v_trial=v_trial+1;
    END WHILE;
    SET v_s=v_s+1;
  END WHILE;
  SET @mixed_batch=v_batch;
END$$

CREATE PROCEDURE run_onboarding_benchmark()
BEGIN
  DECLARE v_batch CHAR(36) DEFAULT UUID();
  DECLARE v_i TINYINT DEFAULT 1;
  DECLARE v_start DATETIME(6);
  DROP TABLE IF EXISTS mt_schema_strategy.onboard_temp;
  DROP DATABASE IF EXISTS mt_onboard_temp;
  WHILE v_i<=5 DO
    SET v_start=SYSDATE(6);
    INSERT INTO mt_shared.tenant VALUES (9000+v_i,CONCAT('Onboard-',v_i));
    DELETE FROM mt_shared.tenant WHERE tenant_id=9000+v_i;
    INSERT INTO onboarding_run VALUES
      (v_batch,v_i,'shared',TIMESTAMPDIFF(MICROSECOND,v_start,SYSDATE(6)));

    SET v_start=SYSDATE(6);
    SET @ddl='CREATE TABLE mt_schema_strategy.onboard_temp LIKE mt_schema_strategy.tenant_0001_assessment';
    PREPARE st FROM @ddl; EXECUTE st; DEALLOCATE PREPARE st;
    DROP TABLE mt_schema_strategy.onboard_temp;
    INSERT INTO onboarding_run VALUES
      (v_batch,v_i,'schema',TIMESTAMPDIFF(MICROSECOND,v_start,SYSDATE(6)));

    SET v_start=SYSDATE(6);
    CREATE DATABASE mt_onboard_temp;
    CREATE TABLE mt_onboard_temp.assessment LIKE mt_db_t0001.assessment;
    DROP DATABASE mt_onboard_temp;
    INSERT INTO onboarding_run VALUES
      (v_batch,v_i,'database',TIMESTAMPDIFF(MICROSECOND,v_start,SYSDATE(6)));

    SET v_i=v_i+1;
  END WHILE;
  SET @onboarding_batch=v_batch;
END$$

CREATE PROCEDURE run_migration_benchmark()
BEGIN
  DECLARE v_batch CHAR(36) DEFAULT UUID();
  DECLARE v_start DATETIME(6);
  DECLARE v_rows INT;

  TRUNCATE TABLE mt_schema_strategy.migration_target;
  SET v_start=SYSDATE(6);
  INSERT INTO mt_schema_strategy.migration_target
  SELECT item_id,score,status,updated_at
  FROM mt_shared.assessment WHERE scale_n=1000 AND tenant_id=10;
  SET v_rows=ROW_COUNT();
  INSERT INTO migration_run VALUES
    (v_batch,'schema',v_rows,TIMESTAMPDIFF(MICROSECOND,v_start,SYSDATE(6)));

  DROP DATABASE IF EXISTS mt_migration_db;
  CREATE DATABASE mt_migration_db;
  CREATE TABLE mt_migration_db.assessment LIKE mt_db_t0010.assessment;
  SET v_start=SYSDATE(6);
  INSERT INTO mt_migration_db.assessment
  SELECT item_id,score,status,updated_at
  FROM mt_shared.assessment WHERE scale_n=1000 AND tenant_id=10;
  SET v_rows=ROW_COUNT();
  INSERT INTO migration_run VALUES
    (v_batch,'database',v_rows,TIMESTAMPDIFF(MICROSECOND,v_start,SYSDATE(6)));

  SET @migration_batch=v_batch;
END$$

CREATE PROCEDURE run_isolation_checks()
BEGIN
  DECLARE v BIGINT;
  TRUNCATE TABLE isolation_check;

  SELECT COUNT(*) INTO v FROM mt_shared.tenant_1_view WHERE tenant_id<>1;
  INSERT INTO isolation_check VALUES ('Shared view leaks other tenants',0,v,v=0);

  SELECT COUNT(*) INTO v FROM mt_schema_strategy.tenant_0001_assessment;
  INSERT INTO isolation_check VALUES ('Schema tenant 1 row count',20,v,v=20);

  SELECT COUNT(*) INTO v FROM mt_db_t0001.assessment;
  INSERT INTO isolation_check VALUES ('Database tenant 1 row count',20,v,v=20);

  SELECT COUNT(*) INTO v FROM (
    SELECT s.item_id FROM mt_shared.assessment s
    LEFT JOIN mt_schema_strategy.tenant_0001_assessment p
      ON p.item_id=s.item_id AND p.score=s.score
    WHERE s.scale_n=1000 AND s.tenant_id=1 AND p.item_id IS NULL
  ) missing_rows;
  INSERT INTO isolation_check VALUES ('Shared and schema data differences',0,v,v=0);

  SELECT COUNT(*) INTO v FROM (
    SELECT s.item_id FROM mt_shared.assessment s
    LEFT JOIN mt_db_t0001.assessment d
      ON d.item_id=s.item_id AND d.score=s.score
    WHERE s.scale_n=1000 AND s.tenant_id=1 AND d.item_id IS NULL
  ) missing_rows;
  INSERT INTO isolation_check VALUES ('Shared and database data differences',0,v,v=0);
END$$

CREATE PROCEDURE noisy_load(IN p_seconds INT)
BEGIN
  DECLARE v_end DATETIME(6);
  DECLARE v_sum BIGINT;
  SET v_end=DATE_ADD(SYSDATE(6),INTERVAL p_seconds SECOND);
  WHILE SYSDATE(6)<v_end DO
    SELECT SUM(a.score*b.score) INTO v_sum
    FROM mt_shared.assessment a
    JOIN mt_shared.assessment b
      ON a.scale_n=b.scale_n AND a.tenant_id=10 AND b.tenant_id=20
    WHERE a.scale_n=1000;
  END WHILE;
END$$

CREATE PROCEDURE run_noisy_benchmark(IN p_mode VARCHAR(12))
BEGIN
  DECLARE v_batch CHAR(36) DEFAULT UUID();
  DECLARE v_trial TINYINT DEFAULT 1;
  DECLARE v_start DATETIME(6);
  DECLARE v_sum BIGINT;
  WHILE v_trial<=10 DO
    SET v_start=SYSDATE(6);
    SELECT SUM(score) INTO v_sum FROM (
      SELECT score FROM mt_shared.assessment
      WHERE scale_n=1000 AND tenant_id=1 ORDER BY score,item_id LIMIT 10
    ) q;
    INSERT INTO noisy_run VALUES
      (v_batch,p_mode,v_trial,'shared',TIMESTAMPDIFF(MICROSECOND,v_start,SYSDATE(6)));

    SET v_start=SYSDATE(6);
    SELECT SUM(score) INTO v_sum FROM (
      SELECT score FROM mt_schema_strategy.tenant_0001_assessment
      ORDER BY score,item_id LIMIT 10
    ) q;
    INSERT INTO noisy_run VALUES
      (v_batch,p_mode,v_trial,'schema',TIMESTAMPDIFF(MICROSECOND,v_start,SYSDATE(6)));

    SET v_start=SYSDATE(6);
    SELECT SUM(score) INTO v_sum FROM (
      SELECT score FROM mt_db_t0001.assessment
      ORDER BY score,item_id LIMIT 10
    ) q;
    INSERT INTO noisy_run VALUES
      (v_batch,p_mode,v_trial,'database',TIMESTAMPDIFF(MICROSECOND,v_start,SYSDATE(6)));
    SET v_trial=v_trial+1;
  END WHILE;
  SET @noisy_batch=v_batch;
END$$

DELIMITER ;

