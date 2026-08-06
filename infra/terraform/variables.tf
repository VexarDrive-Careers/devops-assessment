variable "environment" {
  description = "Deployment environment name: dev, staging, or prod. Drives resource naming and sizing."
  type        = string
  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "environment must be one of: dev, staging, prod."
  }
}

variable "location" {
  description = "Azure region."
  type        = string
  default     = "centralindia"
}

variable "project" {
  description = "Short project name used as a naming prefix for every resource."
  type        = string
  default     = "vexarfleet"
}

variable "container_image" {
  description = "Full image reference (registry/repo:tag) to deploy, e.g. vexaracr.azurecr.io/vexar-fleet-ping:sha-abc123. Passed in by CI/CD per deploy - never hardcoded to :latest."
  type        = string
}

variable "app_min_replicas" {
  description = "Minimum Container App replicas. 0 is acceptable for dev to save cost; prod should stay >= 2 for availability during deploys/node failures."
  type        = number
  default     = 1
}

variable "app_max_replicas" {
  description = "Maximum Container App replicas for autoscaling under bursty fleet-ping traffic."
  type        = number
  default     = 5
}

variable "app_cpu" {
  description = "vCPU allocated per Container App replica."
  type        = number
  default     = 0.5
}

variable "app_memory" {
  description = "Memory allocated per Container App replica."
  type        = string
  default     = "1Gi"
}

variable "postgres_sku_name" {
  description = "Azure Database for PostgreSQL Flexible Server SKU."
  type        = string
  default     = "B_Standard_B1ms" # burstable, cheap - fine for dev/early prod; see docs/DATABASE_OPERATIONS.md for scale-up path
}

variable "postgres_storage_mb" {
  description = "Postgres storage in MB."
  type        = number
  default     = 32768
}

variable "postgres_backup_retention_days" {
  description = "Point-in-time-recovery backup retention window."
  type        = number
  default     = 7
}

variable "postgres_geo_redundant_backup" {
  description = "Whether Postgres backups are geo-redundant. Recommended true for prod, unnecessary cost for dev."
  type        = bool
  default     = false
}

variable "postgres_admin_username" {
  description = "Postgres server admin username (not the application's least-privilege runtime user - see docs/DATABASE_OPERATIONS.md)."
  type        = string
  default     = "vexarpgadmin"
}

variable "alert_email" {
  description = "Email address that receives Azure Monitor alerts."
  type        = string
}

variable "tags" {
  description = "Common resource tags."
  type        = map(string)
  default     = {}
}
