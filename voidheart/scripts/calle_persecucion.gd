extends Node2D

enum Estado {
	CORRIENDO,
	EN_QTE,
	ESCONDIDO_SEGURO,
	VICTORIA,
	DERROTA
}

const ESCENA_CABINA: PackedScene = preload("res://scenes/objects/cabina_escondite.tscn")
const INTERVALO_ESTRES_CALLE: float = 6.5
const AUMENTO_ESTRES_CALLE: float = 5.0
const CANTIDAD_FLECHAS_QTE: int = 6
const TIEMPO_LIMITE_QTE: float = 3.2
const DISTANCIA_MIN_CABINAS: float = 2620.0
const DISTANCIA_MAX_CABINAS: float = 2860.0
const UMBRAL_VICTORIA_ESTRES: float = 40.0
const ESTRES_INICIAL_CRISIS: float = 70.0

const FLECHAS_POSIBLES: Array[int] = [KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT]
const SIMBOLOS_FLECHAS: Dictionary = {
	KEY_UP: "↑",
	KEY_DOWN: "↓",
	KEY_LEFT: "←",
	KEY_RIGHT: "→"
}

@onready var player: CharacterBody2D = $Capa_juego/Player
@onready var perseguidor: Node2D = $Capa_juego/Perseguidor
@onready var contenedor_cabinas: Node2D = $Capa_juego/ContenedorCabinas
@onready var muro_izquierdo: StaticBody2D = get_node_or_null("MuroIzquierdo")
@onready var rect_alucinacion: ColorRect = $CapaAlucinacion/RectAlucinacion

var _estado: Estado = Estado.CORRIENDO
var _timer_estres_calle: float = 0.0
var _proxima_cabina_x: float = 2420.0
var _cabina_actual: Area2D = null
var _intensidad_shader_actual: float = 0.0
var _esperando_reintento: bool = false

# Minijuego de 4 flechas
var _secuencia_flechas: Array[int] = []
var _indice_flecha_actual: int = 0
var _tiempo_qte_restante: float = 0.0

# UI dinámica de persecución
var _capa_ui: CanvasLayer
var _label_aviso_superior: Label
var _panel_qte: PanelContainer
var _cajas_flechas: Array[PanelContainer] = []
var _labels_flechas: Array[Label] = []
var _barra_tiempo_qte: ProgressBar
var _fill_tiempo_qte: StyleBoxFlat
var _label_estado_qte: Label

# UI de jumpscare / colapso / muerte
var _contenedor_muerte: Control
var _rect_fondo_muerte: ColorRect
var _sprite_jumpscare: TextureRect
var _label_muerte_titulo: Label
var _label_muerte_subtitulo: Label
var _player_sfx_escena: AudioStreamPlayer

func _ready() -> void:
	GameManager.activar_checkpoint_persecucion()
	randomize()
	_player_sfx_escena = AudioStreamPlayer.new()
	add_child(_player_sfx_escena)

	GameManager.en_escondite = false
	GameManager.fase_audifonos = "solo_escondite"
	if not GameManager.tiene_audifonos:
		GameManager.tiene_audifonos = true

	if GameManager.estres < ESTRES_INICIAL_CRISIS or GameManager.estres >= 98.0:
		GameManager.establecer_estres(ESTRES_INICIAL_CRISIS, false)

	_configurar_camara_infinita()
	_construir_ui_escena()

	if perseguidor and player:
		perseguidor.global_position = Vector2(player.global_position.x - 440.0, player.global_position.y)
		perseguidor.configurar_objetivo(player)
		if not perseguidor.jugador_alcanzado.is_connected(_on_perseguidor_alcanzo_jugador):
			perseguidor.jugador_alcanzado.connect(_on_perseguidor_alcanzo_jugador)

	if not GameManager.audifonos_estado_cambiado.is_connected(_on_audifonos_estado_cambiado):
		GameManager.audifonos_estado_cambiado.connect(_on_audifonos_estado_cambiado)

	# Generar primeras cabinas delante del jugador
	_generar_cabinas_adelante()
	_actualizar_shader_alucinacion(1.0)

func _exit_tree() -> void:
	if GameManager.audifonos_estado_cambiado.is_connected(_on_audifonos_estado_cambiado):
		GameManager.audifonos_estado_cambiado.disconnect(_on_audifonos_estado_cambiado)

func _configurar_camara_infinita() -> void:
	if not player:
		return
	var cam: Camera2D = player.get_node_or_null("Camera2D")
	if cam:
		cam.limit_left = -200
		cam.limit_top = 0
		cam.limit_right = 100000000
		cam.limit_bottom = 648
		cam.limit_smoothed = false
	var luz_player: PointLight2D = player.get_node_or_null("LuzAudifonos")
	if luz_player:
		luz_player.range_layer_min = -100

func _construir_ui_escena() -> void:
	_capa_ui = CanvasLayer.new()
	_capa_ui.layer = 25
	add_child(_capa_ui)

	# Aviso breve inicial para orientar al jugador
	_label_aviso_superior = Label.new()
	_label_aviso_superior.text = "Huye hacia la derecha [Shift + D]  •  Usa las cabinas [E] para bajar el estrés (< 40%)"
	_label_aviso_superior.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label_aviso_superior.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_label_aviso_superior.offset_top = 22.0
	_label_aviso_superior.offset_left = 290.0
	_label_aviso_superior.offset_right = -20.0
	_label_aviso_superior.add_theme_font_size_override("font_size", 14)
	_label_aviso_superior.add_theme_color_override("font_color", Color(0.78, 0.86, 0.92, 0.92))
	_capa_ui.add_child(_label_aviso_superior)

	var tween_aviso = create_tween()
	tween_aviso.tween_interval(6.5)
	tween_aviso.tween_property(_label_aviso_superior, "modulate:a", 0.0, 1.2)

	# Panel central del minijuego de 6 flechas
	_panel_qte = PanelContainer.new()
	_panel_qte.visible = false
	_panel_qte.custom_minimum_size = Vector2(426, 168)
	_panel_qte.set_anchors_preset(Control.PRESET_CENTER)
	_panel_qte.offset_left = -213.0
	_panel_qte.offset_top = -84.0
	_panel_qte.offset_right = 213.0
	_panel_qte.offset_bottom = 84.0

	var estilo_panel = StyleBoxFlat.new()
	estilo_panel.bg_color = Color(0.043, 0.055, 0.078, 0.94)
	estilo_panel.border_color = Color(0.486, 0.62, 0.698, 0.8)
	estilo_panel.set_border_width_all(2)
	estilo_panel.set_corner_radius_all(8)
	estilo_panel.set_content_margin_all(16)
	_panel_qte.add_theme_stylebox_override("panel", estilo_panel)
	_capa_ui.add_child(_panel_qte)

	var vbox = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	_panel_qte.add_child(vbox)

	_label_estado_qte = Label.new()
	_label_estado_qte.text = "CONTROLA TU RESPIRACIÓN [↑ ↓ ← →]"
	_label_estado_qte.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label_estado_qte.add_theme_font_size_override("font_size", 14)
	_label_estado_qte.add_theme_color_override("font_color", Color(0.84, 0.90, 0.95, 1.0))
	vbox.add_child(_label_estado_qte)

	var hbox_flechas = HBoxContainer.new()
	hbox_flechas.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox_flechas.add_theme_constant_override("separation", 10)
	vbox.add_child(hbox_flechas)

	_cajas_flechas.clear()
	_labels_flechas.clear()
	for i in range(CANTIDAD_FLECHAS_QTE):
		var caja = PanelContainer.new()
		caja.custom_minimum_size = Vector2(52, 52)
		caja.add_theme_stylebox_override("panel", _crear_estilo_caja_flecha("pendiente"))
		hbox_flechas.add_child(caja)
		_cajas_flechas.append(caja)

		var lbl = Label.new()
		lbl.text = "↑"
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.add_theme_font_size_override("font_size", 26)
		lbl.add_theme_color_override("font_color", Color(0.84, 0.90, 0.95, 1.0))
		caja.add_child(lbl)
		_labels_flechas.append(lbl)

	_barra_tiempo_qte = ProgressBar.new()
	_barra_tiempo_qte.min_value = 0.0
	_barra_tiempo_qte.max_value = TIEMPO_LIMITE_QTE
	_barra_tiempo_qte.value = TIEMPO_LIMITE_QTE
	_barra_tiempo_qte.show_percentage = false
	_barra_tiempo_qte.custom_minimum_size = Vector2(374, 12)

	var bg_qte = StyleBoxFlat.new()
	bg_qte.bg_color = Color(0.10, 0.13, 0.18, 1.0)
	bg_qte.set_corner_radius_all(4)
	_barra_tiempo_qte.add_theme_stylebox_override("background", bg_qte)

	_fill_tiempo_qte = StyleBoxFlat.new()
	_fill_tiempo_qte.bg_color = Color(0.486, 0.62, 0.698, 1.0)
	_fill_tiempo_qte.set_corner_radius_all(4)
	_barra_tiempo_qte.add_theme_stylebox_override("fill", _fill_tiempo_qte)
	vbox.add_child(_barra_tiempo_qte)

	# Contenedor para jumpscare / colapso / pantalla de muerte
	_contenedor_muerte = Control.new()
	_contenedor_muerte.visible = false
	_contenedor_muerte.set_anchors_preset(Control.PRESET_FULL_RECT)
	_contenedor_muerte.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_capa_ui.add_child(_contenedor_muerte)

	_rect_fondo_muerte = ColorRect.new()
	_rect_fondo_muerte.color = Color(0.043, 0.055, 0.078, 0.0)
	_rect_fondo_muerte.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect_fondo_muerte.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_contenedor_muerte.add_child(_rect_fondo_muerte)

	_sprite_jumpscare = TextureRect.new()
	_sprite_jumpscare.visible = false
	_sprite_jumpscare.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_sprite_jumpscare.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_sprite_jumpscare.set_anchors_preset(Control.PRESET_CENTER)
	_sprite_jumpscare.offset_left = -260.0
	_sprite_jumpscare.offset_top = -260.0
	_sprite_jumpscare.offset_right = 260.0
	_sprite_jumpscare.offset_bottom = 260.0
	_sprite_jumpscare.pivot_offset = Vector2(260.0, 260.0)
	if ResourceLoader.exists("res://assets/idle/0000.png"):
		_sprite_jumpscare.texture = load("res://assets/idle/0000.png")
	_sprite_jumpscare.modulate = Color(0.03, 0.02, 0.05, 0.96)
	_contenedor_muerte.add_child(_sprite_jumpscare)

	var vbox_muerte = VBoxContainer.new()
	vbox_muerte.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox_muerte.add_theme_constant_override("separation", 18)
	vbox_muerte.set_anchors_preset(Control.PRESET_FULL_RECT)
	_contenedor_muerte.add_child(vbox_muerte)

	_label_muerte_titulo = Label.new()
	_label_muerte_titulo.visible = false
	_label_muerte_titulo.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label_muerte_titulo.add_theme_font_size_override("font_size", 30)
	_label_muerte_titulo.add_theme_color_override("font_color", Color(0.82, 0.24, 0.28, 1.0))
	vbox_muerte.add_child(_label_muerte_titulo)

	_label_muerte_subtitulo = Label.new()
	_label_muerte_subtitulo.visible = false
	_label_muerte_subtitulo.text = "[R para reiniciar desde el inicio]"
	_label_muerte_subtitulo.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label_muerte_subtitulo.add_theme_font_size_override("font_size", 20)
	_label_muerte_subtitulo.add_theme_color_override("font_color", Color(0.486, 0.62, 0.698, 1.0))
	vbox_muerte.add_child(_label_muerte_subtitulo)

func _crear_estilo_caja_flecha(tipo: String) -> StyleBoxFlat:
	var st = StyleBoxFlat.new()
	st.set_corner_radius_all(6)
	st.set_border_width_all(2)
	if tipo == "actual":
		st.bg_color = Color(0.14, 0.21, 0.29, 1.0)
		st.border_color = Color(0.62, 0.82, 0.94, 1.0)
	elif tipo == "completada":
		st.bg_color = Color(0.12, 0.34, 0.24, 0.95)
		st.border_color = Color(0.28, 0.80, 0.52, 1.0)
	elif tipo == "fallida":
		st.bg_color = Color(0.38, 0.11, 0.14, 0.95)
		st.border_color = Color(0.86, 0.24, 0.28, 1.0)
	else:
		st.bg_color = Color(0.08, 0.11, 0.16, 0.9)
		st.border_color = Color(0.30, 0.40, 0.50, 0.65)
	return st

func _process(delta: float) -> void:
	_actualizar_shader_alucinacion(delta)

	if _estado == Estado.VICTORIA or _estado == Estado.DERROTA or GameManager.esta_en_transicion:
		return

	# Verificar condiciones globales de victoria o colapso por estrés
	if GameManager.estres < UMBRAL_VICTORIA_ESTRES:
		_activar_victoria()
		return

	if GameManager.estres >= GameManager.ESTRES_MAX:
		_activar_derrota_colapso()
		return

	# Actualizar muro izquierdo detrás del perseguidor y reciclar/generar cabinas
	if muro_izquierdo and perseguidor:
		muro_izquierdo.global_position.x = maxf(-160.0, perseguidor.global_position.x - 220.0)
	_generar_cabinas_adelante()
	_limpiar_cabinas_atras()

	if _estado == Estado.CORRIENDO:
		# Mientras Jhonny no está escondido, el estrés sube +5% cada 10s
		_timer_estres_calle += delta
		if _timer_estres_calle >= INTERVALO_ESTRES_CALLE:
			_timer_estres_calle -= INTERVALO_ESTRES_CALLE
			GameManager.cambiar_estres(AUMENTO_ESTRES_CALLE, true)
			if GameManager.estres >= GameManager.ESTRES_MAX:
				_activar_derrota_colapso()
				return
	elif _estado == Estado.EN_QTE:
		_tiempo_qte_restante -= delta
		_barra_tiempo_qte.value = maxf(0.0, _tiempo_qte_restante)
		if _tiempo_qte_restante < 1.15:
			_fill_tiempo_qte.bg_color = Color(0.80, 0.24, 0.28, 1.0)
		else:
			_fill_tiempo_qte.bg_color = Color(0.486, 0.62, 0.698, 1.0)
		if _tiempo_qte_restante <= 0.0:
			_fallar_minijuego()

func _actualizar_shader_alucinacion(delta: float) -> void:
	if not rect_alucinacion or not (rect_alucinacion.material is ShaderMaterial):
		return
	var objetivo_intensidad: float = 0.0
	if _estado == Estado.VICTORIA:
		objetivo_intensidad = 0.0
	elif _estado == Estado.DERROTA:
		objetivo_intensidad = 1.0
	else:
		objetivo_intensidad = clampf((GameManager.estres - 28.0) / 72.0, 0.05, 1.0)
	_intensidad_shader_actual = move_toward(_intensidad_shader_actual, objetivo_intensidad, delta * 1.6)
	(rect_alucinacion.material as ShaderMaterial).set_shader_parameter("intensidad", _intensidad_shader_actual)

func _generar_cabinas_adelante() -> void:
	if not player or not contenedor_cabinas:
		return
	while _proxima_cabina_x < player.global_position.x + 3600.0:
		var cabina = ESCENA_CABINA.instantiate()
		cabina.position = Vector2(_proxima_cabina_x, 442.0)
		cabina.solicitar_escondite.connect(_on_cabina_solicitar_escondite)
		contenedor_cabinas.add_child(cabina)
		_proxima_cabina_x += randf_range(DISTANCIA_MIN_CABINAS, DISTANCIA_MAX_CABINAS)

func _limpiar_cabinas_atras() -> void:
	if not player or not contenedor_cabinas:
		return
	for hijo in contenedor_cabinas.get_children():
		if hijo != _cabina_actual and hijo.global_position.x < player.global_position.x - 2200.0:
			hijo.queue_free()

func _on_cabina_solicitar_escondite(cabina: Area2D) -> void:
	if _estado != Estado.CORRIENDO or not player:
		return
	_cabina_actual = cabina
	_cabina_actual.marcar_usada()

	# Ocultar a Jhonny en la posición de la cabina e iniciar el minijuego de 6 flechas
	player.global_position = Vector2(cabina.global_position.x, maxf(446.0, cabina.global_position.y + 8.0))
	player.set_oculto_en_escondite(true)
	GameManager.en_escondite = true
	if perseguidor:
		perseguidor.iniciar_acecho_cabina()

	_iniciar_minijuego_flechas()

func _iniciar_minijuego_flechas() -> void:
	_estado = Estado.EN_QTE
	_secuencia_flechas.clear()
	_indice_flecha_actual = 0
	_tiempo_qte_restante = TIEMPO_LIMITE_QTE

	for i in range(CANTIDAD_FLECHAS_QTE):
		var tecla = FLECHAS_POSIBLES[randi() % FLECHAS_POSIBLES.size()]
		_secuencia_flechas.append(tecla)
		_labels_flechas[i].text = SIMBOLOS_FLECHAS[tecla]
		var modo = "actual" if i == 0 else "pendiente"
		_cajas_flechas[i].add_theme_stylebox_override("panel", _crear_estilo_caja_flecha(modo))

	_label_estado_qte.text = "CONTROLA TU RESPIRACIÓN [↑ ↓ ← →]"
	_label_estado_qte.add_theme_color_override("font_color", Color(0.84, 0.90, 0.95, 1.0))
	_barra_tiempo_qte.value = TIEMPO_LIMITE_QTE
	_fill_tiempo_qte.bg_color = Color(0.486, 0.62, 0.698, 1.0)
	_panel_qte.visible = true

func _unhandled_input(event: InputEvent) -> void:
	if _esperando_reintento or _esperando_reinicio:
		var pulso_reinicio : bool= event.is_action_pressed("reiniciar") or (
			event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R
		)
		if pulso_reinicio:
			_esperando_reintento = false
			_esperando_reinicio = false
			get_viewport().set_input_as_handled()
			_reintentar_persecucion()
			return

	if _estado == Estado.EN_QTE and event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in FLECHAS_POSIBLES:
			get_viewport().set_input_as_handled()
			if event.keycode == _secuencia_flechas[_indice_flecha_actual]:
				_cajas_flechas[_indice_flecha_actual].add_theme_stylebox_override("panel", _crear_estilo_caja_flecha("completada"))
				_indice_flecha_actual += 1
				if _indice_flecha_actual < CANTIDAD_FLECHAS_QTE:
					_cajas_flechas[_indice_flecha_actual].add_theme_stylebox_override("panel", _crear_estilo_caja_flecha("actual"))
				else:
					_completar_minijuego()
			else:
				_cajas_flechas[_indice_flecha_actual].add_theme_stylebox_override("panel", _crear_estilo_caja_flecha("fallida"))
				_fallar_minijuego()

func _completar_minijuego() -> void:
	_estado = Estado.ESCONDIDO_SEGURO
	_panel_qte.visible = false
	_timer_estres_calle = 0.0
	GameManager.en_escondite = true
	GameManager.usar_audifonos(true)
	if perseguidor:
		perseguidor.iniciar_retroceso()

func _fallar_minijuego() -> void:
	if _estado != Estado.EN_QTE:
		return
	_panel_qte.visible = false
	GameManager.en_escondite = false
	if player:
		player.set_oculto_en_escondite(false)
	_reproducir_impacto_sintetico(0.24, -5.0, false)
	if perseguidor:
		perseguidor.acercar_por_fallo()
	_estado = Estado.CORRIENDO

func _on_audifonos_estado_cambiado(activo: bool) -> void:
	if not activo and _estado == Estado.ESCONDIDO_SEGURO:
		if GameManager.estres < UMBRAL_VICTORIA_ESTRES:
			_activar_victoria()
			return
		GameManager.en_escondite = false
		if player:
			player.set_oculto_en_escondite(false)
		if perseguidor:
			perseguidor.reanudar_persecucion()
		_estado = Estado.CORRIENDO

func _activar_victoria() -> void:
	if _estado == Estado.VICTORIA or _estado == Estado.DERROTA:
		return
	_estado = Estado.VICTORIA
	_panel_qte.visible = false
	if perseguidor:
		perseguidor.detener()
	if player:
		player.set_oculto_en_escondite(false)
		player.movimiento_bloqueado = true

	GameManager.persecucion_completada = true
	GameManager.en_escondite = false
	GameManager.detener_audifonos(false)

	if rect_alucinacion and rect_alucinacion.material is ShaderMaterial:
		var mat := rect_alucinacion.material as ShaderMaterial
		var tw = create_tween()
		tw.tween_method(func(v: float): mat.set_shader_parameter("intensidad", v), _intensidad_shader_actual, 0.0, 0.45)
		await tw.finished

	GameManager.cambiar_escena("res://scenes/levels/casa_pasillo.tscn", "desde_calle", false)

func _on_perseguidor_alcanzo_jugador() -> void:
	if _estado == Estado.VICTORIA or _estado == Estado.DERROTA:
		return
	_activar_derrota_perseguidor()

var _esperando_reinicio: bool = false

func _activar_derrota_perseguidor() -> void:
	_estado = Estado.DERROTA
	_esperando_reinicio = false
	_panel_qte.visible = false
	GameManager.en_escondite = false
	GameManager.detener_audifonos(false)
	if perseguidor:
		perseguidor.detener()
	if player:
		player.set_oculto_en_escondite(false)

	# Jumpscare de 0.6s: flash oscuro/rojizo + zoom brusco de la sombra + sonido fuerte
	_contenedor_muerte.visible = true
	_rect_fondo_muerte.color = Color(0.65, 0.08, 0.12, 0.92)
	_sprite_jumpscare.visible = true
	_sprite_jumpscare.scale = Vector2(1.35, 1.35)
	_reproducir_impacto_sintetico(0.6, 1.5, true)

	var tiempo_js: float = 0.0
	while tiempo_js < 0.6:
		if not is_inside_tree() or get_tree() == null:
			return
		var dt = get_process_delta_time()
		tiempo_js += dt
		var t = clampf(tiempo_js / 0.6, 0.0, 1.0)
		var zoom = lerpf(1.35, 3.15, ease(t, 0.45))
		_sprite_jumpscare.scale = Vector2(zoom, zoom)
		var jx = randf_range(-18.0, 18.0)
		var jy = randf_range(-14.0, 14.0)
		_sprite_jumpscare.offset_left = -260.0 + jx
		_sprite_jumpscare.offset_right = 260.0 + jx
		_sprite_jumpscare.offset_top = -260.0 + jy
		_sprite_jumpscare.offset_bottom = 260.0 + jy
		var pulso_flash = 0.85 if int(tiempo_js * 28.0) % 2 == 0 else 0.96
		_rect_fondo_muerte.color = Color(0.043, 0.055, 0.078, pulso_flash).lerp(Color(0.55, 0.05, 0.09, 0.95), 1.0 - t)
		await get_tree().process_frame
		if not is_inside_tree() or get_tree() == null:
			return

	_sprite_jumpscare.visible = false
	_mostrar_pantalla_muerte("LA SOMBRA TE ALCANZÓ")
	_esperando_reinicio = true

func _activar_derrota_colapso() -> void:
	if _estado == Estado.VICTORIA or _estado == Estado.DERROTA:
		return
	_estado = Estado.DERROTA
	_panel_qte.visible = false
	GameManager.en_escondite = false
	GameManager.detener_audifonos(false)
	if perseguidor:
		perseguidor.detener()
	if player:
		player.set_oculto_en_escondite(false)
		player.movimiento_bloqueado = true

	# Efecto de colapso: pantalla oscureciéndose con pulso rojo
	_contenedor_muerte.visible = true
	_sprite_jumpscare.visible = false
	_rect_fondo_muerte.color = Color(0.45, 0.04, 0.08, 0.0)
	_reproducir_impacto_sintetico(0.75, -2.0, false)

	var tw = create_tween()
	tw.tween_property(_rect_fondo_muerte, "color", Color(0.62, 0.06, 0.10, 0.72), 0.28)
	tw.tween_property(_rect_fondo_muerte, "color", Color(0.12, 0.03, 0.05, 0.82), 0.22)
	tw.tween_property(_rect_fondo_muerte, "color", Color(0.70, 0.07, 0.11, 0.92), 0.26)
	tw.tween_property(_rect_fondo_muerte, "color", Color(0.043, 0.055, 0.078, 0.98), 0.42)
	await tw.finished

	_mostrar_pantalla_muerte("COLAPSASTE POR EL ESTRÉS (100%)")

func _mostrar_pantalla_muerte(motivo: String) -> void:
	_rect_fondo_muerte.color = Color(0.043, 0.055, 0.078, 0.98)
	_label_muerte_titulo.text = motivo
	_label_muerte_titulo.visible = true
	_label_muerte_subtitulo.text = "[R para reintentar desde el checkpoint]"
	_label_muerte_subtitulo.visible = true
	_esperando_reintento = true
	_esperando_reinicio = true

func _reintentar_persecucion() -> void:
	if GameManager.esta_en_transicion:
		return
	_esperando_reintento = false
	_esperando_reinicio = false
	GameManager.cargar_checkpoint_persecucion()

func _reproducir_impacto_sintetico(duracion: float, volumen_db: float, es_jumpscare: bool) -> void:
	var tasa_muestreo: int = 22050
	var total_muestras: int = int(tasa_muestreo * duracion)
	var datos := PackedByteArray()
	datos.resize(total_muestras * 2)

	for i in range(total_muestras):
		var t: float = float(i) / float(tasa_muestreo)
		var env: float = exp(-t * (4.2 if es_jumpscare else 3.5))
		var sub_bajo: float = sin(TAU * (54.0 - t * 18.0) * t) * 0.65
		var disonancia: float = 0.0
		if es_jumpscare:
			var chirrido = sin(TAU * (410.0 + sin(t * 48.0) * 95.0) * t) * 0.42
			var ruido = randf_range(-1.0, 1.0) * 0.55 * exp(-t * 6.0)
			disonancia = chirrido + ruido
		else:
			disonancia = sin(TAU * 92.0 * t) * 0.35 + randf_range(-0.25, 0.25) * exp(-t * 5.0)

		var muestra_f: float = clampf((sub_bajo + disonancia) * env, -1.0, 1.0)
		var muestra_i: int = int(muestra_f * 32760.0)
		datos.encode_s16(i * 2, muestra_i)

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = tasa_muestreo
	wav.stereo = false
	wav.data = datos

	_player_sfx_escena.stream = wav
	_player_sfx_escena.volume_db = volumen_db
	_player_sfx_escena.play()
	
	
