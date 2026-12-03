.PHONY: test test-yaml

# Pruebas de este repo (sin Confluent ni Azure). El plan real sigue en DES.
test: test-yaml validate-connect validate-connect-plugins validate-flink-pools validate-flink-conns validate-flink-stmts validate-tableflow

test-yaml:
	"$(REPO_ROOT)/tests/kafka-connect/run.sh"
	"$(REPO_ROOT)/tests/connect-plugins/run.sh"
	"$(REPO_ROOT)/tests/flink-compute-pool/run.sh"
	"$(REPO_ROOT)/tests/flink-connections/run.sh"
	"$(REPO_ROOT)/tests/flink-statements/run.sh"
	"$(REPO_ROOT)/tests/tableflow/run.sh"
