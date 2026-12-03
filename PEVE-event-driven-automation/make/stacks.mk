.PHONY: validate-connect validate-connect-plugins validate-flink-pools validate-flink-conns validate-flink-stmts validate-tableflow plan-connect plan-flink-pools plan-flink-conns plan-flink-stmts plan-tableflow-topics plan-tableflow-cluster

validate-connect:
	cd "$(REPO_ROOT)/stacks/kafka-connect" && terraform init -backend=false -input=false && terraform validate

validate-connect-plugins:
	cd "$(REPO_ROOT)/stacks/connect-plugins" && terraform init -backend=false -input=false && terraform validate

validate-flink-pools:
	cd "$(REPO_ROOT)/stacks/flink-compute-pool" && terraform init -backend=false -input=false && terraform validate

validate-flink-conns:
	cd "$(REPO_ROOT)/stacks/flink-connections" && terraform init -backend=false -input=false && terraform validate

validate-flink-stmts:
	cd "$(REPO_ROOT)/stacks/flink-statements" && terraform init -backend=false -input=false && terraform validate

validate-tableflow:
	cd "$(REPO_ROOT)/stacks/tableflow" && terraform init -backend=false -input=false && terraform validate

plan-connect:
	cd "$(REPO_ROOT)" && ./scripts/local/tf.sh kafka-connect plan

plan-flink-pools:
	cd "$(REPO_ROOT)" && ./scripts/local/tf.sh flink-compute-pool plan

plan-flink-conns:
	cd "$(REPO_ROOT)" && ./scripts/local/tf.sh flink-connections plan

plan-flink-stmts:
	cd "$(REPO_ROOT)" && ./scripts/local/tf.sh flink-statements plan

plan-tableflow-topics:
	cd "$(REPO_ROOT)" && ./scripts/local/tf.sh tableflow-topics plan

plan-tableflow-cluster:
	cd "$(REPO_ROOT)" && ./scripts/local/tf.sh tableflow-cluster plan
