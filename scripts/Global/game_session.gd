## Controlador de sesión de juego.
## Mantiene el estado entre cambios de escena: lectura activa, preguntas,
## nivel de comprensión actual, resultados del jugador.
##
## Registrar como Autoload: Project Settings → Autoload → "GameSession"
extends Node

func _ready() -> void:
	# Para facilitar las pruebas en el editor, reseteamos el tutorial y todas
	# las guías en cada inicio, así aparecen una vez por sesión de depuración.
	if OS.has_feature("editor"):
		print("[GameSession] Ejecución desde el editor: Forzando tutorial y guías para esta sesión.")
		_reset_hints_for_editor()
		
	# Escuchar evento de sesión invalidada
	if AuthManager.has_signal("session_invalidated"):
		AuthManager.session_invalidated.connect(_on_session_invalidated)


func _on_session_invalidated() -> void:
	is_active = false
	current_reading.clear()
	current_typology = ""
	current_level_index = 0
	current_question_index = 0
	level_questions.clear()
	results.clear()
	_current_session_score = 0
	print("[GameSession] Sesión de juego abortada por sesión invalidada")


# ─── Señales ─────────────────────────────────────────────────────────────────

## Emitida cuando la lectura completa se carga (con preguntas).
signal session_ready
## Emitida si falla la carga de la sesión.
signal session_failed(error: String)
## Emitida cuando la puntuación cambia (para actualizar HUD).
signal score_changed(total_score: int)
## Emitida cuando se desbloquea un logro nuevo.
signal achievement_unlocked(achievement_id: String, achievement_name: String)

# ─── Constantes ──────────────────────────────────────────────────────────────

## Niveles de comprensión en orden de progresión.
const LEVELS: Array[String] = ["Literal", "Inferencial", "Critico"]

## Cantidad de preguntas aleatorias por nivel.
const QUESTIONS_PER_LEVEL: int = 2

## Mostrar la respuesta correcta en los desafíos (solo para desarrollo).
## La API solo la envía si el servidor tiene VW_DEBUG_ANSWERS=1, y el juego
## exportado nunca la muestra: OS.is_debug_build() es falso en la exportación.
const DEBUG_SHOW_ANSWER_FLAG: bool = false
var DEBUG_SHOW_ANSWER: bool:
	get: return DEBUG_SHOW_ANSWER_FLAG and OS.is_debug_build()

## Puntos por respuesta correcta según nivel.
const POINTS_BY_LEVEL: Dictionary = {
	"Literal": 10,
	"Inferencial": 20,
	"Critico": 30,
}

## Penalización por respuesta incorrecta según nivel (escalada).
const PENALTY_BY_LEVEL: Dictionary = {
	"Literal": 3,
	"Inferencial": 5,
	"Critico": 8,
}

## Bonus por completar un nivel sin errores (2/2 correctas).
const LEVEL_PERFECT_BONUS: int = 15

## Bonus por completar los 3 niveles de una lectura.
const SESSION_COMPLETE_BONUS: int = 50

## Bonus adicional por sesión perfecta (0 errores en toda la sesión).
const SESSION_PERFECT_BONUS: int = 25

## Lecturas para «Lector ávido». Las tipologías aprobadas se cierran, así que
## quien aprueba todo a la primera juega exactamente 4.
const LOGRO_LECTOR_AVIDO_SESIONES: int = 4

## Aciertos acumulados en un nivel para su Estrella. Con 4 lecturas de 2
## preguntas por nivel, el máximo posible es 8.
const LOGRO_ESTRELLA_ACIERTOS: int = 6

## Señal emitida al completar una sesión con datos completos para progresión.
signal session_completed_with_data(typology: String, session_score: int, tools: Dictionary)

# ─── Rutas de escenas ────────────────────────────────────────────────────────

## Escena del quiz genérico.
const QUIZ_SCENE: String = "res://scenes/Challenges/Templates/quiz_challenge.tscn"

## Escena de resultados al completar la sesión.
const RESULTS_SCENE: String = "res://scenes/UI/session_results.tscn"

## Mapeo de tipologías textuales a sus escenarios (backgrounds) correspondientes.
## Las llaves deben coincidir exactamente con el valor devuelto por la API.
const TYPOLOGY_SCENES: Dictionary = {
	"Narrativo": {
		"level1": "res://scenes/Scenery/Section/Generic Level/generic_level1.tscn",
		"level23": "res://scenes/Scenery/Section/Generic Level/generic_level2-3.tscn"
	},
	"Descriptivo": {
		"level1": "res://scenes/Scenery/Section/Descriptivos/descriptivos_level1.tscn",
		"level23": "res://scenes/Scenery/Section/Descriptivos/descriptivos_level2-3.tscn"
	},
	"Argumentativo": {
		"level1": "res://scenes/Scenery/Section/Argumentativos/argumentativos_level1.tscn",
		"level23": "res://scenes/Scenery/Section/Argumentativos/argumentativos_level2-3.tscn"
	},
	"Expositivo": {
		"level1": "res://scenes/Scenery/Section/Expositivos/expositivos_level1.tscn",
		"level23": "res://scenes/Scenery/Section/Expositivos/expositivos_level2-3.tscn"
	}
}

## Escenas de niveles (escenarios intermedios).
## Estas se configuran al iniciar sesión según la lectura.
var level_scenes: Dictionary = {
	"Literal": "",       # Se configura dinámicamente (level 1 ya pasó, no se usa)
	"Inferencial": "",   # Path al level 2
	"Critico": "",       # Path al level 3
}

## Escena de retorno al completar todos los niveles.
var lobby_scene: String = ""

# ─── Estado de la sesión ─────────────────────────────────────────────────────

## Tiempos de seguimiento de la sesión (en segundos)
var session_start_time: float = 0.0
var reading_start_time: float = 0.0
var reading_end_time: float = 0.0

## Segundos de lectura y de sesión acumulados antes de la última reanudación.
## Los tics del motor vuelven a cero al recargar la página: el tiempo de una
## lectura retomada es lo guardado más lo jugado desde que se retomó.
var _segundos_lectura_previos: float = 0.0
var _segundos_total_previos: float = 0.0

## Lectura completa con preguntas (respuesta de /readings/{id}/full).
var current_reading: Dictionary = {}

## Tipología activa.
var current_typology: String = ""

## Nivel de comprensión actual (índice en LEVELS).
var current_level_index: int = 0

## Índice de la pregunta actual dentro del nivel (0 o 1).
var current_question_index: int = 0

## Preguntas seleccionadas para el nivel actual (2 aleatorias).
var level_questions: Array = []

## Historial de resultados: [{level, question_id, correct, letter_selected}]
var results: Array = []

## True si hay una sesión activa.
var is_active: bool = false

## Contador de errores en el nivel actual (para bonus perfecto).
var _level_errors: int = 0

## Registro de herramientas usadas durante la lectura.
## Se llena desde bookAndTools.gd al confirmar el inicio de desafíos.
var tools_used: Dictionary = {"highlight": false, "underline": false, "notes": false}

# ─── Sistema de puntuación ───────────────────────────────────────────────

## Datos de puntuación. Se reinicia al iniciar el juego.
## En el futuro, persistirá por usuario.
var score_data: Dictionary = {
	"total_score": 0,
	"sessions_completed": 0,
	"correct_by_level": {"Literal": 0, "Inferencial": 0, "Critico": 0},
	"incorrect_by_level": {"Literal": 0, "Inferencial": 0, "Critico": 0},
	"typologies_completed": [],
	"perfect_sessions": 0,
	"achievements": [],
	"best_scores_by_typology": {},
}

## Puntaje acumulado solo en la sesión actual (para comparar con best).
var _current_session_score: int = 0

## La última lectura terminada superó la marca que ya tenía su tipología
## (logro «En mejora»). Se calcula en _on_session_complete, antes de registrarla.
var _supero_marca_previa: bool = false

## Lo que cambió en la progresión al terminar la última lectura:
## {"aprobada_ahora": bool, "desbloqueada": String}. Vacío hasta que termina
## una lectura. Lo usa la pantalla de resultados.
var resultado_progresion: Dictionary = {}

# ─── Sistema de personajes ──────────────────────────────────────────────────

## Personaje seleccionado ("male" o "women").
var selected_character: String = "male"

## Sufijo para las animaciones (ej: "_women").
var anim_suffix: String = ""

## Cambia el personaje y actualiza el sufijo de animación.
func set_character(type: String) -> void:
	selected_character = type
	if type == "women":
		anim_suffix = "_women"
	else:
		anim_suffix = ""
	print("[GameSession] Personaje seleccionado: %s (Sufijo: '%s')" % [selected_character, anim_suffix])


# ─── Persistencia de guías vistas ────────────────────────────────────────────

const _PROGRESS_FILE: String = "user://progress.cfg"
const _PROGRESS_SECTION: String = "tutorial"
const _PROGRESS_KEY: String = "completed"

## Claves de las guías que solo se muestran una vez por jugador.
const HINT_BOOK_TOOLS: String = "book_tools_guide"
const HINT_INTRO_SAGE: String = "intro_sage"
const HINT_INTRO_TEACHER: String = "intro_teacher"

## Caché en memoria de los flags leídos de disco: clave -> bool.
## Evita releer progress.cfg cada vez que un NPC comprueba si ya se presentó.
var _hints_seen_cache: Dictionary = {}


## ¿El jugador ya vio la guía identificada por "key"?
## Se carga de disco la primera vez que se consulta y se cachea.
func is_hint_seen(key: String) -> bool:
	if _hints_seen_cache.has(key):
		return bool(_hints_seen_cache[key])

	var seen := false
	var cfg := ConfigFile.new()
	if cfg.load(_PROGRESS_FILE) == OK:
		seen = bool(cfg.get_value(_PROGRESS_SECTION, key, false))
	_hints_seen_cache[key] = seen
	return seen


## Marca la guía "key" como vista y lo persiste en disco.
func mark_hint_seen(key: String) -> void:
	_hints_seen_cache[key] = true
	var cfg := ConfigFile.new()
	# Cargamos antes de escribir para no perder las otras claves ya guardadas.
	cfg.load(_PROGRESS_FILE)
	cfg.set_value(_PROGRESS_SECTION, key, true)
	cfg.save(_PROGRESS_FILE)


## En ejecuciones desde el editor todas las guías vuelven a mostrarse una vez,
## para poder probarlas sin borrar user://progress.cfg a mano.
func _reset_hints_for_editor() -> void:
	for key: String in [
		_PROGRESS_KEY,
		HINT_BOOK_TOOLS,
		HINT_INTRO_SAGE,
		HINT_INTRO_TEACHER,
	]:
		_hints_seen_cache[key] = false


## ¿El jugador ya completó (o saltó) el tutorial guiado del Lobby?
func is_tutorial_completed() -> bool:
	return is_hint_seen(_PROGRESS_KEY)


## Marca el tutorial como completado y lo persiste en disco.
func mark_tutorial_completed() -> void:
	mark_hint_seen(_PROGRESS_KEY)


## Reinicia el flag del tutorial (útil para depuración / reset desde menú).
func reset_tutorial() -> void:
	_hints_seen_cache[_PROGRESS_KEY] = false
	var cfg := ConfigFile.new()
	cfg.load(_PROGRESS_FILE)
	cfg.set_value(_PROGRESS_SECTION, _PROGRESS_KEY, false)
	cfg.save(_PROGRESS_FILE)


# ─── API Pública ─────────────────────────────────────────────────────────────

## Deja la sesión lista para empezar una lectura nueva de la tipología dada.
## La lectura se pide después, al entrar en la sala (bookAndTools).
func reset_for_new_reading(typology: String) -> void:
	is_active = false
	current_reading = {}
	current_typology = typology
	current_level_index = 0
	current_question_index = 0
	results.clear()
	_current_session_score = 0
	_level_errors = 0
	reading_end_time = 0.0
	_segundos_lectura_previos = 0.0
	_segundos_total_previos = 0.0
	tools_used = {"highlight": false, "underline": false, "notes": false}
	resultado_progresion = {}


## Tipología de la lectura de progresión que hay en memoria, o "" si no hay
## ninguna.
func current_progression_typology() -> String:
	if is_active:
		return current_typology
	return ""


## Inicia una sesión de juego para la tipología dada.
## Llama a la API para obtener una lectura completa con preguntas.
## Configurar level_scenes y lobby_scene ANTES de llamar a esto,
## o usar configure_scenes() después.
func start_session(typology: String) -> void:
	current_typology = typology
	current_level_index = 0
	current_question_index = 0
	results.clear()
	_current_session_score = 0
	is_active = true
	
	# Inicializar tiempos
	session_start_time = Time.get_ticks_msec() / 1000.0
	reading_start_time = session_start_time
	reading_end_time = 0.0
	_segundos_lectura_previos = 0.0
	_segundos_total_previos = 0.0

	_connect_api()
	_pedir_lectura(typology)


## Registra el fin del tiempo de lectura y lo guarda con las herramientas
## usadas (bookAndTools las fija justo antes).
func end_reading() -> void:
	reading_end_time = Time.get_ticks_msec() / 1000.0
	print("[GameSession] Fin de lectura registrado. Tiempo de lectura: %d segundos" % segundos_lectura())
	guardar_progreso()


## true mientras se espera la lectura pedida por GameSession. El libro la mira
## para no reutilizar una lectura vieja ni pedir otra encima.
var esperando_lectura: bool = false


## Pide a la API la lectura siguiente (sin repetir y nunca sin intentos).
func _pedir_lectura(typology: String) -> void:
	esperando_lectura = true
	ReadingAPI.get_next_reading_full(typology)


## Configura las rutas de escenas para los niveles intermedios y el lobby.
func configure_scenes(inferencial_scene: String, critico_scene: String, return_scene: String) -> void:
	level_scenes["Inferencial"] = inferencial_scene
	level_scenes["Critico"] = critico_scene
	lobby_scene = return_scene


## Inicia la sesión usando datos ya cargados (desde caché del libro).
func start_session_with_data(data: Dictionary) -> void:
	current_reading = data
	current_typology = str(data.get("typology", ""))
	current_level_index = 0
	current_question_index = 0
	results.clear()
	_current_session_score = 0
	is_active = true
	
	# Inicializar tiempos
	session_start_time = Time.get_ticks_msec() / 1000.0
	reading_start_time = session_start_time
	reading_end_time = 0.0
	_segundos_lectura_previos = 0.0
	_segundos_total_previos = 0.0

	_prepare_level_questions()
	session_ready.emit()


## Retorna el nivel de comprensión actual como String.
func get_current_level() -> String:
	if current_level_index < LEVELS.size():
		return LEVELS[current_level_index]
	return ""


## Retorna la pregunta actual que debe mostrarse en el quiz.
func get_current_question() -> Dictionary:
	if current_question_index < level_questions.size():
		return level_questions[current_question_index]
	return {}


## Retorna el texto de progreso: "Pregunta 1/2"
func get_progress_text() -> String:
	return "Pregunta %d/%d" % [current_question_index + 1, QUESTIONS_PER_LEVEL]


## Valida la respuesta del jugador.
## Retorna un Dictionary con {correct, justification, correct_answer, points_earned, penalty}
func submit_answer(letter: String) -> Dictionary:
	var question := get_current_question()
	if question.is_empty():
		return {"correct": false, "justification": "", "correct_answer": ""}

	var correct_letter: String = str(question.get("correct_answer", ""))
	var is_correct: bool = letter.to_upper() == correct_letter.to_upper()
	var justification: String = str(question.get("justification", ""))
	var current_level := get_current_level()

	# Una pregunta ya respondida (por ejemplo, al reanudar) no se puntúa dos
	# veces: se devuelve lo que se respondió entonces.
	var qid = question.get("id", 0)
	for previo in results:
		if qid and previo.get("question_id") == qid:
			return {
				"correct": bool(previo.get("correct", false)),
				"justification": justification,
				"correct_answer": correct_letter,
				"points_earned": 0,
				"penalty": 0,
			}

	# La API confirma la primera elección antes de revelar la solución.
	if AuthManager.is_authenticated:
		var correction: Dictionary = await _confirm_answer(int(question.get("id", 0)), letter)
		if correction.has("error"):
			return correction
		correct_letter = str(correction.get("correct_answer", ""))
		is_correct = bool(correction.get("correct", false))
		justification = str(correction.get("justification", ""))
	# Registrar resultado
	results.append({
		"level": current_level,
		"question_id": question.get("id", 0),
		"correct": is_correct,
		"letter_selected": letter,
		"correct_answer": correct_letter,
	})

	# Otorgar puntos o penalizar (solo al puntaje de sesión)
	var points_earned: int = 0
	var penalty: int = 0
	if is_correct:
		points_earned = POINTS_BY_LEVEL.get(current_level, 10)
		_current_session_score += points_earned
		score_data["correct_by_level"][current_level] += 1
	else:
		penalty = PENALTY_BY_LEVEL.get(current_level, 5)
		_current_session_score = maxi(0, _current_session_score - penalty)
		_level_errors += 1
		score_data["incorrect_by_level"][current_level] += 1

	score_changed.emit(_current_session_score)

	# Antes de enseñar la corrección: si se cierra el navegador viendo la
	# respuesta correcta, al volver la pregunta ya cuenta como respondida.
	guardar_progreso()

	return {
		"correct": is_correct,
		"justification": justification,
		"correct_answer": correct_letter,
		"points_earned": points_earned,
		"penalty": penalty,
	}


func _confirm_answer(question_id: int, letter: String) -> Dictionary:
	var http := HTTPRequest.new()
	add_child(http)
	http.timeout = ApiConfig.TIMEOUT_SECONDS
	http.body_size_limit = 32768
	var token := AuthManager.auth_token
	var payload := {
		"reading_id": int(current_reading.get("id", 0)),
		"question_id": question_id,
		"selected_answer": letter.to_upper(),
		"attempt_id": current_reading.get("attempt_id", null),
	}
	var error := http.request("%s/progress/answers" % ApiConfig.BASE_URL,
		PackedStringArray(["Content-Type: application/json", "Authorization: Bearer %s" % token]),
		HTTPClient.METHOD_POST, JSON.stringify(payload))
	if error != OK:
		http.queue_free()
		return {"error": "No se pudo enviar la respuesta. Inténtalo otra vez."}
	var response: Array = await http.request_completed
	http.queue_free()
	if token != AuthManager.auth_token:
		return {"error": "La sesión cambió. Vuelve a iniciar sesión."}
	if response[0] != HTTPRequest.RESULT_SUCCESS:
		return {"error": "No se pudo confirmar la respuesta. Reintenta la misma opción."}
	var data = JSON.parse_string(response[3].get_string_from_utf8())
	if not data is Dictionary:
		return {"error": "Respuesta inesperada del servidor"}
	if response[1] != 200:
		return {"error": str(data.get("detail", "No se pudo confirmar la respuesta"))}
	return data


## Avanza a la siguiente pregunta o nivel.
## Retorna la ruta de la escena a la que se debe transicionar.
## - Si hay más preguntas en el nivel → QUIZ_SCENE (misma escena, nueva pregunta)
## - Si se completó el nivel → escena del siguiente escenario intermedio
## - Si se completaron todos los niveles → RESULTS_SCENE
func advance_to_next() -> String:
	current_question_index += 1

	# ¿Hay más preguntas en este nivel?
	if current_question_index < level_questions.size():
		return QUIZ_SCENE

	# Avanzar al siguiente nivel
	# Verificar bonus de nivel perfecto antes de avanzar
	if _level_errors == 0:
		var bonus := LEVEL_PERFECT_BONUS
		_current_session_score += bonus
		score_changed.emit(_current_session_score)
	current_level_index += 1
	current_question_index = 0
	_level_errors = 0

	# ¿Hay más niveles?
	if current_level_index < LEVELS.size():
		var next_level := get_current_level()
		_prepare_level_questions()
		# Retornar la escena del escenario intermedio
		var scene_path: String = level_scenes.get(next_level, "")
		if scene_path.is_empty():
			# Si no hay escenario intermedio, ir directo al quiz
			return QUIZ_SCENE
		return scene_path

	# Todos los niveles completados → pantalla de resultados
	_on_session_complete()
	return RESULTS_SCENE


## Inicia una nueva sesión con otra lectura de la misma tipología.
## Usado desde la pantalla de resultados para mejorar el puntaje.
func retry_with_new_reading() -> void:
	var typology := current_typology
	current_level_index = 0
	current_question_index = 0
	results.clear()
	_current_session_score = 0
	_level_errors = 0
	is_active = true
	# La lectura anterior no debe seguir a la vista mientras llega la nueva:
	# el libro del escenario la reutilizaba y arrastraba sus notas a la nueva.
	current_reading = {}
	level_questions.clear()

	# Inicializar tiempos
	session_start_time = Time.get_ticks_msec() / 1000.0
	reading_start_time = session_start_time
	reading_end_time = 0.0
	_segundos_lectura_previos = 0.0
	_segundos_total_previos = 0.0

	_connect_api()
	_pedir_lectura(typology)


## Retorna el puntaje obtenido solo en la sesión actual.
func get_session_score() -> int:
	return _current_session_score


## Retorna el mejor puntaje registrado para una tipología.
func get_best_score(typology: String) -> int:
	return ProgressionManager.get_best_score(typology)


## Retorna true si la sesión actual superó el mejor puntaje previo.
func is_new_record() -> bool:
	# Comparamos contra el best ANTES de registrar (el actual ya fue registrado)
	# Usamos el score_data local que se actualiza después del registro
	var best: int = score_data["best_scores_by_typology"].get(current_typology, 0)
	return _current_session_score >= best and _current_session_score > 0


## Retorna un resumen de los resultados al final de la sesión.
func get_results_summary() -> Dictionary:
	var total := results.size()
	var correct := results.filter(func(r): return r["correct"]).size()
	return {
		"total": total,
		"correct": correct,
		"incorrect": total - correct,
		"score_percent": (float(correct) / float(total) * 100.0) if total > 0 else 0.0,
		"details": results,
	}


## Retorna la puntuación total actual (suma de mejores puntajes).
func get_total_score() -> int:
	return ProgressionManager.get_total_score()


## Retorna la lista de logros desbloqueados.
func get_achievements() -> Array:
	return score_data.get("achievements", [])


# ─── Serialización / Restauración de estado ──────────────────────────────────

## Serializa el estado actual de la sesión para persistencia.
## Usado por ReadingProgressManager para guardar al abandonar escenario.
func serialize_state() -> Dictionary:
	return {
		"reading_id": current_reading.get("id", 0),
		"typology": current_typology,
		"current_level_index": current_level_index,
		"current_question_index": current_question_index,
		"reading_completed": reading_end_time > 0,
		"session_score": _current_session_score,
		"results": results.duplicate(true),
		"tools_used": tools_used.duplicate(),
		"reading_start_time": reading_start_time,
		"reading_seconds": segundos_lectura(),
		"total_seconds": segundos_total(),
	}


## Restaura el estado de la sesión desde datos persistidos.
## Usado al regresar a un escenario con lectura pendiente, también tras cerrar
## el navegador. No re-solicita la lectura: asume que current_reading ya fue
## cargado. La posición y el puntaje se deducen de las respuestas guardadas
## (estado_desde_respuestas), no de los campos guardados, que pueden ir un
## paso por detrás si se cerró el juego viendo una corrección.
func restore_state(data: Dictionary) -> void:
	results.clear()
	var vistas := {}
	var saved_results = data.get("results", [])
	if saved_results is Array:
		for r in saved_results:
			if not r is Dictionary:
				continue
			var qid = r.get("question_id", 0)
			if qid and vistas.has(qid):
				continue
			vistas[qid] = true
			results.append(r)

	# Restaurar herramientas
	var saved_tools = data.get("tools_used", {})
	if saved_tools is Dictionary and not saved_tools.is_empty():
		tools_used = saved_tools.duplicate()
	else:
		tools_used = {"highlight": false, "underline": false, "notes": false}

	# Tiempos: lo acumulado antes más lo que se juegue desde ahora.
	_segundos_lectura_previos = float(data.get("reading_seconds", 0))
	_segundos_total_previos = float(data.get("total_seconds", 0))
	var ahora := Time.get_ticks_msec() / 1000.0
	session_start_time = ahora
	reading_start_time = ahora
	reading_end_time = ahora if data.get("reading_completed", false) else 0.0

	var preguntas_por_nivel := {}
	var todas: Array = current_reading.get("questions", [])
	for nivel in LEVELS:
		var del_nivel := todas.filter(func(q): return str(q.get("comprehension_level", "")) == nivel).size()
		preguntas_por_nivel[nivel] = mini(QUESTIONS_PER_LEVEL, del_nivel)
	var estado := estado_desde_respuestas(results, preguntas_por_nivel)

	current_level_index = int(estado["nivel"])
	_current_session_score = int(estado["puntaje"])
	var nivel_actual := get_current_level()
	_level_errors = results.filter(func(r): return r.get("level") == nivel_actual and not r.get("correct", false)).size()
	is_active = true
	if current_level_index < LEVELS.size():
		_prepare_level_questions()
		current_question_index = int(estado["pregunta"])
	score_changed.emit(_current_session_score)
	print("[GameSession] Estado restaurado: nivel=%d, pregunta=%d, score=%d" % [
		current_level_index, current_question_index, _current_session_score
	])


## ¿Están respondidas todas las preguntas? Pasa si se cerró el navegador
## justo después de la última respuesta: al reanudar se completa la sesión.
func sesion_respondida_entera() -> bool:
	return not current_reading.is_empty() and current_level_index >= LEVELS.size()


## Cierra una sesión reanudada que ya estaba toda respondida y devuelve la
## escena de resultados.
func completar_sesion_restaurada() -> String:
	_on_session_complete()
	return RESULTS_SCENE


## Guarda la lectura en curso en la API. Se llama al asignarse la lectura,
## tras cada respuesta y al terminar de leer: si el alumno cierra el
## navegador, la retoma en el mismo punto.
func guardar_progreso() -> void:
	if is_active:
		ReadingProgressManager.save_active_reading()


## Segundos de lectura: lo acumulado antes de reanudar más el tramo actual,
## que acaba al pulsar «Hecho».
func segundos_lectura() -> int:
	var fin := reading_end_time if reading_end_time > 0.0 else Time.get_ticks_msec() / 1000.0
	return int(_segundos_lectura_previos + maxf(0.0, fin - reading_start_time))


func segundos_total() -> int:
	return int(_segundos_total_previos + maxf(0.0, Time.get_ticks_msec() / 1000.0 - session_start_time))


## Desordena una copia de las preguntas con una semilla fija: el mismo
## alumno y la misma lectura dan siempre el mismo orden (Fisher–Yates).
static func orden_preguntas(preguntas: Array, semilla: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = semilla
	var copia := preguntas.duplicate()
	for i in range(copia.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = copia[i]
		copia[i] = copia[j]
		copia[j] = tmp
	return copia


func semilla_preguntas(nivel: String) -> int:
	return AuthManager.get_user_id() * 1000003 + int(current_reading.get("id", 0)) * 97 + LEVELS.find(nivel)


## Deduce de las respuestas dadas (en orden) en qué nivel y pregunta sigue la
## sesión y con qué puntaje, con las mismas reglas que submit_answer y
## advance_to_next: puntos y penalización por nivel con mínimo 0, y bonus de
## nivel perfecto al completar un nivel sin errores. Las respuestas repetidas
## a una misma pregunta cuentan una vez. preguntas_por_nivel: cuántas
## preguntas tiene cada nivel en esta lectura (normalmente 2).
## Devuelve {"nivel", "pregunta", "puntaje", "completa"}.
static func estado_desde_respuestas(respuestas: Array, preguntas_por_nivel: Dictionary) -> Dictionary:
	var unicas := []
	var vistas := {}
	for r in respuestas:
		var qid = r.get("question_id", 0)
		if qid and vistas.has(qid):
			continue
		vistas[qid] = true
		unicas.append(r)

	var puntaje := 0
	for i in LEVELS.size():
		var nivel: String = LEVELS[i]
		var dadas := unicas.filter(func(r): return r.get("level") == nivel)
		var errores := 0
		for r in dadas:
			if r.get("correct", false):
				puntaje += POINTS_BY_LEVEL.get(nivel, 10)
			else:
				puntaje = maxi(0, puntaje - PENALTY_BY_LEVEL.get(nivel, 5))
				errores += 1
		if dadas.size() < int(preguntas_por_nivel.get(nivel, QUESTIONS_PER_LEVEL)):
			return {"nivel": i, "pregunta": dadas.size(), "puntaje": puntaje, "completa": false}
		if errores == 0:
			puntaje += LEVEL_PERFECT_BONUS
	return {"nivel": LEVELS.size(), "pregunta": 0, "puntaje": puntaje, "completa": true}


# ─── Lógica de sesión completada ───────────────────────────────────────

func _on_session_complete() -> void:
	is_active = false

	_current_session_score += SESSION_COMPLETE_BONUS
	var total_errors := results.filter(func(r): return not r["correct"]).size()
	var is_perfect := total_errors == 0
	if is_perfect:
		_current_session_score += SESSION_PERFECT_BONUS
	var tool_bonus: int = ProgressionManager.calculate_tool_bonus(tools_used)
	_current_session_score += tool_bonus
	if tool_bonus > 0:
		print("[GameSession] Bonus herramientas: +%d pts" % tool_bonus)

	score_data["sessions_completed"] += 1

	# Limpiar lectura activa en la API
	if ReadingProgressManager:
		ReadingProgressManager.clear_active_reading()

	# Registrar tipología completada
	if not current_typology.is_empty() and current_typology not in score_data["typologies_completed"]:
		score_data["typologies_completed"].append(current_typology)

	if is_perfect:
		score_data["perfect_sessions"] += 1

	# «En mejora» se mide contra la marca de ANTES de registrar esta sesión y
	# solo si ya había otra sesión de la misma tipología, como en el servidor
	# (achievements.py) y en la tesis. Después de registrar, el mejor puntaje ya
	# es el de esta sesión y la primera lectura de cada tipología lo «superaba».
	_supero_marca_previa = ProgressionManager.intentos_usados(current_typology) > 0 \
		and _current_session_score > ProgressionManager.get_best_score(current_typology)

	# Registrar con el sistema de progresión (solo guarda si es mejor)
	resultado_progresion = ProgressionManager.register_session_result(current_typology, _current_session_score)

	# Actualizar score_data desde ProgressionManager
	score_data["total_score"] = ProgressionManager.get_total_score()
	score_data["best_scores_by_typology"][current_typology] = ProgressionManager.get_best_score(current_typology)

	# ── Sincronizar con la API ────────────────────────────────────────────
	_sync_session_to_api(tool_bonus, is_perfect)

	# Emitir señal con datos completos
	session_completed_with_data.emit(current_typology, _current_session_score, tools_used)
	score_changed.emit(score_data["total_score"])
	_check_achievements()


func _check_achievements() -> void:
	var unlocked: Array = score_data["achievements"]

	# Primera lectura
	if score_data["sessions_completed"] >= 1 and "first_reading" not in unlocked:
		_unlock("first_reading", "Primera lectura")

	# Explorador: 1 sesión de cada tipología de la progresión
	if score_data["typologies_completed"].size() >= ProgressionManager.DIFFICULTY_ORDER.size() and "explorer" not in unlocked:
		_unlock("explorer", "Explorador")

	# Perfeccionista: 1 sesión sin errores
	if score_data["perfect_sessions"] >= 1 and "perfectionist" not in unlocked:
		_unlock("perfectionist", "Perfeccionista")

	# Lector ávido
	if score_data["sessions_completed"] >= LOGRO_LECTOR_AVIDO_SESIONES and "avid_reader" not in unlocked:
		_unlock("avid_reader", "Lector ávido")

	# Estrellas por nivel
	var aciertos: Dictionary = score_data["correct_by_level"]
	if aciertos.get("Literal", 0) >= LOGRO_ESTRELLA_ACIERTOS and "star_literal" not in unlocked:
		_unlock("star_literal", "Estrella literal")
	if aciertos.get("Inferencial", 0) >= LOGRO_ESTRELLA_ACIERTOS and "star_inferencial" not in unlocked:
		_unlock("star_inferencial", "Estrella inferencial")
	if aciertos.get("Critico", 0) >= LOGRO_ESTRELLA_ACIERTOS and "star_critico" not in unlocked:
		_unlock("star_critico", "Estrella crítica")

	# En mejora: superar el mejor puntaje previo de la misma tipología
	if _supero_marca_previa and "improvement" not in unlocked:
		_unlock("improvement", "En mejora")

	# Centurión: 100 pts totales
	if score_data["total_score"] >= 100 and "centurion" not in unlocked:
		_unlock("centurion", "Centurión")

	# Medio milenio: 500 pts totales
	if score_data["total_score"] >= 500 and "half_millennium" not in unlocked:
		_unlock("half_millennium", "Medio milenio")


func _unlock(id: String, display_name: String) -> void:
	score_data["achievements"].append(id)
	achievement_unlocked.emit(id, display_name)
	print("[GameSession] Logro desbloqueado: %s" % display_name)
	# Sincronizar logro con la API
	if AuthManager.is_authenticated:
		AuthManager.save_achievement(id, display_name)


# ─── Sincronización con API ──────────────────────────────────────────────────

## Datos de la sesión completada tal como los espera POST /progress/sessions.
func build_session_payload(tool_bonus: int, is_perfect: bool) -> Dictionary:
	# Construir datos de respuestas
	var answers_data: Array = []
	for r in results:
		answers_data.append({
			"question_id": r.get("question_id", 0),
			"comprehension_level": r.get("level", ""),
			"selected_answer": r.get("letter_selected", ""),
			"correct_answer": r.get("correct_answer", ""),
			"is_correct": r.get("correct", false),
			"points_earned": POINTS_BY_LEVEL.get(r.get("level", ""), 0) if r.get("correct", false) else 0,
			"penalty_applied": PENALTY_BY_LEVEL.get(r.get("level", ""), 0) if not r.get("correct", false) else 0,
		})

	# Construir datos de herramientas
	var tools_data: Array = []
	for tool_name in ["highlight", "underline", "notes"]:
		tools_data.append({
			"tool_name": tool_name,
			"was_used": tools_used.get(tool_name, false),
			"usage_count": 1 if tools_used.get(tool_name, false) else 0,
		})

	var correct_count: int = results.filter(func(r): return r["correct"]).size()
	var incorrect_count: int = results.size() - correct_count

	var reading_time: int = segundos_lectura()
	var total_time: int = segundos_total()

	return {
		"reading_id": current_reading.get("id", 0),
		"attempt_id": current_reading.get("attempt_id", null),
		"typology": current_typology,
		"session_score": _current_session_score,
		"reading_time_seconds": reading_time,
		"total_time_seconds": total_time,
		"is_perfect": is_perfect,
		"correct_count": correct_count,
		"incorrect_count": incorrect_count,
		"tool_bonus": tool_bonus,
		"answers": answers_data,
		"tools": tools_data,
	}


## Envía los datos de la sesión completada a la API.
func _sync_session_to_api(tool_bonus: int, is_perfect: bool) -> void:
	if not AuthManager.is_authenticated:
		return
	AuthManager.save_session(build_session_payload(tool_bonus, is_perfect))
	print("[GameSession] Sesión enviada a la API")


## Carga datos de progreso desde la API y los aplica al estado local.
func load_from_api(progress_data: Dictionary) -> void:
	var user_data: Dictionary = progress_data.get("user", {})
	var typologies: Array = progress_data.get("typology_progress", [])
	var achievements: Array = progress_data.get("achievements", [])

	# Restaurar score_data
	score_data["total_score"] = progress_data.get("total_score", 0)
	score_data["achievements"].clear()
	for ach in achievements:
		var aid: String = str(ach.get("achievement_id", ""))
		if not aid.is_empty():
			score_data["achievements"].append(aid)

	# Restaurar best scores y tipologías completadas
	score_data["typologies_completed"].clear()
	score_data["best_scores_by_typology"].clear()
	# Los contadores se suman tipología a tipología: sin ponerlos a cero, cada
	# recarga del progreso (login, cambio de contraseña) los inflaba y los alias
	# que dependen de las lecturas completadas se desbloqueaban antes de tiempo.
	score_data["sessions_completed"] = 0
	score_data["perfect_sessions"] = 0
	for tp in typologies:
		var typ_name: String = str(tp.get("typology", ""))
		var best: int = tp.get("best_score", 0)
		score_data["best_scores_by_typology"][typ_name] = best
		if best > 0:
			score_data["typologies_completed"].append(typ_name)
		score_data["sessions_completed"] += tp.get("total_sessions", 0)
		score_data["perfect_sessions"] += tp.get("perfect_sessions", 0)

	# Aciertos por nivel acumulados. Antes se perdían en cada
	# inicio de sesión y las Estrellas solo contaban los de una misma partida.
	var aciertos = progress_data.get("correct_by_level", {})
	if not aciertos is Dictionary:
		aciertos = {}
	for nivel in LEVELS:
		score_data["correct_by_level"][nivel] = int(aciertos.get(nivel, 0))

	# Restaurar personaje
	var character: String = str(user_data.get("character", "male"))
	set_character(character)

	score_changed.emit(score_data["total_score"])
	print("[GameSession] Estado restaurado desde la API")

	# Quien ya cumple una regla de logro lo recibe al entrar: con todas las
	# tipologías aprobadas no puede jugar otra lectura para que se evalúe.
	_check_achievements()


# ─── Conexión con la API ─────────────────────────────────────────────────────

func _connect_api() -> void:
	if not ReadingAPI.full_reading_loaded.is_connected(_on_full_reading_loaded):
		ReadingAPI.full_reading_loaded.connect(_on_full_reading_loaded)
	if not ReadingAPI.request_failed.is_connected(_on_request_failed):
		ReadingAPI.request_failed.connect(_on_request_failed)


func _disconnect_api() -> void:
	if ReadingAPI.full_reading_loaded.is_connected(_on_full_reading_loaded):
		ReadingAPI.full_reading_loaded.disconnect(_on_full_reading_loaded)
	if ReadingAPI.request_failed.is_connected(_on_request_failed):
		ReadingAPI.request_failed.disconnect(_on_request_failed)


func _on_full_reading_loaded(data: Dictionary) -> void:
	_disconnect_api()
	esperando_lectura = false
	current_reading = data

	# Validar que la lectura tiene preguntas
	var questions: Array = data.get("questions", [])
	if questions.is_empty():
		session_failed.emit("La lectura no tiene preguntas asociadas.")
		return

	_prepare_level_questions()
	session_ready.emit()
	guardar_progreso()


func _on_request_failed(endpoint: String, error: String) -> void:
	if not is_active:
		return
	_disconnect_api()
	esperando_lectura = false
	if error.contains("403"):
		session_failed.emit("No te quedan intentos en esta tipología.")
		return
	session_failed.emit("Error al cargar lectura: %s" % error)


# ─── Preparación de preguntas ────────────────────────────────────────────────

## Selecciona QUESTIONS_PER_LEVEL preguntas aleatorias del nivel actual.
func _prepare_level_questions() -> void:
	var level := get_current_level()
	var all_questions: Array = current_reading.get("questions", [])

	# Filtrar por nivel de comprensión
	var filtered: Array = all_questions.filter(
		func(q): return str(q.get("comprehension_level", "")) == level
	)

	# Primero las ya respondidas de este nivel y luego un orden fijo por alumno
	# y lectura: al reanudar salen las mismas preguntas (también en lecturas
	# guardadas antes de esto).
	var respondidas := []
	for r in results:
		if r.get("level") != level:
			continue
		for q in filtered:
			if q.get("id") == r.get("question_id") and not q in respondidas:
				respondidas.append(q)
	var resto := filtered.filter(func(q): return not q in respondidas)
	filtered = respondidas + orden_preguntas(resto, semilla_preguntas(level))
	level_questions = filtered.slice(0, mini(QUESTIONS_PER_LEVEL, filtered.size()))
	current_question_index = 0

	if level_questions.is_empty():
		push_warning("[GameSession] No hay preguntas para el nivel '%s'" % level)
