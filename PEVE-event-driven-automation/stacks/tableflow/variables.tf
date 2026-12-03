variable "confluent_cloud_api_key" {
  type      = string
  sensitive = true
}

variable "confluent_cloud_api_secret" {
  type      = string
  sensitive = true
}

variable "tableflow_api_key" {
  description = "Tableflow-scoped API key (Vault). Owned by el SA Tableflow."
  type        = string
  sensitive   = true
}

variable "tableflow_api_secret" {
  type      = string
  sensitive = true
}

variable "environment_id" {
  type = string
}

variable "kafka_cluster_id" {
  description = "lkc-… del cluster (azure_eu2_kafka01, etc.)"
  type        = string
}

variable "schema_registry_id" {
  description = "lsrc-… para RBAC DeveloperRead del SA Tableflow (modo cluster)."
  type        = string
  default     = ""
}

variable "tableflow_sa_display_name" {
  description = "Display name del SA Tableflow (data source). Vacío si el apply solo es topics."
  type        = string
  default     = ""
}

variable "catalog_secrets" {
  description = "Mapa display-name → {client_id, client_secret} para unity/snowflake. Vault."
  type = map(object({
    client_id     = string
    client_secret = string
  }))
  sensitive = true
  default   = {}
}
