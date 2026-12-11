# Tests

Hay una carpeta por stack que ya tiene contrato YAML. Son fixtures, no se aplican.

```
tests/kafka-connect/
tests/connect-plugins/
tests/flink-compute-pool/
tests/flink-connections/
tests/flink-statements/
tests/tableflow/
```

```bash
make test    # fixtures de existencia + terraform validate
make lint    # terraform fmt -check
```

Cada suite también se corre sola, desde la raíz del repo: `./tests/<stack>/run.sh`. Termina en `tests/<stack>: OK`. Las líneas `❌` son esperadas: son los casos que deben rechazarse, y cada una va seguida de su `OK`. Un error real se muestra como `FAIL` y corta la ejecución.

## Requisitos

| Suite | `yq` (mikefarah v4) | `jq`, `envsubst` |
|---|---|---|
| `kafka-connect`, `connect-plugins` | No | No |
| `flink-compute-pool`, `flink-statements` | Solo codegen | Solo codegen |
| `flink-connections`, `tableflow` | **Obligatorio**: sin `yq`, `run.sh` se detiene con `FAIL falta yq de mikefarah v4` | Solo codegen |

Si falta una herramienta de "solo codegen", esas pruebas se omiten con `⏭️ ... se omite` y la suite termina en `OK`. Para cubrir todo, instalar las tres.

El `yq` de Python (`pip install yq`) y el `yq` v3 tienen otra sintaxis y no sirven. Comprobar con `yq --version`: debe decir `mikefarah ... version v4.x`.

### macOS

```bash
brew install yq jq gettext
```

### Windows (Git Bash)

`envsubst` ya viene con Git for Windows (`/mingw64/bin/envsubst`).

Si `winget` está disponible, en PowerShell:

```powershell
winget install --id MikeFarah.yq
winget install --id jqlang.jq
```

Luego cerrar y reabrir Git Bash. Si sigue sin encontrar `yq`, agregar `$LOCALAPPDATA/Microsoft/WinGet/Links` al `PATH` en `~/.bashrc`.

En equipos corporativos sin `winget` (no existe la carpeta `WinGet/Links`), instalar los binarios a mano en `~/bin`. No requiere admin:

```bash
mkdir -p ~/bin
curl -L --ssl-no-revoke -o ~/bin/yq.exe https://github.com/mikefarah/yq/releases/latest/download/yq_windows_amd64.exe
curl -L --ssl-no-revoke -o ~/bin/jq.exe https://github.com/jqlang/jq/releases/latest/download/jq-windows-amd64.exe
echo 'export PATH="$HOME/bin:$PATH"' >> ~/.bashrc
source ~/.bashrc
ls -lh ~/bin        # yq.exe ~16 MB, jq.exe ~1 MB
yq --version
jq --version
```

`--ssl-no-revoke` evita el error `curl: (35) schannel ... CRYPT_E_NO_REVOCATION_CHECK`, que ocurre cuando la red corporativa no deja consultar la revocación del certificado. La validación del certificado se mantiene. Si el proxy bloquea la descarga (archivo de pocos KB), bajar `yq_windows_amd64.exe` desde [releases de yq](https://github.com/mikefarah/yq/releases) y `jq-windows-amd64.exe` desde [releases de jq](https://github.com/jqlang/jq/releases) con el navegador, y guardarlos como `~/bin/yq.exe` y `~/bin/jq.exe`.

Si aparece `$'\r': command not found`, Git convirtió los scripts a finales de línea CRLF: `git config core.autocrlf input` y volver a hacer checkout.
