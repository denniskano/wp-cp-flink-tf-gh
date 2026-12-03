data "confluent_service_account" "sa_flink" {
  display_name = var.flink_principal_display_name
}
