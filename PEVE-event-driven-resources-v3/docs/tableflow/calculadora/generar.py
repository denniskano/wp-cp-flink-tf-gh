"""Generar desde cero el Excel distribuido. Ejecutar con Python 3 y XlsxWriter."""
from pathlib import Path

import xlsxwriter

DESTINO = Path(__file__).resolve().parents[1] / "Tableflow-cost-calculator.xlsx"
PERFILES = ("Ejemplo · Azure East US 2", "azure_eu2_kafka01 · East US 2", "Otro clúster / región · contrato")
FORMATOS = ("Iceberg", "Delta", "Iceberg + Delta")
MODOS = ("Append", "Upsert")


def generar(destino=DESTINO):
    with xlsxwriter.Workbook(destino) as libro:
        hoja = libro.add_worksheet("Estimación")
        tarifas = libro.add_worksheet("Tarifas")
        titulo = libro.add_format(dict(bold=True, bg_color="#19344D", font_color="white", font_size=16))
        cab = libro.add_format(dict(bold=True, bg_color="#27635D", font_color="white"))
        entrada = libro.add_format(dict(bg_color="#FFF2C6", font_color="#503B00", locked=False))
        dinero = libro.add_format(dict(num_format='"$"#,##0.00', bg_color="#E2EFF4", bold=True))
        precio = libro.add_format(dict(num_format='0.0000##', bg_color="#FFF2C6", locked=False))
        salida = libro.add_format(dict(bg_color="#E2EFF4", bold=True))
        for s in (hoja, tarifas):
            s.hide_gridlines(2)
            s.protect()  # Sin contraseña: evita sobrescribir fórmulas por accidente.
            s.set_default_row(21)
            s.fit_to_pages(1, 1)
            s.set_landscape()
        hoja.set_column("A:A", 38)
        hoja.set_column("B:B", 37)
        hoja.set_column("C:C", 23)
        hoja.set_column("D:D", 61)
        hoja.merge_range("A1:D1", "Tableflow   /   Estimación de cargos en USD", titulo)
        hoja.merge_range("A2:D2", "Amarillo: selecciona o escribe.   Azul: resultado protegido.   El ejemplo no es una cotización.", None)
        tarifas.set_column("A:A", 38)
        tarifas.set_column("B:D", 24)
        tarifas.merge_range("A1:D1", "Precios unitarios   /   USD", titulo)
        tarifas.merge_range("A2:D2", "Usa el precio efectivo de tu contrato para el clúster, región y volumen elegidos.", None)
        tarifas.write_row("A4", ["Perfil de clúster / región", "USD / topic-hora", "USD / GiB de datos", "USD / GiB de índice"], cab)
        for i, perfil in enumerate(PERFILES, 5):
            tarifas.write(f"A{i}", perfil)
            for col, valor in zip("BCD", (.10, .04, .04)):
                if i == 5:
                    tarifas.write_number(f"{col}{i}", valor)  # Solo ejemplo; no es precio de lista.
                else:
                    tarifas.write_blank(f"{col}{i}", None, precio)
        tarifas.merge_range("A9:D9", "Fila 5: ejemplo ilustrativo fijo. Filas 6 y 7: completa las tarifas de tu cotización.", None)
        tarifas.merge_range("A10:D10", "Cero significa tarifa gratuita confirmada; una tarifa necesaria en blanco impide calcular.", None)
        libro.define_name("Perfiles", "=Tarifas!$A$5:$A$7")

        def validar(s, rango, **regla):
            s.data_validation(rango, dict(ignore_blank=False, error_type="stop",
                                          error_title="Dato no válido", error_message="Revisa el valor indicado.",
                                          **regla))

        validar(tarifas, "B6:D7", validate="decimal", criteria=">=", value=0)
        for fila, etiqueta, opciones, predeterminado in (
            (4, "Perfil de clúster / región", "=Perfiles", PERFILES[0]),
            (5, "Modo de escritura", list(MODOS), MODOS[0]),
            (6, "Formato de tabla", list(FORMATOS), FORMATOS[0]),
        ):
            hoja.write(f"A{fila}", etiqueta)
            hoja.write(f"B{fila}", predeterminado, entrada)
            validar(hoja, f"B{fila}", validate="list", source=opciones)
        hoja.write("D4", "Selecciona un perfil; sus precios están en Tarifas.")
        hoja.write("D5", "Solo Upsert factura GiB de índice.")
        hoja.write("D6", "Elegir ambos formatos no duplica el cargo.")

        hoja.write_row("A8", ["Consumo agregado", "Primer mes", "Mes estable", "Qué ingresar"], cab)
        for fila, (etiqueta, inicial, estable, nota) in enumerate((
            ("Topics habilitados", 1, 1, "Cantidad de topics con el mismo horario."),
            ("Horas habilitadas por topic", 730, 730, "Horas facturables del período, de 0 a 744."),
            ("Datos procesados (GiB)", 100, 50, "Todos los topics, incluida compactación. Sin backfill ni índice."),
            ("Backfill inicial (GiB)", 40, 0, "Lectura inicial adicional, solo en el primer mes."),
            ("Índice procesado (GiB)", 0, 0, "Total de todos los topics; se ignora en Append."),
        ), 9):
            hoja.write(f"A{fila}", etiqueta)
            for col, valor in (("B", inicial), ("C", estable)):
                if fila == 12 and col == "C":
                    hoja.write_number("C12", 0, salida)
                    continue
                hoja.write_number(f"{col}{fila}", valor, entrada)
                regla = dict(validate="decimal", criteria=">=", value=0)
                if fila == 9:
                    regla = dict(validate="integer", criteria=">=", value=1)
                if fila == 10:
                    regla = dict(validate="integer", criteria="between", minimum=0, maximum=744)
                validar(hoja, f"{col}{fila}", **regla)
            hoja.write(f"D{fila}", nota)

        # Validar también al recalcular: Excel puede omitir la validación al pegar
        # o borrar celdas. COUNT distingue una tarifa vacía de un cero contractual.
        pos = "MATCH(B4,Perfiles,0)"
        necesarios = [f"INDEX(Tarifas!{col}$5:{col}$7,{pos})" for col in "BCD"]
        def tarifa_ok(ref):
            return f"AND(COUNT({ref})=1,{ref}>=0)"
        controles = ["SUMPRODUCT(--(Perfiles=B4))=1", 'OR(B5="Append",B5="Upsert")',
                     'OR(B6="Iceberg",B6="Delta",B6="Iceberg + Delta")',
                     *[tarifa_ok(ref) for ref in necesarios[:2]],
                     f'OR(B5="Append",{tarifa_ok(necesarios[2])})']
        for col in "BC":
            controles += [f"COUNT({col}9:{col}12)=4", f"MIN({col}9:{col}12)>=0",
                          f"{col}9>=1", f"INT({col}9)={col}9", f"INT({col}10)={col}10",
                          f"{col}10<=744", f'OR(B5="Append",AND(COUNT({col}13)=1,{col}13>=0))']
        hoja.write("A15", "Estado")
        hoja.merge_range("B15:D15", "", salida)
        hoja.write_formula("B15", '=IF(IFERROR(AND('+','.join(controles)+
                           '),FALSE),"Listo","Revisa entradas y tarifas del perfil seleccionado")', salida, "Listo")
        hoja.write_row("A17", ["Cargos de Tableflow (USD)", "Primer mes", "Mes estable", "Base del cálculo"], cab)
        for fila, etiqueta, nota in (
            (18, "Topics habilitados", "Topics × horas × tarifa por topic-hora."),
            (19, "Materialización y compactación", "(Datos procesados + backfill) × tarifa por GiB."),
            (20, "Índice de upsert", "GiB de índice × tarifa de índice; cero en Append."),
            (21, "TOTAL ESTIMADO", "Suma de los tres cargos, sin descuentos adicionales."),
        ):
            hoja.write(f"A{fila}", etiqueta, cab if fila == 21 else None)
            hoja.write(f"D{fila}", nota)
        for col, cache in (("B", (73, 5.6, 0, 78.6)), ("C", (73, 2, 0, 75))):
            lookup = lambda n: f"VLOOKUP($B$4,Tarifas!$A$5:$D$7,{n},FALSE)"
            for fila, formula, valor in zip(range(18, 22), (
                f"{col}9*{col}10*{lookup(2)}",
                f"({col}11+{col}12)*{lookup(3)}",
                f'IF($B$5="Upsert",{col}13*{lookup(4)},0)',
                f"SUM({col}18:{col}20)",
            ), cache):
                hoja.write_formula(f"{col}{fila}", f'=IF($B$15="Listo",{formula},"")', dinero, valor)
        hoja.merge_range("A23:D23", "Alcance: solo Tableflow BYOS. No incluye almacenamiento, transacciones del lake, Kafka base, impuestos ni cómputo de consulta.", None)
        hoja.set_selection("B4")


if __name__ == "__main__":
    generar()
