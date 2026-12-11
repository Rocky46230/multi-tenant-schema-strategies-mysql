# Team 24: Multi-Tenant Schema Strategies for SaaS Applications 



# Id: 242-15-584 and 242-15-351



This project uses only Oracle MySQL 8.0 or 8.4 and MySQL Workbench. It compares:

1. **Shared schema:** all tenants share one assessment table and every key includes tenant\_id.
2. **Schema-per-tenant model:** MySQL treats schema and database as synonyms, so this project represents the schema namespace with a tenant-named table inside one strategy database.
3. **Database-per-tenant:** a tenant has its own MySQL database and local assessment table.

The workload simulates 10, 100 and 1,000 tenants. Tenant sizes are uneven:

* 70% small tenants with 20 rows each
* 20% medium tenants with 100 rows each
* 10% large tenants with 500 rows each

## Before running

Use a local MySQL account that can create and drop databases, tables, views and stored procedures. The install creates databases whose names begin with mt\_.

If the project has never been installed, start with 01\_install.sql.

If an older copy is already installed and you want a clean rerun, open 00\_reset\_optional.sql, read its database names, and run it once. It deletes only this project's mt\_ databases and their data.

## Exact execution order

1. Open **01\_install.sql** and run the whole file with the first lightning button. Wait until the Action Output shows green checks.
2. Open **02\_core\_experiments.sql** and run the whole file. It may take a short time because it loads about 93,000 simulated assessment rows and runs repeated tests.
3. Confirm that the isolation result grid shows PASS for every row.
4. Open **03\_noisy\_baseline.sql** and run it. Save the three-row result grid.
5. Open two Workbench tabs connected to the same local server.
6. In the first tab, run **04\_noisy\_session\_A.sql**.
7. Immediately switch to the second tab and run **05\_noisy\_session\_B.sql** while Session A is still busy.
8. Run **06\_final\_results.sql** to display the latest query, mixed-workload, onboarding, migration, isolation and noisy-neighbor results.
9. Export every important result grid as CSV from Workbench.

## Expected checks

* Tenant counts are 10, 100 and 1,000.
* Simulated rows are 840, 8,400 and 84,000.
* Query benchmark returns 10 runs for every scale and strategy.
* Mixed workload returns 5 runs for every scale and strategy.
* Onboarding returns 5 runs for each strategy.
* Migration moves 500 rows to each isolated target.
* Every isolation check returns PASS.
* Baseline and under-load noisy-neighbor results each contain shared, schema and database rows.

## What each experiment means

|Experiment|What it measures|
|-|-|
|Query benchmark|Top-10 read latency as tenant count grows|
|Mixed workload|Read, update and ranking operations inside one transaction|
|Onboarding|Time to add a tenant record, tenant table, or tenant database|
|Migration|Time and row count when a large tenant moves out of shared storage|
|Noisy neighbor|Query time before and during a heavy tenant workload|
|Isolation|Tenant filtering and equality of shared and isolated copies|

## Files

* 00\_reset\_optional.sql: clean reinstall helper
* 01\_install.sql: schemas, sample data, indexes and procedures
* 02\_core\_experiments.sql: main repeated experiments
* 03\_noisy\_baseline.sql: normal server result
* 04\_noisy\_session\_A.sql: heavy tenant workload
* 05\_noisy\_session\_B.sql: query measurement during the heavy workload
* 06\_final\_results.sql: final tables and text chart
* DIU\_Team24\_Proposal.docx: two-page proposal
* DIU\_Team24\_Report\_Template.docx: editable report prepared for measured values

## Demo order

Member A should explain the three designs, 10/100/1000 tenant data and isolation checks. Member B should run the query benchmark, onboarding, migration and two-session noisy-neighbor test. Both members should explain the limits of the MySQL schema-per-tenant emulation.

