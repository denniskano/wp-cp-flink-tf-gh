resource "confluent_role_binding" "tf_sa_cloud_cluster_admin" {
  principal   = "User:${data.confluent_service_account.sa_tableflow.id}"
  role_name   = "CloudClusterAdmin"
  crn_pattern = data.confluent_kafka_cluster.tf_cluster.rbac_crn
}

data "confluent_kafka_cluster" "tf_cluster" {
  id = var.kafka_cluster_id
  environment {
    id = var.environment_id
  }
}
