-- Demo stack only (docker-compose.demo.yml): the package's own checks (row counts, orphans, access rules, demo
-- passwords) after the grants. A failure stops the database's first start instead of leaving a half-loaded demo.
\set ON_ERROR_STOP on
\set demo_password 'DiaMate!2026'
\i /project/Database/sql/11_verify.sql
