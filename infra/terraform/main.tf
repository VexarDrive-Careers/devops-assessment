locals {
  name_prefix = "${var.project}-${var.environment}"
  common_tags = merge(var.tags, {
    project     = var.project
    environment = var.environment
    managed_by  = "terraform"
  })
}

resource "random_password" "postgres_admin" {
  length      = 24
  special     = true
  min_upper   = 2
  min_lower   = 2
  min_numeric = 2
  min_special = 2
}

resource "random_password" "app_jwt_secret" {
  length  = 48
  special = false # keep it URL-safe/env-var-safe; entropy comes from length
}

# ---------------------------------------------------------------------------
# Resource Group - one per environment, so dev/staging/prod are fully
# isolated blast radii and can be torn down independently.
# ---------------------------------------------------------------------------
resource "azurerm_resource_group" "main" {
  name     = "${local.name_prefix}-rg"
  location = var.location
  tags     = local.common_tags
}

# ---------------------------------------------------------------------------
# Networking
# A single VNet with two subnets:
#  - infra subnet: delegated to Container Apps Environment (VNet-integrated,
#    so the environment has a private IP presence and can reach Postgres
#    over the private endpoint below without traversing the public internet)
#  - db subnet: hosts the Postgres Flexible Server private access
# ---------------------------------------------------------------------------
resource "azurerm_virtual_network" "main" {
  name                = "${local.name_prefix}-vnet"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  address_space       = ["10.20.0.0/16"]
  tags                = local.common_tags
}

resource "azurerm_subnet" "container_apps" {
  name                 = "${local.name_prefix}-snet-apps"
  resource_group_name  = azurerm_resource_group.main.name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = ["10.20.0.0/23"] # Container Apps Environment needs a /23 minimum
  delegation {
    name = "containerapps-delegation"
    service_delegation {
      name    = "Microsoft.App/environments"
      actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
    }
  }
}

resource "azurerm_subnet" "postgres" {
  name                 = "${local.name_prefix}-snet-db"
  resource_group_name  = azurerm_resource_group.main.name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = ["10.20.2.0/24"]
  delegation {
    name = "postgres-delegation"
    service_delegation {
      name    = "Microsoft.DBforPostgreSQL/flexibleServers"
      actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
    }
  }
}

resource "azurerm_private_dns_zone" "postgres" {
  name                = "${local.name_prefix}.postgres.database.azure.com"
  resource_group_name = azurerm_resource_group.main.name
  tags                = local.common_tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "postgres" {
  name                  = "${local.name_prefix}-pg-dns-link"
  resource_group_name   = azurerm_resource_group.main.name
  private_dns_zone_name = azurerm_private_dns_zone.postgres.name
  virtual_network_id    = azurerm_virtual_network.main.id
}

# ---------------------------------------------------------------------------
# Log Analytics + Container Apps Environment
# ---------------------------------------------------------------------------
resource "azurerm_log_analytics_workspace" "main" {
  name                = "${local.name_prefix}-law"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  sku                 = "PerGB2018"
  retention_in_days   = var.environment == "prod" ? 90 : 30
  tags                = local.common_tags
}

resource "azurerm_application_insights" "main" {
  name                = "${local.name_prefix}-appi"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  workspace_id        = azurerm_log_analytics_workspace.main.id
  application_type    = "Node.JS"
  tags                = local.common_tags
}

resource "azurerm_container_app_environment" "main" {
  name                       = "${local.name_prefix}-cae"
  location                   = azurerm_resource_group.main.location
  resource_group_name        = azurerm_resource_group.main.name
  log_analytics_workspace_id = azurerm_log_analytics_workspace.main.id
  infrastructure_subnet_id   = azurerm_subnet.container_apps.id
  # internal_load_balancer_enabled = false -> keep the environment's default
  # public ingress point; the app itself decides per-app whether ingress is
  # external or internal (set below on azurerm_container_app.fleet_ping).
  tags = local.common_tags
}

# ---------------------------------------------------------------------------
# Container Registry
# ---------------------------------------------------------------------------
resource "azurerm_container_registry" "main" {
  name                          = "${var.project}${var.environment}acr" # ACR names must be globally unique, alnum only
  resource_group_name           = azurerm_resource_group.main.name
  location                      = azurerm_resource_group.main.location
  sku                           = "Standard"
  admin_enabled                 = false # pull is via managed identity, not an admin password
  public_network_access_enabled = true  # GitHub Actions runners push from outside the VNet; access is still gated by AAD auth + RBAC below
  tags                          = local.common_tags
}

# ---------------------------------------------------------------------------
# Managed Identity for the Container App
# Used for: pulling images from ACR, and reading secrets from Key Vault.
# No credentials are stored anywhere for either of these.
# ---------------------------------------------------------------------------
resource "azurerm_user_assigned_identity" "app" {
  name                = "${local.name_prefix}-app-identity"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  tags                = local.common_tags
}

resource "azurerm_role_assignment" "app_acr_pull" {
  scope                = azurerm_container_registry.main.id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_user_assigned_identity.app.principal_id
}

# ---------------------------------------------------------------------------
# Key Vault
# ---------------------------------------------------------------------------
data "azurerm_client_config" "current" {}

resource "azurerm_key_vault" "main" {
  name                          = "${var.project}-${var.environment}-kv"
  location                      = azurerm_resource_group.main.location
  resource_group_name           = azurerm_resource_group.main.name
  tenant_id                     = data.azurerm_client_config.current.tenant_id
  sku_name                      = "standard"
  purge_protection_enabled      = var.environment == "prod"
  public_network_access_enabled = true # locked down to specific access policies below rather than network isolation, appropriate for this stage - see docs/SECURITY.md
  tags                          = local.common_tags
}

# CI/CD identity (the service principal GitHub Actions authenticates as)
# needs write access to seed/rotate secrets. Scope this to the specific
# secret operations it needs, not Key Vault Administrator.
resource "azurerm_key_vault_access_policy" "cicd" {
  key_vault_id = azurerm_key_vault.main.id
  tenant_id    = data.azurerm_client_config.current.tenant_id
  object_id    = data.azurerm_client_config.current.object_id
  secret_permissions = ["Get", "List", "Set", "Delete", "Purge", "Recover"]
}

# The app's managed identity only needs read access to specific secrets.
resource "azurerm_key_vault_access_policy" "app" {
  key_vault_id = azurerm_key_vault.main.id
  tenant_id    = data.azurerm_client_config.current.tenant_id
  object_id    = azurerm_user_assigned_identity.app.principal_id
  secret_permissions = ["Get", "List"]
}

resource "azurerm_key_vault_secret" "db_password" {
  name         = "db-password"
  value        = random_password.postgres_admin.result
  key_vault_id = azurerm_key_vault.main.id
  depends_on   = [azurerm_key_vault_access_policy.cicd]
}

resource "azurerm_key_vault_secret" "jwt_secret" {
  name         = "jwt-secret"
  value        = random_password.app_jwt_secret.result
  key_vault_id = azurerm_key_vault.main.id
  depends_on   = [azurerm_key_vault_access_policy.cicd]
}

# ---------------------------------------------------------------------------
# Azure Database for PostgreSQL - Flexible Server
# Private access only (no public endpoint) via VNet integration.
# ---------------------------------------------------------------------------
resource "azurerm_postgresql_flexible_server" "main" {
  name                          = "${local.name_prefix}-pg"
  resource_group_name           = azurerm_resource_group.main.name
  location                      = azurerm_resource_group.main.location
  version                       = "16"
  delegated_subnet_id           = azurerm_subnet.postgres.id
  private_dns_zone_id           = azurerm_private_dns_zone.postgres.id
  administrator_login           = var.postgres_admin_username
  administrator_password        = random_password.postgres_admin.result
  storage_mb                    = var.postgres_storage_mb
  sku_name                      = var.postgres_sku_name
  backup_retention_days         = var.postgres_backup_retention_days
  geo_redundant_backup_enabled  = var.postgres_geo_redundant_backup
  zone                          = "1"
  public_network_access_enabled = false

  # High availability: enable zone-redundant standby for prod only. Doubles
  # compute cost, so it's deliberately off by default for dev/staging.
  dynamic "high_availability" {
    for_each = var.environment == "prod" ? [1] : []
    content {
      mode = "ZoneRedundant"
    }
  }

  lifecycle {
    ignore_changes = [zone] # Azure may reassign zone on maintenance; avoid perpetual diffs
  }

  depends_on = [azurerm_private_dns_zone_virtual_network_link.postgres]
  tags       = local.common_tags
}

resource "azurerm_postgresql_flexible_server_database" "app" {
  name      = "vexar_fleet"
  server_id = azurerm_postgresql_flexible_server.main.id
  collation = "en_US.utf8"
  charset   = "utf8"
}

# Reasonable starting connection-pooling defaults; revisit under real load
# (see docs/DATABASE_OPERATIONS.md for the PgBouncer/read-replica path).
resource "azurerm_postgresql_flexible_server_configuration" "max_connections" {
  name      = "max_connections"
  server_id = azurerm_postgresql_flexible_server.main.id
  value     = "100"
}

# ---------------------------------------------------------------------------
# Container App
# ---------------------------------------------------------------------------
resource "azurerm_container_app" "fleet_ping" {
  name                         = "${local.name_prefix}-app"
  container_app_environment_id = azurerm_container_app_environment.main.id
  resource_group_name          = azurerm_resource_group.main.name
  revision_mode                = "Single"
  tags                         = local.common_tags

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.app.id]
  }

  registry {
    server   = azurerm_container_registry.main.login_server
    identity = azurerm_user_assigned_identity.app.id
  }

  secret {
    name                = "db-password"
    key_vault_secret_id = azurerm_key_vault_secret.db_password.versionless_id
    identity            = azurerm_user_assigned_identity.app.id
  }

  secret {
    name                = "jwt-secret"
    key_vault_secret_id = azurerm_key_vault_secret.jwt_secret.versionless_id
    identity            = azurerm_user_assigned_identity.app.id
  }

  template {
    min_replicas = var.app_min_replicas
    max_replicas = var.app_max_replicas

    # Scale on concurrent HTTP requests per replica - a reasonable default
    # proxy for load on a ping-ingestion service; revisit with real traffic
    # data (see docs/MONITORING.md).
    http_scale_rule {
      name                = "http-concurrency"
      concurrent_requests = 50
    }

    container {
      name   = "fleet-ping"
      image  = var.container_image
      cpu    = var.app_cpu
      memory = var.app_memory

      env {
        name  = "NODE_ENV"
        value = "production"
      }
      env {
        name  = "DB_HOST"
        value = azurerm_postgresql_flexible_server.main.fqdn
      }
      env {
        name  = "DB_PORT"
        value = "5432"
      }
      env {
        name  = "DB_NAME"
        value = azurerm_postgresql_flexible_server_database.app.name
      }
      env {
        name  = "DB_USER"
        value = var.postgres_admin_username
      }
      env {
        name        = "DB_PASSWORD"
        secret_name = "db-password"
      }
      env {
        name        = "JWT_SECRET"
        secret_name = "jwt-secret"
      }
      env {
        name  = "JWT_EXPIRY"
        value = "15m"
      }

      liveness_probe {
        transport = "HTTP"
        path      = "/health"
        port      = 3000
      }
      readiness_probe {
        transport = "HTTP"
        path      = "/ready"
        port      = 3000
      }
      startup_probe {
        transport = "HTTP"
        path      = "/health"
        port      = 3000
      }
    }
  }

  ingress {
    external_enabled = true # devices in the field call this over the public internet
    target_port       = 3000
    transport          = "http"
    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }

  depends_on = [
    azurerm_role_assignment.app_acr_pull,
    azurerm_key_vault_access_policy.app,
  ]
}

# ---------------------------------------------------------------------------
# Monitoring: action group + a small set of high-value alerts.
# Full rationale for each in docs/MONITORING.md.
# ---------------------------------------------------------------------------
resource "azurerm_monitor_action_group" "main" {
  name                = "${local.name_prefix}-oncall"
  resource_group_name = azurerm_resource_group.main.name
  short_name          = "vexarops"

  email_receiver {
    name          = "primary"
    email_address = var.alert_email
  }
  tags = local.common_tags
}

resource "azurerm_monitor_metric_alert" "high_5xx_rate" {
  name                = "${local.name_prefix}-high-5xx-rate"
  resource_group_name = azurerm_resource_group.main.name
  scopes              = [azurerm_container_app.fleet_ping.id]
  description         = "Fires when the app returns an elevated rate of 5xx responses - usually a DB outage, bad deploy, or unhandled exception storm."
  severity            = 1
  frequency           = "PT1M"
  window_size         = "PT5M"

  criteria {
    metric_namespace = "Microsoft.App/containerApps"
    metric_name      = "Requests"
    aggregation      = "Total"
    operator         = "GreaterThan"
    threshold        = 20
    dimension {
      name     = "StatusCodeCategory"
      operator = "Include"
      values   = ["5xx"]
    }
  }

  action {
    action_group_id = azurerm_monitor_action_group.main.id
  }
  tags = local.common_tags
}

resource "azurerm_monitor_metric_alert" "postgres_high_cpu" {
  name                = "${local.name_prefix}-pg-high-cpu"
  resource_group_name = azurerm_resource_group.main.name
  scopes              = [azurerm_postgresql_flexible_server.main.id]
  description         = "Postgres CPU sustained above 80% - risk of query latency spikes and connection timeouts under fleet-ping load."
  severity            = 2
  frequency           = "PT5M"
  window_size         = "PT15M"

  criteria {
    metric_namespace = "Microsoft.DBforPostgreSQL/flexibleServers"
    metric_name      = "cpu_percent"
    aggregation      = "Average"
    operator         = "GreaterThan"
    threshold        = 80
  }

  action {
    action_group_id = azurerm_monitor_action_group.main.id
  }
  tags = local.common_tags
}

resource "azurerm_monitor_metric_alert" "postgres_storage_high" {
  name                = "${local.name_prefix}-pg-storage-high"
  resource_group_name = azurerm_resource_group.main.name
  scopes              = [azurerm_postgresql_flexible_server.main.id]
  description         = "Postgres storage above 85% - fleet_pings grows unbounded; needs archival/partitioning before this pages again."
  severity            = 2
  frequency           = "PT15M"
  window_size         = "PT1H"

  criteria {
    metric_namespace = "Microsoft.DBforPostgreSQL/flexibleServers"
    metric_name      = "storage_percent"
    aggregation      = "Average"
    operator         = "GreaterThan"
    threshold        = 85
  }

  action {
    action_group_id = azurerm_monitor_action_group.main.id
  }
  tags = local.common_tags
}

resource "azurerm_monitor_metric_alert" "app_replica_at_max" {
  name                = "${local.name_prefix}-app-scaled-to-max"
  resource_group_name = azurerm_resource_group.main.name
  scopes              = [azurerm_container_app.fleet_ping.id]
  description         = "App has scaled to its max replica count - either a real traffic spike worth knowing about, or max_replicas needs raising."
  severity            = 3
  frequency           = "PT5M"
  window_size         = "PT15M"

  criteria {
    metric_namespace = "Microsoft.App/containerApps"
    metric_name      = "Replicas"
    aggregation      = "Maximum"
    operator         = "GreaterThanOrEqual"
    threshold        = var.app_max_replicas
  }

  action {
    action_group_id = azurerm_monitor_action_group.main.id
  }
  tags = local.common_tags
}
