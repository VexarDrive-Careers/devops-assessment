# Monitoring & Observability

## Health and readiness endpoints

- `GET /health` - liveness. Returns 200 as soon as the process is up.
  Deliberately does **not** touch the database - if it did, a slow/degraded
  DB would make Container Apps kill and restart otherwise-healthy replicas,
  making an outage worse, not better.
- `GET /ready` - readiness. Runs `SELECT 1` against the pool and returns
  503 if the DB isn't reachable, so the platform stops routing traffic to a
  replica that can't actually serve requests, without restarting it.

Both are wired into `azurerm_container_app.fleet_ping`'s `liveness_probe`,
`readiness_probe`, and `startup_probe`.

## Structured logging

`server.js` uses `pino` + `pino-http` for structured JSON logs to stdout,
which Container Apps ships to the Log Analytics Workspace automatically -
no logging agent to install or maintain. Authorization headers and
OTP/password fields are redacted at the logger level so secrets and PII
never land in log storage even by accident.

## Metrics worth watching

| Metric | Source | Why it matters |
|---|---|---|
| Request count by status code | Container App / App Insights | Baseline traffic + error-rate visibility |
| Replica count | Container App | Are we autoscaling as expected under load |
| CPU / memory per replica | Container App | Right-sizing `app_cpu`/`app_memory` |
| Postgres CPU % | Postgres Flexible Server | Query load, SKU right-sizing |
| Postgres storage % | Postgres Flexible Server | `fleet_pings` grows unbounded - this is the early warning for archival/partitioning |
| Postgres active connections | Postgres Flexible Server | Catches pool exhaustion before it becomes 500s |

## Alerts (defined in `infra/terraform/main.tf`)

### High 5xx rate
- **Monitor**: Container App `Requests` metric, filtered to the `5xx`
  status code category.
- **Trigger**: more than 20 5xx responses in a 5-minute window.
- **Why it matters**: this is the single most direct signal that
  something is actively broken for real users right now - a bad deploy, an
  unhandled exception, or the DB being unreachable. Severity 1 (page).

### Postgres high CPU
- **Monitor**: `cpu_percent` on the Flexible Server.
- **Trigger**: average above 80% over 15 minutes.
- **Why it matters**: sustained high CPU precedes query latency spikes and
  connection timeouts under fleet-ping load - this alert should fire
  *before* users notice slowness, not after. Severity 2.

### Postgres storage high
- **Monitor**: `storage_percent` on the Flexible Server.
- **Trigger**: average above 85% over 1 hour.
- **Why it matters**: `fleet_pings` grows unbounded with no archival in
  place yet (see `DATABASE_OPERATIONS.md`). Running out of storage is a
  hard outage (writes start failing), and Postgres storage on Flexible
  Server can only be scaled up, never down - this alert is the trigger to
  start partitioning/archiving before it becomes an emergency. Severity 2.

### App scaled to max replicas
- **Monitor**: Container App `Replicas` metric.
- **Trigger**: replica count reaches `app_max_replicas` for 15 minutes.
- **Why it matters**: either legitimate traffic growth (in which case
  `app_max_replicas` needs raising, and DB connection headroom needs
  rechecking per `DATABASE_OPERATIONS.md`) or a bug causing runaway scaling
  - either way, a human should know. Severity 3 (not urgent, but
  actionable).

## What's intentionally not included yet

Synthetic uptime checks from outside Azure, distributed tracing across
requests, and per-route latency percentile alerting would all be
reasonable additions once there's real production traffic to tune
thresholds against - adding them now would mean guessing at thresholds
with no data, which tends to produce alerts nobody trusts.
