# Deprecated alias — codegen usa *_aws.tf.tpl o *_setup.tf.tpl según cloud.
data "confluent_provider_integration" "pi_${SAFE_NAME}" {
  display_name = "${DISPLAY_NAME}"
  environment {
    id = var.environment_id
  }
}
