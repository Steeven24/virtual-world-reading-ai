# Pipeline de cómics (Pepper&Carrot)

`construir_comics.py` convierte episodios del webcómic **Pepper&Carrot**
(David Revoy, licencia CC BY 4.0) en los assets que empaqueta el juego:
páginas `.webp` reescaladas y `assets/Comics/catalogo.json` con la posición y
el texto de cada bocadillo. El texto va aparte de la imagen porque el juego lo
pinta con `Label` reales y así respeta las siete tipografías (incluida
OpenDyslexic). Se ejecuta a mano, no en el arranque del juego.

## De dónde se descarga el material

- Sitio: <https://www.peppercarrot.com/es/> (sección de descargas).
- Para cada episodio hacen falta las páginas en español (PNG o JPG) y el SVG
  de Inkscape con el texto traducido de cada página.

### Cómo se adaptó el material de los episodios 1-10

Las fuentes por episodio viven en
`https://www.peppercarrot.com/0_sources/epNN_Nombre/`. Para cada episodio:

- Portada real: `low-res/Pepper-and-Carrot_by-David-Revoy_ENN.jpg` (1100x765,
  sin texto). Se copia como `00_portada.jpg` y queda de primera página, sin
  bocadillos (el título va en `titulo`).
- Ilustración sin texto: `lang/gfx_Pepper-and-Carrot_by-David-Revoy_ENNPxx.png`.
  OJO: no todo `Pxx` es una página. `P00` es la cabecera con el título (tira de
  265 px, casi en blanco) y `ep01` P04 un pie de 20 px; el script las descarta
  solo (ver abajo).
- Bocadillos en español: `lang/es/ENNPxx.svg`. Una página sin SVG (por
  ejemplo `ep04` P05) queda sin bocadillos.
- Se copian a `trabajo/epNN/xx.png` y `xx.svg` (el número de página es el de
  `Pxx`) y se escribe `titulo.txt` con el título español, que sale del texto
  de la portada `P00` sin el prefijo «Episodio N:».

Es un paso de un solo uso, por eso no tiene script propio. Los SVG de Inkscape
0.91 guardan casi todo el texto como `<flowRoot>` (la región da el globo) y
con `text-anchor:middle` y `transform` en los grupos; el extractor lo tiene en
cuenta (ver sus pruebas). Las cajas de los efectos de sonido inclinados son la
envolvente del rectángulo girado, así que pueden salir más grandes que la
palabra.

## Carpeta de trabajo que espera el script

Debe estar **fuera del repositorio** y tener una subcarpeta por episodio; el
nombre de la subcarpeta será el id (`ep01`, `ep02`, ...):

```
trabajo/
  ep01/
    titulo.txt     # opcional: título del episodio (si falta, se usa el id)
    01.png  01.svg # página y su SVG de bocadillos (el SVG es opcional)
    02.png  02.svg
```

Las páginas se ordenan por nombre. Una página sin SVG queda sin bocadillos.

## Uso

```
pip install pillow resvg-py
python tools/comics/construir_comics.py --trabajo "D:/trabajo_comics" [--ancho 1100] [--destino assets/Comics]
python -m pytest tools/comics/test_construir_comics.py -v
```

## Qué piezas se descartan

El script no copia todo lo que hay en la carpeta: descarta una pieza si es una
tira (alto < 0,3 x ancho) con al menos un 70 % de blanco (cabeceras y pies), o
si es casi blanca (97 %) y su SVG no trae texto. Una tira con ilustración (una
viñeta de `ep04`) y las páginas de créditos (casi blancas, pero con los
nombres como texto en el SVG) se conservan. Las piezas no tienen por qué ser
verticales: hay páginas de 1401 px, créditos de 816-991 px y viñetas sueltas.
Cada descarte se imprime al ejecutar.

## Globos sin texto

La ilustración `gfx_*.png` no trae globos: viven en el SVG, junto al texto. El
script rasteriza el SVG con `resvg-py` (pip, sin DLL) **después de quitarle
`<text>`, `<tspan>`, `<flowRoot>`, `<flowPara>` e `<image>`**, al tamaño final
de la página, y lo compone con transparencia sobre la ilustración. Así quedan
los globos dibujados por Revoy y el texto lo sigue pintando el juego con
`Label`. Las capas conservan su opacidad (los globos de Pepper&Carrot son
algo translúcidos). Si la proporción del SVG no coincide con la de la
ilustración (más de 1 %), el script se detiene.

## Qué se genera

- `assets/Comics/epNN/NN.webp`: páginas reescaladas al ancho indicado.
- `assets/Comics/catalogo.json`: bloque `atribucion` (autor, título, licencia
  y enlace) y la lista de episodios con `paginas` (rutas relativas a
  `assets/Comics`) y `bocadillos` (una lista por página).
- Las coordenadas de cada bocadillo (`x`, `y`, `ancho`, `alto`) son
  **relativas (0-1)** a la página, no píxeles. El tamaño de la caja es una
  estimación a partir del tamaño de letra, porque el SVG solo da el anclaje
  del texto. Esa estimación no basta para el juego: hay que pasar después
  `recolocar_bocadillos.py` (siguiente apartado).

## Recolocar los bocadillos donde está el texto publicado

La estimación del SVG cae a menudo fuera del globo (las regiones de flujo de
Inkscape son mayores que el texto, y el texto empieza arriba), y el juego
pintaba diálogos desplazados o desbordados. `recolocar_bocadillos.py` mide la
posición real comparando cada página del juego (sin texto) con la página
publicada en español (con texto): la diferencia es el texto.

Hacen falta, por episodio, el SVG y el render publicado de cada página:

```
<svg>/epNN/ENNPxx.svg          https://www.peppercarrot.com/0_sources/<episodio>/lang/es/ENNPxx.svg
<render>/epNN/es_Pepper-and-Carrot_by-David-Revoy_ENNPxx.jpg
                               https://www.peppercarrot.com/0_sources/<episodio>/low-res/es_Pepper-and-Carrot_by-David-Revoy_ENNPxx.jpg
```

```
pip install opencv-python numpy pillow resvg-py
python tools/comics/recolocar_bocadillos.py --svg "D:/comics/svg" --render "D:/comics/render_es"
```

Sobrescribe `assets/Comics/catalogo.json` (o escribe en `--salida`). Cada
bocadillo queda con:

- `x`, `y`, `ancho`, `alto`: la caja del texto real, con 3 px de margen.
- `globo`: si el texto está dentro de un globo. Si no (onomatopeyas, rótulos,
  créditos), el juego lo pinta con contorno blanco.
- `alternativas`: cajas mayores, en orden de preferencia. Dentro de un globo
  parten de la del texto y crecen sin salir del globo ni pisar otros textos;
  fuera de un globo, una caja algo mayor alrededor. El lector usa la primera
  en la que cabe el texto con la letra y el tamaño elegidos; si no cabe en
  ninguna, el texto va al panel de lectura.

Los textos que el SVG parte en trozos (onomatopeyas letra a letra, una palabra
en otro estilo en mitad de la frase) se unen según la tabla `UNIONES` del
script. Los bocadillos cuyo texto no se distingue en la página publicada (letra
diminuta o tapada) conservan la estimación del SVG, y el script lo avisa.
Repetirlo sobre su propia salida da el mismo catálogo.

## Por qué los originales no entran en el repositorio

Los originales de imprenta pesan decenas de megabytes por página y no hacen
falta en pantalla. En el repositorio solo entran las páginas ya reescaladas;
los originales se quedan en la carpeta de trabajo. Al usar el material hay que
mantener la atribución del catálogo (CC BY 4.0).
