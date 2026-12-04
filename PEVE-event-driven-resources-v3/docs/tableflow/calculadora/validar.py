"""Comprobar la calculadora: recalcula copias temporales con el motor `formulas` y las compara
contra un modelo de referencia escrito aparte en Python. No toca el XLSX publicado.

Uso: python3 validar.py        (requiere openpyxl y formulas)
"""
import json
import subprocess
import sys
import warnings
from pathlib import Path
from tempfile import TemporaryDirectory

import formulas

warnings.filterwarnings("ignore")
GENERADOR = Path(__file__).resolve().parent / "generar.py"
ERRORES = {"#VALUE!", "#DIV/0!", "#REF!", "#NAME?", "#N/A", "#NUM!", "#NULL!"}
HOJA = "ESTIMACIÓN"
TARIFAS = {"Azure - ADLS Gen2": (.10, .04), "AWS - S3": (.10, .04), "Google Cloud - GCS": (.10, .04)}
HORAS, COMPACTION = 730, 1.0
# topic, GB hoy, GB nuevos por mes, actualiza (SI/NO), GB indice por mes
TOPICS_BASE = [
    ["azc-peve-transaction", 500, 2000, "NO", None],
    ["topic-ejemplo-2", 120, 800, "SI", 40],
    ["topic-ejemplo-3", 20, 50, "NO", None],
    ["topic-ejemplo-4", 0, 300, "NO", None],
]

CASOS = [
    ("base", {}, "OK"),
    ("aws_6_meses", {"generales": {"destino": "AWS - S3", "meses": 6}}, "OK"),
    ("todos_actualizan", {"topics": [["a", 10, 100, "SI", 5], ["b", 0, 50, "SI", 2]]}, "OK"),
    ("falta_indice", {"topics": [["a", 10, 100, "SI", None]]}, "Revisa la columna Aviso"),
    ("faltan_gb", {"topics": [["a", None, None, None, None]]}, "Revisa la columna Aviso"),
    ("sin_topics", {"topics": []}, "Agrega al menos un topic"),
    ("destino_invalido", {"generales": {"destino": "Otro"}}, "Elige un destino de la lista"),
]


def referencia(ov):
    g = ov.get("generales", {})
    destino, meses = g.get("destino", "Azure - ADLS Gen2"), g.get("meses", 12)
    th, gb = TARIFAS.get(destino, (0, 0))
    m1 = est = 0.0
    for nombre, hoy, nuevos, actualiza, indice in ov.get("topics", TOPICS_BASE):
        if not nombre:
            continue
        idx = (indice or 0) * gb if actualiza == "SI" else 0
        m1 += th * HORAS + ((hoy or 0) + (nuevos or 0) * (1 + COMPACTION)) * gb + idx
        est += th * HORAS + (nuevos or 0) * (1 + COMPACTION) * gb + idx
    return m1, est, m1 + (meses - 1) * est


def validar():
    with TemporaryDirectory() as tmp:
        for nombre, ov, estado in CASOS:
            ruta = Path(tmp) / f"{nombre}.xlsx"
            ovf = Path(tmp) / f"{nombre}.json"
            ovf.write_text(json.dumps(ov))
            subprocess.run([sys.executable, str(GENERADOR), str(ruta), str(ovf)], check=True, capture_output=True)
            sol = formulas.ExcelModel().loads(str(ruta)).finish().calculate()

            def v(celda):
                return sol[f"'[{nombre}.xlsx]{HOJA}'!{celda}"].value[0, 0]

            m1, est, total = referencia(ov)
            assert abs(v("H6") - m1) < 1e-6, (nombre, "primer mes", v("H6"), m1)
            assert abs(v("H7") - est) < 1e-6, (nombre, "mes siguiente", v("H7"), est)
            assert abs(v("H8") - total) < 1e-6, (nombre, "total", v("H8"), total)
            assert abs(v("H113") - total) < 1e-6, (nombre, "fila TOTAL", v("H113"), total)
            assert v("H9") == estado, (nombre, v("H9"))
            for clave, c in sol.items():
                valor = getattr(c, "value", None)
                if valor is not None and any(str(x) in ERRORES for x in valor.ravel()):
                    raise AssertionError((nombre, clave, valor))
            print(f"OK {nombre}: primer mes={m1:.2f} mes siguiente={est:.2f} total={total:.2f} estado={estado}")


if __name__ == "__main__":
    validar()
