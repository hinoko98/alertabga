"""Carga completa de 75fz-q98y como incidentes históricos: no se pierde ninguna fila ni columna."""

from alertabga_etl.limpieza import limpiar_historico_incidentes
from alertabga_etl.mongo_sink import ORIGEN_HISTORICO, documento_incidente_historico

COLS = ["orden", "armas_medios", "barrios_hecho", "latitud", "longitud", "zona", "nom_comuna", "ano", "mes", "dia",
        "dia_semana", "descripcion_conducta", "conducta", "clasificaciones_delito", "curso_de_vida",
        "estado_civil_persona", "genero", "movil_agresor", "movil_victima"]


def _fila(orden, barrio, lat, lon):
    return (str(orden), "ARMA BLANCA / CORTOPUNZANTE", barrio, lat, lon, "URBANA", "14. MORRORICO", "2010", "01. ENERO",
            "1", "05. VIERNES", "ARTÍCULO 111. LESIONES PERSONALES", "LESIONES PERSONALES", "LESIONES NO FATALES",
            "05. ADULTEZ", "UNION LIBRE", "MASCULINO", "A PIE", "A PIE")


def test_conserva_todas_las_filas_y_recupera_coordenadas_invertidas(spark):
    rows = [
        _fila(1, "BUENOS AIRES", "7,170,557,382", "-73,135,108"),
        _fila(2, "INVERTIDA", "-73.1217527171", "7.1307539383"),
        _fila(3, "SIN COORD", "xx.xxxx", "-yy.yyyy"),
        _fila(4, "BOGOTA", "4,590,126,666", "-7,419,390,437"),
    ]
    out = {r.orden: r for r in limpiar_historico_incidentes(spark.createDataFrame(rows, COLS)).collect()}

    assert len(out) == 4
    assert out[1].calidad_ubicacion == "ORIGINAL" and abs(out[1].lat - 7.170557382) < 1e-9
    assert out[2].calidad_ubicacion == "INVERTIDA" and abs(out[2].lat - 7.1307539383) < 1e-9
    assert abs(out[2].lon + 73.1217527171) < 1e-9
    assert out[3].calidad_ubicacion == "SIN_UBICACION" and out[3].lat is None
    assert out[4].calidad_ubicacion == "SIN_UBICACION" and out[4].latitud_original == "4,590,126,666"
    r = out[1]
    assert (r.armas_medios, r.zona, r.comuna, r.num_comuna, r.dia, r.dia_semana) == (
        "ARMA BLANCA / CORTOPUNZANTE", "URBANA", "MORRORICO", 14, 1, "VIERNES")
    assert (r.curso_de_vida, r.genero, r.movil_agresor) == ("ADULTEZ", "MASCULINO", "A PIE")


def test_documento_incidente_cerrado_sin_datos_inventados():
    base = {"orden": 7, "barrio": "BUENOS AIRES", "comuna": "MORRORICO", "anio": 2010, "mes": 1, "dia": 1,
            "conducta": "LESIONES PERSONALES", "descripcion_conducta": "ARTÍCULO 111. LESIONES PERSONALES"}
    doc = documento_incidente_historico({**base, "lat": 7.17, "lon": -73.13}, fuente="datos.gov.co/75fz-q98y")
    assert doc["_id"] == "hist-75fz-7" and doc["radicado"] == "HIST-2010-000007"
    assert doc["source"] == ORIGEN_HISTORICO and doc["status"] == "CERRADO" and doc["historical"] is True
    assert doc["priority"] is None and doc["assigned_to"] is None and doc["hora_conocida"] is False
    assert doc["location"] == {"type": "Point", "coordinates": [-73.13, 7.17]}
    assert doc["received_at"].isoformat() == "2010-01-01T17:00:00+00:00"  # mediodía en Bogotá
    assert doc["address_text"] == "Barrio Buenos Aires · Comuna Morrorico"
    assert doc["historico"]["fuente"] == "datos.gov.co/75fz-q98y"

    sin = documento_incidente_historico({**base, "lat": None, "lon": None}, fuente="x")
    assert sin["location"] is None and sin["out_of_scope"] is True
