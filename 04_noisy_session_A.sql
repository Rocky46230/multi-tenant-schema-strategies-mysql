-- NOISY-NEIGHBOR TEST, SESSION A
-- Open a second Workbench connection/tab and run this file.
-- It creates CPU load for 15 seconds using large tenants.
USE mt_lab;
CALL noisy_load(15);

