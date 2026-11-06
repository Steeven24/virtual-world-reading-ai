extends Node

var finished := false

func _ready() -> void:
	var timeout_timer := Timer.new()
	timeout_timer.one_shot = true
	timeout_timer.wait_time = 45.0
	timeout_timer.timeout.connect(_on_timeout)
	add_child(timeout_timer)
	timeout_timer.start()
	_run.call_deferred()

func _on_timeout() -> void:
	if not finished:
		push_error("SECURITY_FLOW: tiempo agotado")
		get_tree().quit(1)

func _run() -> void:
	ApiConfig.BASE_URL = "http://127.0.0.1:18001"
	AuthManager.login_failed.connect(func(error):
		push_error("SECURITY_FLOW: login falló: " + error)
		get_tree().quit(1)
	)
	AuthManager.login("security-player@example.com", "Test1234!")
	await AuthManager.login_success
	AuthManager.load_progress()
	await AuthManager.progress_loaded
	ReadingAPI.get_next_reading_full("Narrativo")
	var reading: Dictionary = await ReadingAPI.full_reading_loaded
	assert(reading.has("attempt_id"))
	for question in reading.get("questions", []):
		assert(not question.has("correct_answer"))
	GameSession.start_session_with_data(reading)
	for i in range(6):
		var result: Dictionary = await GameSession.submit_answer("A")
		if result.has("error"):
			push_error("SECURITY_FLOW: " + str(result["error"]))
			get_tree().quit(1)
			return
		assert(result.get("correct", false))
		GameSession.advance_to_next()
	var saved: Dictionary = await AuthManager.session_saved
	assert(int(saved.get("session_score", 0)) == 240)
	assert(int(saved.get("correct_count", 0)) == 6)
	var password_scene: PackedScene = load("res://scenes/UI/change_password_screen.tscn")
	var password_screen: Node = password_scene.instantiate()
	add_child(password_screen)
	assert(password_screen.get_node("CenterContainer/VBoxContainer/CurrentPasswordInput") != null)
	password_screen.queue_free()
	Sonido.desactivar()
	await get_tree().create_timer(0.75).timeout
	for player in Sonido.get_children():
		if player is AudioStreamPlayer:
			player.stop()
			player.stream = null
	await get_tree().process_frame
	finished = true
	print("SECURITY_FLOW PASS: login, progreso, preguntas sin soluciones, 6 elecciones confirmadas, puntaje 240 y pantalla de cambio de clave")
	get_tree().quit.call_deferred(0)
