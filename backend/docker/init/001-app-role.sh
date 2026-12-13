#!/bin/sh
# This runs only when PostgreSQL initializes an empty data volume.
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" --set=app_password="$APP_DB_PASSWORD" <<'SQL'
CREATE ROLE hds_app LOGIN PASSWORD :'app_password';
GRANT CONNECT ON DATABASE hds TO hds_app;
GRANT USAGE, CREATE ON SCHEMA public TO hds_app;
SQL
