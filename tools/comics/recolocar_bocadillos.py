"""Recoloca los bocadillos del catálogo de cómics donde el autor puso el texto.

El catálogo se generó estimando la caja de cada texto a partir del SVG (punto de
anclaje y tamaño de letra), y en muchas páginas la estimación cae lejos del
globo: el juego pintaba el texto desplazado o desbordando el globo.

Este script mide la posición real: compara cada página del juego (ilustración
y globos, sin texto) con la página publicada en español por Pepper&Carrot (con
texto). La diferencia entre las dos es exactamente el texto. Cada trozo de
texto se asigna al bocadillo del SVG cuya caja estimada lo cubre, y la caja
nueva es la del texto real. Si el texto está dentro de un globo, se añaden
cajas alternativas que parten de la del texto y crecen sin salir del globo ni
pisar otros textos; si es texto suelto sobre la ilustración (onomatopeyas,
rótulos), una caja algo mayor a su alrededor. El juego usa la primera caja en
la que cabe el texto con la letra que eligió el alumno, y si no cabe en
ninguna, lo manda al panel de lectura.

Hay que ejecutarlo después de construir_comics.py, que vuelve a escribir las
cajas estimadas. Repetirlo sobre su propia salida da el mismo catálogo.

    python recolocar_bocadillos.py --svg <carpeta> --render <carpeta> [--catalogo ...]

<carpeta svg>/epNN/ENNPxx.svg y <carpeta render>/epNN/es_Pepper-and-Carrot_by-David-Revoy_ENNPxx.jpg
se descargan de https://www.peppercarrot.com/0_sources/<episodio>/lang/es/ y /low-res/.
"""
import argparse
import json
import sys
from pathlib import Path

import cv2
import numpy as np

sys.path.insert(0, str(Path(__file__).parent))
import construir_comics as cc  # noqa: E402

RAIZ_JUEGO = Path(__file__).resolve().parents[2]
CATALOGO_POR_DEFECTO = RAIZ_JUEGO / "assets" / "Comics" / "catalogo.json"

UMBRAL_DIFERENCIA = 60  # diferencia de color (0-255) a partir de la cual un píxel es texto
AREA_MINIMA_MOTA = 5  # px: una mancha de diferencia más pequeña es ruido, no texto
UMBRAL_GLOBO = 60  # alfa mínima para que un píxel cuente como globo
HOLGURA_SEMILLA = 0.025  # margen (fracción del ancho) alrededor de la caja estimada
DISTANCIA_MAXIMA = 0.07  # un trozo más lejos que esto de toda caja estimada no se asigna
MARGEN_TEXTO = 3  # píxeles de margen alrededor del texto real
EROSION_GLOBO = 2  # píxeles que se dejan entre la caja alternativa y el borde del globo
SEPARACION_GRUPO = 22  # px: dos trozos más separados que esto no son del mismo texto
FACTOR_SUELTO = 1.6  # cuánto puede crecer la caja de un texto que no está en un globo


def _leer(ruta: Path, modo=cv2.IMREAD_COLOR):
    return cv2.imdecode(np.fromfile(str(ruta), np.uint8), modo)


def registrar(pagina: np.ndarray, render: np.ndarray) -> np.ndarray:
    """Matriz afín que lleva el render publicado a las coordenadas de la página.

    El render de baja resolución mide 1200 px de ancho y le faltan unos píxeles
    de margen superior; si los puntos característicos no bastan se usa esa
    relación fija (medida en las páginas con buen registro).
    """
    alto, ancho = pagina.shape[:2]
    escala = ancho / render.shape[1]
    por_defecto = np.float32([[escala, 0, -0.5], [0, escala, 31 * ancho / 1100]])
    ga, gb = cv2.cvtColor(pagina, cv2.COLOR_BGR2GRAY), cv2.cvtColor(render, cv2.COLOR_BGR2GRAY)
    orb = cv2.ORB_create(5000)
    ka, da = orb.detectAndCompute(ga, None)
    kb, db = orb.detectAndCompute(gb, None)
    if da is None or db is None:
        return por_defecto
    pares = cv2.BFMatcher(cv2.NORM_HAMMING, crossCheck=True).match(da, db)
    if len(pares) < 30:
        return por_defecto
    pa = np.float32([ka[p.queryIdx].pt for p in pares])
    pb = np.float32([kb[p.trainIdx].pt for p in pares])
    matriz, internos = cv2.estimateAffinePartial2D(pb, pa, ransacReprojThreshold=1.5)
    if matriz is None or internos.sum() < 150 or abs(matriz[0, 0] - escala) > 0.01:
        return por_defecto
    return matriz.astype(np.float32)


def mascara_de_texto(pagina: np.ndarray, render: np.ndarray) -> np.ndarray:
    """Píxeles (0/1) donde el render publicado difiere de la página sin texto."""
    alto, ancho = pagina.shape[:2]
    matriz = registrar(pagina, render)
    llevado = cv2.warpAffine(render, matriz, (ancho, alto), flags=cv2.INTER_AREA, borderValue=(255, 255, 255))
    valido = cv2.warpAffine(np.full(render.shape[:2], 255, np.uint8), matriz, (ancho, alto)) > 0
    diferencia = cv2.absdiff(cv2.GaussianBlur(pagina, (3, 3), 0), cv2.GaussianBlur(llevado, (3, 3), 0)).max(axis=2)
    mascara = ((diferencia > UMBRAL_DIFERENCIA) & valido).astype(np.uint8)
    # Se quitan las motas sueltas (ruido de la compresión) pero no se «abre» la
    # máscara: una apertura borraría los trazos de 1 px de la letra pequeña.
    n, etiquetas, stats, _ = cv2.connectedComponentsWithStats(mascara, 8)
    pequenas = np.isin(etiquetas, np.nonzero(stats[:, cv2.CC_STAT_AREA] < AREA_MINIMA_MOTA)[0])
    mascara[pequenas] = 0
    return mascara


def mascara_de_globos(svg: Path, ancho: int, alto: int) -> np.ndarray:
    """Globos del SVG (0/1) rellenos: un globo dibujado solo con contorno cuenta entero."""
    alfa = np.array(cc.rasterizar_globos(svg, ancho, alto))[:, :, 3]
    if alfa.shape != (alto, ancho):  # resvg redondea el alto a su manera
        alfa = cv2.resize(alfa, (ancho, alto), interpolation=cv2.INTER_NEAREST)
    globos = (alfa > UMBRAL_GLOBO).astype(np.uint8)
    # Rellenar huecos: lo que no se alcanza desde fuera de la página sin cruzar un globo.
    relleno = np.pad(globos, 1)
    cv2.floodFill(relleno, np.zeros((alto + 4, ancho + 4), np.uint8), (0, 0), 1)
    return globos | (1 - relleno[1:-1, 1:-1])


def trozos_de_texto(mascara: np.ndarray) -> list[tuple[int, int, int, int]]:
    """Cajas (x0, y0, x1, y1) de los trozos de texto: letras unidas en palabras."""
    # Solo en horizontal: si también se dilatara en vertical, una letra negrita
    # que roza la línea de arriba uniría dos líneas (y dos bocadillos) en un trozo.
    unida = cv2.dilate(mascara, np.ones((1, 5), np.uint8))
    n, etiquetas, stats, _ = cv2.connectedComponentsWithStats(unida, 8)
    trozos = []
    for i in range(1, n):
        ys, xs = np.nonzero((etiquetas == i) & (mascara > 0))
        if len(xs) < 6:
            continue
        caja = (int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1)
        lados = sorted((caja[2] - caja[0], caja[3] - caja[1]))
        if lados[0] <= 3 and lados[1] >= 25:
            continue  # una raya larga y fina es el borde de una viñeta, no texto
        trozos.append(caja)
    return trozos


def _area(c):
    return max(0, c[2] - c[0]) * max(0, c[3] - c[1])


def _interseccion(a, b):
    return (max(a[0], b[0]), max(a[1], b[1]), min(a[2], b[2]), min(a[3], b[3]))


def _union(cajas):
    return (min(c[0] for c in cajas), min(c[1] for c in cajas), max(c[2] for c in cajas), max(c[3] for c in cajas))


def _centro(c):
    return ((c[0] + c[2]) / 2, (c[1] + c[3]) / 2)


def asignar(trozos, semillas, ancho, globo_de_trozo=None, globo_de_semilla=None):
    """Para cada bocadillo, los trozos de texto que le corresponden.

    Un trozo va al bocadillo cuya caja estimada lo cubre (al menos la mitad);
    si son varias, a la más pequeña; si ninguna, a la que lo cubre con holgura,
    y a igualdad, al de centro más cercano. Uno que
    no toca ninguna caja va al más cercano si está a menos de DISTANCIA_MAXIMA.
    Si se dan los globos (número de globo de cada trozo y de cada semilla; 0 =
    fuera de todo globo), un trozo solo puede ir a un bocadillo de su mismo globo:
    así el ruido de la ilustración no se cuela en el texto de un globo.
    """
    holgura = HOLGURA_SEMILLA * ancho
    ampliadas = [(s[0] - holgura, s[1] - holgura, s[2] + holgura, s[3] + holgura) for s in semillas]
    asignados = [[] for _ in semillas]
    for t in trozos:
        ct = _centro(t)
        mejor, clave_mejor = None, None
        for i, s in enumerate(semillas):
            if globo_de_trozo is not None and globo_de_trozo[t] != globo_de_semilla[i]:
                continue
            cubre = _area(_interseccion(t, s)) / max(1, _area(t))
            cubre_holgura = _area(_interseccion(t, ampliadas[i])) / max(1, _area(t))
            cs = _centro(s)
            distancia = ((ct[0] - cs[0]) ** 2 + (ct[1] - cs[1]) ** 2) ** 0.5
            if cubre_holgura == 0 and distancia > DISTANCIA_MAXIMA * ancho:
                continue
            # Entre las cajas que lo cubren, la más pequeña: un bocadillo corto («mí»,
            # «!!!?») suele estar dentro de la caja estimada de uno largo vecino.
            clave = (cubre >= 0.5, cubre_holgura >= 0.5, -_area(s) if cubre >= 0.5 else 0, cubre, -distancia)
            if clave_mejor is None or clave > clave_mejor:
                mejor, clave_mejor = i, clave
        if mejor is not None:
            asignados[mejor].append(t)
    return asignados


def grupo_principal(trozos, separacion: int = SEPARACION_GRUPO):
    """El grupo mayor de trozos que se tocan (a menos de `separacion` px): descarta
    trozos sueltos que caen en la holgura del bocadillo pero son de la ilustración
    (las páginas publicadas no son idénticas píxel a píxel a la del juego)."""
    grupos = []
    for t in trozos:
        ampliado = (t[0] - separacion, t[1] - separacion, t[2] + separacion, t[3] + separacion)
        tocados = [g for g in grupos if any(_area(_interseccion(ampliado, o)) > 0 for o in g)]
        nuevo = [t] + [o for g in tocados for o in g]
        grupos = [g for g in grupos if g not in tocados] + [nuevo]
    return max(grupos, key=lambda g: sum(_area(o) for o in g))


def caja_mayor_en(mascara: np.ndarray, inicio, orden=((-1, 0, 0, 0), (0, 0, 1, 0), (0, -1, 0, 0), (0, 0, 0, 1))):
    """Rectángulo que parte de `inicio` y crece de píxel en píxel mientras siga
    dentro de la máscara. Si `inicio` no cabe entero, primero se encoge hacia su
    centro hasta que quepa. Con el orden por defecto crece por los cuatro lados
    por turnos; si los primeros lados del orden son los horizontales y se
    repiten, sale más ancho. None si ni el centro está dentro.

    Partir de la caja del texto (y no de un píxel) hace que la alternativa la
    contenga: un globo estrecho no la convierte en un cuadrado o una tira."""
    alto, ancho = mascara.shape

    def dentro(a, b, c, d):
        return a >= 0 and b >= 0 and c <= ancho and d <= alto and mascara[b:d, a:c].all()

    x0, y0, x1, y1 = [int(round(v)) for v in inicio]
    x0, y0, x1, y1 = max(0, x0), max(0, y0), min(ancho, x1), min(alto, y1)
    while not dentro(x0, y0, x1, y1):
        if x1 - x0 <= 1 and y1 - y0 <= 1:
            return None
        if x1 - x0 > 1:
            x0, x1 = x0 + 1, max(x0 + 2, x1 - 1)
        if y1 - y0 > 1:
            y0, y1 = y0 + 1, max(y0 + 2, y1 - 1)

    for pasos in (orden, ((-1, 0, 0, 0), (0, 0, 1, 0), (0, -1, 0, 0), (0, 0, 0, 1))):
        creciendo = True
        while creciendo:
            creciendo = False
            for dx0, dy0, dx1, dy1 in pasos:
                n = (x0 + dx0, y0 + dy0, x1 + dx1, y1 + dy1)
                if dentro(*n):
                    x0, y0, x1, y1 = n
                    creciendo = True
    return x0, y0, x1, y1


# Formas de crecer dentro del globo: por igual, primero a lo ancho y primero a lo alto.
CRECIMIENTOS = (
    ((-1, 0, 0, 0), (0, 0, 1, 0), (0, -1, 0, 0), (0, 0, 0, 1)),
    ((-1, 0, 0, 0), (0, 0, 1, 0)),
    ((0, -1, 0, 0), (0, 0, 0, 1)),
)


# Textos que el SVG parte en varios <text>/<flowRoot> y que se leen como uno: las
# onomatopeyas compuestas letra a letra («B», «l», «e», «rgh !») y las frases con
# una palabra en otro estilo en medio («¿¡¡¡ A» + «mí» + «!!!?»). Pintadas por
# separado salen desperdigadas o una encima de otra, así que se unen en un solo
# bocadillo con el texto tal como se lee en la página publicada.
# Página SVG -> [(índices en el SVG, texto unido)].
UNIONES: dict[str, list[tuple[list[int], str]]] = {
    "E02P04": [([6, 7, 8], "Mmm"), ([9, 10, 11, 12], "Blergh !"), ([13, 14, 15, 16, 17, 18, 19], "SSSPlop")],
    "E02P05": [([0, 1], "Blub"), ([2, 3], "Blub"), ([5, 6], "plof"), ([7, 8], "plof")],
    "E06P03": [([3, 4], "Recibid con un\nfuerte aplauso a:")],
    "E06P04": [([14, 15], "... ¡mi poción de\nZOMBIFICACIÓN!")],
    "E06P05": [([16, 20, 59], "...y observad\nMI Poción"), ([22, 21], "... ¡poción de\nBURGUESÍA!")],
    "E08P05": [([0, 1, 5], "¡¡¿ Cómo han sido capaces\nde hacerme esto ?!!\n¿¡¡¡ A mí !!!?")],
    "E08P06": [([1, 2], "¿Quién dešeáis nošotŗos\nàtacaŗ?...")],
}


def unir_textos_partidos(pagina_svg: str, bocadillos: list[dict]) -> list[dict]:
    """Une los trozos de UNIONES en un bocadillo por palabra (en la
    posición del primero), con la caja que los envuelve a todos."""
    grupos = UNIONES.get(pagina_svg, [])
    unidos, absorbidos = {}, set()
    for indices, texto in grupos:
        trozos = [bocadillos[i] for i in indices]
        x0, y0 = min(t["x"] for t in trozos), min(t["y"] for t in trozos)
        x1, y1 = max(t["x"] + t["ancho"] for t in trozos), max(t["y"] + t["alto"] for t in trozos)
        unidos[indices[0]] = {"x": x0, "y": y0, "ancho": x1 - x0, "alto": y1 - y0, "texto": texto}
        absorbidos.update(indices[1:])
    return [unidos.get(i, b) for i, b in enumerate(bocadillos) if i not in absorbidos]


def _globo_en(numeros: np.ndarray, caja, minimo: float = 0.5) -> int:
    """Número del globo que cubre al menos `minimo` de la caja (0 si ninguno)."""
    alto, ancho = numeros.shape
    x0, y0, x1, y1 = [int(round(v)) for v in caja]
    x0, y0, x1, y1 = max(0, x0), max(0, y0), min(ancho, max(x1, x0 + 1)), min(alto, max(y1, y0 + 1))
    zona = numeros[y0:y1, x0:x1]
    if zona.size == 0:
        return 0
    valores, cuentas = np.unique(zona, return_counts=True)
    mejor = cuentas[valores > 0].argmax() if (valores > 0).any() else None
    if mejor is None:
        return 0
    numero, cuenta = valores[valores > 0][mejor], cuentas[valores > 0][mejor]
    return int(numero) if cuenta / zona.size >= minimo else 0


def recolocar_pagina(svg: Path, pagina: np.ndarray, render: np.ndarray, anteriores: list[dict]) -> tuple[list[dict], list[str]]:
    alto, ancho = pagina.shape[:2]
    texto = mascara_de_texto(pagina, render)
    globos = mascara_de_globos(svg, ancho, alto)
    semillas = [(b["x"] * ancho, b["y"] * alto, (b["x"] + b["ancho"]) * ancho, (b["y"] + b["alto"]) * alto) for b in anteriores]
    trozos = trozos_de_texto(texto)
    _, numeros = cv2.connectedComponents(globos, connectivity=8)
    globo_de_trozo = {t: _globo_en(numeros, t) for t in trozos}
    globo_de_semilla = [_globo_en(numeros, s, minimo=0.3) for s in semillas]
    asignados = asignar(trozos, semillas, ancho, globo_de_trozo, globo_de_semilla)
    reales = [(_union(grupo_principal(t)) if t else None) for t in asignados]
    avisos = []
    for i, b in enumerate(anteriores):
        if reales[i] is None:
            # Sin texto medido (letra diminuta o tapada por otro texto): se queda la estimación.
            avisos.append(f"#{i} {b['texto'][:25]!r}: sin texto medido, se usa la estimación del SVG")
            reales[i] = tuple(int(round(v)) for v in semillas[i])
    nuevos = []
    for i, b in enumerate(anteriores):
        real = reales[i]
        caja = (max(0, real[0] - MARGEN_TEXTO), max(0, real[1] - MARGEN_TEXTO),
                min(ancho, real[2] + MARGEN_TEXTO), min(alto, real[3] + MARGEN_TEXTO))
        cx, cy = [min(int(v), lim - 1) for v, lim in zip(_centro(caja), (ancho, alto))]
        en_globo = bool(globos[cy, cx]) and bool(globos[caja[1]:caja[3], caja[0]:caja[2]].mean() > 0.6)
        nuevo = {**_relativa(caja, ancho, alto), "texto": b["texto"], "globo": en_globo}
        if en_globo:
            # Espacio libre del globo: sin los textos de los demás bocadillos.
            libre = cv2.erode(globos, np.ones((2 * EROSION_GLOBO + 1, 2 * EROSION_GLOBO + 1), np.uint8))
            for j, otro in enumerate(reales):
                if j != i:
                    libre[max(0, otro[1] - 4):otro[3] + 4, max(0, otro[0] - 4):otro[2] + 4] = 0
            alternativas = []
            for orden in CRECIMIENTOS:
                mayor = caja_mayor_en(libre, caja, orden)
                if mayor and _area(mayor) > 1.05 * _area(caja) and mayor not in alternativas:
                    alternativas.append(mayor)
            if alternativas:
                nuevo["alternativas"] = [_relativa(m, ancho, alto) for m in alternativas]
        else:
            # Texto suelto sobre la ilustración (onomatopeyas, rótulos, créditos): no hay
            # globo del que salirse, así que puede ocupar algo más alrededor de su sitio.
            w, h = caja[2] - caja[0], caja[3] - caja[1]
            w2, h2 = min(ancho, max(w * FACTOR_SUELTO, w + 40)), min(alto, max(h * FACTOR_SUELTO, h + 30))
            x0 = min(max(0, cx - w2 / 2), ancho - w2)
            y0 = min(max(0, cy - h2 / 2), alto - h2)
            nuevo["alternativas"] = [_relativa((x0, y0, x0 + w2, y0 + h2), ancho, alto)]
        nuevos.append(nuevo)
    return nuevos, avisos


def _relativa(caja, ancho, alto) -> dict:
    return {
        "x": round(caja[0] / ancho, 5), "y": round(caja[1] / alto, 5),
        "ancho": round((caja[2] - caja[0]) / ancho, 5), "alto": round((caja[3] - caja[1]) / alto, 5),
    }


def main(argv=None) -> None:
    sys.stdout.reconfigure(encoding="utf-8")
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--svg", type=Path, required=True)
    ap.add_argument("--render", type=Path, required=True)
    ap.add_argument("--catalogo", type=Path, default=CATALOGO_POR_DEFECTO)
    ap.add_argument("--salida", type=Path, default=None, help="por defecto, sobrescribe el catálogo")
    args = ap.parse_args(argv)
    carpeta = args.catalogo.parent
    catalogo = json.loads(args.catalogo.read_text(encoding="utf-8"))
    for ep in catalogo["episodios"]:
        n = ep["id"][2:]
        for k, (ruta, bocadillos) in enumerate(zip(ep["paginas"], ep["bocadillos"])):
            if not bocadillos:
                continue
            pxx = Path(ruta).stem
            svg = args.svg / ep["id"] / f"E{n}P{pxx}.svg"
            render = args.render / ep["id"] / f"es_Pepper-and-Carrot_by-David-Revoy_E{n}P{pxx}.jpg"
            if not svg.exists() or not render.exists():
                print(f"{ruta}: falta el SVG o el render, se deja igual")
                continue
            # Siempre desde la estimación del SVG: repetirlo da lo mismo.
            # El catálogo puede venir de construir_comics.py (textos sin unir) o de
            # una pasada anterior de este script (ya unidos): vale cualquiera de los dos.
            estimados = cc.extraer_bocadillos(svg)
            unidos = unir_textos_partidos(svg.stem, estimados)
            textos = [b["texto"] for b in bocadillos]
            if textos not in ([b["texto"] for b in estimados], [b["texto"] for b in unidos]):
                print(f"{ruta}: el SVG no coincide con el catálogo, se deja igual")
                continue
            estimados = unidos
            nuevos, avisos = recolocar_pagina(svg, _leer(carpeta / ruta), _leer(render), estimados)
            ep["bocadillos"][k] = nuevos
            for a in avisos:
                print(f"{ruta} {a}")
    destino = args.salida or args.catalogo
    # Saltos de línea LF, como el resto del repositorio (en Windows write_text pondría CRLF).
    destino.write_text(json.dumps(catalogo, ensure_ascii=False, indent=2) + "\n", encoding="utf-8", newline="\n")
    print(f"Escrito {destino}")


if __name__ == "__main__":
    main()
