# Database Operations - Azure Database for PostgreSQL

## Backup and recovery

Azure Database for PostgreSQL Flexible Server takes automated backups with
no extra configuration:

- **Dev**: 7-day retention, locally redundant.
- **Prod**: 35-day retention, geo-redundant (`geo_redundant_backup_enabled`
  in `infra/terraform/environments/prod.tfvars`), so a regional outage
  doesn't take backups down with the primary.

## Point-in-time recovery (PITR)

Flexible Server supports restoring to any point within the retention
window. The restore always creates a **new server** (Azure does not restore
in-place), so the runbook is:

1. `az postgres flexible-server restore --source-server <prod-server> --restore-time <timestamp> --name <prod-server>-restored`
2. Validate the restored data against the incident timeline.
3. Point the app at the restored server (update `DB_HOST` via a Terraform
   var change and re-apply, or a temporary Container App env override for
   faster incident response), then decide whether to promote the restore
   to be the new primary or extract specific rows back into the original.
4. Tear down the restored server once no longer needed - it bills like a
   normal server.

## Connection management

The original code opened and closed a brand-new TCP+TLS connection to
Postgres on every single request - fine at demo scale, unworkable once
vehicles are pinging every few seconds. `server.js` now uses a single `pg`
`Pool` (`DB_POOL_MAX`, default 10) shared across all requests in the
process, and `max_connections = 100` is set explicitly on the server
(`azurerm_postgresql_flexible_server_configuration.max_connections`) so pool
sizing and server limits are both deliberate rather than defaults nobody
checked.

**Bursty traffic path**: at `app_max_replicas = 10` (prod) x `DB_POOL_MAX =
10`, worst case is 100 concurrent connections - right at the server's
configured limit, with no headroom for admin/migration connections. Before
raising `app_max_replicas` further, put **PgBouncer** (transaction pooling)
in front of Postgres, or move to Azure's built-in connection pooling on a
larger SKU, so replica count and DB connection count decouple.

## Access control / least privilege

Terraform currently provisions a single Postgres admin login
(`postgres_admin_username`) and the app connects as that user - acceptable
to get a working, secure baseline in the time available, but not
least-privilege. Before this goes to real production traffic:

1. Create a dedicated `vexarapp` role with `INSERT`/`SELECT`/`UPDATE` only
   on `fleet_pings` and `SELECT` on `drivers` - no `DROP`, `ALTER`, or
   superuser bits.
2. Create a separate `vexarmigrate` role (broader DDL rights) used only by
   the CI/CD migration step, never by the running app.
3. Rotate the admin password (it's Terraform-generated and stored only in
   Key Vault today) and use it solely for break-glass/migration access.

## Schema changes / migrations

There's no migration tool in the starter repo - `schema.sql` is applied
once, by hand. For anything beyond this assessment, introduce a real
migration tool (`node-pg-migrate` or `Flyway`) and add a **Migrate** step to
the CI/CD pipeline between **Build** and **Deploy**, running against a
short-lived Postgres admin connection, with migrations checked into
`migrations/` and applied in order, never by hand against prod.

## Evolving with fleet size and ping volume

- **Now → early growth**: current setup (single Flexible Server,
  connection pooling in-app) is enough.
- **Growing write volume**: `fleet_pings` grows unbounded and is the
  highest write-volume table by far. Partition it by time (e.g. monthly
  range partitions) so old data can be archived or dropped cheaply, and add
  an index on `(vehicle_id, ts)` for the query patterns fleet dashboards
  will actually use.
- **Read-heavy dashboards/analytics**: add a **read replica** and point
  reporting/analytics traffic at it, keeping the primary free for
  ingestion writes.
- **Very high ingestion rate**: consider buffering pings through a queue
  (Azure Service Bus/Event Hubs) and batching inserts, the same pattern
  already used successfully for the bulk-ingestion pipeline at Swiggy -
  rather than one INSERT per HTTP request at extreme scale.
