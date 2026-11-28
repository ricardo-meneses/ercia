"""Propone tipo de dato, código, longitud y obligatoriedad de cada campo extraído.

Uso: python3 -I proponer_tipos.py <campos_anexos.csv> <salida_dir>
Genera:
  - campos_tipos_propuestos.csv   un renglón por campo final (columnas de "marcar X" ya agrupadas)
  - dominios_propuestos.csv       un renglón por valor de cada dominio propuesto
  - resumen_tipos_propuestos.md   conteos por tipo y confianza, y lista de revisión prioritaria

Es una PROPUESTA para revisión del PO/DBA. Nada se carga a BD desde aquí.
"""
import csv
import os
import re
import sys
import unicodedata
from collections import Counter, OrderedDict

# Grupos de columnas "marca con X" que se convierten en un solo campo de catálogo.
# padre (normalizado) -> (codigo_dominio, nombre_dominio)
# padre normalizado -> (codigo_dominio, nombre_dominio, etiqueta del campo resultante o None = el padre)
PADRES_CATALOGO = {
    "ESTADO FISICO": ("ESTADO_FISICO", "Estado físico", None),
    "CONTRATACION": ("TIPO_CONTRATACION", "Tipo de contratación", None),
    "PERSONA": ("TIPO_PERSONA", "Tipo de persona", None),
    "SI": ("SI_NO", "Sí / No", None),
    "EXISTE": ("SI_NO", "Sí / No", None),
    "TIPO DE SESION": ("TIPO_SESION", "Tipo de sesión", None),
    "TIPO DE DOCUMENTO": (None, None, None),          # el dominio se nombra por anexo (sus valores difieren)
    "TIPO DE FIRMA": ("TIPO_FIRMA", "Tipo de firma", None),
    "GASTO": ("TIPO_GASTO", "Tipo de gasto", "TIPO DE GASTO"),
    'MARCAR UNA "X" EL TIPO DE CONTRATO': ("TIPO_CONTRATO", "Tipo de contrato", "TIPO DE CONTRATO"),
    'MARCAR CON UNA "X"': ("TIPO_BIEN_SERVICIO", "Tipo de bien o servicio", "TIPO DE BIEN O SERVICIO"),
}
# Dominios con los mismos valores se unifican con este código canónico.
CANONICOS = {
    frozenset({"NO", "SI", "NO APLICA"}): ("SI_NO_NA", "Sí / No / No aplica"),
    frozenset({"NORMAL", "SEGUIMIENTO", "ATENCION INMEDIATA", "CONOCIMIENTO", "EVALUACION", "DECISION", "URGENTE", "OTRO (OBSERVACIONES)"}):
        ("PRIORIDAD_ATENCION", "Prioridad de atención"),
}
# Columnas sueltas consecutivas que forman un catálogo sin padre explícito.
CONJUNTOS_SUELTOS = [
    ({"EXCELENTE", "BUENO", "REGULAR", "MALO", "SINIESTRADO", "INSERVIBLE", "OTRO"}, "ESTADO_FISICO", "Estado físico", "estado_fisico", "ESTADO FÍSICO"),
    ({"ORDINARIA", "EXTRAORDINARIA", "SOLEMNE"}, "TIPO_SESION", "Tipo de sesión", "tipo_sesion", "TIPO DE SESIÓN"),
    ({"ATENDIDO", "EN PROCESO", "PENDIENTE"}, "ESTATUS_ATENCION", "Estatus de atención", "estatus_atencion", "ESTATUS"),
]

R = lambda p: re.compile(p, re.I)
REGLAS = [
    # (nombre_regla, patrón, tipo, longitud, confianza)
    ("rfc", R(r"\bR\.?\s?F\.?\s?C\b"), "RFC", 13, "ALTA"),
    ("curp", R(r"\bCURP\b"), "CURP", 18, "ALTA"),
    ("importe_con_letra", R(r"CON LETRA"), "TEXTO", 300, "ALTA"),
    ("fecha", R(r"\bFECHA\b"), "FECHA", None, "ALTA"),
    ("porcentaje", R(r"PORCENTAJE|%"), "DECIMAL", None, "MEDIA"),
    ("antiguedad_monto", R(r"^A \d+ D[IÍ]AS$|M[AÁ]S DE \d+ D[IÍ]AS"), "MONEDA", None, "MEDIA"),
    ("estatus", R(r"^ESTATUS|ESTADO QUE GUARDA|SITUACI[OÓ]N ACTUAL"), "TEXTO", 100, "MEDIA"),
    ("monto", R(r"IMPORTE|MONTO|SALDO|VALOR (DE ADQUISICI|CATASTRAL|EN LIBROS|COMERCIAL)|COSTO|PRECIO|PERCEPCI|DEDUCCI|SUELDO|"
                r"DEVENGADO|PAGADO|COMPROMETIDO|EJERCIDO|PRESUPUEST|AUTORIZADO|MODIFICADO|RECAUDADO|ESTIMADO|ADEUDO TOTAL"), "MONEDA", None, "ALTA"),
    ("anio", R(r"^A\s*Ñ\s*O$|\bEJERCICIO\b"), "ENTERO", None, "MEDIA"),
    ("identificador", R(r"FOLIO|CUENTA|CLAVE|C[OÓ]DIGO|C[OÓ]DIFICACI|P[OÓ]LIZA|CONTRATO\b|FACTURA|SERIE|PLACA|INVENTARIO|EXPEDIENTE|"
                        r"ESCRITURA|PLAZA|N[UÚ]MERO DE (LA )?OBRA|CHEQUE|RECIBO|REGISTRO|LICITACI|OFICIO|PARTIDA|CLASIFICADOR"), "TEXTO", 60, "MEDIA"),
    ("conteo", R(r"N[UÚ]M(\.|ERO)? (TOTAL )?DE (LEGAJOS|DISPOSITIVOS|FOJAS|DOCUMENTOS|CONTRATOS|BASES|EXPEDIENTES|SESI)|^N[OÚU]\.? DE |"
                 r"CANTIDAD|LEGAJOS$|FOJAS"), "ENTERO", None, "ALTA"),
    ("booleano", R(r"^REQUIERE|CON COSTO$|^S[IÍ] / NO$"), "BOOLEANO", None, "MEDIA"),
    ("consecutivo", R(r"^(N[UÚ]MERO|NO\.?|N[UÚ]M\.?|CONSECUTIVO)$"), "ENTERO", None, "BAJA"),
    ("texto_largo", R(r"OBSERVACI|DESCRIPCI|CONCEPTO|ASUNTO|COMENTARIO|FUNCIONES|OBJETO|JUSTIFICACI|SITUACI|ACCIONES"), "TEXTO", 1000, "ALTA"),
    ("nombre", R(r"NOMBRE|RESPONSABLE|RESGUARDANTE|BENEFICIARI|CONTRATISTA|PROVEEDOR|INSTITUCI[OÓ]N|BANCO"), "TEXTO", 200, "ALTA"),
    ("ubicacion", R(r"UBICACI|DOMICILIO|LUGAR|LOCALIDAD|DIRECCI"), "TEXTO", 300, "ALTA"),
]
OPCIONALES = R(r"OBSERVACI|COMENTARIO|NOTAS?$")


def sin_acentos(s):
    return "".join(c for c in unicodedata.normalize("NFD", s) if unicodedata.category(c) != "Mn")


def norm_up(s):
    return re.sub(r"\s+", " ", sin_acentos(s).upper()).strip(" :")


def a_codigo(etiqueta):
    s = sin_acentos(etiqueta).lower()
    s = re.sub(r"^\([a-z]\)\s*", "", s)          # '(c) documento...' -> 'documento...'
    s = re.sub(r"\(.*?\)", " ", s)
    stop = {"de", "del", "la", "las", "los", "el", "o", "y", "en", "a", "para", "por", "que", "su", "al", "se", "con"}
    tokens = [t for t in re.split(r"[^a-z0-9]+", s) if t and t not in stop]
    return ("_".join(tokens) or "campo")[:60].rstrip("_")


def clasificar(etiqueta):
    e = norm_up(etiqueta)
    hijo = e.split(" / ")[-1]
    for nombre, pat, tipo, longitud, conf in REGLAS:
        if pat.search(hijo) or (nombre in ("fecha", "monto", "rfc", "curp") and pat.search(e)):
            return tipo, longitud, nombre, conf
    return "TEXTO", 300, "default", "BAJA"


def agrupar(campos):
    """Une columnas de 'marcar X' consecutivas en un solo campo de catálogo."""
    salida, i = [], 0
    while i < len(campos):
        c = campos[i]
        e = norm_up(c["campo"])
        padre = e.split(" / ")[0] if " / " in e else None
        # 1) grupo con padre conocido: 'ESTADO FÍSICO / BUENO', 'CONTRATACIÓN / BASE', ...
        if padre in PADRES_CATALOGO and c.get("tipo") != "catalogo":
            j, valores = i, []
            while j < len(campos) and norm_up(campos[j]["campo"]).split(" / ")[0] == padre and " / " in norm_up(campos[j]["campo"]):
                valores.append(campos[j]["campo"].split(" / ", 1)[1].strip())
                j += 1
            if len(valores) >= 2:
                cod, nom, etiqueta = PADRES_CATALOGO[padre]
                if cod == "SI_NO":
                    valores = ["SÍ", "NO"]
                salida.append({**c, "campo": etiqueta or c["campo"].split(" / ")[0].strip(), "tipo": "catalogo_x",
                               "dominio": "; ".join(valores), "dominio_codigo": cod or "", "dominio_nombre": nom or ""})
                i = j
                continue
        # 2) conjunto suelto: 'BUENO', 'REGULAR', 'MALO' consecutivos
        agrupado = False
        for conjunto, cod, nom, _codigo, etiqueta in CONJUNTOS_SUELTOS:
            if e in conjunto:
                j, valores = i, []
                while j < len(campos) and norm_up(campos[j]["campo"]) in conjunto:
                    valores.append(campos[j]["campo"].strip())
                    j += 1
                if len(valores) >= 2:
                    salida.append({**c, "campo": etiqueta, "tipo": "catalogo_x", "dominio": "; ".join(valores),
                                   "dominio_codigo": cod, "dominio_nombre": nom})
                    i, agrupado = j, True
                break
        if agrupado:
            continue
        salida.append(c)
        i += 1
    return salida


def main():
    src, out = sys.argv[1], sys.argv[2]
    os.makedirs(out, exist_ok=True)
    rows = list(csv.DictReader(open(src, encoding="utf-8")))
    por_hoja = OrderedDict()
    for r in rows:
        por_hoja.setdefault((r["codigo_anexo"], r["hoja"]), []).append(r)

    finales, dominios, dom_vistos, firmas = [], [], set(), {}
    for (anexo, hoja), campos in por_hoja.items():
        usados = Counter()
        for orden, c in enumerate(agrupar(campos), 1):
            etiqueta = c["campo"]
            if c.get("tipo") in ("catalogo", "catalogo_x"):
                tipo, longitud, regla, conf = "CATALOGO", None, ("lista_desplegable" if c["tipo"] == "catalogo" else "columnas_marcar_x"), "ALTA"
                valores = [v.strip() for v in c["dominio"].split(";") if v.strip()]
                firma = frozenset(norm_up(v) for v in valores)
                dom_cod = c.get("dominio_codigo") or a_codigo(etiqueta).upper()[:50]
                dom_nom = c.get("dominio_nombre") or etiqueta.title()
                if firma in CANONICOS:
                    dom_cod, dom_nom = CANONICOS[firma]
                elif firma in firmas:
                    dom_cod, dom_nom = firmas[firma]
                elif dom_cod in dom_vistos:
                    dom_cod = f"{dom_cod}_{anexo.replace('.', '_').upper()}"
                    dom_nom = f"{dom_nom} ({anexo})"
                firmas.setdefault(firma, (dom_cod, dom_nom))
                if dom_cod not in dom_vistos:
                    dom_vistos.add(dom_cod)
                    for k, v in enumerate(valores, 1):
                        dominios.append({"dominio_codigo": dom_cod, "dominio_nombre": dom_nom, "orden": k,
                                         "valor_codigo": a_codigo(v).upper() or f"V{k}", "etiqueta": v})
            else:
                tipo, longitud, regla, conf = clasificar(etiqueta)
                dom_cod, valores = "", []
            codigo = a_codigo(etiqueta)
            usados[codigo] += 1
            if usados[codigo] > 1:
                codigo = f"{codigo[:56]}_{usados[codigo]}"
            finales.append({
                "codigo_anexo": anexo, "hoja": hoja, "orden": orden, "etiqueta": etiqueta,
                "codigo_propuesto": codigo, "tipo_dato_propuesto": tipo,
                "longitud_max_propuesta": longitud or "",
                "obligatorio_propuesto": 0 if OPCIONALES.search(norm_up(etiqueta)) else 1,
                "dominio_codigo": dom_cod, "dominio_valores": "; ".join(valores),
                "regla": regla, "confianza": conf,
            })

    with open(os.path.join(out, "campos_tipos_propuestos.csv"), "w", newline="", encoding="utf-8") as fh:
        w = csv.DictWriter(fh, fieldnames=list(finales[0].keys()))
        w.writeheader()
        w.writerows(finales)
    with open(os.path.join(out, "dominios_propuestos.csv"), "w", newline="", encoding="utf-8") as fh:
        w = csv.DictWriter(fh, fieldnames=["dominio_codigo", "dominio_nombre", "orden", "valor_codigo", "etiqueta"])
        w.writeheader()
        w.writerows(dominios)

    por_tipo = Counter(f["tipo_dato_propuesto"] for f in finales)
    por_conf = Counter(f["confianza"] for f in finales)
    baja = [f for f in finales if f["confianza"] == "BAJA"]
    md = ["# Resumen — tipos de dato propuestos (anexos ASE Puebla 2024)\n",
          "Propuesta automática para revisión del PO/DBA. Editar `campos_tipos_propuestos.csv` directamente.\n",
          f"- Campos de origen: {len(rows)}",
          f"- Campos finales (columnas de \"marcar X\" agrupadas en catálogos): {len(finales)}",
          f"- Dominios propuestos: {len(dom_vistos)}\n",
          "## Por tipo\n", "| Tipo | Campos |", "| --- | --- |"]
    md += [f"| {t} | {n} |" for t, n in por_tipo.most_common()]
    md += ["\n## Por confianza\n", "| Confianza | Campos | Qué revisar |", "| --- | --- | --- |",
           f"| ALTA | {por_conf['ALTA']} | Muestreo |",
           f"| MEDIA | {por_conf['MEDIA']} | Revisar: identificadores (texto vs número), porcentajes, booleanos |",
           f"| BAJA | {por_conf['BAJA']} | Revisar uno por uno (lista abajo) |",
           "\n## Revisión prioritaria (confianza BAJA)\n", "| Anexo | Etiqueta | Propuesta |", "| --- | --- | --- |"]
    md += [f"| {f['codigo_anexo']} | {f['etiqueta'][:80]} | {f['tipo_dato_propuesto']} |" for f in baja]
    with open(os.path.join(out, "resumen_tipos_propuestos.md"), "w", encoding="utf-8") as fh:
        fh.write("\n".join(md) + "\n")
    print(f"origen={len(rows)} finales={len(finales)} dominios={len(dom_vistos)} tipos={dict(por_tipo)} conf={dict(por_conf)}")


if __name__ == "__main__":
    main()
