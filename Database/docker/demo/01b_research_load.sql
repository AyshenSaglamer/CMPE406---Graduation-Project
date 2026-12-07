-- Demo stack only (docker-compose.demo.yml): loads the open research data into the research schema on the first start
-- of an empty volume, between 02_research_schema and 04_research_keys_indexes, the same order as Database/sql/run_all.sql.
-- docker-compose.demo.yml mounts Database/ and Dataset/unified/ under /project (read-only).
\set ON_ERROR_STOP on
\set data_dir '/project'
\i /project/Database/sql/03_research_load.sql
\i /project/Database/sql/05_research_verify.sql
