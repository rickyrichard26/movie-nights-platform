-- Variant: Movie nights (ci-takahindangen-rick-2983) - MySQL 8.0, password length >= 16 + symbol.
-- Applied on the PRIMARY by scripts/db-bootstrap.sh; __PLACEHOLDERS__ come from SSM SecureString
-- (never commit real values). Component/policy statements are NOT replicated (sql_log_bin=0).
SET sql_log_bin = 0;
INSTALL COMPONENT 'file://component_validate_password';
SET PERSIST validate_password.length = 16;
SET PERSIST validate_password.policy = 'MEDIUM';      -- upper + lower + digit + special
SET PERSIST validate_password.special_char_count = 1;
SET sql_log_bin = 1;

CREATE DATABASE IF NOT EXISTS movienights;

CREATE USER IF NOT EXISTS 'admin'@'localhost' IDENTIFIED BY '__ADMIN_PW__';
CREATE USER IF NOT EXISTS 'app_rw'@'10.15.10.%' IDENTIFIED BY '__RW_PW__' WITH MAX_USER_CONNECTIONS 50;
CREATE USER IF NOT EXISTS 'app_rw'@'10.15.11.%' IDENTIFIED BY '__RW_PW__' WITH MAX_USER_CONNECTIONS 50;
CREATE USER IF NOT EXISTS 'app_ro'@'10.15.10.%' IDENTIFIED BY '__RO_PW__' WITH MAX_USER_CONNECTIONS 10;
CREATE USER IF NOT EXISTS 'app_ro'@'10.15.11.%' IDENTIFIED BY '__RO_PW__' WITH MAX_USER_CONNECTIONS 10;
CREATE USER IF NOT EXISTS 'repl'@'10.15.20.%' IDENTIFIED BY '__REPL_PW__';
CREATE USER IF NOT EXISTS 'repl'@'10.15.21.%' IDENTIFIED BY '__REPL_PW__';

-- admin: schema owner, used only for migrations/backups, never by the app (localhost only).
GRANT ALL PRIVILEGES ON movienights.* TO 'admin'@'localhost';
GRANT RELOAD, PROCESS, REPLICATION CLIENT ON *.* TO 'admin'@'localhost';
-- app_rw: DML (+CREATE/ALTER/INDEX only because the app creates its tables at startup).
GRANT SELECT, INSERT, UPDATE, DELETE, CREATE, ALTER, INDEX ON movienights.* TO 'app_rw'@'10.15.10.%';
GRANT SELECT, INSERT, UPDATE, DELETE, CREATE, ALTER, INDEX ON movienights.* TO 'app_rw'@'10.15.11.%';
-- app_ro: reports / replica reads.
GRANT SELECT ON movienights.* TO 'app_ro'@'10.15.10.%';
GRANT SELECT ON movienights.* TO 'app_ro'@'10.15.11.%';
GRANT REPLICATION SLAVE ON *.* TO 'repl'@'10.15.20.%';
GRANT REPLICATION SLAVE ON *.* TO 'repl'@'10.15.21.%';
FLUSH PRIVILEGES;
