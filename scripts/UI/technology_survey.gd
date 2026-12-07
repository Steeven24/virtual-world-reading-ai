## Formulario obligatorio SUS (10 × 1-5) + TAM (12 × 1-7).
## Evalúa el mundo virtual completo, no la zona de cómics.
##
## Cada afirmación va en una fila con su escala al lado, y los extremos de la
## escala encima de los botones, para que una sección quepa sin scroll a la
## resolución base. En la evaluación con alumnos la opción marcada era casi igual
## de oscura que las demás (no sabían si habían respondido) y el scroll los
## desorientaba: la última afirmación quedaba cortada y la sección siguiente se
## abría a media altura.
extends CanvasLayer

signal cerrado
signal completada

const PAGINAS := [
	{
		"title": "Usabilidad (SUS) · 1 de 2",
		"help": "Indica cuánto estás de acuerdo con cada afirmación (de 1 a 5).",
		"scale": 5,
		"items": [
			["sus_1", "Creo que me gustaría usar este mundo virtual frecuentemente."],
			["sus_2", "Me ha parecido innecesariamente complejo este mundo virtual."],
			["sus_3", "El mundo virtual me ha parecido fácil de usar."],
			["sus_4", "Creo que necesitaría ayuda de una persona con conocimientos técnicos para usar este mundo virtual."],
			["sus_5", "Las distintas funciones de este mundo virtual me han parecido bien integradas."],
		],
	},
	{
		"title": "Usabilidad (SUS) · 2 de 2",
		"help": "Responde según tu experiencia completa en el mundo virtual (de 1 a 5).",
		"scale": 5,
		"items": [
			["sus_6", "Creo que el mundo virtual es demasiado inconsistente."],
			["sus_7", "Imagino que la mayoría de las personas aprendería a usar este mundo virtual muy rápidamente."],
			["sus_8", "El mundo virtual me ha parecido engorroso de usar."],
			["sus_9", "Me sentí con confianza al usar este mundo virtual."],
			["sus_10", "Tuve que aprender muchas cosas antes de poder usar este mundo virtual."],
		],
	},
	{
		"title": "Utilidad percibida (TAM)",
		"help": "Atención: ahora la escala va de 1 a 7.",
		"scale": 7,
		"items": [
			["tam_pu_1", "El mundo virtual me permitió completar más rápidamente las actividades de comprensión lectora."],
			["tam_pu_2", "Usar el mundo virtual mejoró mi desempeño en comprensión lectora."],
			["tam_pu_3", "Usar el mundo virtual aumentó mi productividad en las actividades de lectura."],
			["tam_pu_4", "Usar el mundo virtual aumentó mi eficacia en las actividades de comprensión lectora."],
			["tam_pu_5", "El mundo virtual hizo más fáciles las actividades de comprensión lectora."],
			["tam_pu_6", "El mundo virtual me resultó útil para aprender y practicar comprensión lectora."],
		],
	},
	{
		"title": "Facilidad de uso percibida (TAM)",
		"help": "Última sección · la escala sigue de 1 a 7.",
		"scale": 7,
		"items": [
			["tam_peou_1", "Aprender a utilizar el mundo virtual me resultó fácil."],
			["tam_peou_2", "Me resultó fácil hacer que el mundo virtual respondiera como yo quería."],
			["tam_peou_3", "Mi interacción con el mundo virtual fue clara y comprensible."],
			["tam_peou_4", "El mundo virtual me pareció flexible al interactuar con él."],
			["tam_peou_5", "Me resultó fácil adquirir habilidad para usar el mundo virtual."],
			["tam_peou_6", "El mundo virtual me pareció fácil de usar."],
		],
	},
]

## La opción marcada va rellena de dorado con el número oscuro; las demás, solo
## con borde. Así se distingue de un vistazo (y no solo por el color).
const COLOR_MARCADA := Color(0.93, 0.79, 0.28)
const COLOR_MARCADA_HOVER := Color(1.0, 0.88, 0.45)
const COLOR_TEXTO_MARCADA := Color(0.08, 0.07, 0.04)
const COLOR_TEXTO_OPCION := Color(0.92, 0.92, 0.95)
const COLOR_FONDO_OPCION := Color(1, 1, 1, 0.04)
const COLOR_FONDO_OPCION_HOVER := Color(1, 1, 1, 0.14)
const COLOR_BORDE_OPCION := Color(1, 1, 1, 0.45)
const COLOR_FILA_PAR := Color(1, 1, 1, 0.05)
const COLOR_PENDIENTE := Color(1, 0.45, 0.4)
const COLOR_TENUE := Color(0.62, 0.64, 0.72)
const ANCHO_OPCION := 46
const ALTO_OPCION := 38
const SEPARACION_OPCIONES := 8
const MARGEN_FILA := 10

var _page := 0
var _answers := {}
var _groups: Array[ButtonGroup] = []
var _submitting := false
## Fila de cada afirmación de la sección visible, por clave.
var _filas := {}
## Afirmaciones sin responder señaladas al intentar avanzar.
var _pendientes: Array[String] = []

@onready var _title: Label = %SectionTitle
@onready var _help: Label = %ScaleHelp
@onready var _scale_ends: HBoxContainer = %ScaleEnds
@onready var _scroll: ScrollContainer = %Scroll
@onready var _answered: Label = %Answered
@onready var _questions: VBoxContainer = %Questions
@onready var _progress: Label = %Progress
@onready var _error: Label = %Error
@onready var _previous: Button = %Previous
@onready var _next: Button = %Next
@onready var _close: Button = %Close


func _ready() -> void:
	_previous.pressed.connect(_go_previous)
	_next.pressed.connect(_go_next)
	_close.pressed.connect(_try_close)
	SurveyManager.submission_finished.connect(_on_submission_finished)
	_render_page()


func _exit_tree() -> void:
	if SurveyManager.submission_finished.is_connected(_on_submission_finished):
		SurveyManager.submission_finished.disconnect(_on_submission_finished)


func _render_page() -> void:
	# Fuera del árbol ya: con queue_free las filas viejas seguían midiendo un
	# fotograma junto a las nuevas.
	for child in _questions.get_children():
		_questions.remove_child(child)
		child.queue_free()
	_groups.clear()
	_filas.clear()
	_pendientes.clear()
	var data: Dictionary = PAGINAS[_page]
	var scale := int(data["scale"])
	_title.text = data["title"]
	_help.text = data["help"]
	_progress.text = "Paso %d de %d" % [_page + 1, PAGINAS.size()]
	_previous.visible = _page > 0
	_next.text = "Enviar y desbloquear" if _page == PAGINAS.size() - 1 else "Siguiente"
	_error.text = ""
	_build_scale_ends(scale)
	var index := 0
	for item in data["items"]:
		_questions.add_child(_build_question(str(item[0]), str(item[1]), scale, index))
		index += 1
	# Cada sección empieza arriba aunque la anterior se dejara desplazada.
	_scroll.scroll_vertical = 0
	_update_answered()


## Los extremos de la escala, encima de la columna de botones.
func _build_scale_ends(scale: int) -> void:
	for child in _scale_ends.get_children():
		_scale_ends.remove_child(child)
		child.queue_free()
	_scale_ends.custom_minimum_size.x = _scale_width(scale)
	for extremo in [["Totalmente\nen desacuerdo", HORIZONTAL_ALIGNMENT_LEFT], ["Totalmente\nde acuerdo", HORIZONTAL_ALIGNMENT_RIGHT]]:
		var label := Label.new()
		label.text = extremo[0]
		label.horizontal_alignment = extremo[1]
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.add_theme_font_size_override("font_size", 13)
		label.add_theme_color_override("font_color", COLOR_TENUE)
		_scale_ends.add_child(label)
	# Alinea con los botones, que están dentro del margen derecho de la fila.
	var margen := Control.new()
	margen.custom_minimum_size.x = MARGEN_FILA
	_scale_ends.add_child(margen)


func _scale_width(scale: int) -> int:
	return scale * ANCHO_OPCION + (scale - 1) * SEPARACION_OPCIONES


func _build_question(key: String, text: String, scale: int, index: int) -> Control:
	var fila := PanelContainer.new()
	var fondo := StyleBoxFlat.new()
	# Filas alternas para seguir con la vista de la afirmación a su escala.
	fondo.bg_color = COLOR_FILA_PAR if index % 2 == 0 else Color(0, 0, 0, 0)
	fondo.set_corner_radius_all(8)
	fondo.set_border_width_all(2)
	fondo.border_color = Color(0, 0, 0, 0)
	fondo.content_margin_left = 12
	fondo.content_margin_right = MARGEN_FILA
	fondo.content_margin_top = 5
	fondo.content_margin_bottom = 5
	fila.add_theme_stylebox_override("panel", fondo)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	fila.add_child(row)
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 17)
	row.add_child(label)
	fila.set_meta("label", label)

	var escala := HBoxContainer.new()
	escala.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	escala.add_theme_constant_override("separation", SEPARACION_OPCIONES)
	var group := ButtonGroup.new()
	_groups.append(group)
	for value in range(1, scale + 1):
		var button := Button.new()
		button.text = str(value)
		button.toggle_mode = true
		button.button_group = group
		button.custom_minimum_size = Vector2(ANCHO_OPCION, ALTO_OPCION)
		button.focus_mode = Control.FOCUS_NONE
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.set_meta("value", value)
		button.set_meta("key", key)
		_style_option(button)
		button.button_pressed = int(_answers.get(key, 0)) == value
		button.pressed.connect(_select_answer.bind(key, value))
		escala.add_child(button)
	row.add_child(escala)
	_filas[key] = fila
	return fila


func _style_option(button: Button) -> void:
	button.add_theme_stylebox_override("normal", _option_box(COLOR_FONDO_OPCION, COLOR_BORDE_OPCION))
	button.add_theme_stylebox_override("hover", _option_box(COLOR_FONDO_OPCION_HOVER, COLOR_MARCADA))
	button.add_theme_stylebox_override("pressed", _option_box(COLOR_MARCADA, COLOR_MARCADA))
	button.add_theme_stylebox_override("hover_pressed", _option_box(COLOR_MARCADA_HOVER, COLOR_MARCADA_HOVER))
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	button.add_theme_color_override("font_color", COLOR_TEXTO_OPCION)
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_color_override("font_pressed_color", COLOR_TEXTO_MARCADA)
	button.add_theme_color_override("font_hover_pressed_color", COLOR_TEXTO_MARCADA)


func _option_box(fondo: Color, borde: Color) -> StyleBoxFlat:
	var caja := StyleBoxFlat.new()
	caja.bg_color = fondo
	caja.border_color = borde
	caja.set_border_width_all(2)
	caja.set_corner_radius_all(8)
	return caja


func _select_answer(key: String, value: int) -> void:
	_answers[key] = value
	if key in _pendientes:
		_pendientes.erase(key)
		_mark_pending(key, false)
		if _pendientes.is_empty():
			_error.text = ""
	_update_answered()


## Señala (o deja de señalar) una afirmación sin responder.
func _mark_pending(key: String, pending: bool) -> void:
	var fila: PanelContainer = _filas.get(key)
	if fila == null:
		return
	var fondo := fila.get_theme_stylebox("panel") as StyleBoxFlat
	fondo.border_color = COLOR_PENDIENTE if pending else Color(0, 0, 0, 0)
	var label: Label = fila.get_meta("label")
	if pending:
		label.add_theme_color_override("font_color", COLOR_PENDIENTE)
	else:
		label.remove_theme_color_override("font_color")


func _update_answered() -> void:
	var items: Array = PAGINAS[_page]["items"]
	var hechas := 0
	for item in items:
		if int(_answers.get(str(item[0]), 0)) > 0:
			hechas += 1
	_answered.text = "Respondidas: %d de %d" % [hechas, items.size()]
	_answered.add_theme_color_override("font_color", COLOR_MARCADA if hechas == items.size() else COLOR_TENUE)


## Claves de las afirmaciones señaladas como pendientes en la sección visible.
func pendientes() -> Array[String]:
	return _pendientes.duplicate()


func _current_page_complete() -> bool:
	for item in PAGINAS[_page]["items"]:
		if int(_answers.get(str(item[0]), 0)) == 0:
			return false
	return true


func _go_previous() -> void:
	if _submitting or _page == 0:
		return
	_page -= 1
	_render_page()


func _go_next() -> void:
	if _submitting:
		return
	if not _current_page_complete():
		_pendientes.clear()
		for item in PAGINAS[_page]["items"]:
			var key := str(item[0])
			var falta := int(_answers.get(key, 0)) == 0
			if falta:
				_pendientes.append(key)
			_mark_pending(key, falta)
		_error.text = "Falta responder %s, marcada%s en rojo." % [
			"1 afirmación" if _pendientes.size() == 1 else "%d afirmaciones" % _pendientes.size(),
			"" if _pendientes.size() == 1 else "s",
		]
		_scroll.ensure_control_visible(_filas[_pendientes[0]])
		return
	if _page < PAGINAS.size() - 1:
		_page += 1
		_render_page()
		return
	_submit()


func _submit() -> void:
	_submitting = true
	_set_buttons_disabled(true)
	_error.text = "Guardando tus respuestas…"
	SurveyManager.submit(
		_collect("sus", 10),
		_collect("tam_pu", 6),
		_collect("tam_peou", 6),
	)


func _collect(prefix: String, count: int) -> Array:
	var values := []
	for i in range(1, count + 1):
		values.append(int(_answers.get("%s_%d" % [prefix, i], 0)))
	return values


func _set_buttons_disabled(disabled: bool) -> void:
	_previous.disabled = disabled
	_next.disabled = disabled
	_close.disabled = disabled
	# Se ignoran los clics en vez de deshabilitar: un botón deshabilitado pierde
	# el dorado y, mientras se guarda, parecería que se borraron las respuestas.
	for group in _groups:
		for button in group.get_buttons():
			button.mouse_filter = Control.MOUSE_FILTER_IGNORE if disabled else Control.MOUSE_FILTER_STOP


func _on_submission_finished(success: bool, error: String) -> void:
	_submitting = false
	if success:
		completada.emit()
		return
	_set_buttons_disabled(false)
	_error.text = error


func _try_close() -> void:
	if not _submitting:
		cerrado.emit()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not _submitting:
		cerrado.emit()
		get_viewport().set_input_as_handled()


func answer_count() -> int:
	return _answers.size()


func current_page() -> int:
	return _page
