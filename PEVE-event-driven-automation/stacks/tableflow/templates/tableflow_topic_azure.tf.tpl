#INI TF: tableflow_${SAFE_NAME}
resource "confluent_tableflow_topic" "tableflow_${SAFE_NAME}" {
  environment {
    id = var.environment_id
  }
  kafka_cluster {
    id = var.kafka_cluster_id
  }
  display_name  = "${TOPIC_NAME}"
  table_formats = ${TABLE_FORMATS_HCL}

  azure_data_lake_storage_gen_2 {
    storage_account_name    = "${STORAGE_ACCOUNT}"
    container_name          = "${CONTAINER_NAME}"
    provider_integration_id = ${PI_DATA_REF}.id
  }
}
#FIN TF
