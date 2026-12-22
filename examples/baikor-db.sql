-- Run once with psql as the DBA. Both logins and the database must be new.
\set ON_ERROR_STOP on

CREATE ROLE baikor_r_owner LOGIN;
CREATE ROLE baikor_r_writer LOGIN;
\password baikor_r_owner
\password baikor_r_writer

CREATE DATABASE baikor_r OWNER baikor_r_owner;
\connect baikor_r
REVOKE CONNECT ON DATABASE baikor_r FROM PUBLIC;
GRANT CONNECT ON DATABASE baikor_r TO baikor_r_owner, baikor_r_writer;

CREATE EXTENSION IF NOT EXISTS postgis WITH SCHEMA public;
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
GRANT USAGE, CREATE ON SCHEMA public TO baikor_r_owner;
GRANT USAGE ON SCHEMA public TO baikor_r_writer;
CREATE SCHEMA baikor AUTHORIZATION baikor_r_owner;
GRANT USAGE ON SCHEMA baikor TO baikor_r_writer;

ALTER DEFAULT PRIVILEGES FOR ROLE baikor_r_owner IN SCHEMA baikor
  GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO baikor_r_writer;
ALTER DEFAULT PRIVILEGES FOR ROLE baikor_r_owner IN SCHEMA baikor
  GRANT USAGE, SELECT ON SEQUENCES TO baikor_r_writer;

SELECT current_database(), postgis_version();
