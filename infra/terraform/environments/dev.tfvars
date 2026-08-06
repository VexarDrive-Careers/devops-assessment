environment      = "dev"
location         = "centralindia"
project          = "vexarfleet"
app_min_replicas = 0 # allow scale-to-zero in dev to save cost
app_max_replicas = 2
app_cpu          = 0.25
app_memory       = "0.5Gi"

postgres_sku_name             = "B_Standard_B1ms"
postgres_storage_mb           = 32768
postgres_backup_retention_days = 7
postgres_geo_redundant_backup  = false

alert_email = "devops-alerts@vexardrive.example"

tags = {
  cost_center = "engineering"
}

# container_image is intentionally not set here - CI/CD passes it explicitly
# per deploy via -var, so a stale tag in this file can never silently get
# applied: terraform plan -var-file=environments/dev.tfvars -var="container_image=..."
