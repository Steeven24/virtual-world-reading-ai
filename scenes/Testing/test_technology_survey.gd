## Prueba estructural y de navegación del formulario, sin red ni sesión real.
extends Node

const SCENE := "res://scenes/UI/technology_survey.tscn"
var _fails := 0


func check(condition: bool, description: String) -> void:
	if condition:
		print("OK    - %s" % description)
	else:
		_fails += 1
		print("FALLO - %s" % description)


func _ready() -> void:
	print("USERDIR: %s" % OS.get_user_data_dir())
	if not OS.get_user_data_dir().contains("vw_prueba_encuesta"):
		push_error("ABORTADO: el user:// no está aislado.")
		get_tree().quit(2)
		return
	var packed = load(SCENE)
	if packed == null:
		print("RESULTADO: ROJO (no carga)")
		get_tree().quit(1)
		return
	var survey = packed.instantiate()
	add_child(survey)
	await get_tree().process_frame
	check(survey.PAGINAS.size() == 4, "el instrumento se reparte en cuatro secciones")
	var total := 0
	for page in survey.PAGINAS:
		total += page["items"].size()
	check(total == 22, "hay exactamente 22 ítems SUS + TAM")
	check(survey.PAGINAS[0]["scale"] == 5 and survey.PAGINAS[2]["scale"] == 7,
		"SUS usa escala 1-5 y TAM escala 1-7")
	survey._go_next()
	check(survey.current_page() == 0 and not survey.get_node("Margin/Panel/Padding/Content/Error").text.is_empty(),
		"no avanza con respuestas incompletas")
	for item in survey.PAGINAS[0]["items"]:
		survey._select_answer(item[0], 3)
	survey._go_next()
	check(survey.current_page() == 1 and survey.answer_count() == 5,
		"avanza al completar la sección y conserva respuestas")
	check(survey.get_node("Margin/Panel/Padding/Content/Actions/Close").text == "Responder después",
		"permite cerrar sin presentar los cómics como desbloqueados")
	await _comprobar_legibilidad(survey)
	print("RESULTADO: %s (%d fallos)" % ["VERDE" if _fails == 0 else "ROJO", _fails])
	get_tree().quit(0 if _fails == 0 else 1)


## En la evaluación los alumnos no sabían si habían marcado una opción (el botón
## marcado era casi igual de oscuro que los demás) y el scroll los desorientaba:
## la última afirmación quedaba cortada y la sección siguiente se abría a media
## altura.
func _comprobar_legibilidad(survey: Node) -> void:
	var scroll: ScrollContainer = survey.get_node("Margin/Panel/Padding/Content/Scroll")
	var contador: Label = survey.get_node_or_null("Margin/Panel/Padding/Content/Actions/Answered")

	# Sección 2 (SUS), recién abierta y sin respuestas.
	await _esperar(3)
	var boton := _boton(survey, 0, 3)
	boton.button_pressed = true
	boton.pressed.emit()
	var normal = boton.get_theme_stylebox("normal")
	var marcado = boton.get_theme_stylebox("pressed")
	var marcado_hover = boton.get_theme_stylebox("hover_pressed")
	if normal is StyleBoxFlat and marcado is StyleBoxFlat and marcado_hover is StyleBoxFlat:
		var fondo_normal: Color = _sobre_panel(normal.bg_color)
		var fondo_marcado: Color = _sobre_panel(marcado.bg_color)
		check(_contraste(fondo_normal, fondo_marcado) >= 3.0,
			"la opción marcada contrasta con las demás (%.1f:1, mínimo 3:1)" % _contraste(fondo_normal, fondo_marcado))
		check(_contraste(fondo_marcado, boton.get_theme_color("font_pressed_color")) >= 4.5,
			"el número marcado se lee sobre su fondo (mínimo 4,5:1)")
		check(_contraste(fondo_normal, _sobre_panel(marcado_hover.bg_color)) >= 3.0,
			"con el ratón encima sigue viéndose marcada")
	else:
		check(false, "los botones de la escala tienen estilos propios (normal, pressed, hover_pressed)")

	check(contador != null and contador.text.contains("1 de 5"), "un contador dice cuántas afirmaciones van respondidas (%s)" % (contador.text if contador else "sin contador"))

	# Falta una: se señala y se lleva la vista hasta ella.
	for i in survey.PAGINAS[1]["items"].size():
		if i != 3:
			survey._select_answer(survey.PAGINAS[1]["items"][i][0], 4)
	survey._go_next()
	check(survey.current_page() == 1, "no avanza si falta una")
	check(survey.has_method("pendientes") and survey.pendientes() == ["sus_9"],
		"señala exactamente la afirmación que falta (%s)" % (str(survey.pendientes()) if survey.has_method("pendientes") else "sin pendientes()"))
	survey._select_answer("sus_9", 4)
	check(survey.has_method("pendientes") and survey.pendientes().is_empty(), "al responderla deja de estar señalada")

	# Cada sección cabe sin scroll a la resolución base (1280x720).
	for pagina in survey.PAGINAS.size():
		survey._page = pagina
		survey._render_page()
		await _esperar(3)
		check(survey._questions.get_combined_minimum_size().y <= scroll.size.y,
			"la sección %d cabe sin scroll (%d de %d px)" % [pagina + 1, survey._questions.get_combined_minimum_size().y, scroll.size.y])

	# Si hay scroll (letra grande), la sección siguiente empieza arriba.
	survey._page = 0
	survey._render_page()
	survey._questions.custom_minimum_size.y = 2000
	await _esperar(3)
	scroll.scroll_vertical = 600
	await _esperar(2)
	for item in survey.PAGINAS[0]["items"]:
		survey._select_answer(item[0], 3)
	survey._go_next()
	await _esperar(3)
	check(survey.current_page() == 1 and scroll.scroll_vertical == 0, "al pasar de sección el scroll vuelve arriba (%d)" % scroll.scroll_vertical)
	survey._questions.custom_minimum_size.y = 0


func _esperar(n: int) -> void:
	for _i in n:
		await get_tree().process_frame


func _boton(survey: Node, pregunta: int, valor: int) -> Button:
	for boton in survey._groups[pregunta].get_buttons():
		if int(boton.get_meta("value")) == valor:
			return boton
	return null


## Color con transparencia compuesto sobre el fondo del panel de la encuesta.
func _sobre_panel(color: Color) -> Color:
	var panel := Color(0.09, 0.09, 0.1)
	return Color(lerpf(panel.r, color.r, color.a), lerpf(panel.g, color.g, color.a), lerpf(panel.b, color.b, color.a))


func _luminancia(c: Color) -> float:
	var canal := func(v: float) -> float: return v / 12.92 if v <= 0.03928 else pow((v + 0.055) / 1.055, 2.4)
	return 0.2126 * canal.call(c.r) + 0.7152 * canal.call(c.g) + 0.0722 * canal.call(c.b)


func _contraste(a: Color, b: Color) -> float:
	var la := _luminancia(a)
	var lb := _luminancia(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)
