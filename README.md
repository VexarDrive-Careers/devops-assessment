# Fleet Ping Service

Node.js/Express backend that receives vehicle location pings and handles
driver login, backed by PostgreSQL. This version has been hardened for
production as part of the VexarDrive DevOps & Cloud Infrastructure
Engineer assessment - see `docs/TECHNICAL_REPORT.md` for the full writeup
of what was found, what changed, and why.

## Start here

| Deliverable | Where |
|---|---|
| Technical report (read this first) | `docs/TECHNICAL_REPORT.md` |
| Architecture diagram | `docs/ARCHITECTURE.md` |
| Database operations | `docs/DATABASE_OPERATIONS.md` |
| Security model | `docs/SECURITY.md` |
| Monitoring & alerts | `docs/MONITORING.md` |
| Infrastructure as Code (Terraform) | `infra/terraform/` (see its own README) |
| CI/CD pipeline | `.github/workflows/ci-cd.yml` |

## Technology stack

Node.js 22, Express, PostgreSQL, Docker, GitHub Actions, Terraform, Azure
(Container Apps, Database for PostgreSQL Flexible Server, Key Vault,
Container Registry, Monitor).

## API endpoints

- `POST /api/auth/login` - driver login, returns a short-lived JWT
- `POST /api/fleet/ping` - vehicle location ping ingestion (requires JWT)
- `GET /api/admin/drivers` - admin driver listing (requires JWT with
  `role: "admin"`)
- `GET /health` - liveness probe
- `GET /ready` - readiness probe (checks DB connectivity)

## Local setup

```bash
cp .env.example .env   # then edit DB_PASSWORD / JWT_SECRET for local use
docker compose up --build
```

This starts the app and a local Postgres instance (schema auto-applied on
first run) with the app reachable at `http://localhost:3000`. No public
Postgres port is exposed by default - see the comment in
`docker-compose.yml` if you need one for local debugging.

To run without Docker:

```bash
npm install
cp .env.example .env   # point DB_HOST at your local Postgres instance
psql -f schema.sql <your local db>
npm start
```

## Tests

```bash
npm install
npm test
```

Unit tests cover the pure validation logic (`validators.js`) and require no
database or secrets.

## Configuration

All configuration is via environment variables - see `.env.example` for the
full list. The process refuses to start if any required secret
(`DB_HOST`, `DB_USER`, `DB_PASSWORD`, `DB_NAME`, `JWT_SECRET`) is missing,
rather than falling back to an insecure default. In Azure, these are
injected from Key Vault via the Container App's managed identity - see
`docs/SECURITY.md`.

## CI/CD

`.github/workflows/ci-cd.yml` runs Test → Build → Security Scan
(Trivy) → Containerize (push to ACR) → Deploy to dev → Verify → **manual
approval** → Deploy to prod → Verify, on every push to `main`. See
`docs/TECHNICAL_REPORT.md` for the rollback procedure.

## Repository structure

```text
.
├── .github/workflows/ci-cd.yml
├── docs/                  # architecture, security, database, monitoring, report
├── infra/terraform/        # Azure infrastructure as code
├── test/
├── Dockerfile
├── docker-compose.yml
├── schema.sql
├── server.js
├── validators.js
└── package.json
```
