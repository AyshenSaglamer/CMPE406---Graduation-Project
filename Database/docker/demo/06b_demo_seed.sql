-- Demo stack only (docker-compose.demo.yml): the 12 demo accounts and 90 days of demo data (Database/sql/09_demo_seed.sql),
-- after the reference seed and before the grants, the same order as Database/sql/run_all.sql. It runs on the baseline
-- schema (Flyway version 1); the migrate service then applies V2, V3, ... to the seeded data, as on Neon.
-- All demo passwords: DiaMate!2026 (Database/docs/DEMO_ACCOUNTS.md).
\set ON_ERROR_STOP on
\i /project/Database/sql/09_demo_seed.sql
