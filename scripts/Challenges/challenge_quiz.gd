## Script genérico para el desafío de selección múltiple.
## Recibe los datos de la pregunta desde GameSession y puebla la UI dinámicamente.
##
## Se usa la MISMA escena para los 3 niveles (Literal, Inferencial, Crítico).
## La diferencia es solo el contenido de la pregunta y las opciones.
extends Control

# ─── Constantes ──────────────────────────────────────────────────────────────

## Colores para los botones de opciones.
const COLOR_NORMAL := Color(0.15, 0.15, 0.22, 1.0)
const COLOR_HOVER := Color(0.22, 0.22, 0.32, 1.0)
const COLOR_CORRECT := Color(0.1, 0.55, 0.2, 1.0)
const COLOR_INCORRECT := Color(0.65, 0.12, 0.12, 1.0)
const COLOR_DEBUG_HINT := Color(0.1, 0.45, 0.18, 0.3)
const COLOR_LETTER := Color(0.85, 0.75, 0.3, 1.0)

## Fuente del proyecto para aplicar a los botones generados dinámicamente.
const FONT_PATH := "res://fonts/fuente_juego.tres"

# ─── Nodos referenciados ─────────────────────────────────────────────────────

@onready var level_badge: Label = %LevelBadge
@onready var debug_label: Label = %DebugLabel
@onready var question_label: RichTextLabel = %QuestionLabel
@onready var options_container: VBoxContainer = %OptionsContainer
@onready var feedback_panel: PanelContainer = %FeedbackPanel
@onready var result_label: Label = %ResultLabel
@onready var justification_label: RichTextLabel = %JustificationLabel
@onready var assistant_sprite: Sprite2D = %AssistantSprite
@onready var continue_button: Button = %ContinueButton
@onready var background: TextureRect = %Background

# ─── Estado interno ──────────────────────────────────────────────────────────

var _current_question: Dictionary = {}
var _answered: bool = false
var _was_correct: bool = false
var _font: Font = null
## Pregunta cuya retroalimentación se está esperando, para descartar una
## respuesta que llegue tarde cuando el alumno ya avanzó.
var _esperando_feedback_id: int = -1
## Justificación fija de la pregunta. Se guarda para poder mostrarla si la
## IA no responde.
var _justificacion_fija: String = ""
## Animación de los puntos suspensivos mientras se espera a la IA.
var _tween_cargando: Tween = null

# ─── Ciclo de vida ───────────────────────────────────────────────────────────

func _ready() -> void:
	# Precargar la fuente del proyecto
	_font = load(FONT_PATH)
	if SceneManager and _font:
		SceneManager.ensure_fallbacks(_font)

	feedback_panel.visible = false
	continue_button.visible = false

	continue_button.pressed.connect(_on_continue_pressed)

	# La corrección la escribe la IA de LecturaIA. Llega después, así que
	# el panel se pinta antes con la justificación fija de la pregunta.
	NpcChatAPI.feedback_received.connect(_on_feedback_received)
	NpcChatAPI.feedback_failed.connect(_on_feedback_failed)

	_load_question()


# ─── Carga de datos ──────────────────────────────────────────────────────────

func _load_question() -> void:
	_current_question = GameSession.get_current_question()

	if _current_question.is_empty():
		push_error("[ChallengeQuiz] No hay pregunta disponible")
		_show_error("No hay preguntas disponibles para este nivel.")
		return

	# Header
	var level_name: String = GameSession.get_current_level()
	var progress: String = GameSession.get_progress_text()
	level_badge.text = "Nivel %s • %s" % [level_name, progress]

	# Debug: mostrar respuesta correcta
	if GameSession.DEBUG_SHOW_ANSWER:
		var correct: String = str(_current_question.get("correct_answer", ""))
		if correct.is_empty():
			debug_label.text = "🔑 DEBUG: el servidor no envió la respuesta (VW_DEBUG_ANSWERS=1 en Docker/.env)"
		else:
			debug_label.text = "🔑 DEBUG: respuesta correcta %s" % correct
		debug_label.visible = true
	else:
		debug_label.visible = false

	# Pregunta
	var q_text: String = str(_current_question.get("question_text", ""))
	question_label.text = "[color=white]%s[/color]" % q_text

	# Opciones
	_create_option_buttons()

	_answered = false


func _create_option_buttons() -> void:
	# Limpiar opciones anteriores
	for child in options_container.get_children():
		child.queue_free()

	var answers: Array = _current_question.get("answers", [])

	for answer in answers:
		var letter: String = str(answer.get("letter", ""))
		var text: String = str(answer.get("answer_text", ""))

		var button := Button.new()
		# Las opciones suenan a acierto o error, no a clic.
		button.set_meta("sin_clic", true)
		button.text = "  %s)  %s" % [letter, text]
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size = Vector2(0, 60)

		# Estilizar el botón
		var stylebox := StyleBoxFlat.new()
		stylebox.bg_color = COLOR_NORMAL
		stylebox.corner_radius_top_left = 8
		stylebox.corner_radius_top_right = 8
		stylebox.corner_radius_bottom_left = 8
		stylebox.corner_radius_bottom_right = 8
		stylebox.content_margin_left = 16
		stylebox.content_margin_right = 16
		stylebox.content_margin_top = 8
		stylebox.content_margin_bottom = 8

		button.add_theme_stylebox_override("normal", stylebox)

		var hover_style := stylebox.duplicate()
		hover_style.bg_color = COLOR_HOVER
		button.add_theme_stylebox_override("hover", hover_style)

		button.add_theme_color_override("font_color", Color.WHITE)
		button.add_theme_font_size_override("font_size", 18)
		if _font:
			button.add_theme_font_override("font", _font)

		# Debug: resaltar la respuesta correcta sutilmente
		if GameSession.DEBUG_SHOW_ANSWER:
			var correct_answer: String = str(_current_question.get("correct_answer", ""))
			if letter == correct_answer:
				var debug_style := stylebox.duplicate()
				debug_style.bg_color = COLOR_DEBUG_HINT
				debug_style.border_color = COLOR_CORRECT
				debug_style.border_width_left = 3
				debug_style.border_width_right = 3
				debug_style.border_width_top = 3
				debug_style.border_width_bottom = 3
				button.add_theme_stylebox_override("normal", debug_style)

		button.pressed.connect(_on_option_pressed.bind(letter))
		options_container.add_child(button)

	# Manejable con teclado: las flechas recorren las opciones y Enter, Espacio
	# o E eligen la que esté enfocada. Antes solo respondía al ratón, porque
	# ningún botón llegaba a tener el foco.
	var opciones: Array[Button] = []
	for child in options_container.get_children():
		if child is Button:
			opciones.append(child)
	DialogFocus.encadenar(opciones, true)
	if not opciones.is_empty():
		DialogFocus.enfocar(opciones[0])


# ─── Interacción ─────────────────────────────────────────────────────────────

func _on_option_pressed(letter: String) -> void:
	if _answered:
		return

	_answered = true

	# Validar respuesta
	for option in options_container.get_children():
		if option is Button:
			option.disabled = true
	var result: Dictionary = await GameSession.submit_answer(letter)
	if not is_inside_tree():
		return
	if result.has("error"):
		_answered = false
		feedback_panel.visible = true
		result_label.text = "No se pudo confirmar la respuesta"
		justification_label.bbcode_enabled = false
		justification_label.text = str(result["error"])
		for option in options_container.get_children():
			if option is Button:
				option.disabled = false
		return
	_was_correct = result.get("correct", false)
	Sonido.efecto("acierto" if _was_correct else "error")
	var justification: String = str(result.get("justification", ""))
	var correct_letter: String = str(result.get("correct_answer", ""))
	var points: int = result.get("points_earned", 0)

	# Colorear los botones
	_highlight_answers(letter, correct_letter)

	# La corrección la escribe la IA y tarda unos segundos. Mientras tanto
	# se avisa de que está cargando, en vez de enseñar el texto fijo y
	# cambiarlo de golpe cuando llega, que resultaba brusco y se cortaba a
	# media lectura. El texto fijo queda de reserva por si la IA falla.
	var penalty: int = result.get("penalty", 0)
	_justificacion_fija = justification
	_show_feedback(_was_correct, justification, points, penalty)
	_pedir_feedback_ia(letter)


func _highlight_answers(selected: String, correct: String) -> void:
	var idx := 0
	var answers: Array = _current_question.get("answers", [])

	for child in options_container.get_children():
		if child is Button and idx < answers.size():
			var letter: String = str(answers[idx].get("letter", ""))
			child.disabled = true

			var style := StyleBoxFlat.new()
			style.corner_radius_top_left = 8
			style.corner_radius_top_right = 8
			style.corner_radius_bottom_left = 8
			style.corner_radius_bottom_right = 8
			style.content_margin_left = 16
			style.content_margin_right = 16
			style.content_margin_top = 8
			style.content_margin_bottom = 8

			if letter == correct:
				style.bg_color = COLOR_CORRECT
				style.border_color = Color(0.2, 0.8, 0.3, 1.0)
				style.border_width_left = 2
				style.border_width_right = 2
				style.border_width_top = 2
				style.border_width_bottom = 2
			elif letter == selected and selected != correct:
				style.bg_color = COLOR_INCORRECT
				style.border_color = Color(0.9, 0.2, 0.2, 1.0)
				style.border_width_left = 2
				style.border_width_right = 2
				style.border_width_top = 2
				style.border_width_bottom = 2
			else:
				style.bg_color = Color(0.15, 0.15, 0.22, 0.5)

			child.add_theme_stylebox_override("normal", style)
			child.add_theme_stylebox_override("disabled", style)

		idx += 1


func _show_feedback(correct: bool, justification: String, points: int = 0, penalty: int = 0) -> void:
	feedback_panel.visible = true
	continue_button.visible = true

	if correct:
		result_label.text = "¡Correcto! +%d pts" % points
		result_label.add_theme_color_override("font_color", COLOR_CORRECT)
	else:
		result_label.text = "Incorrecto -%d pts" % penalty
		result_label.add_theme_color_override("font_color", COLOR_INCORRECT)

	justification_label.bbcode_enabled = true
	justification_label.text = "[color=white]%s[/color]" % justification

	# Activar animación del asistente (reemplazado por Teacher estático)
	# if assistant_sprite:
	# 	assistant_sprite.play("default")

	# Animación de aparición
	feedback_panel.modulate.a = 0.0
	var tween := create_tween().set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tween.tween_property(feedback_panel, "modulate:a", 1.0, 0.4)

	# Las opciones quedan deshabilitadas: el foco pasa a Continuar para poder
	# seguir con Enter sin tocar el ratón.
	DialogFocus.marcar(continue_button)
	DialogFocus.enfocar(continue_button)


# ─── Retroalimentación de la IA ──────────────────────────────────────────────

## Pide la corrección a LecturaIA para la opción que acaba de elegir el alumno.
func _pedir_feedback_ia(letter: String) -> void:
	var question_id: int = int(_current_question.get("id", 0))
	var reading_id: int = int(GameSession.current_reading.get("id", 0))
	if question_id <= 0 or reading_id <= 0:
		# Sin datos para pedirla: se queda la justificación de siempre.
		return
	_esperando_feedback_id = question_id
	_mostrar_cargando()
	NpcChatAPI.request_feedback(reading_id, question_id, letter)


## Puntos suspensivos animados mientras la IA redacta la corrección.
func _mostrar_cargando() -> void:
	if not is_instance_valid(justification_label):
		return
	_detener_cargando()
	justification_label.text = "[color=#b9c2d0][i]Cargando[/i][/color]"
	_tween_cargando = create_tween().set_loops()
	for puntos in ["", ".", "..", "..."]:
		_tween_cargando.tween_callback(
			func() -> void:
				if is_instance_valid(justification_label):
					justification_label.text = (
						"[color=#b9c2d0][i]Cargando%s[/i][/color]" % puntos)
		)
		_tween_cargando.tween_interval(0.35)


func _detener_cargando() -> void:
	if _tween_cargando != null and _tween_cargando.is_valid():
		_tween_cargando.kill()
	_tween_cargando = null


func _on_feedback_received(question_id: int, texto: String) -> void:
	# Puede llegar cuando el alumno ya pasó a la siguiente pregunta.
	if question_id != _esperando_feedback_id or not is_instance_valid(justification_label):
		return
	_esperando_feedback_id = -1
	_detener_cargando()
	# El texto viene de un modelo: un «[» suelto se leería como etiqueta BBCode.
	justification_label.text = "[color=white]%s[/color]" % texto.replace("[", "[lb]")


func _on_feedback_failed(question_id: int, error: String) -> void:
	if question_id != _esperando_feedback_id:
		return
	_esperando_feedback_id = -1
	_detener_cargando()
	# Sin ruido para el alumno: cae a la justificación de siempre, que es
	# mejor que dejarlo mirando un "Cargando" que no termina.
	if is_instance_valid(justification_label):
		justification_label.text = "[color=white]%s[/color]" % _justificacion_fija
	push_warning("[ChallengeQuiz] Sin retroalimentación de la IA: %s" % error)


func _show_error(message: String) -> void:
	question_label.text = "[color=red][center]%s[/center][/color]" % message
	for child in options_container.get_children():
		child.queue_free()


# ─── Navegación ──────────────────────────────────────────────────────────────

func _on_continue_pressed() -> void:
	# Si se avanza antes de que llegue la IA, la animación no debe seguir
	# viva en la siguiente pregunta.
	_detener_cargando()
	_esperando_feedback_id = -1
	var next_scene: String = GameSession.advance_to_next()
	if next_scene.is_empty():
		# Fallback al lobby
		next_scene = GameSession.lobby_scene
	SceneManager.transition_to(next_scene)
