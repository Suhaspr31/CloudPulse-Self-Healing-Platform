#!/usr/bin/env bash

set -Eeuo pipefail

if (( EUID != 0 )); then
    echo "Run this command using sudo."
    exit 1
fi

exec 9>/run/cloudpulse-healing.lock
flock -w 120 9

if [[ -e /run/cloudpulse-maintenance ]]; then
    echo "Another maintenance operation is active."
    exit 1
fi

CLOUDPULSE_IMAGE="$(cat /var/lib/cloudpulse/current-image)"
export CLOUDPULSE_IMAGE

docker image inspect "$CLOUDPULSE_IMAGE" >/dev/null

docker compose \
    --project-name source \
    --env-file /etc/cloudpulse/runtime.env \
    -f /etc/cloudpulse/compose.yaml \
    up -d --no-deps --no-build --pull never app
