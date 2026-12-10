# CloudPulse Self-Healing Validation

## Test Environment

- Platform: AWS EC2
- Application: Spring Boot Order Service
- Container runtime: Docker
- Orchestration: Docker Compose
- Monitoring: Prometheus
- Reverse proxy: Nginx
- Database: PostgreSQL
- Cache: Redis
- Recovery engine: Bash, Python and systemd

## Test Date

December 10, 2026

## Objective

Validate automated recovery of a running but
unresponsive application without manual intervention.

## Failure Injection

The Java process was suspended using SIGSTOP.

The Docker container remained running, but the
application stopped responding to HTTP requests.

## Incident Timeline (UTC)

| Time | Event |
|---|---|
| 08:51:05 | Application failure injected |
| 08:51:53 | ApplicationDown alert pending |
| 08:51:58 | ApplicationDown alert observed firing |
| 08:52:16 | Recovery engine detected alert |
| 08:52:24 | Liveness failure confirmed and restart initiated |
| 08:52:34 | Docker container restarted |
| 08:52:50 | Application liveness restored |
| 08:54:11 | Business API and order data verified |

## Results

- Total time to liveness recovery: 105 seconds
- Recovery execution duration: 26 seconds
- Automatic restart attempts: 1
- Manual recovery interventions: 0
- Existing test order: Preserved
- Final application status: Healthy

## Recovery Safeguards

- Independent HTTP liveness verification
- PostgreSQL and Redis health verification
- 120-second restart cooldown
- Maximum 3 recovery attempts per 15-minute window
- Maintenance mode
- Concurrent execution protection
- Persistent restart history
- Systemd journal logging

## Conclusion

CloudPulse successfully detected and recovered an
unresponsive application automatically.

Docker restart policies alone could not recover
the suspended process because it remained running.

The custom recovery engine detected the Prometheus
alert, validated the failure, restarted the
application and verified restored liveness.

The existing order was successfully retrieved
after recovery.

## Limitations

Results are from a single controlled failure test.
The measured recovery time is not a production SLA.

The platform currently operates on a single EC2
instance and does not provide host-level high
availability.

## Evidence

See evidence/self-healing-recovery.log.
