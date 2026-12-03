resource "confluent_catalog_integration" "catalog_${SAFE_NAME}" {
  environment {
    id = var.environment_id
  }
  kafka_cluster {
    id = var.kafka_cluster_id
  }
  display_name = "${DISPLAY_NAME}"
  aws_glue {
    provider_integration_id = ${PI_DATA_REF}.id
  }

  depends_on = [
    confluent_role_binding.tf_sa_cloud_cluster_admin,
    confluent_role_binding.tf_sa_assigner_${PI_SAFE},
    confluent_role_binding.tf_sa_developer_read_sr,
  ]
}
