resource "confluent_role_binding" "tf_sa_assigner_${SAFE_NAME}" {
  principal   = "User:${data.confluent_service_account.sa_tableflow.id}"
  role_name   = "Assigner"
  # ${${PI_DATA_REF}.id} → tras envsubst: ${data.…pi_….id} (interpolación TF, no literal)
  crn_pattern = "${data.confluent_environment.tf_env.resource_name}/provider-integration=${${PI_DATA_REF}.id}"
}
