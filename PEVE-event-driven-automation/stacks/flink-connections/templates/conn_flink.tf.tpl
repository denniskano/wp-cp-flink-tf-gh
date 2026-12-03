#INI CONN: flink_conn_${RESOURCE_NAME}
resource "confluent_flink_connection" "flink_conn_${RESOURCE_NAME}" {
  organization { id = var.organization_id }
  environment  { id = var.environment_id }
  compute_pool { id = data.confluent_flink_compute_pool.cp_${COMPUTE_POOL}.id }
  principal    { id = data.confluent_service_account.sa_flink.id }
  credentials {
    key    = var.flink_api_key
    secret = var.flink_api_secret
  }
  rest_endpoint = var.flink_private_rest_endpoint

  display_name = "${CONNECTION_NAME}"
  type         = "${CONNECTION_TYPE}"
  endpoint     = "${ENDPOINT}"
  api_key      = var.connection_secrets["${CONNECTION_NAME}"]
}
#FIN CONN
