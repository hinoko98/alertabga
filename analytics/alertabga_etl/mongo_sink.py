"""Escritura a MongoDB con pymongo (sin el conector Spark–Mongo, para no atarse a versiones de Scala)."""

from datetime import UTC, date, datetime, time, timedelta, timezone
from typing import Any

from pyspark.sql import DataFrame

LOTE = 1000


def escribir_agregados(db: Any, df: DataFrame, *, fuente: str, tipo_fuente: str, periodo: str) -> int:
    """Reemplaza los agregados de `fuente` (idempotente). Los agregados son pequeños: se recogen en el driver."""
    generado = datetime.now(UTC)
    docs = [
        {**r.asDict(), "fuente": fuente, "tipo_fuente": tipo_fuente, "periodo": periodo, "generado_en": generado}
        for r in df.collect()
    ]
    db.crime_aggregates.delete_many({"fuente": fuente})
    if docs:
        db.crime_aggregates.insert_many(docs)
    return len(docs)


def escribir_registros(db: Any, df: DataFrame, *, fuente: str, periodo: str) -> int:
    """Registros georreferenciados limpios → historical_crimes, con GeoJSON Point [lon, lat]."""
    db.historical_crimes.delete_many({"fuente": fuente})
    total, lote = 0, []
    for r in df.toLocalIterator():
        d = r.asDict()
        d["location"] = {"type": "Point", "coordinates": [d.pop("lon"), d.pop("lat")]}
        d.update(fuente=fuente, periodo=periodo)
        lote.append(d)
        if len(lote) >= LOTE:
            db.historical_crimes.insert_many(lote)
            total, lote = total + len(lote), []
    if lote:
        db.historical_crimes.insert_many(lote)
        total += len(lote)
    return total


ORIGEN_HISTORICO = "HISTORICO_OFICIAL"
_BOGOTA = timezone(timedelta(hours=-5))


def documento_incidente_historico(d: dict, *, fuente: str) -> dict:
    """Fila limpia de 75fz-q98y → documento de `incidents` (cerrado, solo lectura en el panel).

    La fuente no trae hora: se fija el mediodía de Bogotá y se marca `hora_conocida = False` para que las
    estadísticas por hora no lo usen. Nada se inventa: prioridad y asignación quedan vacías.
    """
    d = dict(d)
    try:
        dia = date(d["anio"], d["mes"] or 1, d["dia"] or 1)
        fecha_exacta = bool(d["mes"] and d["dia"])
    except (TypeError, ValueError):
        dia, fecha_exacta = date(d.get("anio") or 2010, 1, 1), False
    ocurrido = datetime.combine(dia, time(12), _BOGOTA).astimezone(UTC)
    lat, lon = d.pop("lat"), d.pop("lon")
    sin = "SIN INFORMACION"
    partes = []
    if d.get("barrio") and d["barrio"] != sin:
        partes.append(f"Barrio {d['barrio'].title()}")
    if d.get("comuna") and d["comuna"] != sin:
        partes.append(f"Comuna {d['comuna'].title()}")
    return {
        "_id": f"hist-75fz-{d['orden']}",
        "radicado": f"HIST-{dia.year}-{d['orden']:06d}",
        "source": ORIGEN_HISTORICO,
        "historical": True,
        "category_id": None,
        "category_name": (d.get("conducta") or sin).capitalize(),
        "description": (d.get("descripcion_conducta") or sin).capitalize(),
        "additional_info": None,
        "occurred_at": ocurrido,
        "received_at": ocurrido,
        "updated_at": ocurrido,
        "hora_conocida": False,
        "fecha_exacta": fecha_exacta,
        "location": {"type": "Point", "coordinates": [lon, lat]} if lat is not None and lon is not None else None,
        "accuracy_m": None,
        "location_manual": False,
        "address_text": " · ".join(partes) or None,
        "out_of_scope": lat is None,
        "status": "CERRADO",
        "priority": None,
        "verification_level": "REGISTRO_OFICIAL",
        "reporter_id": None,
        "anon_token_hash": None,
        "quadrant_id": None,
        "assigned_to": None,
        "assigned_name": None,
        "first_response_at": None,
        "closed_at": None,
        "historico": {**d, "fuente": fuente},
    }


def escribir_incidentes_historicos(db: Any, df: DataFrame, *, fuente: str) -> int:
    """Reemplaza los incidentes históricos (idempotente; no toca los reportes de la app)."""
    db.incidents.delete_many({"source": ORIGEN_HISTORICO})
    total, lote = 0, []
    for r in df.toLocalIterator():
        lote.append(documento_incidente_historico(r.asDict(), fuente=fuente))
        if len(lote) >= LOTE:
            db.incidents.insert_many(lote, ordered=False)
            total, lote = total + len(lote), []
    if lote:
        db.incidents.insert_many(lote, ordered=False)
        total += len(lote)
    return total
