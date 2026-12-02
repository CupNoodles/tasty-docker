#!/bin/bash
set -e
cd "$(dirname "$0")"

# Create the bind mount as your user (Docker would make it root-owned).
mkdir -p ./tastyigniter

export UID GID="$(id -g)"

docker compose up --build -d "$@"
docker compose ps
