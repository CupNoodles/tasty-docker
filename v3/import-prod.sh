#!/bin/bash
# Load a production database dump into the v3 stack, then make it safe to use locally:
#   - all mail goes to Mailpit (http://localhost:8026), not the prod SMTP server
#   - every payment method except Cash on Delivery is disabled
#   - blanks live/production API keys in extension settings (strip-live-keys.php)
#
# Usage: ./import-prod.sh path/to/dump.sql[.gz]
#
# Make the dump on prod WITHOUT --databases so it has no CREATE DATABASE / USE lines, e.g.
#   mysqldump --single-transaction --no-tablespaces -u USER -p DBNAME | gzip > ti-prod.sql.gz
set -euo pipefail
cd "$(dirname "$0")"

dump="${1:?usage: $0 path/to/dump.sql[.gz]}"
[ -f "$dump" ] || { echo "No such file: $dump" >&2; exit 1; }

# Same default as docker-compose.yml; override in v3/.env if prod uses another prefix.
prefix="$(grep -s '^DB_PREFIX=' .env | cut -d= -f2- || true)"
prefix="${prefix:-ti_}"

db() { docker compose exec -T db sh -c 'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysql -uroot "$@"' mysql "$@"; }

if grep -qsE '^(CREATE DATABASE|USE )' <(case "$dump" in *.gz) zcat "$dump";; *) cat "$dump";; esac | head -100); then
    echo "Dump contains CREATE DATABASE / USE statements; re-dump without --databases." >&2
    exit 1
fi

echo "Recreating database tastyigniter..."
db -e "DROP DATABASE IF EXISTS tastyigniter; CREATE DATABASE tastyigniter CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci; GRANT ALL ON tastyigniter.* TO 'tastyigniter'@'%';"

echo "Importing $dump..."
case "$dump" in
    *.gz) zcat "$dump" ;;
    *)    cat "$dump" ;;
esac | db tastyigniter

echo "Sanitizing (table prefix '$prefix')..."
db tastyigniter <<SQL
-- Mail: TI v3 takes mail config from the settings table, which overrides .env
UPDATE ${prefix}settings SET value = 'smtp'    WHERE sort = 'config' AND item = 'protocol';
UPDATE ${prefix}settings SET value = 'mailpit' WHERE sort = 'config' AND item = 'smtp_host';
UPDATE ${prefix}settings SET value = '1025'    WHERE sort = 'config' AND item = 'smtp_port';
UPDATE ${prefix}settings SET value = ''        WHERE sort = 'config' AND item IN ('smtp_user', 'smtp_pass');

-- Payments: keep only Cash on Delivery enabled. Re-enable others with sandbox keys if needed.
UPDATE ${prefix}payments SET status = 0 WHERE code <> 'cod';
UPDATE ${prefix}payments SET is_default = (code = 'cod');
SQL

echo
echo "Blanking live credentials in extension settings (sandbox/test keys are kept):"
docker compose exec -T -e TI_DB_PREFIX="$prefix" app php < strip-live-keys.php
echo "Review the remaining extension settings in the admin; names that don't look like"
echo "live_*/production_*/*auth_token/*secret/api_key are left alone:"
db tastyigniter -e "SELECT item FROM ${prefix}extension_settings" 2>/dev/null || true

echo
echo "Clearing caches..."
docker compose exec -T app sh -c 'php artisan config:clear; mkdir -p storage/framework/cache/data; php artisan cache:clear; php artisan view:clear; rm -rf storage/system/cache/*/; true'

echo "Done. Site: http://localhost:${HTTP_PORT:-8081}  Mail: http://localhost:${MAILPIT_PORT:-8026}"
echo "Reset an admin password with: docker compose exec app php artisan igniter:passwd <username>   (e.g. admin)"
