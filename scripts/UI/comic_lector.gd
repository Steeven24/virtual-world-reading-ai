## comic_lector.gd
## Lector de las páginas de un episodio. La página es una imagen sin texto; cada
## bocadillo es un Label real colocado con las coordenadas relativas del catálogo,
## así que el texto usa la fuente y el tamaño que eligió el alumno (Tipografia).
##
## Cada bocadillo trae la caja del texto original (medida sobre la página
## publicada) y, opcionalmente, «alternativas»: cajas más grandes que no salen
## del globo ni pisan otros textos. Se usa la primera en la que quepa el texto.
## Si no cabe en ninguna con la fuente actual, ese bocadillo concreto no se
## pinta recortado: pasa al panel de lectura de debajo, y en la página queda un
## marco que señala dónde estaba. «No cabe» se MIDE con la misma fuente y el
## mismo tamaño que tendría el Label (ver cabe). Un texto que no va en un globo
## («globo»: false, las onomatopeyas y rótulos sobre la ilustración) lleva un
## contorno blanco para leerse sobre cualquier fondo.
##
## No se libera solo: emite salir y quien lo instancia lo libera.
extends CanvasLayer

## El alumno pulsó «Volver al catálogo» (o Escape) o terminó el episodio.
signal salir
## Se pasó de la última página: el episodio queda guardado como leído.
signal episodio_terminado(episode_id: String)

## Tamaños de letra de diseño de los bocadillos (antes de la escala de Tipografia):
## normal, grande y máximo.
const TAMANOS_TEXTO: Array[int] = [16, 21, 28]
const ZOOM_MIN := 1.0
const ZOOM_MAX := 3.0
const PASO_ZOOM := 1.25
## Píxeles que se desplaza la página con la rueda o las flechas de arriba y abajo.
const PASO_DESPLAZAR := 90.0
## Margen interior del globo que se respeta al medir y al pintar el texto.
const MARGEN_GLOBO := 3.0
const COLOR_MARCO := Color(1.0, 0.75, 0.2, 0.9)
## Contorno de los textos sueltos sobre la ilustración (no altera lo que mide el Label).
const CONTORNO_SUELTO := 5

const FUENTE := preload("res://fonts/fuente_juego.tres")

@onready var _titulo: Label = %Titulo
@onready var _indicador: Label = %Indicador
@onready var _boton_texto_menos: Button = %BotonTextoMenos
@onready var _boton_texto_mas: Button = %BotonTextoMas
@onready var _boton_zoom_menos: Button = %BotonZoomMenos
@onready var _boton_zoom_mas: Button = %BotonZoomMas
@onready var _boton_salir: Button = %BotonSalir
@onready var _visor: Control = %Visor
@onready var _pagina_nodo: Control = %Pagina
@onready var _panel: PanelContainer = %PanelLectura
@onready var _boton_panel: Button = %BotonPanel
@onready var _desplazable: ScrollContainer = %Desplazable
@onready var _lista: VBoxContainer = %Lista
@onready var _boton_anterior: Button = %BotonAnterior
@onready var _boton_siguiente: Button = %BotonSiguiente
@onready var _atribucion: Label = %Atribucion

var _episodio := ""
var _titulo_episodio := ""
var _num_paginas := 0
var _pagina := 0
var _textura: Texture2D
var _bocadillos: Array[Dictionary] = []
var _zoom := ZOOM_MIN
## Esquina superior izquierda de la página dentro del visor (<= 0 si hay desplazamiento).
var _desplazamiento := Vector2.ZERO
var _nivel_texto := 0
var _panel_oculto := false
var _arrastrando := false

## Un Label por bocadillo que cabe; null en los que van al panel.
var _etiquetas: Array[Label] = []
var _en_panel: Array[int] = []
## Caja (en píxeles de la página) en la que se pintó cada bocadillo; vacía si va al panel.
var _cajas_usadas: Array[Rect2] = []


func _ready() -> void:
	_boton_salir.pressed.connect(func(): salir.emit())
	_boton_anterior.pressed.connect(anterior)
	_boton_siguiente.pressed.connect(siguiente)
	_boton_zoom_mas.pressed.connect(cambiar_zoom.bind(PASO_ZOOM))
	_boton_zoom_menos.pressed.connect(cambiar_zoom.bind(1.0 / PASO_ZOOM))
	_boton_texto_mas.pressed.connect(fijar_nivel_texto.bind(1, true))
	_boton_texto_menos.pressed.connect(fijar_nivel_texto.bind(-1, true))
	_boton_panel.pressed.connect(_alternar_panel)
	# Ningún botón toma foco: con uno enfocado el GUI se queda las flechas e Intro
	# y la navegación de páginas dejaría de funcionar tras el primer clic.
	for b in [_boton_salir, _boton_anterior, _boton_siguiente, _boton_zoom_mas,
			_boton_zoom_menos, _boton_texto_mas, _boton_texto_menos, _boton_panel]:
		b.focus_mode = Control.FOCUS_NONE
	_visor.resized.connect(_maquetar)
	_visor.gui_input.connect(_al_entrar_visor)
	# Si cambia la familia tipográfica, cambia lo que cabe: se vuelve a medir.
	Tipografia.familia_aplicada.connect(_al_cambiar_familia)
	# El nivel de texto elegido se recuerda entre episodios y sesiones.
	_nivel_texto = clampi(int(Ajustes.obtener("comics_texto")), 0, TAMANOS_TEXTO.size() - 1)

	var atrib := ComicLibrary.atribucion()
	_atribucion.text = "«%s», de %s · %s · %s" % [
		atrib.get("titulo", ""), atrib.get("autor", ""), atrib.get("licencia", ""), atrib.get("enlace", "")]


# ─── API pública ────────────────────────────────────────────────────────────

## Abre un episodio en la página indicada (acotada al rango).
func abrir(episode_id: String, pagina: int) -> void:
	_episodio = ""
	for ep in ComicLibrary.episodios():
		if ep["id"] == episode_id:
			_episodio = episode_id
			_titulo_episodio = ep["titulo"]
			_num_paginas = ep["num_paginas"]
	if _episodio.is_empty():
		push_warning("[ComicLector] Episodio desconocido: %s" % episode_id)
		return
	_titulo.text = _titulo_episodio
	_zoom = ZOOM_MIN
	pagina = clampi(pagina, 0, _num_paginas - 1)
	# Registrar la entrada: «abrió y leyó la primera página» no es «entró y se fue».
	ComicLibrary.guardar_progreso(_episodio, pagina, ComicLibrary.progreso(_episodio)["finished"])
	_mostrar_pagina(pagina)


func episodio_actual() -> String:
	return _episodio


func pagina_actual() -> int:
	return _pagina


## Avanza una página; pasar de la última termina el episodio.
func siguiente() -> void:
	if _episodio.is_empty():
		return
	if _pagina + 1 < _num_paginas:
		ir_a(_pagina + 1)
	else:
		ComicLibrary.guardar_progreso(_episodio, _num_paginas - 1, true)
		episodio_terminado.emit(_episodio)
		salir.emit()


func anterior() -> void:
	if not _episodio.is_empty() and _pagina > 0:
		ir_a(_pagina - 1)


func ir_a(pagina: int) -> void:
	if _episodio.is_empty():
		return
	pagina = clampi(pagina, 0, _num_paginas - 1)
	# Un episodio ya leído sigue leído aunque se vuelva a páginas anteriores.
	ComicLibrary.guardar_progreso(_episodio, pagina, ComicLibrary.progreso(_episodio)["finished"])
	_mostrar_pagina(pagina)


func zoom() -> float:
	return _zoom


## Multiplica el zoom por un factor, entre ZOOM_MIN y ZOOM_MAX, manteniendo fijo
## el punto de la página que está en el centro del visor.
func cambiar_zoom(factor: float) -> void:
	var nuevo := clampf(_zoom * factor, ZOOM_MIN, ZOOM_MAX)
	if is_equal_approx(nuevo, _zoom):
		return
	var centro := _visor.size / 2.0
	_desplazamiento = centro - (centro - _desplazamiento) * (nuevo / _zoom)
	_zoom = nuevo
	_maquetar()


## Mueve la página (delta en píxeles del visor); nunca deja ver fuera de ella.
func desplazar(delta: Vector2) -> void:
	_desplazamiento += delta
	_acotar_desplazamiento()
	_pagina_nodo.position = _desplazamiento


func desplazamiento() -> Vector2:
	return _desplazamiento


## Tamaño de la página ya con el zoom, en píxeles del visor.
func tam_pagina() -> Vector2:
	return _pagina_nodo.size


func tam_visor() -> Vector2:
	return _visor.size


## 0 normal, 1 grande, 2 máximo. Con relativo = true el valor se suma al actual.
func fijar_nivel_texto(nivel: int, relativo: bool = false) -> void:
	var nuevo := clampi((_nivel_texto + nivel) if relativo else nivel, 0, TAMANOS_TEXTO.size() - 1)
	if nuevo == _nivel_texto:
		return
	_nivel_texto = nuevo
	Ajustes.fijar("comics_texto", nuevo)
	_maquetar()


func nivel_texto() -> int:
	return _nivel_texto


## Tamaño de diseño del texto de los bocadillos (antes de la escala de Tipografia).
func tam_texto_diseno() -> int:
	return TAMANOS_TEXTO[_nivel_texto]


## Índices (en ComicLibrary.bocadillos) de los bocadillos que van al panel.
func bocadillos_en_panel() -> Array[int]:
	return _en_panel


## Label del bocadillo i dentro del globo, o null si ese va al panel.
func etiqueta(i: int) -> Label:
	return _etiquetas[i] if i >= 0 and i < _etiquetas.size() else null


func total_bocadillos() -> int:
	return _bocadillos.size()


## Cajas candidatas del bocadillo i en píxeles de la página, en orden de
## preferencia: la del texto original y después sus alternativas.
func cajas_bocadillo(i: int) -> Array[Rect2]:
	var res: Array[Rect2] = []
	if i < 0 or i >= _bocadillos.size():
		return res
	var b: Dictionary = _bocadillos[i]
	var candidatas: Array = [b]
	candidatas.append_array(b.get("alternativas", []))
	for c in candidatas:
		res.append(Rect2(
			c["x"] * _pagina_nodo.size.x, c["y"] * _pagina_nodo.size.y,
			c["ancho"] * _pagina_nodo.size.x, c["alto"] * _pagina_nodo.size.y))
	return res


## Caja en la que se pintó el bocadillo i (Rect2 vacío si va al panel).
func caja_usada(i: int) -> Rect2:
	return _cajas_usadas[i] if i >= 0 and i < _cajas_usadas.size() else Rect2()


func panel_visible() -> bool:
	return _panel.visible


## Labels de texto del panel de lectura, en el orden de la página.
func etiquetas_panel() -> Array[Label]:
	var res: Array[Label] = []
	for h in _lista.get_children():
		if h is Label and not h.is_queued_for_deletion():
			res.append(h)
	return res


## ¿Cabe este texto en una caja de ancho x alto píxeles con la fuente del juego a
## tam_diseno? Mide con la fuente compartida y el mismo tamaño que acabará teniendo
## el Label (diseño por la escala de la familia activa) y el mismo ajuste de línea
## que usa (AUTOWRAP_WORD_SMART). Una palabra más ancha que la caja no cabe: el
## Label la partiría por la mitad, y eso es justo lo que hay que evitar.
##
## Margen solo a los lados: la caja ya deja 3 px alrededor del texto original
## (recolocar_bocadillos.py) y la altura de línea de la fuente trae su propio
## interlineado; lo que no puede pasar es que el Label sea más alto que la caja,
## porque entonces crece y el texto centrado se sale del globo.
func cabe(texto: String, ancho: float, alto: float, tam_diseno: int) -> bool:
	var util_ancho := ancho - 2.0 * MARGEN_GLOBO
	if util_ancho <= 0.0 or alto <= 0.0:
		return false
	# LIMITACIÓN CONOCIDA: un texto con letras que la fuente no trae (nombres en
	# cirílico o chino de los créditos) se dibuja con una fuente del sistema de otra
	# altura de línea, y esa altura NO se puede medir con fiabilidad desde aquí
	# (TextParagraph y Label discrepan). No se mide: se manda al panel por norma.
	# Esos casos no están verificados por medida, solo por esta regla.
	for c in texto:
		if c != " " and c != "\n" and not FUENTE.has_char(c.unicode_at(0)):
			return false
	var tam := Tipografia.tam(tam_diseno)
	# Las palabras se separan también por los saltos de línea del texto: «toque\nfinal.»
	# son dos palabras, cada una en su línea, no una más ancha que la caja.
	for palabra in texto.replace("\n", " ").split(" ", false):
		if FUENTE.get_string_size(palabra, HORIZONTAL_ALIGNMENT_LEFT, -1, tam).x > util_ancho:
			return false
	# El alto lo dice un Label igual que el del globo (fuente, tamaño, ajuste de
	# línea, interlineado del tema), con el ancho útil: su alto mínimo es lo que
	# ocuparía. Contar líneas con un TextParagraph se quedaba corto unos píxeles
	# en los textos que llenan su caja (sin el line_spacing del Label).
	var m := _medidor()
	m.text = texto
	m.add_theme_font_size_override("font_size", tam)
	# Dos veces: el alto mínimo se calcula con el ancho que el Label ya tenía.
	m.size = Vector2(util_ancho, 1.0)
	m.size = Vector2(util_ancho, 1.0)
	return m.get_minimum_size().y <= alto


## Label oculto con el que mide cabe(). Vive en el visor, no en la página, porque
## _maquetar vacía la página cada vez.
var _medidor_label: Label = null

func _medidor() -> Label:
	if _medidor_label == null or not is_instance_valid(_medidor_label):
		_medidor_label = Label.new()
		_medidor_label.name = "Medidor"
		_medidor_label.visible = false
		_medidor_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_medidor_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_medidor_label.add_theme_font_override("font", FUENTE)
		_medidor_label.set_meta("sin_escala", true)
		_visor.add_child(_medidor_label)
	return _medidor_label


# ─── Maquetación ────────────────────────────────────────────────────────────

func _mostrar_pagina(pagina: int) -> void:
	_pagina = pagina
	_textura = ComicLibrary.pagina(_episodio, pagina)
	_bocadillos = ComicLibrary.bocadillos(_episodio, pagina)
	_desplazamiento = Vector2.ZERO
	_panel_oculto = false
	_indicador.text = "Página %d de %d" % [pagina + 1, _num_paginas]
	_boton_anterior.disabled = pagina == 0
	_boton_siguiente.text = "Siguiente >" if pagina + 1 < _num_paginas else "Terminar"
	_maquetar()


## Coloca la página con el zoom actual y reparte los bocadillos entre los que
## caben en su globo (Label) y los que van al panel.
func _maquetar() -> void:
	if _episodio.is_empty() or _textura == null or _visor.size.x <= 0.0:
		return
	for h in _pagina_nodo.get_children():
		_pagina_nodo.remove_child(h)
		h.queue_free()
	# Zoom 1 = página a todo el ancho del visor; las altas se recorren desplazando.
	var tam_tex := _textura.get_size()
	var ancho := _visor.size.x * _zoom
	_pagina_nodo.size = Vector2(ancho, ancho * tam_tex.y / tam_tex.x)

	var imagen := TextureRect.new()
	imagen.name = "Imagen"
	imagen.texture = _textura
	imagen.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	imagen.stretch_mode = TextureRect.STRETCH_SCALE
	imagen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	imagen.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pagina_nodo.add_child(imagen)

	_etiquetas.clear()
	_en_panel.clear()
	_cajas_usadas.clear()
	var tam := tam_texto_diseno()
	for i in _bocadillos.size():
		var b: Dictionary = _bocadillos[i]
		var cajas := cajas_bocadillo(i)
		var elegida := Rect2()
		for c in cajas:
			if cabe(b["texto"], c.size.x, c.size.y, tam):
				elegida = c
				break
		_cajas_usadas.append(elegida)
		if elegida.has_area():
			var suelto := not bool(b.get("globo", true))
			_etiquetas.append(_crear_etiqueta(b["texto"], elegida.position, elegida.size, tam, i, suelto))
		else:
			_etiquetas.append(null)
			_en_panel.append(i)
			_crear_marco(cajas[0].position, cajas[0].size, i)
	_llenar_panel(tam)
	_acotar_desplazamiento()
	_pagina_nodo.position = _desplazamiento
	_boton_zoom_menos.disabled = _zoom <= ZOOM_MIN + 0.001
	_boton_zoom_mas.disabled = _zoom >= ZOOM_MAX - 0.001
	_boton_texto_menos.disabled = _nivel_texto == 0
	_boton_texto_mas.disabled = _nivel_texto == TAMANOS_TEXTO.size() - 1


func _crear_etiqueta(texto: String, pos: Vector2, caja: Vector2, tam: int, i: int, suelto: bool = false) -> Label:
	var l := Label.new()
	l.name = "Bocadillo_%d" % i
	l.text = texto
	# El ajuste de línea ANTES que el tamaño: sin él, el ancho mínimo del Label es
	# la frase entera en una línea, el size se queda en ese mínimo (más ancho que
	# la caja) y el texto centrado se sale del globo por un lado.
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.clip_text = false
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", FUENTE)
	# Ya con el tamaño escalado y fuera del reescalado diferido de Tipografia: si
	# naciera al tamaño de diseño, el Label crecería a lo alto un fotograma para
	# que cupiera ese texto mayor y ya no encogería al reescalarse (el texto,
	# centrado, bajaría y se saldría del globo). Al cambiar de familia el lector
	# se vuelve a maquetar entero (_al_cambiar_familia).
	l.add_theme_font_size_override("font_size", Tipografia.tam(tam))
	l.set_meta("sin_escala", true)
	l.add_theme_color_override("font_color", Color.BLACK)
	if suelto:
		l.add_theme_color_override("font_outline_color", Color.WHITE)
		l.add_theme_constant_override("outline_size", CONTORNO_SUELTO)
	# El tamaño, dos veces. El alto mínimo de un Label con ajuste de línea depende
	# de su ancho actual y de su fuente, y el size nunca baja de ese mínimo:
	# - antes de entrar al árbol, para que ya tenga el ancho de la caja (dentro y
	#   con ancho 0, cada palabra iría en una línea y el mínimo sería enorme);
	# - y dentro, porque fuera del árbol mide con la fuente por defecto del tema
	#   (no con sus overrides) y el alto se quedaría en ese mínimo, más alto.
	l.position = pos
	l.size = caja
	_pagina_nodo.add_child(l)
	l.size = caja
	return l


## Marco que señala en la página el globo cuyo texto está en el panel.
func _crear_marco(pos: Vector2, caja: Vector2, i: int) -> void:
	var m := ReferenceRect.new()
	m.name = "Marco_%d" % i
	m.editor_only = false
	m.border_color = COLOR_MARCO
	m.border_width = 2.0
	m.position = pos
	m.size = Vector2(maxf(caja.x, 4.0), maxf(caja.y, 4.0))
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pagina_nodo.add_child(m)


func _llenar_panel(tam: int) -> void:
	for h in _lista.get_children():
		_lista.remove_child(h)
		h.queue_free()
	_panel.visible = not _en_panel.is_empty()
	for i in _en_panel:
		var l := Label.new()
		l.text = _bocadillos[i]["texto"]
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.add_theme_font_override("font", FUENTE)
		l.add_theme_font_size_override("font_size", maxi(tam, TAMANOS_TEXTO[1]))
		_lista.add_child(l)
	_aplicar_panel_oculto()


func _alternar_panel() -> void:
	_panel_oculto = not _panel_oculto
	_aplicar_panel_oculto()


func _aplicar_panel_oculto() -> void:
	_desplazable.visible = not _panel_oculto
	_boton_panel.text = "Mostrar" if _panel_oculto else "Ocultar"


## Si la página (con zoom) es mayor que el visor, no se puede arrastrar más allá
## de sus bordes; si es menor en un eje, queda centrada en él.
func _acotar_desplazamiento() -> void:
	var libre := _visor.size - _pagina_nodo.size
	for eje in 2:
		if libre[eje] >= 0.0:
			_desplazamiento[eje] = libre[eje] / 2.0
		else:
			_desplazamiento[eje] = clampf(_desplazamiento[eje], libre[eje], 0.0)


func _al_cambiar_familia(_id: String) -> void:
	_maquetar()


# ─── Entradas ───────────────────────────────────────────────────────────────

func _al_entrar_visor(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				_arrastrando = event.pressed
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if not event.pressed:
					return
				var arriba: bool = event.button_index == MOUSE_BUTTON_WHEEL_UP
				if event.ctrl_pressed:
					cambiar_zoom(PASO_ZOOM if arriba else 1.0 / PASO_ZOOM)
				else:
					desplazar(Vector2(0, PASO_DESPLAZAR if arriba else -PASO_DESPLAZAR))
	elif event is InputEventMouseMotion and _arrastrando:
		desplazar(event.relative)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		salir.emit()
	elif event.is_action_pressed("ui_right") or event.is_action_pressed("ui_accept"):
		siguiente()
	elif event.is_action_pressed("ui_left"):
		anterior()
	elif event.is_action_pressed("ui_down"):
		desplazar(Vector2(0, -PASO_DESPLAZAR))
	elif event.is_action_pressed("ui_up"):
		desplazar(Vector2(0, PASO_DESPLAZAR))
	elif event is InputEventKey and event.pressed and not event.echo \
			and (event.keycode == KEY_EQUAL or event.keycode == KEY_PLUS or event.keycode == KEY_KP_ADD):
		cambiar_zoom(PASO_ZOOM)
	elif event is InputEventKey and event.pressed and not event.echo \
			and (event.keycode == KEY_MINUS or event.keycode == KEY_KP_SUBTRACT):
		cambiar_zoom(1.0 / PASO_ZOOM)
	else:
		return
	get_viewport().set_input_as_handled()
