# Checklist — nueva app CODAPP (connections)

Para un código de 4 letras que va a usar Flink AI.

1. **Pool** ya desplegado en el ambiente (`compute-pool/`) o planearlo antes.
2. Crear carpeta `{CODAPP}/{desa|cert|prod}/connections/`.
3. Agregar **`cc-flink-connections.yaml`** (nombre fijo) con al menos un ítem válido — ver [contrato](contrato-yaml.md).
4. Cargar API key(s) en **Vault** con el path de [vault.md](vault.md) **antes** del primer workflow.
5. Abrir PR en **este** repo y **mergear a `master`**. El workflow clona el YAML desde `master` (una feature branch sin merge no se despliega).
6. En **PEVE-event-driven-resources-v2**, disparar el workflow desde la rama **`automation-v3-flink-stream-processing`**:
   - DESA: `Deploy Flink Connections-Desa-2.0`
   - CERT / PROD: variantes `-Cert-` / `-Prod-`
7. Inputs: `CODAPP`, `action=plan-apply`, `iac_ref` = rama/tag del IAC si el stack aún no está en `master` del automation.
8. Revisar job **CI** (plan) y aprobar **CD** (apply) según el environment de GitHub.
9. Recién después: statements con `CREATE MODEL` / `AI_*` que referencien el mismo `connection-name`.

Detalle operativo: [deploy-y-ciclo-de-vida.md](deploy-y-ciclo-de-vida.md).
