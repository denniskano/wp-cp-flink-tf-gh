# Azure/GCP BYOS (y PI "setup" modernos). No usar data.confluent_provider_integration (solo AWS v1).
data "confluent_provider_integration_setup" "pi_${SAFE_NAME}" {
  display_name = "${DISPLAY_NAME}"
  environment {
    id = var.environment_id
  }
}
