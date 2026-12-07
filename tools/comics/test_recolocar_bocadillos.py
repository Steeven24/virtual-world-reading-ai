"""Pruebas de la recolocación de bocadillos (texto medido sobre la página publicada)."""
import sys
from pathlib import Path

import cv2
import numpy as np

sys.path.insert(0, str(Path(__file__).parent))
import recolocar_bocadillos as rb  # noqa: E402


def _elipse(ancho=300, alto=200, centro=(150, 100), ejes=(120, 60)):
    mascara = np.zeros((alto, ancho), np.uint8)
    cv2.ellipse(mascara, centro, ejes, 0, 0, 360, 1, -1)
    return mascara


def _dentro(mascara, caja):
    x0, y0, x1, y1 = caja
    return bool(mascara[y0:y1, x0:x1].all())


def _contiene(grande, pequena):
    return grande[0] <= pequena[0] and grande[1] <= pequena[1] and grande[2] >= pequena[2] and grande[3] >= pequena[3]


# ─── Caja alternativa dentro del globo ───────────────────────────────────────

def test_caja_mayor_parte_del_texto_y_no_sale_del_globo():
    globo = _elipse()
    texto = (110, 80, 190, 120)
    for orden in rb.CRECIMIENTOS:
        mayor = rb.caja_mayor_en(globo, texto, orden)
        assert _dentro(globo, mayor)
        # Contiene el texto: crecer desde un píxel daba cuadrados o tiras más
        # pequeños que el propio texto en los globos ovalados.
        assert _contiene(mayor, texto)
    ancha = rb.caja_mayor_en(globo, texto, rb.CRECIMIENTOS[1])
    alta = rb.caja_mayor_en(globo, texto, rb.CRECIMIENTOS[2])
    assert ancha[2] - ancha[0] > alta[2] - alta[0]
    assert alta[3] - alta[1] > ancha[3] - ancha[1]


def test_caja_mayor_encoge_el_inicio_que_se_sale_del_globo():
    globo = _elipse()
    texto = (20, 40, 280, 160)  # más ancho que la elipse en sus esquinas
    mayor = rb.caja_mayor_en(globo, texto)
    assert mayor is not None and _dentro(globo, mayor)


def test_caja_mayor_sin_globo_en_el_centro_no_da_caja():
    assert rb.caja_mayor_en(_elipse(), (0, 0, 10, 10)) is None


# ─── Asignación de trozos de texto a bocadillos ──────────────────────────────

def test_un_trozo_cubierto_por_dos_cajas_va_a_la_mas_pequena():
    # «mí» dentro de la caja estimada de la frase larga que lo rodea.
    larga, corta = (0, 0, 200, 60), (90, 40, 120, 60)
    trozo = (92, 42, 118, 58)
    asignados = rb.asignar([trozo], [larga, corta], ancho=1000)
    assert asignados == [[], [trozo]]


def test_un_trozo_solo_va_a_un_bocadillo_de_su_mismo_globo():
    trozo = (10, 10, 40, 20)
    semillas = [(0, 0, 50, 30), (0, 0, 60, 40)]
    asignados = rb.asignar([trozo], semillas, ancho=1000, globo_de_trozo={trozo: 2}, globo_de_semilla=[1, 2])
    assert asignados == [[], [trozo]]


def test_un_trozo_lejos_de_todo_no_se_asigna():
    assert rb.asignar([(900, 900, 920, 910)], [(0, 0, 50, 30)], ancho=1000) == [[]]


def test_grupo_principal_descarta_ruido_suelto():
    texto = [(100, 100, 140, 115), (145, 100, 190, 115), (100, 120, 170, 135)]
    ruido = (400, 400, 405, 404)
    assert sorted(rb.grupo_principal(texto + [ruido])) == sorted(texto)


# ─── Textos que el SVG parte en trozos ───────────────────────────────────────

def test_unir_textos_partidos_junta_la_frase_con_su_caja():
    trozos = [
        {"x": 0.10, "y": 0.10, "ancho": 0.30, "alto": 0.05, "texto": "¡¡¿ Cómo han sido capaces\nde hacerme esto ?!!\n¿¡¡¡ A"},
        {"x": 0.20, "y": 0.14, "ancho": 0.03, "alto": 0.02, "texto": "mí"},
        {"x": 0.50, "y": 0.50, "ancho": 0.10, "alto": 0.05, "texto": "otro"},
        {"x": 0.24, "y": 0.14, "ancho": 0.04, "alto": 0.03, "texto": "!!!?"},
    ]
    original = dict(rb.UNIONES)
    try:
        rb.UNIONES["PRUEBA"] = [([0, 1, 3], "¡¡¿ Cómo han sido capaces\nde hacerme esto ?!!\n¿¡¡¡ A mí !!!?")]
        unidos = rb.unir_textos_partidos("PRUEBA", trozos)
    finally:
        rb.UNIONES.clear()
        rb.UNIONES.update(original)
    assert [b["texto"] for b in unidos] == ["¡¡¿ Cómo han sido capaces\nde hacerme esto ?!!\n¿¡¡¡ A mí !!!?", "otro"]
    assert unidos[0]["x"] == 0.10 and abs(unidos[0]["y"] + unidos[0]["alto"] - 0.17) < 1e-9


# ─── Medida del texto sobre la página publicada ──────────────────────────────

def _pagina_con_textura(ancho, alto):
    ruido = np.random.default_rng(7).integers(0, 255, (alto, ancho, 3), dtype=np.uint8)
    return cv2.GaussianBlur(ruido, (0, 0), 3)


def test_trozos_de_texto_separa_lineas_e_ignora_bordes_de_vineta():
    mascara = np.zeros((200, 300), np.uint8)
    mascara[50:60, 40:120] = 1  # línea 1
    mascara[63:73, 40:100] = 1  # línea 2, a 3 px: no se une a la primera
    mascara[150, 10:290] = 1  # borde de viñeta: raya de 1 px
    trozos = rb.trozos_de_texto(mascara)
    assert sorted(trozos) == [(40, 50, 120, 60), (40, 63, 100, 73)]


def test_recolocar_pagina_pone_la_caja_donde_esta_el_texto_publicado(tmp_path):
    ancho, alto = 1100, 1400
    svg = tmp_path / "E01P01.svg"
    svg.write_text(
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {ancho} {alto}">'
        '<ellipse cx="550" cy="400" rx="220" ry="110" fill="#ffffff"/>'
        '<text x="470" y="500" style="font-size:30px">Hola</text></svg>',
        encoding="utf-8",
    )
    pagina = _pagina_con_textura(ancho, alto)
    cv2.ellipse(pagina, (550, 400), (220, 110), 0, 0, 360, (255, 255, 255), -1)
    # El render publicado lleva el texto y está desplazado como los de Pepper&Carrot.
    desplazamiento = 31
    render = np.full_like(pagina, 255)
    render[:alto - desplazamiento] = pagina[desplazamiento:]
    texto = (470, 380, 630, 420)  # donde está el texto en la página del juego
    cv2.rectangle(render, (texto[0], texto[1] - desplazamiento), (texto[2] - 1, texto[3] - 1 - desplazamiento), (0, 0, 0), -1)
    # La estimación del SVG cae por debajo, como pasaba con las regiones de flujo.
    estimado = [{"x": 450 / ancho, "y": 430 / alto, "ancho": 200 / ancho, "alto": 60 / alto, "texto": "Hola"}]

    nuevos, avisos = rb.recolocar_pagina(svg, pagina, render, estimado)

    assert avisos == []
    b = nuevos[0]
    caja = (b["x"] * ancho, b["y"] * alto, (b["x"] + b["ancho"]) * ancho, (b["y"] + b["alto"]) * alto)
    margen = rb.MARGEN_TEXTO + 2
    assert all(abs(c - e) <= margen for c, e in zip(caja, texto)), caja
    assert b["globo"] is True and b["texto"] == "Hola"
    globo = _elipse(ancho, alto, (550, 400), (220, 110))
    assert b["alternativas"], "el globo tiene sitio: debe haber caja alternativa"
    for alt in b["alternativas"]:
        a = [round(v) for v in (alt["x"] * ancho, alt["y"] * alto, (alt["x"] + alt["ancho"]) * ancho, (alt["y"] + alt["alto"]) * alto)]
        assert _dentro(globo, a) and _contiene(a, [round(v) for v in caja])
