# CloudPulse-Self-Healing-Platform
An automated, self-healing microservice platform on AWS using Terraform, Docker Compose, GitHub Actions, Prometheus, Grafana and DevSecOps practices.

## Automated DevSecOps and Deployment

CloudPulse implements an automated delivery pipeline
for a containerized Spring Boot microservice.

### Deployment Lifecycle

1. GitHub Actions compiles and tests the application.
2. Docker builds and runtime-tests the application image.
3. Trivy enforces a fixable HIGH/CRITICAL vulnerability gate.
4. The verified image artifact is checksum-validated.
5. GitHub Actions authenticates to AWS using OIDC.
6. The verified image is published to Amazon ECR.
7. AWS Systems Manager deploys the immutable image digest.
8. Readiness, gateway and business API checks validate deployment.
9. Failed deployment verification triggers automatic rollback.

### Deployment Architecture

```mermaid
flowchart TD
    A[GitHub Repository] --> B[GitHub Actions CI]
    B --> C[Automated Tests]
    C --> D[Docker Build and Smoke Test]
    D --> E[Trivy Security Gate]
    E --> F[Amazon ECR]
    F --> G[AWS Systems Manager]
    G --> H[EC2 Deployment Engine]
    H --> I[Spring Boot Application]
    I --> J[PostgreSQL]
    I --> K[Redis]
    L[Nginx Gateway] --> I
    M[Prometheus] --> I
    M --> N[Self-Healing Engine]
    N --> I
    H --> O[Deployment Health Verification]
    O -->|Failure| P[Automatic Image Rollback]
    P --> I
```

### Measured Engineering Results

| Metric | Controlled Test Result |
|---|---|
| End-to-end CI/CD pipeline | 4 minutes 2 seconds |
| Initial SSM deployment | 31 seconds |
| Automated deployment job | 43 seconds |
| Automatic rollback recovery | 18 seconds |
| Self-healing failure recovery | 105 seconds |
| Existing business data preservation | Passed |

### Operational Safety

- Immutable image digest deployment.
- AWS OIDC authentication.
- Root-owned deployment configuration.
- Shared deployment and self-healing lock.
- Maintenance mode during application replacement.
- Previous image preservation and automatic rollback.
- Bounded deployment operations and health checks.

### Application Maintenance

Use the installed maintenance wrapper:

    sudo cloudpulse-app-maintenance

Do not use ordinary repository Compose commands to
replace the deployed application.

Do not remove orphan containers from the trusted
application-only Compose configuration.

### Current Scope and Limitations

- Single-instance cloud engineering MVP.
- Multi-instance high availability is not implemented.
- Rollback covers application images, not database migrations.
- Grafana enhancements are deferred.
- SSM permissions require further production hardening.
- Public HTTPS and custom domain configuration are deferred.
- Controlled recovery timings are not production SLAs.

### Validation Evidence

- [Deployment validation](docs/evidence/deployment-validation.md)
- [Successful CI/CD workflow](https://github.com/Suhaspr31/CloudPulse-Self-Healing-Platform/actions/runs/52976130919)
