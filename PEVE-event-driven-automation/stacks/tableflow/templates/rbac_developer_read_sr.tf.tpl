resource "confluent_role_binding" "tf_sa_developer_read_sr" {
  principal   = "User:${data.confluent_service_account.sa_tableflow.id}"
  role_name   = "DeveloperRead"
  crn_pattern = "${data.confluent_schema_registry_cluster.tf_sr.resource_name}/subject=*"
}

data "confluent_schema_registry_cluster" "tf_sr" {
  id = var.schema_registry_id
  environment {
    id = var.environment_id
  }
}
