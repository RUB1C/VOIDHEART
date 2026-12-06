extends Node

signal audifonos_equipados
signal audifonos_estado_cambiado(activo: bool)
signal estres_cambiado(nuevo_valor: float)

var tiene_audifonos: bool = false
var audifonos_activos: bool = false
var fase_audifonos: String = "bloqueados":
	set(valor):
		fase_audifonos = valor
		if valor == "libres":
			_tiempo_cooldown_restante = 0.0
		if is_node_ready():
			_actualizar_hud()
var en_escondite: bool = false:
	set(valor):
		en_escondite = valor
		if is_node_ready():
			_actualizar_hud()

var estres: float = 35.0
const ESTRES_MIN: float = 0.0
const ESTRES_MAX: float = 100.0

const DURACION_AUDIFONOS: float = 5.0
const REDUCCION_TOTAL_AUDIFONOS: float = 10.0
const COOLDOWN_AUDIFONOS: float = 10.0

const RUTA_AMBIENTE_CASA: String = "res://assets/audio/sfx/ambiente_casa.wav"
const VOLUMEN_AMBIENTE_NORMAL: float = -6.0
const VOLUMEN_AMBIENTE_AUDIFONOS: float = -18.0

var _tiempo_uso_restante: float = 0.0
var _tiempo_cooldown_restante: float = 0.0
var _calma_total_activa: bool = false
var _tasa_calma_total: float = 8.0

var is_dialog: bool = false
var tutorial_completado: bool = false
var hablo_con_npc: bool = false
var persecucion_completada: bool = false
var despertar_mostrado: bool = false
var esta_en_transicion: bool = false
var spawn_id: String = "inicio"
var prototipo_finalizado: bool = false

var _capa_transicion: CanvasLayer
var _rect_negro: ColorRect
var _label_fin: Label
var _sfx_player: AudioStreamPlayer
var _ambiente_player: AudioStreamPlayer
var _tween_ambiente: Tween

# HUD de Estrés y Audífonos
var _capa_hud: CanvasLayer
var _rect_destello: ColorRect
var _tween_destello: Tween
var _tween_aviso_audifonos: Tween
var _barra_estres: ProgressBar
var _fill_barra: StyleBoxFlat
var _label_estres: Label
var _label_audifonos: Label
var _panel_aviso_hud: PanelContainer
var _label_aviso_hud: Label
var _tween_aviso_hud: Tween

func _ready() -> void:
	_configurar_controles_flechas()
	_crear_hud()
	_crear_transicion()
	_sfx_player = AudioStreamPlayer.new()
	add_child(_sfx_player)
	_configurar_ambiente()
	_actualizar_hud()

func _configurar_controles_flechas() -> void:
	var mapeo := {
		"izquierda": KEY_LEFT,
		"derecha": KEY_RIGHT,
		"arriba": KEY_UP,
		"abajo": KEY_DOWN,
	}
	for accion in mapeo:
		if not InputMap.has_action(accion):
			continue
		var keycode: Key = mapeo[accion] as Key
		var ya_existe := false
		for ev in InputMap.action_get_events(accion):
			if ev is InputEventKey and (ev.keycode == keycode or ev.physical_keycode == keycode):
				ya_existe = true
				break
		if not ya_existe:
			var nuevo_ev := InputEventKey.new()
			nuevo_ev.keycode = keycode
			InputMap.action_add_event(accion, nuevo_ev)

func _configurar_ambiente() -> void:
	_ambiente_player = AudioStreamPlayer.new()
	_ambiente_player.volume_db = VOLUMEN_AMBIENTE_NORMAL
	add_child(_ambiente_player)
	if ResourceLoader.exists(RUTA_AMBIENTE_CASA):
		var stream = load(RUTA_AMBIENTE_CASA)
		if stream is AudioStream:
			_ambiente_player.stream = stream
			if not _tiene_loop_configurado(stream):
				if not _ambiente_player.finished.is_connected(_on_ambiente_finished):
					_ambiente_player.finished.connect(_on_ambiente_finished)
			_ambiente_player.play()

func _tiene_loop_configurado(stream: AudioStream) -> bool:
	if stream is AudioStreamWAV:
		return stream.loop_mode != AudioStreamWAV.LOOP_DISABLED
	if "loop" in stream:
		return bool(stream.get("loop"))
	return false

func _on_ambiente_finished() -> void:
	if _ambiente_player and _ambiente_player.stream and not _tiene_loop_configurado(_ambiente_player.stream):
		_ambiente_player.play()

func _actualizar_volumen_ambiente(suave: bool = true) -> void:
	if not _ambiente_player:
		return
	var destino_db = VOLUMEN_AMBIENTE_AUDIFONOS if audifonos_activos else VOLUMEN_AMBIENTE_NORMAL
	if _tween_ambiente and _tween_ambiente.is_valid():
		_tween_ambiente.kill()
	if suave:
		_tween_ambiente = create_tween()
		_tween_ambiente.tween_property(_ambiente_player, "volume_db", destino_db, 0.3)
	else:
		_ambiente_player.volume_db = destino_db

func _crear_hud() -> void:
	_capa_hud = CanvasLayer.new()
	_capa_hud.layer = 20
	add_child(_capa_hud)

	_rect_destello = ColorRect.new()
	_rect_destello.color = Color(0.82, 0.16, 0.20, 0.0)
	_rect_destello.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect_destello.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_capa_hud.add_child(_rect_destello)

	var panel = PanelContainer.new()
	panel.position = Vector2(20, 18)
	panel.custom_minimum_size = Vector2(270, 0)
	var style_panel = StyleBoxFlat.new()
	style_panel.bg_color = Color(0.043, 0.055, 0.078, 0.82)
	style_panel.border_color = Color(0.486, 0.62, 0.698, 0.55)
	style_panel.set_border_width_all(1)
	style_panel.set_corner_radius_all(6)
	style_panel.set_content_margin_all(10)
	panel.add_theme_stylebox_override("panel", style_panel)
	_capa_hud.add_child(panel)

	var vbox = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	_label_estres = Label.new()
	_label_estres.text = "ESTRÉS: 35%"
	_label_estres.add_theme_font_size_override("font_size", 14)
	_label_estres.add_theme_color_override("font_color", Color(0.84, 0.89, 0.94, 1.0))
	vbox.add_child(_label_estres)

	_barra_estres = ProgressBar.new()
	_barra_estres.min_value = ESTRES_MIN
	_barra_estres.max_value = ESTRES_MAX
	_barra_estres.value = estres
	_barra_estres.show_percentage = false
	_barra_estres.custom_minimum_size = Vector2(246, 14)

	var bg_bar = StyleBoxFlat.new()
	bg_bar.bg_color = Color(0.11, 0.14, 0.19, 1.0)
	bg_bar.set_corner_radius_all(4)
	_barra_estres.add_theme_stylebox_override("background", bg_bar)

	_fill_barra = StyleBoxFlat.new()
	_fill_barra.bg_color = Color(0.486, 0.62, 0.698, 1.0)
	_fill_barra.set_corner_radius_all(4)
	_barra_estres.add_theme_stylebox_override("fill", _fill_barra)
	vbox.add_child(_barra_estres)

	_label_audifonos = Label.new()
	_label_audifonos.text = "Audífonos: No recogidos"
	_label_audifonos.add_theme_font_size_override("font_size", 12)
	_label_audifonos.add_theme_color_override("font_color", Color(0.55, 0.62, 0.70, 0.9))
	vbox.add_child(_label_audifonos)

	_panel_aviso_hud = PanelContainer.new()
	_panel_aviso_hud.visible = false
	_panel_aviso_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel_aviso_hud.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_panel_aviso_hud.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel_aviso_hud.offset_left = -260.0
	_panel_aviso_hud.offset_right = 260.0
	_panel_aviso_hud.offset_top = -92.0
	_panel_aviso_hud.offset_bottom = -46.0

	var style_aviso = StyleBoxFlat.new()
	style_aviso.bg_color = Color(0.043, 0.055, 0.078, 0.90)
	style_aviso.border_color = Color(0.486, 0.62, 0.698, 0.68)
	style_aviso.set_border_width_all(1)
	style_aviso.set_corner_radius_all(6)
	style_aviso.set_content_margin_all(10)
	_panel_aviso_hud.add_theme_stylebox_override("panel", style_aviso)
	_capa_hud.add_child(_panel_aviso_hud)

	_label_aviso_hud = Label.new()
	_label_aviso_hud.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label_aviso_hud.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label_aviso_hud.add_theme_font_size_override("font_size", 14)
	_label_aviso_hud.add_theme_color_override("font_color", Color(0.86, 0.91, 0.96, 1.0))
	_panel_aviso_hud.add_child(_label_aviso_hud)

func _crear_transicion() -> void:
	_capa_transicion = CanvasLayer.new()
	_capa_transicion.layer = 100
	add_child(_capa_transicion)

	_rect_negro = ColorRect.new()
	_rect_negro.color = Color(0.043, 0.055, 0.078, 1.0)
	_rect_negro.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect_negro.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect_negro.modulate.a = 0.0
	_capa_transicion.add_child(_rect_negro)

	_label_fin = Label.new()
	_label_fin.text = "VOIDHEART\n\nFin del Prototipo — Día 1\n\n[Presiona R para reiniciar]"
	_label_fin.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label_fin.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label_fin.set_anchors_preset(Control.PRESET_FULL_RECT)
	_label_fin.add_theme_font_size_override("font_size", 28)
	_label_fin.add_theme_color_override("font_color", Color(0.486, 0.62, 0.698, 1.0))
	_label_fin.visible = false
	_capa_transicion.add_child(_label_fin)

func _process(delta: float) -> void:
	if prototipo_finalizado or esta_en_transicion:
		return

	if audifonos_activos:
		if _calma_total_activa:
			cambiar_estres(-_tasa_calma_total * delta, false)
			_tiempo_uso_restante = estres / maxf(_tasa_calma_total, 0.1)
			if estres <= 0.0:
				audifonos_activos = false
				_calma_total_activa = false
				_tiempo_uso_restante = 0.0
				_tiempo_cooldown_restante = 0.0
				_actualizar_volumen_ambiente(true)
				audifonos_estado_cambiado.emit(false)
			_actualizar_hud()
		else:
			var paso = minf(delta, _tiempo_uso_restante)
			_tiempo_uso_restante -= paso
			var tasa = REDUCCION_TOTAL_AUDIFONOS / DURACION_AUDIFONOS
			cambiar_estres(-tasa * paso, false)

			if _tiempo_uso_restante <= 0.0:
				audifonos_activos = false
				_tiempo_uso_restante = 0.0
				_tiempo_cooldown_restante = COOLDOWN_AUDIFONOS
				_actualizar_volumen_ambiente(true)
				audifonos_estado_cambiado.emit(false)
			_actualizar_hud()
	elif _tiempo_cooldown_restante > 0.0:
		_tiempo_cooldown_restante = maxf(0.0, _tiempo_cooldown_restante - delta)
		_actualizar_hud()

func _unhandled_input(event: InputEvent) -> void:
	if prototipo_finalizado and event is InputEventKey and event.pressed and event.keycode == KEY_R:
		reiniciar_prototipo()
		return

	# Atajo DEV para saltar diálogos activos
	if is_dialog and not esta_en_transicion:
		var pulso_saltar: bool = (InputMap.has_action("saltar_dialogo") and event.is_action_pressed("saltar_dialogo")) or (
			event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F1
		)
		if pulso_saltar:
			get_viewport().set_input_as_handled()
			saltar_dialogo_actual()
			return

	if not prototipo_finalizado and not is_dialog and not esta_en_transicion:
		if tiene_audifonos and event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_Q or event.physical_keycode == KEY_Q):
			usar_audifonos()

func cambiar_estres(delta_valor: float, mostrar_destello: bool = true) -> void:
	var nuevo = clampf(estres + delta_valor, ESTRES_MIN, ESTRES_MAX)
	if nuevo < 0.05:
		nuevo = 0.0
	if not is_equal_approx(nuevo, estres):
		var subio = nuevo > estres
		estres = nuevo
		if mostrar_destello:
			_mostrar_destello_estres(subio)
		estres_cambiado.emit(estres)
		_actualizar_hud()

func establecer_estres(nuevo_valor: float, mostrar_destello: bool = false) -> void:
	var nuevo = clampf(nuevo_valor, ESTRES_MIN, ESTRES_MAX)
	if nuevo < 0.05:
		nuevo = 0.0
	var subio = nuevo > estres
	estres = nuevo
	if mostrar_destello:
		_mostrar_destello_estres(subio)
	estres_cambiado.emit(estres)
	_actualizar_hud()

func mostrar_aviso_hud(mensaje: String, duracion: float = 2.8) -> void:
	if not _panel_aviso_hud or not _label_aviso_hud:
		return
	if _tween_aviso_hud and _tween_aviso_hud.is_valid():
		_tween_aviso_hud.kill()
	_label_aviso_hud.text = mensaje
	_panel_aviso_hud.modulate.a = 1.0
	_panel_aviso_hud.visible = true
	_tween_aviso_hud = create_tween()
	_tween_aviso_hud.tween_interval(duracion)
	_tween_aviso_hud.tween_property(_panel_aviso_hud, "modulate:a", 0.0, 0.45)
	_tween_aviso_hud.tween_callback(func(): _panel_aviso_hud.visible = false)

func _mostrar_destello_estres(subio: bool) -> void:
	if not _rect_destello:
		return
	if _tween_destello and _tween_destello.is_valid():
		_tween_destello.kill()
	if subio:
		_rect_destello.color = Color(0.82, 0.16, 0.20, 0.28)
	else:
		_rect_destello.color = Color(0.20, 0.75, 0.42, 0.24)
	_tween_destello = create_tween()
	_tween_destello.tween_property(_rect_destello, "color:a", 0.0, 0.38).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

func _resaltar_aviso_audifonos() -> void:
	if not _label_audifonos:
		return
	if _tween_aviso_audifonos and _tween_aviso_audifonos.is_valid():
		_tween_aviso_audifonos.kill()
	_label_audifonos.modulate = Color(1.35, 1.15, 0.85, 1.0)
	_tween_aviso_audifonos = create_tween()
	_tween_aviso_audifonos.tween_property(_label_audifonos, "modulate", Color(1.0, 1.0, 1.0, 1.0), 0.35)

func _actualizar_hud() -> void:
	if not _barra_estres:
		return
	_barra_estres.value = estres
	_label_estres.text = "ESTRÉS: %d%%" % int(round(estres))

	if estres >= 70.0:
		_fill_barra.bg_color = Color(0.75, 0.25, 0.28, 1.0)
	elif estres >= 45.0:
		_fill_barra.bg_color = Color(0.76, 0.56, 0.30, 1.0)
	else:
		_fill_barra.bg_color = Color(0.486, 0.62, 0.698, 1.0)

	if not tiene_audifonos:
		_label_audifonos.text = "Audífonos: No recogidos"
		_label_audifonos.add_theme_color_override("font_color", Color(0.55, 0.62, 0.70, 0.85))
	elif audifonos_activos:
		_label_audifonos.text = "Audífonos: ACTIVOS (%.1fs)" % _tiempo_uso_restante
		_label_audifonos.add_theme_color_override("font_color", Color(0.486, 0.78, 0.88, 1.0))
	elif fase_audifonos == "bloqueados":
		_label_audifonos.text = "Audífonos: Guardados"
		_label_audifonos.add_theme_color_override("font_color", Color(0.58, 0.65, 0.73, 0.9))
	elif _tiempo_cooldown_restante > 0.0:
		_label_audifonos.text = "Audífonos: Enfriando (%.0fs)" % ceil(_tiempo_cooldown_restante)
		_label_audifonos.add_theme_color_override("font_color", Color(0.76, 0.56, 0.30, 0.95))
	elif fase_audifonos == "solo_escondite" and not en_escondite:
		_label_audifonos.text = "Audífonos: Solo en escondite"
		_label_audifonos.add_theme_color_override("font_color", Color(0.65, 0.62, 0.55, 0.9))
	elif persecucion_completada and fase_audifonos == "libres":
		if estres <= 0.0:
			_label_audifonos.text = "Audífonos: En calma [Listo para salir]"
			_label_audifonos.add_theme_color_override("font_color", Color(0.486, 0.78, 0.88, 0.95))
		else:
			_label_audifonos.text = "Audífonos: Listos [Q para calmar a 0%]"
			_label_audifonos.add_theme_color_override("font_color", Color(0.72, 0.80, 0.86, 0.95))
	else:
		_label_audifonos.text = "Audífonos: Listos [Q para usar -10%]"
		_label_audifonos.add_theme_color_override("font_color", Color(0.72, 0.80, 0.86, 0.95))

func reproducir_sfx(ruta_audio: String, volumen_db: float = -6.0) -> void:
	if ResourceLoader.exists(ruta_audio):
		_sfx_player.stream = load(ruta_audio)
		_sfx_player.volume_db = volumen_db
		_sfx_player.play()

func equipar_audifonos() -> void:
	tiene_audifonos = true
	audifonos_activos = false
	_calma_total_activa = false
	_tiempo_uso_restante = 0.0
	_tiempo_cooldown_restante = 0.0
	_actualizar_volumen_ambiente(false)
	reproducir_sfx("res://assets/audio/sfx/sfx_equipar_audifonos.wav", -6.0)
	audifonos_equipados.emit()
	_actualizar_hud()

func usar_audifonos(forzar: bool = false) -> void:
	if forzar:
		tiene_audifonos = true
		_tiempo_cooldown_restante = 0.0
	if not tiene_audifonos or audifonos_activos:
		return
	if persecucion_completada and fase_audifonos == "libres" and not forzar:
		if estres <= 0.0:
			_actualizar_hud()
			return
		_calma_total_activa = true
		_tiempo_cooldown_restante = 0.0
		_tasa_calma_total = maxf(7.5, estres / DURACION_AUDIFONOS)
		_tiempo_uso_restante = estres / _tasa_calma_total
		audifonos_activos = true
		_actualizar_volumen_ambiente(true)
		reproducir_sfx("res://assets/audio/sfx/sfx_equipar_audifonos.wav", -9.0)
		audifonos_estado_cambiado.emit(true)
		_actualizar_hud()
		return
	if not forzar:
		if fase_audifonos == "bloqueados":
			_actualizar_hud()
			_resaltar_aviso_audifonos()
			return
		if fase_audifonos == "solo_escondite" and not en_escondite:
			_actualizar_hud()
			_resaltar_aviso_audifonos()
			return
		if _tiempo_cooldown_restante > 0.0:
			return
	_calma_total_activa = false
	audifonos_activos = true
	_tiempo_uso_restante = DURACION_AUDIFONOS
	_actualizar_volumen_ambiente(true)
	reproducir_sfx("res://assets/audio/sfx/sfx_equipar_audifonos.wav", -9.0)
	audifonos_estado_cambiado.emit(true)
	_actualizar_hud()

func detener_audifonos(iniciar_cooldown: bool = false) -> void:
	if audifonos_activos:
		audifonos_activos = false
		_calma_total_activa = false
		_tiempo_uso_restante = 0.0
		if iniciar_cooldown:
			_tiempo_cooldown_restante = COOLDOWN_AUDIFONOS
		_actualizar_volumen_ambiente(true)
		audifonos_estado_cambiado.emit(false)
		_actualizar_hud()

func cambiar_escena(ruta_escena: String, nuevo_spawn: String = "inicio", reproducir_puerta: bool = true) -> void:
	if esta_en_transicion:
		return
	esta_en_transicion = true
	spawn_id = nuevo_spawn

	if reproducir_puerta:
		reproducir_sfx("res://assets/audio/sfx/sfx_abrir_puerta.wav", -8.0)

	var tween_out = create_tween()
	tween_out.tween_property(_rect_negro, "modulate:a", 1.0, 0.45)
	await tween_out.finished

	get_tree().change_scene_to_file(ruta_escena)
	await get_tree().process_frame
	await get_tree().process_frame

	var tween_in = create_tween()
	tween_in.tween_property(_rect_negro, "modulate:a", 0.0, 0.45)
	await tween_in.finished

	esta_en_transicion = false

func mostrar_fin_prototipo() -> void:
	if esta_en_transicion:
		return
	esta_en_transicion = true
	if audifonos_activos:
		audifonos_activos = false
		_tiempo_uso_restante = 0.0
		_actualizar_volumen_ambiente(true)
		audifonos_estado_cambiado.emit(false)
	_capa_hud.visible = false
	reproducir_sfx("res://assets/audio/sfx/sfx_abrir_puerta.wav", -8.0)

	var tween_out = create_tween()
	tween_out.tween_property(_rect_negro, "modulate:a", 1.0, 0.6)
	await tween_out.finished

	_label_fin.visible = true
	prototipo_finalizado = true

func reiniciar_prototipo() -> void:
	esta_en_transicion = true
	if _rect_negro:
		_rect_negro.modulate.a = 1.0
	prototipo_finalizado = false
	_label_fin.visible = false
	tiene_audifonos = false
	audifonos_activos = false
	_calma_total_activa = false
	fase_audifonos = "bloqueados"
	en_escondite = false
	_tiempo_uso_restante = 0.0
	_tiempo_cooldown_restante = 0.0
	_actualizar_volumen_ambiente(false)
	if _tween_destello and _tween_destello.is_valid():
		_tween_destello.kill()
	if _rect_destello:
		_rect_destello.color.a = 0.0
	if _tween_aviso_hud and _tween_aviso_hud.is_valid():
		_tween_aviso_hud.kill()
	if _panel_aviso_hud:
		_panel_aviso_hud.visible = false
	estres = 35.0
	# Si el jugador ya completó el tutorial una vez en la sesión, se conserva en true
	tutorial_completado = tutorial_completado
	hablo_con_npc = false
	persecucion_completada = false
	despertar_mostrado = false
	is_dialog = false
	spawn_id = "inicio"
	_capa_hud.visible = true
	_actualizar_hud()
	get_tree().change_scene_to_file("res://scenes/levels/habitacion.tscn")
	await get_tree().process_frame
	var tween_in = create_tween()
	tween_in.tween_property(_rect_negro, "modulate:a", 0.0, 0.45)
	await tween_in.finished
	esta_en_transicion = false

const ESCENA_PERSECUCION := "res://scenes/levels/calle_persecucion.tscn"

var checkpoint_persecucion_activo: bool = false
var escena_checkpoint: String = ""

func activar_checkpoint_persecucion() -> void:
	checkpoint_persecucion_activo = true
	escena_checkpoint = ESCENA_PERSECUCION
	hablo_con_npc = true
	is_dialog = false
	esta_en_transicion = false

func cargar_checkpoint_persecucion() -> void:
	is_dialog = false
	esta_en_transicion = false
	var tree := get_tree()
	if tree and checkpoint_persecucion_activo and ResourceLoader.exists(ESCENA_PERSECUCION):
		tree.change_scene_to_file(ESCENA_PERSECUCION)
		
func saltar_dialogo_actual() -> void:
	var tree := get_tree()
	if tree:
		for nodo in tree.get_nodes_in_group("dialogue_balloon"):
			if is_instance_valid(nodo):
				# Si el globo está dentro de un CanvasLayer creado por DialogueManager, libera el contenedor adecuado
				var padre := nodo.get_parent()
				if padre and padre != tree.root and padre is CanvasLayer and padre.get_child_count() == 1:
					padre.queue_free()
				else:
					nodo.queue_free()

		# Si estás en el flujo inicial de la casa y aún no se marcó que habló con el NPC
		if not hablo_con_npc and tree.current_scene:
			var nombre_escena := tree.current_scene.name.to_lower()
			if nombre_escena.contains("casa") or nombre_escena.contains("habitacion"):
				hablo_con_npc = true
				tree.call_group("npc_dialogo", "cambiar_animacion_npc", "idle_npc")

	is_dialog = false

func _input(event: InputEvent) -> void:
	if is_dialog and not esta_en_transicion:
		var pulso_saltar: bool = (InputMap.has_action("saltar_dialogo") and event.is_action_pressed("saltar_dialogo")) or (
			event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F1
		)
		if pulso_saltar:
			get_viewport().set_input_as_handled()
			saltar_dialogo_actual()
