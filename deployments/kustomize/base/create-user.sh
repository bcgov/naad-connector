#!/bin/sh
set -eu

get_secret() {
  name="$1"
  file="/vault/secrets/$name"

  if [ -f "$file" ]; then
    value=$(tr -d '\r\n' < "$file")
  else
    eval "value=\${$name:-}"
  fi

  if [ -z "$value" ]; then
    echo "ERROR: Missing required configuration: $name" >&2
    exit 1
  fi

  printf '%s' "$value"
}

MARIADB_ROOT_PASSWORD=$(get_secret MARIADB_ROOT_PASSWORD)
MARIADB_DATABASE=$(get_secret MARIADB_DATABASE)
MARIADB_SERVICE_USER=$(get_secret MARIADB_SERVICE_USER)
MARIADB_SERVICE_PASSWORD=$(get_secret MARIADB_SERVICE_PASSWORD)

echo "[database-init] Creating user '$MARIADB_SERVICE_USER'@'%'"

mariadb -u root -p"$MARIADB_ROOT_PASSWORD" "$MARIADB_DATABASE" <<SQL
CREATE OR REPLACE USER '$MARIADB_SERVICE_USER'@'%'
  IDENTIFIED BY '$MARIADB_SERVICE_PASSWORD';

GRANT CREATE, ALTER, SELECT, INSERT, UPDATE, DELETE
  ON \`$MARIADB_DATABASE\`.*
  TO '$MARIADB_SERVICE_USER'@'%';
SQL

echo "[database-init] SUCCESS: User '$MARIADB_SERVICE_USER'@'%' created."
echo "[database-init] SUCCESS: Granted CREATE, ALTER, SELECT, INSERT, UPDATE, DELETE on '$MARIADB_DATABASE'.* to '$MARIADB_SERVICE_USER'@'%'."