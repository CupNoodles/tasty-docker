# TastyIgniter v3 stack

A second, independent stack for TastyIgniter **v3**, used to mirror the v3 production
site and test updates before applying them there. It runs alongside the v4 stack in
the parent directory (different compose project, ports, and DB volume).

| Service     | What it runs                               | Host URL / port                     |
|-------------|--------------------------------------------|-------------------------------------|
| `app`       | PHP 8.1 FPM, Composer, Node, Xdebug (off)  | –                                   |
| `webserver` | nginx (v3 serves from the project root)    | http://localhost:8081               |
| `db`        | MySQL 8.0                                  | `127.0.0.1:3307` (tastyigniter / password) |
| `mailpit`   | Catches all outgoing mail                  | http://localhost:8026               |

It reuses the parent `Dockerfile`, `php/local.ini` and `mysql/my.cnf`. Run all
`docker compose` commands from this `v3/` directory.

## Match prod first

Create `v3/.env` (gitignored) with prod's versions so you test against what prod runs:

```
PHP_VERSION=8.1          # prod's PHP version (v3 supports 7.4 - 8.1); rebuild after changing
MYSQL_IMAGE=mysql:8.0    # e.g. mysql:5.7, mariadb:10.6 (needs a fresh DB volume to change)
DB_PREFIX=ti_            # prod's table prefix
TI_PATH=./tastyigniter  # code dir to run; e.g. ../../tasty-vagrant/shared/osakana.vm
HTTP_PORT=8081
DB_HOST_PORT=3307
MAILPIT_PORT=8026
```

## Fresh v3 install

```
./build.sh
```

With an empty `./tastyigniter`, first boot runs `composer create-project tastyigniter/tastyigniter:^3.0`
and `igniter:install`. Watch with `docker compose logs -f app`. Admin login: `admin` / `123456`.

Composer >= 2.9 refuses to install v3's dependencies (Laravel 8, Guzzle 6, Flysystem 1 all have
published security advisories), so this stack sets `COMPOSER_NO_BLOCKING=1`. That's fine for a
local mirror of what prod already runs, and a reminder that prod is on unsupported packages.

## Cloning prod

1. Dump the prod DB **without** `--databases`, scrubbing email addresses on the way. Streaming it
   over ssh means the unscrubbed dump is never written to disk on either machine:

   ```
   mkdir -p backups
   ssh USER@PROD 'mysqldump --single-transaction --no-tablespaces -u DBUSER -p"DBPASS" DBNAME' \
       | perl scrub-emails.pl | gzip > backups/ti-prod.sql.gz
   ```

   `scrub-emails.pl` swaps every address for a unique fake (`user-1df66fbb427f@example.invalid`).
   The same address always gets the same fake, so unique indexes hold and orders still line up
   with customers. It fixes the length prefix on PHP-serialized strings and skips names like
   `logo@2x.png`. Staff emails get scrubbed too, so reset admin passwords by **username**
   (`igniter:passwd admin`). Names, phone numbers and addresses are **not** touched.

   Check nothing slipped through:

   ```
   zcat backups/ti-prod.sql.gz | grep -oE '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' | grep -v example.invalid | sort -u
   ```

2. Here, replace the local code with prod's (the entrypoint skips installing when `artisan` exists):

   ```
   docker compose down
   find tastyigniter -mindepth 1 -delete
   rsync -az --exclude 'storage/logs/*' --exclude 'storage/framework/sessions/*' \
       --exclude 'storage/system/cache/*' USER@PROD:/path/to/tastyigniter/ ./tastyigniter/
   ./build.sh
   docker compose exec app composer install   # only if you didn't copy vendor/
   ```

3. Import and sanitize:

   ```
   ./import-prod.sh backups/ti-prod.sql.gz
   docker compose exec app php artisan igniter:passwd admin   # by username
   ```

`import-prod.sh` recreates the DB from the dump, points TI's mail settings at Mailpit,
disables every payment method except Cash on Delivery, and runs `strip-live-keys.php`, which
blanks live/production credentials in `extension_settings` (keys named `live_*`, `production_*`,
`*auth_token`, `*secret*`, `api_key`, ...) while keeping sandbox/test keys. Otherwise a clone
could place real Twilio calls, book Postmates couriers or charge real Square gift cards. It
prints what it blanked; check anything with other key names in the admin.

If the code dir has a stale `storage/framework/config.php` (e.g. copied from a server where
`config:cache` was run), the compose env overrides are ignored until it's cleared;
`import-prod.sh` runs `config:clear` for this reason.

Prod's `.env` comes along with the files, but the compose environment overrides the parts that
matter (DB connection, `APP_URL`, `APP_ENV`/`APP_DEBUG`, cache/session/queue drivers, cookie
domain and secure flag).

## Testing an update

```
mkdir -p backups
docker compose exec -T db sh -c 'mysqldump -uroot -p"$MYSQL_ROOT_PASSWORD" tastyigniter' > backups/before-update.sql
cp tastyigniter/composer.lock backups/composer.lock.before-update

docker compose exec app php artisan igniter:update      # or composer update / update via the admin
```

To roll back, restore `composer.lock` and run `composer install`, then
`./import-prod.sh backups/before-update.sql`.

## Day-to-day

```
docker compose exec app bash
docker compose exec app php artisan ...
docker compose exec app php artisan cache:clear && docker compose exec app php artisan view:clear
docker compose exec db mysql -uroot -ppassword tastyigniter
```

Xdebug: `XDEBUG_MODE=debug docker compose up -d app`; PhpStorm server name `tastyigniter-v3`,
map `/var/www/tastyigniter` to `v3/tastyigniter`.
