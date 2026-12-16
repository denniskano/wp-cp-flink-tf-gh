resource "confluent_catalog_integration" "catalog_${SAFE_NAME}" {
  environment {
    id = var.environment_id
  }
  kafka_cluster {
    id = var.kafka_cluster_id
  }
  display_name = "${DISPLAY_NAME}"
  biglake_metastore {
    provider_integration_id = ${PI_DATA_REF}.id
    gcp_project_id          = "${GCP_PROJECT_ID}"
    catalog_name            = "${CATALOG_NAME}"
${CUSTOM_NAMESPACE_LINE}
  }

  depends_on = [
    confluent_role_binding.tf_sa_cloud_cluster_admin,
    confluent_role_binding.tf_sa_assigner_${PI_SAFE},
    confluent_role_binding.tf_sa_developer_read_sr,
  ]
}
