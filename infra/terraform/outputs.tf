output "container_app_fqdn" {
  description = "Public URL of the deployed Fleet Ping Service."
  value       = azurerm_container_app.fleet_ping.ingress[0].fqdn
}

output "acr_login_server" {
  description = "ACR login server for CI/CD to push images to (e.g. vexarfleetprodacr.azurecr.io)."
  value       = azurerm_container_registry.main.login_server
}

output "key_vault_name" {
  description = "Key Vault holding app secrets."
  value       = azurerm_key_vault.main.name
}

output "postgres_fqdn" {
  description = "Private FQDN of the Postgres Flexible Server (reachable only from inside the VNet)."
  value       = azurerm_postgresql_flexible_server.main.fqdn
}

output "resource_group_name" {
  value = azurerm_resource_group.main.name
}

output "log_analytics_workspace_id" {
  value = azurerm_log_analytics_workspace.main.workspace_id
}
