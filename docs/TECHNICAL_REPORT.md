# Technical Report - Fleet Ping Service Production Readiness

**Candidate:** Preeti Sharma
**Assessment:** VexarDrive Technologies - DevOps & Cloud Infrastructure Engineer

## 1. Initial assessment of the repository

The starter repo (`server.js`, `Dockerfile`, `docker-compose.yml`,
`.github/workflows/deploy.yml`) is a working demo with several deliberate
production-blocking issues:

- **Critical - security**: hardcoded production DB credentials and JWT
  secret directly in `server.js`; SQL injection in `/api/auth/login` via
  string-concatenated SQL; `/api/admin/drivers` had no authentication at
  all, leaking every driver's PII to the open internet.
- **Critical - reliability**: a brand-new Postgres connection was opened
  and torn down on every single request, including the highest-frequency
  route (`/api/fleet/ping`), which cannot survive real fleet traffic.
- **High - container hygiene**: `FROM node:latest` (unpinned, large image,
  build tools in the runtime layer), runs as root, `EXPOSE 22` for no
  reason (no SSH server is even installed - just an open, unused port),
  no `HEALTHCHECK`, no `.dockerignore`.
- **High - CI/CD**: the workflow only builds and deploys - no tests, no
  security scanning, no environment separation, no approval gate before
  production, no verification step, no documented rollback path.
- **Medium**: no health/readiness endpoints, no structured logging, no
  input validation, 30-day JWTs with no refresh strategy, `docker-compose`
  bound Postgres to `0.0.0.0:5432` (publicly, on any host without a
  separately-configured firewall).

## 2. Changes made and why

Covered in depth in `server.js` inline comments and `docs/SECURITY.md` /
`docs/DATABASE_OPERATIONS.md`. Summary:

- Parameterized all SQL queries; removed the injection vector.
- Removed all hardcoded secrets; the app now fails fast at startup if
  required secrets are missing, rather than silently running insecurely.
- Replaced per-request DB connections with a shared `pg.Pool`.
- Added `authMiddleware`/`requireAdmin` and applied them to the admin
  route; added rate limiting, `helmet`, and body-size limits.
- Added `/health` and `/ready` endpoints, structured logging via `pino`
  with secret/PII redaction, and graceful shutdown on `SIGTERM`.
- Extracted pure validation logic into `validators.js` so it's unit
  testable without a database (`test/validators.test.js`, 7 tests, all
  passing - see verification section below).
- Rewrote `Dockerfile` as a two-stage, non-root, pinned (`node:22-alpine`),
  minimal image with a `HEALTHCHECK` and no unused exposed ports.
- Rewrote `docker-compose.yml` to use `.env`, removed the public Postgres
  port binding, added service health checks and dependency ordering.
- Replaced the single-stage deploy workflow with a full
  Test → Build → Security Scan → Containerize → Deploy(dev) → Verify(dev)
  → **manual approval** → Deploy(prod) → Verify(prod) pipeline using GitHub
  Environments for the production gate and OIDC for Azure auth (no stored
  Azure client secret).
- Wrote the full Azure IaC in `infra/terraform/` (Container Apps, private
  Postgres, Key Vault, managed identity, VNet, Log Analytics, and four
  alerts) - see `infra/terraform/README.md` for the reasoning behind each
  major choice.

## 3. What I chose not to change, and why

- **OTP verification for driver login**: the trimmed schema has no OTP
  table and no OTP provider integration. Implementing a fake/placeholder
  OTP check would look like a fix while adding a false sense of security.
  Flagged explicitly instead of papering over it.
- **Role-based access control beyond a placeholder**: `requireAdmin`
  checks `driver.role === "admin"`, but the `drivers` table has no `role`
  column. I left this as a clearly-marked placeholder rather than
  inventing a schema change I couldn't validate against real requirements
  (who is actually an admin, how are they provisioned) in the time
  available.
- **A refresh-token flow**: cutting JWT expiry from 30 days to 15 minutes
  closes the biggest window of risk immediately. A proper refresh-token
  flow needs its own storage and revocation design - worth doing, not
  worth rushing into this pass.
- **Splitting Terraform into per-resource modules**: at one service and a
  handful of resources, a flat root module is easier to read and review
  than premature module abstraction. See `infra/terraform/README.md`.
- **AKS instead of Container Apps**: the existing pipeline already
  targeted Container Apps, and it's the better fit for a single stateless
  HTTP service with bursty traffic - AKS would add cluster operations
  overhead this workload doesn't need yet.

## 4. Architecture decisions

See `docs/ARCHITECTURE.md` for the diagram and per-component rationale.
Highlights: public ingress only at the Container Apps Environment edge;
Postgres has no public network access at all; secrets flow through Key
Vault via managed identity, never as static credentials; CI/CD authenticates
via OIDC, never a stored client secret.

## 5. Trade-offs

| Decision | Trade-off accepted |
|---|---|
| Container Apps over AKS | Less flexibility for future multi-service/sidecar needs, in exchange for far less operational surface now |
| Flat Terraform root module | Less reusable if a second service appears, in exchange for readability today |
| Key Vault/ACR keep public endpoints (identity-gated, not network-isolated) | Slightly larger network attack surface, in exchange for CI/CD simplicity (no VNet-joined runner needed) |
| Burstable Postgres SKU in dev/early-prod | Lower cost, in exchange for less headroom under sudden load - documented upgrade path in `DATABASE_OPERATIONS.md` |
| No refresh-token flow yet | Users re-authenticate every 15 minutes, in exchange for not shipping a rushed token-revocation design |

## 6. Security approach

See `docs/SECURITY.md` in full. In short: no secret is ever in the repo,
image, or Terraform code; both human-facing identities involved (CI/CD's
service principal and the app's managed identity) hold the minimum
role/access-policy grants each actually needs; Postgres is fully private;
the application layer got parameterized queries, real auth on the admin
route, and standard HTTP hardening.

## 7. Database strategy

See `docs/DATABASE_OPERATIONS.md` in full: backup/PITR, connection pooling
math (replica count x pool size vs. `max_connections`), the least-privilege
role split I'd add next, and the partitioning/read-replica path as
`fleet_pings` grows.

## 8. Deployment strategy

Test → Build → Security Scan (Trivy, fails the pipeline on HIGH/CRITICAL)
→ Containerize (immutable `sha-<commit>` tags, never `:latest`) → Deploy to
dev (auto) → Verify dev (`/health`, `/ready`) → **required human approval on
the `prod` GitHub Environment** → Deploy to prod → Verify prod. A failed
verify step fails the workflow run loudly with a pointer to the rollback
procedure below, rather than silently leaving a bad deploy live.

### Rollback

Container Apps keeps prior revisions. Fastest rollback for a bad deploy:

```bash
az containerapp revision list -n vexarfleet-prod-app -g vexarfleet-prod-rg -o table
az containerapp ingress traffic set -n vexarfleet-prod-app -g vexarfleet-prod-rg \
  --revision-weight <previous-good-revision>=100
```

This shifts traffic back in seconds without a full `terraform apply`. Once
stable, re-run the pipeline with a fixed commit rather than leaving the
manual traffic override in place long-term (Terraform's `revision_mode =
"Single"` will otherwise fight the manual override on the next apply).

## 9. Monitoring approach

See `docs/MONITORING.md`: `/health` vs `/ready` split and why liveness
never touches the DB, structured logging with redaction, and the four
alerts (high 5xx rate, Postgres CPU, Postgres storage, replicas at max)
with the operational reasoning behind each threshold.

## 10. Assumptions and constraints

- No Azure subscription was available for this assessment - the
  infrastructure was written and reasoned about carefully but **not
  applied**. `terraform validate`/`plan` should be run against a real
  subscription before trusting it further; brace/syntax structure was
  manually verified in this environment.
- No Docker daemon was available in the environment I did this work in, so
  the image could not be built/run here either. The application logic was
  validated via the unit test suite (`npm test`, 7/7 passing) and careful
  manual review instead; both `docker-compose.yml` and the GitHub Actions
  workflow YAML were validated for syntax correctness.
- Assumed a single Azure region (Central India) is sufficient - no
  multi-region requirement was stated.
- Assumed GitHub Actions (already in the starter repo) as the CI/CD
  platform, since replacing it entirely wasn't justified by anything in
  the brief.

## 11. Known limitations

- RBAC on the admin endpoint is a placeholder pending a real `role` column.
- No refresh-token flow.
- No live Azure deployment was performed or verified end-to-end.
- No database migration tool - `schema.sql` is still applied by hand.
- Rate limiting is in-process (per replica), not shared/global - fine at
  current scale, would need a shared store (e.g. Redis) once there are
  enough replicas for it to matter.

## 12. Cost considerations

Dev is intentionally cheap: `app_min_replicas = 0` (scale-to-zero),
burstable Postgres SKU (`B_Standard_B1ms`), no HA, no geo-redundant backup,
30-day log retention. Prod trades cost for reliability where it matters:
`app_min_replicas = 2` (never scale to zero - devices ping continuously),
general-purpose Postgres SKU with zone-redundant HA, geo-redundant 35-day
backups, 90-day log retention. The biggest lever if cost becomes a concern
is Postgres HA (roughly doubles DB compute cost) - reasonable to defer
until there's an actual SLA commitment to justify it.

## 13. Scalability considerations

The app scales horizontally and statelessly via Container Apps' HTTP
concurrency-based autoscaling. The real bottleneck as fleet size grows is
Postgres: connection count (replica count x pool size vs.
`max_connections` - see `DATABASE_OPERATIONS.md`) and unbounded growth of
`fleet_pings`. Both have a documented path forward (PgBouncer/read
replicas, and time-based partitioning) rather than being solved
prematurely with no real traffic data to size against.

## 14. What I'd do next with more time

1. Get this actually deployed and `terraform apply`'d against a real
   subscription, and load-test `/api/fleet/ping` to validate the pool-size
   assumptions in `DATABASE_OPERATIONS.md` against real numbers.
2. Add a real migration tool and a **Migrate** CI/CD step.
3. Design and add the least-privilege Postgres role split
   (`vexarapp`/`vexarmigrate`) instead of running the app as the admin.
4. Add a real `role` column and finish RBAC on the admin endpoint.
5. Add a refresh-token flow so the 15-minute JWT expiry doesn't force
   frequent re-logins.

## AI tool usage disclosure

Claude (Anthropic) was used throughout this assessment: to review the
starter repository, draft the hardened application code, Dockerfile,
Terraform, CI/CD pipeline, and this report, and to run the local unit test
suite for verification. All code and reasoning here was reviewed by me and
I take responsibility for it, per the assessment rules.
