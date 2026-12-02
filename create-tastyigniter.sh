#!/bin/bash
set -e

TI_DIR=/var/www/tastyigniter

# Version constraint for fresh installs. The v3 stack (v3/docker-compose.yml) sets this to ^3.0.
TI_VERSION="${TI_VERSION:-^4.0}"

# First boot: bootstrap a fresh TastyIgniter install into the (empty) bind mount.
# If you copied an existing site (e.g. a prod clone) into the mount first, this is skipped.
if [ ! -e "$TI_DIR/artisan" ]; then
    echo "[tastyigniter] No install found in $TI_DIR, running composer create-project ($TI_VERSION)..."
    composer create-project --no-interaction "tastyigniter/tastyigniter:$TI_VERSION" "$TI_DIR"

    # Keep .env consistent with the compose environment (compose env vars win at runtime anyway).
    # v3 has no .env yet at this point; its igniter:install writes one from the env vars.
    [ -f "$TI_DIR/.env" ] && sed -i \
        -e "s/^DB_HOST=.*/DB_HOST=${DB_HOST:-db}/" \
        -e "s/^DB_PORT=.*/DB_PORT=${DB_PORT:-3306}/" \
        -e "s/^DB_DATABASE=.*/DB_DATABASE=${DB_DATABASE:-tastyigniter}/" \
        -e "s/^DB_USERNAME=.*/DB_USERNAME=${DB_USERNAME:-tastyigniter}/" \
        -e "s/^DB_PASSWORD=.*/DB_PASSWORD=${DB_PASSWORD:-password}/" \
        "$TI_DIR/.env"

    cd "$TI_DIR"
    php artisan igniter:install --no-interaction
    echo "[tastyigniter] Install complete. Set an admin password with:"
    echo "  docker compose exec app php artisan igniter:passwd admin@domain.tld"
fi

exec "$@"
