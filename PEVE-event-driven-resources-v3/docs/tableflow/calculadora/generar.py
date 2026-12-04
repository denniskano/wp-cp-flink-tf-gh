#!/usr/bin/env python3
"""Genera Tableflow-cost-calculator.xlsx para equipos de negocio: solo cargos de Tableflow.

Dos hojas:
  Estimación  - datos generales, resultado y un topic por fila. Solo se llenan las celdas amarillas.
  Tarifas     - precios del contrato (tabla 9) y supuestos. Gris, protegida sin contraseña.

Uso: python3 generar.py [SALIDA.xlsx] [overrides.json]
Sin argumentos escribe ../Tableflow-cost-calculator.xlsx. Requiere openpyxl.
overrides.json cambia los datos de ejemplo (solo pruebas, ver validar.py).
"""
import json
import sys
from pathlib import Path

from openpyxl import Workbook
from openpyxl.formatting.rule import FormulaRule
from openpyxl.styles import Alignment, Border, Font, PatternFill, Side
from openpyxl.workbook.defined_name import DefinedName
from openpyxl.worksheet.datavalidation import DataValidation

OUT = sys.argv[1] if len(sys.argv) > 1 else str(Path(__file__).resolve().parents[1] / "Tableflow-cost-calculator.xlsx")
OVR = json.load(open(sys.argv[2])) if len(sys.argv) > 2 else {}

AMARILLO = PatternFill("solid", fgColor="FFF2CC")
GRIS = PatternFill("solid", fgColor="EDEDED")
VERDE = PatternFill("solid", fgColor="D5F5E3")
AZUL = PatternFill("solid", fgColor="1F4E79")
CELESTE = PatternFill("solid", fgColor="D6EAF8")
BLANCO_B = Font(color="FFFFFF", bold=True)
TITULO = Font(bold=True, size=16, color="1F4E79")
NEGRITA = Font(bold=True)
GRANDE = Font(bold=True, size=14)
LINEA = Side(style="thin", color="BFBFBF")
CAJA = Border(left=LINEA, right=LINEA, top=LINEA, bottom=LINEA)
CENTRO = Alignment(horizontal="center", vertical="center", wrap_text=True)
AJUSTE = Alignment(wrap_text=True, vertical="top")
USD = '"$"#,##0.00'
USD4 = '"$"#,##0.0000'
NUM = '#,##0'

EST, TAR = "Estimación", "Tarifas"
R0, NROWS = 13, 100                 # filas de topics
R1 = R0 + NROWS - 1                 # 112
RT = R1 + 1                         # fila de totales
D0, D1 = 5, 7                       # filas de destinos en Tarifas
HORAS, COMPACTION = f"{TAR}!$B$11", f"{TAR}!$B$12"
DESTINO, MESES, P_HORA, P_GB = "$B$5", "$B$6", "$B$7", "$B$8"

wb = Workbook()
wb.calculation.fullCalcOnLoad = True


def celda(ws, ref, valor, fill=None, font=None, fmt=None, align=None, borde=True):
    c = ws[ref]
    c.value = valor
    if fill:
        c.fill = fill
    if font:
        c.font = font
    if fmt:
        c.number_format = fmt
    if align:
        c.alignment = align
    if borde:
        c.border = CAJA
    return c


def encabezado(ws, rango, texto):
    ws.merge_cells(rango)
    c = ws[rango.split(":")[0]]
    c.value, c.fill, c.font, c.alignment = texto, AZUL, BLANCO_B, Alignment(vertical="center")


def lista(origen):
    d = DataValidation(type="list", formula1=origen, allow_blank=True, showErrorMessage=True)
    d.error = "Elige un valor de la lista."
    return d


def numero(tipo, op, a, b=None, err="Ingresa un número mayor o igual a 0."):
    d = DataValidation(type=tipo, operator=op, formula1=str(a), formula2=None if b is None else str(b),
                       allow_blank=True, showErrorMessage=True)
    d.error = err
    return d


# =====================================================================
# Estimación
# =====================================================================
ws = wb.active
ws.title = EST
ws.sheet_properties.tabColor = "F1C40F"
ws["A1"] = "Estimación de costo de Tableflow"
ws["A1"].font = TITULO
ws["A2"] = ("Llena solo las celdas amarillas. El resultado se calcula solo. "
            "Precios del contrato con Confluent, vigente del 24-jul-2026 al 23-jul-2029. "
            "Solo incluye el cobro de Tableflow.")
ws.merge_cells("A2:I2")
ws["A2"].alignment = AJUSTE
ws.row_dimensions[2].height = 30

g = OVR.get("generales", {})
encabezado(ws, "A4:C4", "1. Datos generales")
celda(ws, "A5", "Destino de las tablas")
celda(ws, "B5", g.get("destino", "Azure - ADLS Gen2"), AMARILLO)
ws.merge_cells("B5:C5")
celda(ws, "A6", "Meses a estimar")
celda(ws, "B6", g.get("meses", 12), AMARILLO, fmt=NUM)
celda(ws, "C6", "Hasta jul-2029", GRIS)
celda(ws, "A7", "Precio por topic por hora")
celda(ws, "B7", f"=IFERROR(INDEX({TAR}!$C${D0}:$C${D1},MATCH({DESTINO},{TAR}!$A${D0}:$A${D1},0)),0)", GRIS, fmt=USD4)
celda(ws, "C7", "Contrato", GRIS)
celda(ws, "A8", "Precio por GB procesado")
celda(ws, "B8", f"=IFERROR(INDEX({TAR}!$D${D0}:$D${D1},MATCH({DESTINO},{TAR}!$A${D0}:$A${D1},0)),0)", GRIS, fmt=USD4)
celda(ws, "C8", "Contrato", GRIS)
celda(ws, "A9", "Cluster de origen")
celda(ws, "B9", "Dedicated", GRIS)
ws.merge_cells("B9:C9")

encabezado(ws, "E4:H4", "2. Resultado (USD)")
filas_res = [
    (5, "Topics incluidos", f"=COUNTA(A{R0}:A{R1})", NUM),
    (6, "Primer mes (incluye la carga inicial)", f"=SUM(F{R0}:F{R1})", USD),
    (7, "Cada mes siguiente", f"=SUM(G{R0}:G{R1})", USD),
    (8, f'="Total "&{MESES}&" meses"', f"=SUM(H{R0}:H{R1})", USD),
    (9, "Estado", (f'=IF(B7=0,"Elige un destino de la lista",IF(H5=0,"Agrega al menos un topic",'
                   f'IF(COUNTIF(I{R0}:I{R1},"Falta*")>0,"Revisa la columna Aviso","OK")))'), None),
]
for r, etiqueta, formula, fmt in filas_res:
    ws.merge_cells(f"E{r}:G{r}")
    celda(ws, f"E{r}", etiqueta, font=NEGRITA)
    for col in "FG":
        ws[f"{col}{r}"].border = CAJA
    celda(ws, f"H{r}", formula, VERDE, GRANDE if fmt == USD else NEGRITA, fmt, Alignment(horizontal="right"))

encabezado(ws, "A11:I11", "3. Topics (un topic por fila)")
cabeceras = ["Topic", "GB que el topic tiene hoy", "GB nuevos por mes", "¿Actualiza registros? (SI/NO)",
             "GB de índice por mes (solo si actualiza)", "Costo primer mes", "Costo cada mes siguiente",
             "Costo total del periodo", "Aviso"]
for i, t in enumerate(cabeceras):
    c = ws.cell(row=12, column=1 + i, value=t)
    c.fill, c.font, c.border, c.alignment = (AMARILLO if i < 5 else GRIS), NEGRITA, CAJA, CENTRO
ws.row_dimensions[12].height = 45

topics = OVR.get("topics", None) if "topics" in OVR else [
    ["azc-peve-transaction", 500, 2000, "NO", None],
    ["topic-ejemplo-2", 120, 800, "SI", 40],
    ["topic-ejemplo-3", 20, 50, "NO", None],
    ["topic-ejemplo-4", 0, 300, "NO", None],
]
for i in range(NROWS):
    r = R0 + i
    fila = topics[i] if i < len(topics) else [None] * 5
    for j, v in enumerate(fila):
        c = ws.cell(row=r, column=1 + j, value=v)
        c.fill, c.border = AMARILLO, CAJA
        if j in (1, 2, 4):
            c.number_format = NUM
    indice = f'IF(D{r}="SI",E{r},0)*{P_GB}'
    formulas_fila = {
        "F": f'=IF(A{r}="","",{P_HORA}*{HORAS}+(B{r}+C{r}*(1+{COMPACTION}))*{P_GB}+{indice})',
        "G": f'=IF(A{r}="","",{P_HORA}*{HORAS}+C{r}*(1+{COMPACTION})*{P_GB}+{indice})',
        "H": f'=IF(A{r}="","",F{r}+({MESES}-1)*G{r})',
        "I": (f'=IF(A{r}="","",IF(AND(B{r}="",C{r}=""),"Faltan los GB",'
              f'IF(AND(D{r}="SI",E{r}=""),"Falta el GB de índice","")))'),
    }
    for col, f in formulas_fila.items():
        c = ws[f"{col}{r}"]
        c.value, c.fill, c.border = f, GRIS, CAJA
        if col != "I":
            c.number_format = USD

celda(ws, f"A{RT}", "TOTAL", VERDE, NEGRITA)
for col in "BCDE":
    ws[f"{col}{RT}"].fill, ws[f"{col}{RT}"].border = VERDE, CAJA
for col in "FGH":
    celda(ws, f"{col}{RT}", f"=SUM({col}{R0}:{col}{R1})", VERDE, NEGRITA, USD)
ws[f"I{RT}"].fill, ws[f"I{RT}"].border = VERDE, CAJA

for d, rango in (
    (lista("LISTA_DESTINO"), "B5"),
    (numero("whole", "between", 1, 120, "Ingresa meses entre 1 y 120."), "B6"),
    (lista('"NO,SI"'), f"D{R0}:D{R1}"),
    (numero("decimal", "greaterThanOrEqual", 0), f"B{R0}:C{R1}"),
    (numero("decimal", "greaterThanOrEqual", 0), f"E{R0}:E{R1}"),
):
    d.add(rango)
    ws.add_data_validation(d)

naranja = PatternFill("solid", bgColor="FAD7A0", fgColor="FAD7A0")
verde_cf = PatternFill("solid", bgColor="ABEBC6", fgColor="ABEBC6")
ws.conditional_formatting.add("H9", FormulaRule(formula=['H9="OK"'], fill=verde_cf))
ws.conditional_formatting.add("H9", FormulaRule(formula=['H9<>"OK"'], fill=naranja))
ws.conditional_formatting.add(f"I{R0}:I{R1}", FormulaRule(formula=[f"LEN(I{R0})>0"], fill=naranja))

for col, w in zip("ABCDEFGHI", (30, 16, 16, 16, 20, 16, 16, 18, 22)):
    ws.column_dimensions[col].width = w
ws.freeze_panes = f"B{R0}"

# =====================================================================
# Tarifas (contrato y supuestos)
# =====================================================================
wt = wb.create_sheet(TAR)
wt.sheet_properties.tabColor = "7F8C8D"
wt["A1"] = "Tarifas y supuestos (no modificar)"
wt["A1"].font = TITULO
wt["A2"] = ("Contrato con Confluent, tabla 9 de Tableflow. Vigente del 24-jul-2026 al 23-jul-2029. "
            "Mismo precio en las tres nubes y en cualquier región. Sin descuento por cantidad de topics.")
wt.merge_cells("A2:D2")
wt["A2"].alignment = AJUSTE
wt.row_dimensions[2].height = 30

hdr = ["Destino de las tablas", "Nube del cluster", "USD por topic por hora", "USD por GB procesado"]
for i, t in enumerate(hdr):
    c = wt.cell(row=4, column=1 + i, value=t)
    c.fill, c.font, c.border, c.alignment = AZUL, BLANCO_B, CAJA, CENTRO
tarifas = OVR.get("tarifas", None) if "tarifas" in OVR else [
    ["Azure - ADLS Gen2", "Azure", 0.10, 0.04],
    ["AWS - S3", "AWS", 0.10, 0.04],
    ["Google Cloud - GCS", "Google Cloud", 0.10, 0.04],
]
for i, fila in enumerate(tarifas):
    for j, v in enumerate(fila):
        c = wt.cell(row=D0 + i, column=1 + j, value=v)
        c.fill, c.border = GRIS, CAJA
        if j >= 2:
            c.number_format = USD4

encabezado(wt, "A10:D10", "Supuestos")
supuestos = [
    (11, "Horas por mes", 730, NUM, "Tableflow activo 24x7. Una hora parcial se cobra completa."),
    (12, "Factor de compaction", 1.0, "0.0", "GB extra que se leen por cada GB nuevo. Supuesto hasta medirlo en un piloto."),
    (13, "Índice (actualiza registros)", "Mismo precio por GB", None, "Solo si el topic actualiza registros (upsert)."),
]
for r, k, v, fmt, nota in supuestos:
    celda(wt, f"A{r}", k, font=NEGRITA)
    celda(wt, f"B{r}", v, GRIS, fmt=fmt)
    celda(wt, f"C{r}", nota, align=AJUSTE)
    wt.merge_cells(f"C{r}:D{r}")

encabezado(wt, "A15:D15", "Qué incluye la estimación")
notas = [
    "Incluye: el cobro de Tableflow de Confluent (topic por hora y GB procesado).",
    "El primer mes incluye la carga inicial: Tableflow lee una vez los GB que el topic ya tiene.",
    "No incluye: los topics y Kafka (ya existen), el storage del destino (ADLS, S3 o GCS), egress, soporte ni impuestos.",
    "Si cambia el contrato, regenerar este archivo con calculadora/generar.py.",
]
for i, t in enumerate(notas):
    wt.cell(row=16 + i, column=1, value=t)
    wt.merge_cells(f"A{16 + i}:D{16 + i}")
for col, w in zip("ABCD", (30, 22, 24, 40)):
    wt.column_dimensions[col].width = w
# Seleccion permitida (selectLockedCells/selectUnlockedCells en False); solo se bloquea la edicion.
wt.protection.sheet = True

wb.defined_names.add(DefinedName("LISTA_DESTINO", attr_text=f"{TAR}!$A${D0}:$A${D1}"))
wb.save(OUT)
print("OK", OUT, wb.sheetnames)
