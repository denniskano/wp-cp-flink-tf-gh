variable "confluent_cloud_api_key" {
  type      = string
  sensitive = true
}

variable "confluent_cloud_api_secret" {
  type      = string
  sensitive = true
}

variable "organization_id" {
  type = string
}

variable "environment_id" {
  type = string
}

variable "flink_private_rest_endpoint" {
  description = "REST Flink por Private Link. Obligatorio; no hay fallback público."
  type        = string
}

variable "flink_api_key" {
  description = "Flink API key del principal que crea/usa la connection"
  type        = string
  sensitive   = true
}

variable "flink_api_secret" {
  description = "Flink API secret del principal"
  type        = string
  sensitive   = true
}

variable "flink_principal_display_name" {
  description = "Display name del SA Flink (data source)"
  type        = string
}

variable "connection_secrets" {
  description = "Mapa connection-name → api_key del provider (OPENAI/AZUREOPENAI/…). Keys desde Vault; no del YAML."
  type        = map(string)
  sensitive   = true
  default     = {}
}
