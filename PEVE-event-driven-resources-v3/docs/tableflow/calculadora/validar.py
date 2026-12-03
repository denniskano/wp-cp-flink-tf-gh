"""Comprobar el XLSX publicado, incluidos resultados tras editar y recalcular."""
from math import isclose
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from openpyxl import load_workbook


LIBRO = Path(__file__).resolve().parents[1] / "Tableflow-cost-calculator.xlsx"
# Valores esperados calculados independientemente del libro, en USD.
BASE = (73, 5.60, 0, 78.60, 73, 2, 0, 75)
CASOS = [
    ("ejemplo", {}, {}, BASE),
    ("dual", {"B6": "Iceberg + Delta", "B13": 60}, {}, BASE),
    ("contrato", {"B4": "azure_eu2_kafka01 · East US 2", "B9": 2, "B10": 744,
                  "B5": "Upsert", "B6": "Delta", "B13": 25, "C13": 5},
     {"B6": .12, "C6": .05, "D6": .08}, (178.56, 7, 2, 187.56, 87.6, 2.5, .4, 90.5)),
    ("cero", {"B4": "Otro clúster / región · contrato", "B10": 0, "C10": 0},
     {"B7": .33, "C7": 0}, (0,) * 8),
    ("sin_quote", {"B4": "azure_eu2_kafka01 · East US 2"}, {}, None),
    ("sin_indice", {"B4": "Otro clúster / región · contrato", "B5": "Upsert"},
     {"B7": .11, "C7": .03}, None),
    ("negativo", {"C11": -1}, {}, None),
    ("sin_volumen", {"B11": None}, {}, None),
    ("texto", {"C10": "730 horas"}, {}, None),
    ("topics_fraccion", {"B9": 1.5}, {}, None),
    ("horas_fuera", {"B10": 745}, {}, None),
    ("perfil_invalido", {"B4": "no existe"}, {}, None),
]


def comprobar(ruta, esperado):
    libro = load_workbook(ruta, data_only=True)
    h = libro["Estimación"]
    assert not any(c.data_type == "e" for s in libro for fila in s for c in fila), ruta
    cifras = [h[f"{col}{n}"].value for col in "BC" for n in range(18, 22)]
    if esperado is None:
        assert h["B15"].value.startswith("Revisa") and all(v in (None, "") for v in cifras), ruta
    else:
        assert h["B15"].value == "Listo", ruta
        assert all(isclose(v, e, abs_tol=1e-8) for v, e in zip(cifras, esperado)), (ruta, cifras)


def validar():
    comprobar(LIBRO, BASE)  # Incluye los valores cacheados antes del primer recálculo.
    with TemporaryDirectory() as tmp:
        raiz = Path(tmp)
        salida = raiz / "salida"
        salida.mkdir()
        for caso, cambios, precios, _ in CASOS:
            libro = load_workbook(LIBRO)
            assert libro.sheetnames == ["Estimación", "Tarifas"]
            h = libro["Estimación"]
            listas = {str(v.sqref): v.formula1 for v in h.data_validations.dataValidation if v.type == "list"}
            assert listas.keys() == {"B4", "B5", "B6"} and listas["B4"] == "Perfiles"
            assert list(libro.defined_names["Perfiles"].destinations) == [("Tarifas", "$A$5:$A$7")]
            assert h.protection.sheet and not h["B4"].protection.locked and h["B21"].protection.locked
            for celda, valor in cambios.items():
                h[celda].value = valor
            for celda, valor in precios.items():
                libro["Tarifas"][celda].value = valor
            libro.save(raiz / f"{caso}.xlsx")
        subprocess.run(["soffice", "--headless", f"-env:UserInstallation={(raiz/'perfil').as_uri()}",
                        "--convert-to", "xlsx", "--outdir", str(salida), *sorted(raiz.glob("*.xlsx"))],
                       check=True, timeout=60, stdout=subprocess.DEVNULL)
        for caso, _, _, esperado in CASOS:
            comprobar(salida / f"{caso}.xlsx", esperado)
    print(f"{len(CASOS)} escenarios verificados con LibreOffice Calc")


if __name__ == "__main__":
    validar()
