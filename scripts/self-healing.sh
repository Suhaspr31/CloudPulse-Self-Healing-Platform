#!/usr/bin/env bash

set -Eeuo pipefail

APP_CONTAINER="cloudpulse-app"
POSTGRES_CONTAINER="source-postgres-1"
REDIS_CONTAINER="source-redis-1"

PROMETHEUS_URL="http://127.0.0.1:9090"

STATE_DIR="/var/lib/cloudpulse"
LOCK_FILE="/run/cloudpulse-healing.lock"
MAINTENANCE_FILE="/run/cloudpulse-maintenance"

HISTORY_FILE="$STATE_DIR/restart-history"

COOLDOWN=120
MAX_ATTEMPTS=3
ATTEMPT_WINDOW=900

log() {
    printf '[%s] [%s] %s\n' \
        "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" \
        "$1" "$2"
}

mkdir -p "$STATE_DIR"
touch "$HISTORY_FILE"

exec 9>"$LOCK_FILE"

if ! flock -n 9; then
    log INFO "Another recovery operation is running."
    exit 0
fi

if [[ -f "$MAINTENANCE_FILE" ]]; then
    log INFO "Maintenance mode enabled. Skipping recovery."
    exit 0
fi

container_running() {
    [[ "$(docker inspect \
        --format '{{.State.Status}}' "$1" 2>/dev/null)" == "running" ]]
}

dependency_healthy() {
    [[ "$(docker inspect \
        --format '{{.State.Health.Status}}' "$1" 2>/dev/null)" == "healthy" ]]
}

check_liveness() {
    timeout 8s docker exec "$APP_CONTAINER" bash -c '
        exec 3<>/dev/tcp/127.0.0.1/8080 || exit 1

        printf "GET /actuator/health/liveness HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n" >&3

        read -r response <&3

        [[ "$response" == HTTP/*" 200 "* ]]
    ' 2>/dev/null
}

if ! ALERTS=$(curl -fsS --max-time 5 \
    "$PROMETHEUS_URL/api/v1/alerts"); then

    log WARN "Prometheus unavailable. Recovery skipped."
    exit 0
fi

if ! ALERT_STATE=$(printf '%s' "$ALERTS" | python3 -c '
import json
import sys

data = json.load(sys.stdin)

if data.get("status") != "success":
    sys.exit(1)

alerts = data["data"]["alerts"]

firing = any(
    alert.get("labels", {}).get("alertname") == "ApplicationDown"
    and alert.get("state") == "firing"
    for alert in alerts
)

print("firing" if firing else "normal")
'); then
    log WARN "Invalid Prometheus response. Recovery skipped."
    exit 0
fi

if [[ "$ALERT_STATE" != "firing" ]]; then
    log INFO "No application-down alert. No recovery required."
    exit 0
fi

log WARN "ApplicationDown alert is firing."

if ! container_running "$APP_CONTAINER"; then
    log WARN "Application container is not running. Leaving crash recovery to Docker."
    exit 0
fi

if check_liveness; then
    log INFO "Application liveness is healthy. Restart avoided."
    exit 0
fi

log WARN "Application liveness check failed."

if ! dependency_healthy "$POSTGRES_CONTAINER"; then
    log WARN "PostgreSQL unhealthy. Application restart skipped."
    exit 0
fi

if ! dependency_healthy "$REDIS_CONTAINER"; then
    log WARN "Redis unhealthy. Application restart skipped."
    exit 0
fi

NOW=$(date +%s)

awk -v cutoff="$((NOW - ATTEMPT_WINDOW))" \
    '$1 > cutoff' "$HISTORY_FILE" > "$HISTORY_FILE.tmp"

mv "$HISTORY_FILE.tmp" "$HISTORY_FILE"

ATTEMPTS=$(wc -l < "$HISTORY_FILE")
LAST_RESTART=$(tail -n 1 "$HISTORY_FILE")

if [[ "$ATTEMPTS" -ge "$MAX_ATTEMPTS" ]]; then
    log ERROR "Maximum recovery attempts reached. Manual investigation required."
    exit 0
fi

if [[ -n "$LAST_RESTART" ]] && \
   (( NOW - LAST_RESTART < COOLDOWN )); then

    log WARN "Recovery cooldown active. Restart skipped."
    exit 0
fi

if [[ -f "$MAINTENANCE_FILE" ]]; then
    log INFO "Maintenance mode enabled. Recovery cancelled."
    exit 0
fi

log WARN "Initiating automatic application recovery."

printf '%s\n' "$NOW" >> "$HISTORY_FILE"

if ! docker restart --time 10 "$APP_CONTAINER"; then
    log ERROR "Docker restart command failed."
    exit 1
fi

log INFO "Container restarted. Verifying application recovery."

DEADLINE=$(( $(date +%s) + 60 ))

while (( $(date +%s) < DEADLINE )); do
    if check_liveness; then
        log INFO "RECOVERY_SUCCESS: Application liveness restored."
        exit 0
    fi

    sleep 5
done

log ERROR "RECOVERY_FAILED: Application did not recover within the verification window."
exit 1
