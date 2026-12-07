## Prueba del logro «En mejora» en el juego. Se lanza en headless:
##   Godot --headless --path <copia aislada> res://scenes/Testing/test_logro_en_mejora.tscn
## IMPORTANTE: ejecutar sobre una copia con config/use_custom_user_dir y
## custom_user_dir_name que contenga «vw_prueba_logros», nunca sobre el user://
## real (GameSession y ProgressionManager guardan progreso).
##
## Regla de la tesis (tabla 40) y del servidor (achievements.py): superar en una
## sesión el mejor puntaje previo de la MISMA tipología. Antes el juego lo daba
## al terminar la primera lectura de una tipología nueva (comparaba con el mejor
## puntaje ya actualizado), el servidor lo rechazaba y el aviso era falso.
extends Node

var _fallos := 0
var _desbloqueados: Array[String] = []


func _comprobar(condicion: bool, descripcion: String) -> void:
	if condicion:
		print("OK    - %s" % descripcion)
	else:
		_fallos += 1
		print("FALLO - %s" % descripcion)


func _ready() -> void:
	print("USERDIR: %s" % OS.get_user_data_dir())
	if not OS.get_user_data_dir().contains("vw_prueba_logros"):
		push_error("ABORTADO: el user:// no es el aislado de la prueba.")
		get_tree().quit(2)
		return
	if AuthManager.is_authenticated or not AuthManager.auth_token.is_empty():
		push_error("ABORTADO: hay una sesión real restaurada; ejecuta la prueba en una copia con user:// aislado.")
		get_tree().quit(2)
		return
	ProgressionManager.reset_all()
	GameSession.score_data["achievements"].clear()
	GameSession.score_data["sessions_completed"] = 0
	GameSession.achievement_unlocked.connect(func(id, _nombre): _desbloqueados.append(id))

	_terminar("Narrativo", 100)
	_comprobar(not _desbloqueados.has("improvement"), "la primera lectura de todas no es «En mejora»")

	_terminar("Descriptivo", 50)
	_comprobar(not _desbloqueados.has("improvement"), "la primera lectura de otra tipología no es «En mejora» (ya van 2 sesiones)")

	_terminar("Narrativo", 60)
	_comprobar(not _desbloqueados.has("improvement"), "una lectura peor que la marca no es «En mejora»")

	_terminar("Narrativo", 100)
	_comprobar(not _desbloqueados.has("improvement"), "igualar la marca no es superarla")

	_terminar("Narrativo", 140)
	_comprobar(_desbloqueados.count("improvement") == 1, "superar la marca de la misma tipología desbloquea «En mejora» (%s)" % str(_desbloqueados))

	_terminar("Narrativo", 200)
	_comprobar(_desbloqueados.count("improvement") == 1, "no se vuelve a desbloquear")

	print("RESULTADO: %s (%d fallos)" % ["VERDE" if _fallos == 0 else "ROJO", _fallos])
	get_tree().quit(0 if _fallos == 0 else 1)


## Termina una lectura de esa tipología con ese puntaje antes de las
## bonificaciones de fin de sesión (son las mismas en todas, así que el orden
## entre puntajes se conserva).
func _terminar(tipologia: String, puntaje: int) -> void:
	GameSession.reset_for_new_reading(tipologia)
	GameSession._current_session_score = puntaje
	GameSession._on_session_complete()
