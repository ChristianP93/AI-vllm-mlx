#!/bin/bash
# =============================================================================
#  Postgres init — creates TWO dedicated application users, each owner of its
#  own database. The administrative account (POSTGRES_USER) stays only for
#  bootstrap/administration and is NOT used by any application.
#
#  Least privilege:
#    - litellm  -> owner of the litellm DB, no access to phoenix
#    - phoenix  -> owner of the phoenix DB, no access to litellm
#
#  NOTE: runs ONLY ONCE, on the first init of the Postgres volume. If you later
#        change users/passwords, recreate the volume (make clean) or apply by hand.
# =============================================================================
set -euo pipefail

# All these variables come from the postgres service environment (.env).
: "${LITELLM_DB_USER:?}"  "${LITELLM_DB_PASSWORD:?}"  "${LITELLM_DB_NAME:?}"
: "${PHOENIX_DB_USER:?}"  "${PHOENIX_DB_PASSWORD:?}"  "${PHOENIX_DB_NAME:?}"

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<-EOSQL
    -- Application roles: LOGIN only, no SUPERUSER/CREATEDB/CREATEROLE.
    CREATE ROLE "${LITELLM_DB_USER}" LOGIN PASSWORD '${LITELLM_DB_PASSWORD}';
    CREATE ROLE "${PHOENIX_DB_USER}" LOGIN PASSWORD '${PHOENIX_DB_PASSWORD}';

    -- One database per service, owned by the respective user.
    CREATE DATABASE "${LITELLM_DB_NAME}" OWNER "${LITELLM_DB_USER}";
    CREATE DATABASE "${PHOENIX_DB_NAME}" OWNER "${PHOENIX_DB_USER}";

    -- No cross access: revoke CONNECT from PUBLIC, leave it only to the owner.
    REVOKE CONNECT ON DATABASE "${LITELLM_DB_NAME}" FROM PUBLIC;
    REVOKE CONNECT ON DATABASE "${PHOENIX_DB_NAME}" FROM PUBLIC;
    GRANT  ALL PRIVILEGES ON DATABASE "${LITELLM_DB_NAME}" TO "${LITELLM_DB_USER}";
    GRANT  ALL PRIVILEGES ON DATABASE "${PHOENIX_DB_NAME}" TO "${PHOENIX_DB_USER}";
EOSQL

echo "Postgres init OK: users '${LITELLM_DB_USER}' and '${PHOENIX_DB_USER}' with dedicated DBs."
