## Prueba de los avisos de alias por puntos. Se lanza en headless:
##   Godot --headless --path <copia aislada> res://scenes/Testing/test_alias_por_puntos.tscn
## IMPORTANTE: ejecutar sobre una copia con config/use_custom_user_dir y
## custom_user_dir_name que contenga «vw_prueba_alias_hud», nunca sobre el
## user:// real (ProfileHUD guarda sus preferencias en progress.cfg).
##
## Los alias van por puntos (suma de los mejores puntajes). Quien ya tenía los
## puntos al cambiar la regla, o termina todas las tipologías y no puede volver
## a jugar, nunca cruzaba un umbral durante una lectura: tenía los alias en la
## lista, pero ni aviso ni marca de «nuevo», y seguía viendo «Intuición».
extends Node

var _fallos := 0


func _comprobar(condicion: bool, descripcion: String) -> void:
	if condicion:
		print("OK    - %s" % descripcion)
	else:
		_fallos += 1
		print("FALLO - %s" % descripcion)


func _ready() -> void:
	print("USERDIR: %s" % OS.get_user_data_dir())
	if not OS.get_user_data_dir().contains("vw_prueba_alias_hud"):
		push_error("ABORTADO: el user:// no es el aislado de la prueba.")
		get_tree().quit(2)
		return
	if AuthManager.is_authenticated or not AuthManager.auth_token.is_empty():
		push_error("ABORTADO: hay una sesión real restaurada; ejecuta la prueba en una copia con user:// aislado.")
		get_tree().quit(2)
		return
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ProfileHUD.CONFIG_PATH))
	# Con un aviso «en pantalla» los nuevos se quedan en la cola y se pueden leer.
	AchievementToast._is_showing = true

	# Entrar con 879 puntos de antes, como un alumno que ya había jugado.
	AuthManager.progress_loaded.emit({"total_score": 879, "typology_progress": [], "achievements": []})
	var avisos := _avisos_de_alias()
	_comprobar(ProfileHUD._hay_alias_nuevo, "al entrar con 879 puntos se marca que hay alias nuevos")
	_comprobar(avisos.size() == 1, "un solo aviso para los 6 alias alcanzados (%d avisos)" % avisos.size())
	_comprobar(avisos.size() == 1 and str(avisos[0]["name"]).contains("Sabiduría"), "el aviso nombra el más alto, Sabiduría (%s)" % str(avisos))

	if not ProfileHUD.has_method("_avisar_alias_alcanzados"):
		_comprobar(false, "ProfileHUD tiene _avisar_alias_alcanzados")
		_terminar()
		return

	ProfileHUD._hay_alias_nuevo = false
	_comprobar(ProfileHUD.call("_avisar_alias_alcanzados", 879).is_empty(), "volver a entrar con los mismos puntos no repite el aviso")
	_comprobar(not ProfileHUD._hay_alias_nuevo, "ni vuelve a marcar «nuevo»")
	_comprobar(ProfileHUD.call("_avisar_alias_alcanzados", 990).is_empty(), "subir sin cruzar otro umbral no avisa")
	_comprobar(ProfileHUD.call("_avisar_alias_alcanzados", 1000) == ["Conocimiento"], "cruzar 1000 avisa de Conocimiento")
	_comprobar(ProfileHUD._hay_alias_nuevo, "y marca «nuevo»")
	_comprobar(ProfileHUD.call("_avisar_alias_alcanzados", 0).is_empty(), "un progreso reiniciado (0 puntos) no avisa")
	_comprobar(ProfileHUD.call("_avisar_alias_alcanzados", 120) == ["Interés"], "tras el reinicio, volver a cruzar 100 avisa de Interés")

	# Terminar una lectura que cruza un umbral avisa una vez (y no al entrar después).
	_avisos_de_alias()
	GameSession.score_data["total_score"] = 260
	GameSession.session_completed_with_data.emit("Narrativo", 140, {})
	avisos = _avisos_de_alias()
	_comprobar(avisos.size() == 1 and str(avisos[0]["name"]) == "Curiosidad", "al terminar una lectura que llega a 250 se avisa de Curiosidad (%s)" % str(avisos))
	AuthManager.progress_loaded.emit({"total_score": 260, "typology_progress": [], "achievements": []})
	_comprobar(_avisos_de_alias().is_empty(), "y al volver a entrar no se repite")
	_terminar()


func _terminar() -> void:
	print("RESULTADO: %s (%d fallos)" % ["VERDE" if _fallos == 0 else "ROJO", _fallos])
	get_tree().quit(0 if _fallos == 0 else 1)


## Saca de la cola de AchievementToast los avisos de alias.
func _avisos_de_alias() -> Array:
	var avisos := []
	for aviso in AchievementToast._queue:
		if str(aviso.get("title", "")).contains("alias"):
			avisos.append(aviso)
	AchievementToast._queue.clear()
	return avisos
