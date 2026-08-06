# Technical Report - Fleet Ping Service

## 1. Summary

This project was hardened into a production-ready Node.js/Express service with secure authentication, safer database access, container hardening, infrastructure-as-code, and a CI/CD pipeline designed for Azure deployment.

## 2. What was improved

- Replaced unsafe SQL string concatenation with parameterized queries.
- Removed hardcoded secrets and made the app fail fast if required environment variables are missing.
- Switched from per-request database connections to a shared PostgreSQL pool.
- Added authentication and authorization protections to the admin endpoint.
- Added rate limiting, HTTP security headers, and request-size limits.
- Added health and readiness endpoints for container orchestration.
- Added structured logging with secret redaction.
- Rebuilt the container image to be smaller, non-root, and health-checked.
- Added local Docker Compose support with PostgreSQL initialization.
- Added unit tests for the validation layer.
- Prepared Terraform and CI/CD assets for Azure deployment.

## 3. Architecture choices

- Public ingress only at the application edge.
- Database remains private within the Azure VNet.
- Secrets flow through Azure Key Vault and managed identity rather than static credentials.
- CI/CD uses GitHub Actions and OIDC-based authentication to Azure.

## 4. Security posture

- No secrets stored in source control.
- Admin route now requires authentication and role-based access control placeholder.
- Parameterized SQL protects against injection.
- The service uses HTTPS-oriented defaults and middleware hardening.

## 5. Verification

- Unit tests: 7 passing.
- Local Docker validation was attempted, but the Docker daemon was not available in this environment.

## 6. Assumptions and constraints

- No Azure subscription was available to apply or validate the infrastructure live.
- The GitHub Actions secrets and production environment approvals must be configured in GitHub for deployment to work.
- The service is ready for deployment topology review, but live Azure validation remains pending.
