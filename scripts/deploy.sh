#!/usr/bin/env bash

set -Eeuo pipefail
umask 077

AWS_REGION="ap-southeast-2"
REGISTRY="895757147406.dkr.ecr.ap-southeast-2.amazonaws.com"
REPOSITORY="$REGISTRY/cloudpulse-order-service"

APP_CONTAINER="cloudpulse-app"
STATE_DIR="/var/lib/cloudpulse"
LOCK_FILE="/run/cloudpulse-healing.lock"
MAINTENANCE_FILE="/run/cloudpulse-maintenance"

COMPOSE_FILE="/etc/cloudpulse/compose.yaml"
ENV_FILE="/etc/cloudpulse/runtime.env"

CURRENT_FILE="$STATE_DIR/current-image"
PREVIOUS_FILE="$STATE_DIR/previous-image"

NEW_IMAGE="${1:-}"
PREVIOUS_IMAGE=""
PREVIOUS_ID=""
DOCKER_AUTH_DIR=""
MAINTENANCE_CREATED=0
DEPLOYMENT_STARTED=0
DEPLOYMENT_COMMITTED=0

log() {
    printf '[%s] [%s] %s\n' \
        "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" \
        "$1" "$2"
}

compose_app() {
    CLOUDPULSE_IMAGE="$1" timeout --kill-after=10s 90s docker compose \
        --project-name source \
        --env-file "$ENV_FILE" \
        -f "$COMPOSE_FILE" \
        up -d --no-deps --no-build --pull never app
}

write_state() {
    local target="$1"
    local value="$2"

    printf '%s\n' "$value" > "${target}.tmp" || return 1
    mv -f "${target}.tmp" "$target"
}

dependency_healthy() {
    [[ "$(docker inspect \
        --format '{{.State.Health.Status}}' \
        "$1" 2>/dev/null)" == "healthy" ]]
}

check_readiness() {
    timeout 8s docker exec "$APP_CONTAINER" bash -c '
        exec 3<>/dev/tcp/127.0.0.1/8080 || exit 1

        printf "GET /actuator/health/readiness HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n" >&3

        read -r response <&3

        [[ "$response" == HTTP/*" 200 "* ]]
    ' 2>/dev/null
}

check_gateway() {
    curl -fsS --max-time 5 \
        http://127.0.0.1:8081/health |
        python3 -c '
import json
import sys

data = json.load(sys.stdin)
sys.exit(0 if data.get("status") == "UP" else 1)
'
}

check_business_api() {
    curl -fsS --max-time 5 \
        http://127.0.0.1:8081/api/orders/1 |
        python3 -c '
import json
import sys

data = json.load(sys.stdin)
sys.exit(0 if data.get("id") == 1 else 1)
'
}

wait_for_health() {
    local deadline=$(( $(date +%s) + 120 ))

    while (( $(date +%s) < deadline )); do

        if check_readiness &&
           check_gateway &&
           check_business_api; then

            log INFO "Readiness, gateway and business API checks passed."
            return 0
        fi

        sleep 5
    done

    log ERROR "Application health verification timed out."
    return 1
}

rollback() {
    log WARN "ROLLBACK_STARTED: Restoring previous image."

    if ! docker image tag "$PREVIOUS_ID" "$PREVIOUS_IMAGE"; then
        log ERROR "ROLLBACK_FAILED: Previous image unavailable."
        return 1
    fi

    if ! compose_app "$PREVIOUS_IMAGE"; then
        log ERROR "ROLLBACK_FAILED: Container restoration failed."
        return 1
    fi

    if [[ "$(docker inspect --format '{{.Image}}' "$APP_CONTAINER")" != "$PREVIOUS_ID" ]]; then
        log ERROR "ROLLBACK_FAILED: Restored image ID mismatch."
        return 1
    fi

    if ! wait_for_health; then
        log ERROR "ROLLBACK_FAILED: Previous application unhealthy."
        return 1
    fi

    if ! write_state "$CURRENT_FILE" "$PREVIOUS_IMAGE"; then
        log ERROR "ROLLBACK_FAILED: Unable to persist restored state."
        return 1
    fi

    log INFO "ROLLBACK_SUCCESS: Previous application restored."
}

cleanup() {
    local rc=$?

    trap - EXIT
    trap '' INT TERM

    set +e

    if (( DEPLOYMENT_STARTED == 1 &&
          DEPLOYMENT_COMMITTED == 0 )); then

        if ! rollback; then
            log ERROR "Manual intervention required."
            rc=2
        else
            rc=1
        fi
    fi

    if (( MAINTENANCE_CREATED == 1 )); then
        rm -f "$MAINTENANCE_FILE"
    fi

    if [[ -n "$DOCKER_AUTH_DIR" ]]; then
        rm -rf -- "$DOCKER_AUTH_DIR"
    fi

    log INFO "Deployment cleanup completed."

    exit "$rc"
}

if (( EUID != 0 )); then
    log ERROR "Deployment must run as root."
    exit 1
fi

if [[ "$NEW_IMAGE" != "$REPOSITORY@sha256:"* ]]; then
    log ERROR "Only the authorized ECR repository is permitted."
    exit 1
fi

DIGEST="${NEW_IMAGE#"$REPOSITORY@sha256:"}"

if [[ ! "$DIGEST" =~ ^[a-f0-9]{64}$ ]]; then
    log ERROR "Invalid immutable image digest."
    exit 1
fi

exec 9>"$LOCK_FILE"

if ! flock -w 120 9; then
    log ERROR "Unable to acquire deployment lock."
    exit 1
fi

if [[ -e "$MAINTENANCE_FILE" ]]; then
    log ERROR "Existing maintenance operation detected."
    exit 1
fi

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

log INFO "DEPLOYMENT_STARTED: $NEW_IMAGE"

if ! dependency_healthy source-postgres-1 ||
   ! dependency_healthy source-redis-1; then

    log ERROR "Application dependencies are unhealthy."
    exit 1
fi

if ! check_readiness ||
   ! check_gateway ||
   ! check_business_api; then

    log ERROR "Current application is unhealthy. Deployment aborted."
    exit 1
fi

PREVIOUS_ID="$(docker inspect \
    --format '{{.Image}}' "$APP_CONTAINER")"

PREVIOUS_IMAGE="cloudpulse-order-service:rollback-${PREVIOUS_ID#sha256:}"

docker image tag "$PREVIOUS_ID" "$PREVIOUS_IMAGE"

log INFO "Previous image preserved: $PREVIOUS_ID"

DOCKER_AUTH_DIR="$(mktemp -d /run/cloudpulse-ecr.XXXXXX)"

log INFO "Authenticating to Amazon ECR."

timeout --kill-after=5s 60s aws ecr get-login-password --region "$AWS_REGION" |
    timeout --kill-after=5s 60s docker --config "$DOCKER_AUTH_DIR" login \
        --username AWS \
        --password-stdin "$REGISTRY"

log INFO "Pulling verified image by immutable digest."

timeout --kill-after=10s 300s docker --config "$DOCKER_AUTH_DIR" pull "$NEW_IMAGE"

docker image inspect "$NEW_IMAGE" > /dev/null

NEW_ID="$(docker image inspect \
    --format '{{.Id}}' "$NEW_IMAGE")"

log INFO "New image ID: $NEW_ID"

touch "$MAINTENANCE_FILE"
MAINTENANCE_CREATED=1

log INFO "Maintenance mode enabled."

DEPLOYMENT_STARTED=1

compose_app "$NEW_IMAGE"

ACTUAL_ID="$(docker inspect \
    --format '{{.Image}}' "$APP_CONTAINER")"

if [[ "$ACTUAL_ID" != "$NEW_ID" ]]; then
    log ERROR "Running container image does not match requested image."
    exit 1
fi

if ! wait_for_health; then
    log ERROR "New application failed deployment verification."
    exit 1
fi

write_state "$PREVIOUS_FILE" "$PREVIOUS_IMAGE"
write_state "$CURRENT_FILE" "$NEW_IMAGE"

DEPLOYMENT_COMMITTED=1

log INFO "DEPLOYMENT_SUCCESS: $NEW_IMAGE"

