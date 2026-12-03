# PEVE-event-driven-automation

Terraform para Confluent Cloud (Connect, Flink, topics/SR/RBAC). Los workflows están en `PEVE-event-driven-resources-v2`. El YAML de cada app va en el repo de resources que corresponda.

En Actions este repo se clona a `./iac` (`IAC_REF`). El YAML se clona a `./externo`.

```
modules/              # lógica compartida; no tienen backend
stacks/<nombre>/      # un apply = un state
  scripts/            # codegen y validate de ese stack
  templates/          # .tf.tpl (Flink, eda-core)
scripts/local/        # tf.sh en la laptop
tests/ make/ docs/
```

Hoy se usa de verdad: `kafka-connect`, `connect-plugins`, `flink-compute-pool`, `flink-connections`, `flink-statements`, `tableflow`, `eda-core`. El resto de `stacks/` está vacío o a medio hacer.

```bash
make lint
make test
make fmt

EXTERNO=/ruta/PEVE-kafka-connect-resources-v1 CODAPP=PEVE USE_CASE=use-case-name-02 make plan-connect
EXTERNO=/ruta/PEVE-stream-processing-resources-v2 CODAPP=PEVE make plan-flink-pools
# connections: además TF_VAR_connection_secrets='{"nombre":"…"}' + Flink REST/API vars (ver DEVELOPER.md)
EXTERNO=/ruta/PEVE-stream-processing-resources-v2 CODAPP=PEVE make plan-flink-conns
EXTERNO=/ruta/PEVE-stream-processing-resources-v2 CODAPP=PEVE PIPELINE=pipeline-nombre-caso-negocio-compras-04 make plan-flink-stmts
```

Doc apps (connections AI): `PEVE-stream-processing-resources-v2/docs/connections/`.  
Stacks y keys de state: [docs/STACKS.md](docs/STACKS.md), [docs/STATE.md](docs/STATE.md). Cómo trabajar un PR: [docs/DEVELOPER.md](docs/DEVELOPER.md).
