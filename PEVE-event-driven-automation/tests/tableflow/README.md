# tests/tableflow

```bash
./tests/tableflow/run.sh
```

Requiere `yq` de mikefarah v4. Para las pruebas de codegen también `jq` y `envsubst`; si faltan, esas pruebas se omiten.

- macOS: `brew install yq jq gettext`
- Windows (Git Bash): `winget install --id MikeFarah.yq` y `winget install --id jqlang.jq`. `envsubst` viene con Git for Windows.

Valida contrato BYOS, catálogos (sin gravitino sync), codegen cluster/topics.
