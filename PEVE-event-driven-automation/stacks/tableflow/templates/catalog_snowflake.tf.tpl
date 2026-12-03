resource "confluent_catalog_integration" "catalog_${SAFE_NAME}" {
  environment {
    id = var.environment_id
  }
  kafka_cluster {
    id = var.kafka_cluster_id
  }
  display_name = "${DISPLAY_NAME}"
  snowflake {
    endpoint      = "${ENDPOINT}"
    warehouse     = "${WAREHOUSE}"
    allowed_scope = "${ALLOWED_SCOPE}"
    client_id     = var.catalog_secrets["${DISPLAY_NAME}"].client_id
    client_secret = var.catalog_secrets["${DISPLAY_NAME}"].client_secret
  }

  depends_on = [
    confluent_role_binding.tf_sa_cloud_cluster_admin,
    confluent_role_binding.tf_sa_developer_read_sr,
  ]
}
