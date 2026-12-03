data "confluent_provider_integration" "pi_${SAFE_NAME}" {
  display_name = "${DISPLAY_NAME}"
  environment {
    id = var.environment_id
  }
}
