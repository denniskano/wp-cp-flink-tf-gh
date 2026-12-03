data "confluent_service_account" "sa_tableflow" {
  display_name = var.tableflow_sa_display_name
}
