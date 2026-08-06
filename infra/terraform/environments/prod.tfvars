environment      = "prod"
location         = "centralindia"
project          = "vexarfleet"
app_min_replicas = 2 # never scale to zero in prod - fleet devices ping continuously
app_max_replicas = 10
app_cpu          = 0.5
app_memory       = "1Gi"

postgres_sku_name              = "GP_Standard_D2s_v3" # general purpose; burstable is not appropriate once real fleet traffic lands
postgres_storage_mb            = 65536
postgres_backup_retention_days = 35
postgres_geo_redundant_backup   = true

alert_email = "devops-alerts@vexardrive.example"

tags = {
  cost_center = "engineering"
  criticality = "high"
}

# container_image passed via -var at apply time, pinned to the immutable
# digest/SHA tag that passed CI, never :latest.
