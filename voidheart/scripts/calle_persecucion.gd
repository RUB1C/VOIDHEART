extends Node2D

enum Estado {
	CORRIENDO,
	EN_QTE,
	ESCONDIDO_SEGURO,
	VICTORIA,
	DERROTA
}

enum TipoQTE {
	FLECHAS,
	PULSO_RITMICO,
	RESPIRACION_MASH
}

const ESCENA_CABINA: PackedScene = preload("res://scenes/objects/cabina_escondite.tscn")
const INTERVALO_ESTRES_CALLE: float = 6.5
const AUMENTO_ESTRES_CALLE: float = 2.5
const CANTIDAD_FLECHAS_QTE: int = 6
const TIEMPO_LIMITE_QTE: float = 3.2
const PULSO_ACIERTOS_OBJETIVO: int = 3
const PULSO_ANCHO_PISTA: float = 374.0
const PULSO_ALTO_PISTA: float = 28.0
const PULSO_ANCHO_ZONA: float = 0.25
const PULSO_VELOCIDAD: float = 1.45
const MASH_OBJETIVO_QTE: int = 12

const DISTANCIA_MIN_CABINAS: float = 2620.0
const DISTANCIA_MAX_CABINAS: float = 2860.0
const MARGEN_DESPEJADO_CABINA: float = 280.0
const DURACION_RALENTIZACION: float = 0.2
const FACTOR_RALENTIZACION: float = 0.55
const ESTRES_GOLPE_OBSTACULO: float = 2.0

const UMBRAL_VICTORIA_ESTRES: float = 50.0
const ESTRES_INICIAL_CRISIS: float = 70.0

const COLOR_OSCURO: Color = Color("#0B0E14")
const COLOR_MEDIO: Color = Color("#1E2B3A")
const COLOR_ACENTO: Color = Color("#7C9EB2")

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
@onready var contenedor_obstaculos: Node2D = get_node_or_null("Capa_juego/ContenedorObstaculos")
@onready var muro_izquierdo: StaticBody2D = get_node_or_null("MuroIzquierdo")
@onready var rect_alucinacion: ColorRect = $CapaAlucinacion/RectAlucinacion

var _estado: Estado = Estado.CORRIENDO
var _timer_estres_calle: float = 0.0
var _proxima_cabina_x: float = 2420.0
var _ultima_cabina_x: float = 680.0
var _ultimo_carril_obstaculo: int = -1
var _cabina_actual: Area2D = null
var _intensidad_shader_actual: float = 0.0
var _esperando_reintento: bool = false
var _esperando_reinicio: bool = false

# Ralentización temporal por obstáculos
var _velocidad_base_player: float = 300.0
var _timer_ralentizacion: float = 0.0

# Estado compartido de minijuegos QTE
var _tipo_qte_actual: TipoQTE = TipoQTE.FLECHAS
var _ultimo_tipo_qte: int = -1
var _tiempo_qte_restante: float = 0.0
var _tiempo_gracia_qte: float = 0.0

# Minijuego A: Secuencia de 6 flechas
var _secuencia_flechas: Array[int] = []
var _indice_flecha_actual: int = 0

# Minijuego B: Pulso rítmico / Calibración
var _pulso_pos: float = 0.0
var _pulso_dir: float = 1.0
var _pulso_zona_inicio: float = 0.375
var _pulso_aciertos: int = 0

# Minijuego C: Estabilizar respiración (mash)
var _mash_actual: int = 0

# UI dinámica de persecución
var _capa_ui: CanvasLayer
var _panel_banner_inicio: PanelContainer
var _label_aviso_superior: Label
var _panel_qte: PanelContainer
var _label_estado_qte: Label
var _contenedor_qte_flechas: HBoxContainer
var _cajas_flechas: Array[PanelContainer] = []
var _labels_flechas: Array[Label] = []

var _contenedor_qte_pulso: VBoxContainer
var _pista_pulso: Panel
var _zona_segura_pulso: ColorRect
var _indicador_pulso: ColorRect
var _pips_pulso: Array[PanelContainer] = []

var _contenedor_qte_respiracion: VBoxContainer
var _barra_calma_mash: ProgressBar
var _label_progreso_mash: Label

var _barra_tiempo_qte: ProgressBar
var _fill_tiempo_qte: StyleBoxFlat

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

	if not contenedor_obstaculos:
		contenedor_obstaculos = Node2D.new()
		contenedor_obstaculos.name = "ContenedorObstaculos"
		contenedor_obstaculos.y_sort_enabled = true
		$Capa_juego.add_child(contenedor_obstaculos)

	if player and "move_speed" in player:
		_velocidad_base_player = player.move_speed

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

	# Generar primeras cabinas y obstáculos delante del jugador
	_generar_cabinas_adelante()
	_actualizar_shader_alucinacion(1.0)

func _exit_tree() -> void:
	_restaurar_velocidad_player()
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

	# Banner inicial de persecución (3.5s y desvanecimiento suave sin bloquear movimiento)
	_panel_banner_inicio = PanelContainer.new()
	_panel_banner_inicio.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel_banner_inicio.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_panel_banner_inicio.offset_top = 18.0
	_panel_banner_inicio.offset_left = 304.0
	_panel_banner_inicio.offset_right = -24.0
	_panel_banner_inicio.offset_bottom = 62.0

	var estilo_banner := StyleBoxFlat.new()
	estilo_banner.bg_color = Color(COLOR_OSCURO.r, COLOR_OSCURO.g, COLOR_OSCURO.b, 0.90)
	estilo_banner.border_color = Color(COLOR_ACENTO.r, COLOR_ACENTO.g, COLOR_ACENTO.b, 0.85)
	estilo_banner.set_border_width_all(1)
	estilo_banner.set_corner_radius_all(6)
	estilo_banner.set_content_margin_all(10)
	_panel_banner_inicio.add_theme_stylebox_override("panel", estilo_banner)
	_capa_ui.add_child(_panel_banner_inicio)

	_label_aviso_superior = Label.new()
	_label_aviso_superior.text = "¡Huye! Mantén [Shift + D] para correr y escóndete en las cabinas [E]."
	_label_aviso_superior.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label_aviso_superior.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label_aviso_superior.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label_aviso_superior.add_theme_font_size_override("font_size", 15)
	_label_aviso_superior.add_theme_color_override("font_color", Color(0.86, 0.92, 0.96, 1.0))
	_panel_banner_inicio.add_child(_label_aviso_superior)

	var tween_aviso := create_tween()
	tween_aviso.tween_interval(3.5)
	tween_aviso.tween_property(_panel_banner_inicio, "modulate:a", 0.0, 0.65).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween_aviso.tween_callback(func(): _panel_banner_inicio.visible = false)

	# Panel central compartido para los 3 minijuegos QTE
	_panel_qte = PanelContainer.new()
	_panel_qte.visible = false
	_panel_qte.custom_minimum_size = Vector2(426, 174)
	_panel_qte.set_anchors_preset(Control.PRESET_CENTER)
	_panel_qte.offset_left = -213.0
	_panel_qte.offset_top = -87.0
	_panel_qte.offset_right = 213.0
	_panel_qte.offset_bottom = 87.0

	var estilo_panel := StyleBoxFlat.new()
	estilo_panel.bg_color = Color(COLOR_OSCURO.r, COLOR_OSCURO.g, COLOR_OSCURO.b, 0.95)
	estilo_panel.border_color = Color(COLOR_ACENTO.r, COLOR_ACENTO.g, COLOR_ACENTO.b, 0.85)
	estilo_panel.set_border_width_all(2)
	estilo_panel.set_corner_radius_all(8)
	estilo_panel.set_content_margin_all(16)
	_panel_qte.add_theme_stylebox_override("panel", estilo_panel)
	_capa_ui.add_child(_panel_qte)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	_panel_qte.add_child(vbox)

	_label_estado_qte = Label.new()
	_label_estado_qte.text = "CONTROLA TU RESPIRACIÓN [↑ ↓ ← →]"
	_label_estado_qte.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label_estado_qte.add_theme_font_size_override("font_size", 14)
	_label_estado_qte.add_theme_color_override("font_color", Color(0.84, 0.90, 0.95, 1.0))
	vbox.add_child(_label_estado_qte)

	# --- Minijuego A: 6 flechas direccionales ---
	_contenedor_qte_flechas = HBoxContainer.new()
	_contenedor_qte_flechas.alignment = BoxContainer.ALIGNMENT_CENTER
	_contenedor_qte_flechas.add_theme_constant_override("separation", 10)
	vbox.add_child(_contenedor_qte_flechas)

	_cajas_flechas.clear()
	_labels_flechas.clear()
	for i in range(CANTIDAD_FLECHAS_QTE):
		var caja := PanelContainer.new()
		caja.custom_minimum_size = Vector2(52, 52)
		caja.add_theme_stylebox_override("panel", _crear_estilo_caja_flecha("pendiente"))
		_contenedor_qte_flechas.add_child(caja)
		_cajas_flechas.append(caja)

		var lbl := Label.new()
		lbl.text = "↑"
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.add_theme_font_size_override("font_size", 26)
		lbl.add_theme_color_override("font_color", Color(0.84, 0.90, 0.95, 1.0))
		caja.add_child(lbl)
		_labels_flechas.append(lbl)

	# --- Minijuego B: Pulso rítmico / Calibración ---
	_contenedor_qte_pulso = VBoxContainer.new()
	_contenedor_qte_pulso.visible = false
	_contenedor_qte_pulso.add_theme_constant_override("separation", 10)
	vbox.add_child(_contenedor_qte_pulso)

	_pista_pulso = Panel.new()
	_pista_pulso.custom_minimum_size = Vector2(PULSO_ANCHO_PISTA, PULSO_ALTO_PISTA)
	var estilo_pista := StyleBoxFlat.new()
	estilo_pista.bg_color = COLOR_MEDIO
	estilo_pista.border_color = Color(COLOR_ACENTO.r, COLOR_ACENTO.g, COLOR_ACENTO.b, 0.65)
	estilo_pista.set_border_width_all(1)
	estilo_pista.set_corner_radius_all(5)
	_pista_pulso.add_theme_stylebox_override("panel", estilo_pista)
	_contenedor_qte_pulso.add_child(_pista_pulso)

	_zona_segura_pulso = ColorRect.new()
	_zona_segura_pulso.color = Color(COLOR_ACENTO.r, COLOR_ACENTO.g, COLOR_ACENTO.b, 0.68)
	_zona_segura_pulso.position = Vector2(140.0, 2.0)
	_zona_segura_pulso.size = Vector2(PULSO_ANCHO_PISTA * PULSO_ANCHO_ZONA, PULSO_ALTO_PISTA - 4.0)
	_pista_pulso.add_child(_zona_segura_pulso)

	_indicador_pulso = ColorRect.new()
	_indicador_pulso.color = Color(0.90, 0.96, 1.0, 1.0)
	_indicador_pulso.position = Vector2(0.0, 0.0)
	_indicador_pulso.size = Vector2(8.0, PULSO_ALTO_PISTA)
	_pista_pulso.add_child(_indicador_pulso)

	var hbox_pips := HBoxContainer.new()
	hbox_pips.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox_pips.add_theme_constant_override("separation", 12)
	_contenedor_qte_pulso.add_child(hbox_pips)

	_pips_pulso.clear()
	for i in range(PULSO_ACIERTOS_OBJETIVO):
		var pip := PanelContainer.new()
		pip.custom_minimum_size = Vector2(36, 14)
		pip.add_theme_stylebox_override("panel", _crear_estilo_caja_flecha("pendiente"))
		hbox_pips.add_child(pip)
		_pips_pulso.append(pip)

	# --- Minijuego C: Estabilizar respiración (mash) ---
	_contenedor_qte_respiracion = VBoxContainer.new()
	_contenedor_qte_respiracion.visible = false
	_contenedor_qte_respiracion.add_theme_constant_override("separation", 8)
	vbox.add_child(_contenedor_qte_respiracion)

	_barra_calma_mash = ProgressBar.new()
	_barra_calma_mash.min_value = 0.0
	_barra_calma_mash.max_value = float(MASH_OBJETIVO_QTE)
	_barra_calma_mash.value = 0.0
	_barra_calma_mash.show_percentage = false
	_barra_calma_mash.custom_minimum_size = Vector2(374, 24)

	var bg_calma := StyleBoxFlat.new()
	bg_calma.bg_color = COLOR_MEDIO
	bg_calma.border_color = Color(COLOR_ACENTO.r, COLOR_ACENTO.g, COLOR_ACENTO.b, 0.55)
	bg_calma.set_border_width_all(1)
	bg_calma.set_corner_radius_all(5)
	_barra_calma_mash.add_theme_stylebox_override("background", bg_calma)

	var fill_calma := StyleBoxFlat.new()
	fill_calma.bg_color = COLOR_ACENTO
	fill_calma.set_corner_radius_all(4)
	_barra_calma_mash.add_theme_stylebox_override("fill", fill_calma)
	_contenedor_qte_respiracion.add_child(_barra_calma_mash)

	_label_progreso_mash = Label.new()
	_label_progreso_mash.text = "0 / %d  [Pulsa ESPACIO repetidamente]" % MASH_OBJETIVO_QTE
	_label_progreso_mash.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label_progreso_mash.add_theme_font_size_override("font_size", 13)
	_label_progreso_mash.add_theme_color_override("font_color", Color(0.76, 0.85, 0.92, 0.95))
	_contenedor_qte_respiracion.add_child(_label_progreso_mash)

	# --- Barra de tiempo límite compartida ---
	_barra_tiempo_qte = ProgressBar.new()
	_barra_tiempo_qte.min_value = 0.0
	_barra_tiempo_qte.max_value = TIEMPO_LIMITE_QTE
	_barra_tiempo_qte.value = TIEMPO_LIMITE_QTE
	_barra_tiempo_qte.show_percentage = false
	_barra_tiempo_qte.custom_minimum_size = Vector2(374, 12)

	var bg_qte := StyleBoxFlat.new()
	bg_qte.bg_color = COLOR_MEDIO
	bg_qte.set_corner_radius_all(4)
	_barra_tiempo_qte.add_theme_stylebox_override("background", bg_qte)

	_fill_tiempo_qte = StyleBoxFlat.new()
	_fill_tiempo_qte.bg_color = COLOR_ACENTO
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
	_rect_fondo_muerte.color = Color(COLOR_OSCURO.r, COLOR_OSCURO.g, COLOR_OSCURO.b, 0.0)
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

	var vbox_muerte := VBoxContainer.new()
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
	_label_muerte_subtitulo.add_theme_color_override("font_color", COLOR_ACENTO)
	vbox_muerte.add_child(_label_muerte_subtitulo)

func _crear_estilo_caja_flecha(tipo: String) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.set_corner_radius_all(6)
	st.set_border_width_all(2)
	if tipo == "actual":
		st.bg_color = COLOR_MEDIO
		st.border_color = COLOR_ACENTO
	elif tipo == "completada":
		st.bg_color = Color(0.12, 0.34, 0.24, 0.95)
		st.border_color = Color(0.28, 0.80, 0.52, 1.0)
	elif tipo == "fallida":
		st.bg_color = Color(0.38, 0.11, 0.14, 0.95)
		st.border_color = Color(0.86, 0.24, 0.28, 1.0)
	else:
		st.bg_color = Color(COLOR_OSCURO.r + 0.03, COLOR_OSCURO.g + 0.04, COLOR_OSCURO.b + 0.06, 0.92)
		st.border_color = Color(COLOR_MEDIO.r + 0.16, COLOR_MEDIO.g + 0.20, COLOR_MEDIO.b + 0.24, 0.72)
	return st

func _process(delta: float) -> void:
	_actualizar_shader_alucinacion(delta)

	if _timer_ralentizacion > 0.0:
		_timer_ralentizacion = maxf(0.0, _timer_ralentizacion - delta)
		if _timer_ralentizacion <= 0.0:
			_restaurar_velocidad_player()

	if _estado == Estado.VICTORIA or _estado == Estado.DERROTA or GameManager.esta_en_transicion:
		return

	# Verificar condiciones globales de victoria o colapso por estrés
	if GameManager.estres < UMBRAL_VICTORIA_ESTRES:
		_activar_victoria()
		return

	if GameManager.estres >= GameManager.ESTRES_MAX:
		_activar_derrota_colapso()
		return

	# Actualizar muro izquierdo detrás del perseguidor y reciclar/generar cabinas y obstáculos
	if muro_izquierdo and perseguidor:
		muro_izquierdo.global_position.x = maxf(-160.0, perseguidor.global_position.x - 220.0)
	_generar_cabinas_adelante()
	_limpiar_cabinas_atras()
	_limpiar_obstaculos_atras()

	if _estado == Estado.CORRIENDO:
		_timer_estres_calle += delta
		if _timer_estres_calle >= INTERVALO_ESTRES_CALLE:
			_timer_estres_calle -= INTERVALO_ESTRES_CALLE
			GameManager.cambiar_estres(AUMENTO_ESTRES_CALLE, true)
			if GameManager.estres >= GameManager.ESTRES_MAX:
				_activar_derrota_colapso()
				return
	elif _estado == Estado.EN_QTE:
		if _tiempo_gracia_qte > 0.0:
			_tiempo_gracia_qte = maxf(0.0, _tiempo_gracia_qte - delta)

		_tiempo_qte_restante -= delta
		_barra_tiempo_qte.value = maxf(0.0, _tiempo_qte_restante)
		if _tiempo_qte_restante < 1.15:
			_fill_tiempo_qte.bg_color = Color(0.80, 0.24, 0.28, 1.0)
		else:
			_fill_tiempo_qte.bg_color = COLOR_ACENTO

		if _tipo_qte_actual == TipoQTE.PULSO_RITMICO:
			_actualizar_pulso_ritmico(delta)

		if _tiempo_qte_restante <= 0.0:
			_fallar_minijuego()

func _actualizar_pulso_ritmico(delta: float) -> void:
	_pulso_pos += _pulso_dir * PULSO_VELOCIDAD * delta
	if _pulso_pos >= 1.0:
		_pulso_pos = 1.0
		_pulso_dir = -1.0
	elif _pulso_pos <= 0.0:
		_pulso_pos = 0.0
		_pulso_dir = 1.0

	var max_x: float = PULSO_ANCHO_PISTA - _indicador_pulso.size.x
	_indicador_pulso.position.x = _pulso_pos * max_x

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
		var cabina_x: float = _proxima_cabina_x
		var cabina := ESCENA_CABINA.instantiate()
		cabina.position = Vector2(cabina_x, 442.0)
		cabina.solicitar_escondite.connect(_on_cabina_solicitar_escondite)
		contenedor_cabinas.add_child(cabina)

		_generar_obstaculos_en_tramo(_ultima_cabina_x, cabina_x)
		_ultima_cabina_x = cabina_x
		_proxima_cabina_x += randf_range(DISTANCIA_MIN_CABINAS, DISTANCIA_MAX_CABINAS)

func _generar_obstaculos_en_tramo(x_inicio: float, x_fin: float) -> void:
	if not contenedor_obstaculos:
		return
	# Garantiza al menos MARGEN_DESPEJADO_CABINA (>= 250 px) antes y después de cada cabina
	var desde_x: float = x_inicio + MARGEN_DESPEJADO_CABINA
	var hasta_x: float = x_fin - MARGEN_DESPEJADO_CABINA
	if hasta_x <= desde_x + 120.0:
		return

	var cursor_x: float = desde_x + randf_range(90.0, 220.0)
	var tipos: Array[String] = ["barrera", "cono", "escombros"]
	var carriles_y: Array[Vector2] = [
		Vector2(426.0, 456.0),
		Vector2(476.0, 506.0),
		Vector2(524.0, 554.0)
	]

	while cursor_x <= hasta_x:
		var carril: int = randi() % carriles_y.size()
		if carril == _ultimo_carril_obstaculo:
			carril = (carril + 1 + (randi() % 2)) % carriles_y.size()
		_ultimo_carril_obstaculo = carril

		var rango_y: Vector2 = carriles_y[carril]
		var pos_y: float = randf_range(rango_y.x, rango_y.y)
		var tipo_obs: String = tipos[randi() % tipos.size()]
		var obstaculo := _crear_obstaculo_urbano(tipo_obs, Vector2(cursor_x, pos_y))
		contenedor_obstaculos.add_child(obstaculo)

		cursor_x += randf_range(400.0, 540.0)

func _crear_obstaculo_urbano(tipo: String, pos: Vector2) -> Area2D:
	var area := Area2D.new()
	area.position = pos
	area.monitoring = true
	area.monitorable = false
	area.set_meta("golpeado", false)

	var col := CollisionShape2D.new()
	var shape := RectangleShape2D.new()

	var sombra := Polygon2D.new()
	sombra.color = Color(COLOR_OSCURO.r, COLOR_OSCURO.g, COLOR_OSCURO.b, 0.58)

	if tipo == "barrera":
		shape.size = Vector2(60.0, 20.0)
		sombra.polygon = PackedVector2Array([
			Vector2(-32, 4), Vector2(32, 4), Vector2(28, 12), Vector2(-28, 12)
		])
		area.add_child(sombra)

		var patas := Polygon2D.new()
		patas.color = COLOR_OSCURO
		patas.polygon = PackedVector2Array([
			Vector2(-26, 6), Vector2(-20, 6), Vector2(-17, -26), Vector2(-23, -26)
		])
		area.add_child(patas)

		var pata_der := Polygon2D.new()
		pata_der.color = COLOR_OSCURO
		pata_der.polygon = PackedVector2Array([
			Vector2(20, 6), Vector2(26, 6), Vector2(23, -26), Vector2(17, -26)
		])
		area.add_child(pata_der)

		var tablero := Polygon2D.new()
		tablero.color = COLOR_MEDIO
		tablero.polygon = PackedVector2Array([
			Vector2(-31, -24), Vector2(31, -24), Vector2(31, -8), Vector2(-31, -8)
		])
		area.add_child(tablero)

		for offset_x in [-20.0, 0.0, 20.0]:
			var franja := Polygon2D.new()
			franja.color = Color(COLOR_ACENTO.r, COLOR_ACENTO.g, COLOR_ACENTO.b, 0.78)
			franja.polygon = PackedVector2Array([
				Vector2(offset_x - 6.0, -23.0),
				Vector2(offset_x + 2.0, -23.0),
				Vector2(offset_x - 4.0, -9.0),
				Vector2(offset_x - 12.0, -9.0)
			])
			area.add_child(franja)

	elif tipo == "cono":
		shape.size = Vector2(28.0, 18.0)
		sombra.polygon = PackedVector2Array([
			Vector2(-18, 4), Vector2(18, 4), Vector2(15, 11), Vector2(-15, 11)
		])
		area.add_child(sombra)

		var base := Polygon2D.new()
		base.color = COLOR_OSCURO
		base.polygon = PackedVector2Array([
			Vector2(-15, 6), Vector2(15, 6), Vector2(12, -2), Vector2(-12, -2)
		])
		area.add_child(base)

		var cuerpo := Polygon2D.new()
		cuerpo.color = COLOR_MEDIO
		cuerpo.polygon = PackedVector2Array([
			Vector2(-11, -1), Vector2(11, -1), Vector2(4, -30), Vector2(-4, -30)
		])
		area.add_child(cuerpo)

		var banda1 := Polygon2D.new()
		banda1.color = Color(COLOR_ACENTO.r, COLOR_ACENTO.g, COLOR_ACENTO.b, 0.85)
		banda1.polygon = PackedVector2Array([
			Vector2(-8, -10), Vector2(8, -10), Vector2(6.5, -16), Vector2(-6.5, -16)
		])
		area.add_child(banda1)

		var banda2 := Polygon2D.new()
		banda2.color = Color(COLOR_ACENTO.r, COLOR_ACENTO.g, COLOR_ACENTO.b, 0.75)
		banda2.polygon = PackedVector2Array([
			Vector2(-5.5, -21), Vector2(5.5, -21), Vector2(4.5, -25), Vector2(-4.5, -25)
		])
		area.add_child(banda2)

	else:
		shape.size = Vector2(50.0, 20.0)
		sombra.polygon = PackedVector2Array([
			Vector2(-27, 4), Vector2(27, 4), Vector2(23, 12), Vector2(-23, 12)
		])
		area.add_child(sombra)

		var bloque_izq := Polygon2D.new()
		bloque_izq.color = COLOR_OSCURO
		bloque_izq.polygon = PackedVector2Array([
			Vector2(-24, 5), Vector2(-4, 5), Vector2(-8, -15), Vector2(-20, -11)
		])
		area.add_child(bloque_izq)

		var bloque_centro := Polygon2D.new()
		bloque_centro.color = COLOR_MEDIO
		bloque_centro.polygon = PackedVector2Array([
			Vector2(-10, 6), Vector2(16, 6), Vector2(12, -19), Vector2(-4, -16)
		])
		area.add_child(bloque_centro)

		var bloque_der := Polygon2D.new()
		bloque_der.color = COLOR_OSCURO
		bloque_der.polygon = PackedVector2Array([
			Vector2(8, 5), Vector2(25, 5), Vector2(21, -9), Vector2(11, -12)
		])
		area.add_child(bloque_der)

		var arista := Polygon2D.new()
		arista.color = Color(COLOR_ACENTO.r, COLOR_ACENTO.g, COLOR_ACENTO.b, 0.55)
		arista.polygon = PackedVector2Array([
			Vector2(-4, -16), Vector2(12, -19), Vector2(10, -14), Vector2(-3, -12)
		])
		area.add_child(arista)

	col.shape = shape
	area.add_child(col)
	area.body_entered.connect(_on_obstaculo_tocado.bind(area))
	return area

func _on_obstaculo_tocado(body: Node2D, obstaculo: Area2D) -> void:
	if body != player or _estado != Estado.CORRIENDO:
		return
	if not is_instance_valid(obstaculo) or bool(obstaculo.get_meta("golpeado", false)):
		return

	obstaculo.set_meta("golpeado", true)
	_aplicar_ralentizacion_obstaculo()
	GameManager.cambiar_estres(ESTRES_GOLPE_OBSTACULO, true)
	_reproducir_impacto_sintetico(0.14, -8.5, false)

	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(obstaculo, "rotation", randf_range(-0.32, 0.32), 0.18)
	tw.tween_property(obstaculo, "modulate:a", 0.42, 0.22)

	if player and player.has_node("AnimatedSprite2D"):
		var spr: AnimatedSprite2D = player.get_node("AnimatedSprite2D")
		var tw_p := create_tween()
		spr.modulate = Color(0.95, 0.65, 0.68, 1.0)
		tw_p.tween_property(spr, "modulate", Color(1.0, 1.0, 1.0, 1.0), 0.32)

	if GameManager.estres >= GameManager.ESTRES_MAX:
		_activar_derrota_colapso()

func _aplicar_ralentizacion_obstaculo() -> void:
	if not player or not ("move_speed" in player):
		return
	_timer_ralentizacion = DURACION_RALENTIZACION
	player.move_speed = _velocidad_base_player * FACTOR_RALENTIZACION

func _restaurar_velocidad_player() -> void:
	_timer_ralentizacion = 0.0
	if player and is_instance_valid(player) and ("move_speed" in player):
		player.move_speed = _velocidad_base_player

func _limpiar_cabinas_atras() -> void:
	if not player or not contenedor_cabinas:
		return
	for hijo in contenedor_cabinas.get_children():
		if hijo != _cabina_actual and hijo.global_position.x < player.global_position.x - 2200.0:
			hijo.queue_free()

func _limpiar_obstaculos_atras() -> void:
	if not player or not contenedor_obstaculos:
		return
	for hijo in contenedor_obstaculos.get_children():
		if hijo.global_position.x < player.global_position.x - 1600.0:
			hijo.queue_free()

func _on_cabina_solicitar_escondite(cabina: Area2D) -> void:
	if _estado != Estado.CORRIENDO or not player:
		return
	_restaurar_velocidad_player()
	_cabina_actual = cabina
	_cabina_actual.marcar_usada()

	# Ocultar a Jhonny en la posición de la cabina e iniciar un minijuego aleatorio
	player.global_position = Vector2(cabina.global_position.x, maxf(446.0, cabina.global_position.y + 8.0))
	player.set_oculto_en_escondite(true)
	GameManager.en_escondite = true
	if perseguidor:
		perseguidor.iniciar_acecho_cabina()

	_iniciar_minijuego_aleatorio()

func _iniciar_minijuego_aleatorio() -> void:
	var opciones: Array[int] = [TipoQTE.FLECHAS, TipoQTE.PULSO_RITMICO, TipoQTE.RESPIRACION_MASH]
	if _ultimo_tipo_qte != -1 and opciones.size() > 1:
		opciones.erase(_ultimo_tipo_qte)
	_tipo_qte_actual = opciones[randi() % opciones.size()] as TipoQTE
	_ultimo_tipo_qte = int(_tipo_qte_actual)

	_estado = Estado.EN_QTE
	_tiempo_qte_restante = TIEMPO_LIMITE_QTE
	_tiempo_gracia_qte = 0.08
	_barra_tiempo_qte.max_value = TIEMPO_LIMITE_QTE
	_barra_tiempo_qte.value = TIEMPO_LIMITE_QTE
	_fill_tiempo_qte.bg_color = COLOR_ACENTO
	_label_estado_qte.add_theme_color_override("font_color", Color(0.84, 0.90, 0.95, 1.0))

	_contenedor_qte_flechas.visible = false
	_contenedor_qte_pulso.visible = false
	_contenedor_qte_respiracion.visible = false

	match _tipo_qte_actual:
		TipoQTE.FLECHAS:
			_iniciar_minijuego_flechas()
		TipoQTE.PULSO_RITMICO:
			_iniciar_minijuego_pulso()
		TipoQTE.RESPIRACION_MASH:
			_iniciar_minijuego_respiracion()

	_panel_qte.visible = true

func _iniciar_minijuego_flechas() -> void:
	_secuencia_flechas.clear()
	_indice_flecha_actual = 0

	for i in range(CANTIDAD_FLECHAS_QTE):
		var tecla: int = FLECHAS_POSIBLES[randi() % FLECHAS_POSIBLES.size()]
		_secuencia_flechas.append(tecla)
		_labels_flechas[i].text = SIMBOLOS_FLECHAS[tecla]
		var modo := "actual" if i == 0 else "pendiente"
		_cajas_flechas[i].add_theme_stylebox_override("panel", _crear_estilo_caja_flecha(modo))

	_label_estado_qte.text = "CONTROLA TU RESPIRACIÓN [↑ ↓ ← →]"
	_contenedor_qte_flechas.visible = true

func _iniciar_minijuego_pulso() -> void:
	_pulso_aciertos = 0
	_pulso_pos = 0.02
	_pulso_dir = 1.0
	_reubicar_zona_segura_pulso(true)

	for i in range(PULSO_ACIERTOS_OBJETIVO):
		var modo := "actual" if i == 0 else "pendiente"
		_pips_pulso[i].add_theme_stylebox_override("panel", _crear_estilo_caja_flecha(modo))

	_indicador_pulso.position.x = 0.0
	_label_estado_qte.text = "CALIBRA EL PULSO [Espacio / E]  (0/%d)" % PULSO_ACIERTOS_OBJETIVO
	_contenedor_qte_pulso.visible = true

func _reubicar_zona_segura_pulso(inicial: bool = false) -> void:
	var min_inicio: float = 0.22 if inicial else 0.12
	var max_inicio: float = 1.0 - PULSO_ANCHO_ZONA - 0.12
	var nuevo_inicio: float = randf_range(min_inicio, max_inicio)
	if not inicial:
		for _intento in range(6):
			var centro_nuevo: float = nuevo_inicio + PULSO_ANCHO_ZONA * 0.5
			if absf(centro_nuevo - _pulso_pos) >= 0.22:
				break
			nuevo_inicio = randf_range(min_inicio, max_inicio)
	_pulso_zona_inicio = nuevo_inicio
	_zona_segura_pulso.position.x = _pulso_zona_inicio * PULSO_ANCHO_PISTA
	_zona_segura_pulso.size.x = PULSO_ANCHO_ZONA * PULSO_ANCHO_PISTA

func _iniciar_minijuego_respiracion() -> void:
	_mash_actual = 0
	_barra_calma_mash.max_value = float(MASH_OBJETIVO_QTE)
	_barra_calma_mash.value = 0.0
	_label_estado_qte.text = "ESTABILIZA TU RESPIRACIÓN [ESPACIO]"
	_label_progreso_mash.text = "0 / %d  [Pulsa ESPACIO repetidamente]" % MASH_OBJETIVO_QTE
	_contenedor_qte_respiracion.visible = true

func _unhandled_input(event: InputEvent) -> void:
	if _esperando_reintento or _esperando_reinicio:
		var pulso_reinicio: bool = event.is_action_pressed("reiniciar") or (
			event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R
		)
		if pulso_reinicio:
			_esperando_reintento = false
			_esperando_reinicio = false
			get_viewport().set_input_as_handled()
			_reintentar_persecucion()
			return

	if _estado == Estado.EN_QTE and event is InputEventKey and event.pressed and not event.echo:
		if _tiempo_gracia_qte > 0.0:
			get_viewport().set_input_as_handled()
			return

		match _tipo_qte_actual:
			TipoQTE.FLECHAS:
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

			TipoQTE.PULSO_RITMICO:
				if event.keycode == KEY_SPACE or event.keycode == KEY_E or event.physical_keycode == KEY_E:
					get_viewport().set_input_as_handled()
					var margen: float = 0.025
					var en_zona: bool = _pulso_pos >= (_pulso_zona_inicio - margen) and _pulso_pos <= (_pulso_zona_inicio + PULSO_ANCHO_ZONA + margen)
					if en_zona:
						_pips_pulso[_pulso_aciertos].add_theme_stylebox_override("panel", _crear_estilo_caja_flecha("completada"))
						_pulso_aciertos += 1
						_label_estado_qte.text = "CALIBRA EL PULSO [Espacio / E]  (%d/%d)" % [_pulso_aciertos, PULSO_ACIERTOS_OBJETIVO]
						if _pulso_aciertos >= PULSO_ACIERTOS_OBJETIVO:
							_completar_minijuego()
						else:
							_pips_pulso[_pulso_aciertos].add_theme_stylebox_override("panel", _crear_estilo_caja_flecha("actual"))
							_reubicar_zona_segura_pulso(false)
					else:
						_pips_pulso[_pulso_aciertos].add_theme_stylebox_override("panel", _crear_estilo_caja_flecha("fallida"))
						_fallar_minijuego()

			TipoQTE.RESPIRACION_MASH:
				if event.keycode == KEY_SPACE:
					get_viewport().set_input_as_handled()
					_mash_actual += 1
					_barra_calma_mash.value = float(_mash_actual)
					_label_progreso_mash.text = "%d / %d  [Pulsa ESPACIO repetidamente]" % [_mash_actual, MASH_OBJETIVO_QTE]
					if _mash_actual >= MASH_OBJETIVO_QTE:
						_completar_minijuego()

func _completar_minijuego() -> void:
	_estado = Estado.ESCONDIDO_SEGURO
	_panel_qte.visible = false
	_timer_estres_calle = 0.0
	GameManager.en_escondite = true
	GameManager.usar_audifonos(true)
	if perseguidor:
		perseguidor.registrar_cabina_superada()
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
	_restaurar_velocidad_player()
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
		var tw := create_tween()
		tw.tween_method(func(v: float): mat.set_shader_parameter("intensidad", v), _intensidad_shader_actual, 0.0, 0.45)
		await tw.finished

	GameManager.cambiar_escena("res://scenes/levels/casa_pasillo.tscn", "desde_calle", false)

func _on_perseguidor_alcanzo_jugador() -> void:
	if _estado == Estado.VICTORIA or _estado == Estado.DERROTA:
		return
	_activar_derrota_perseguidor()

func _activar_derrota_perseguidor() -> void:
	_estado = Estado.DERROTA
	_restaurar_velocidad_player()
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
		var dt := get_process_delta_time()
		tiempo_js += dt
		var t := clampf(tiempo_js / 0.6, 0.0, 1.0)
		var zoom := lerpf(1.35, 3.15, ease(t, 0.45))
		_sprite_jumpscare.scale = Vector2(zoom, zoom)
		var jx := randf_range(-18.0, 18.0)
		var jy := randf_range(-14.0, 14.0)
		_sprite_jumpscare.offset_left = -260.0 + jx
		_sprite_jumpscare.offset_right = 260.0 + jx
		_sprite_jumpscare.offset_top = -260.0 + jy
		_sprite_jumpscare.offset_bottom = 260.0 + jy
		var pulso_flash := 0.85 if int(tiempo_js * 28.0) % 2 == 0 else 0.96
		_rect_fondo_muerte.color = Color(COLOR_OSCURO.r, COLOR_OSCURO.g, COLOR_OSCURO.b, pulso_flash).lerp(Color(0.55, 0.05, 0.09, 0.95), 1.0 - t)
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
	_restaurar_velocidad_player()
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

	var tw := create_tween()
	tw.tween_property(_rect_fondo_muerte, "color", Color(0.62, 0.06, 0.10, 0.72), 0.28)
	tw.tween_property(_rect_fondo_muerte, "color", Color(0.12, 0.03, 0.05, 0.82), 0.22)
	tw.tween_property(_rect_fondo_muerte, "color", Color(0.70, 0.07, 0.11, 0.92), 0.26)
	tw.tween_property(_rect_fondo_muerte, "color", Color(COLOR_OSCURO.r, COLOR_OSCURO.g, COLOR_OSCURO.b, 0.98), 0.42)
	await tw.finished

	_mostrar_pantalla_muerte("COLAPSASTE POR EL ESTRÉS (100%)")

func _mostrar_pantalla_muerte(motivo: String) -> void:
	_rect_fondo_muerte.color = Color(COLOR_OSCURO.r, COLOR_OSCURO.g, COLOR_OSCURO.b, 0.98)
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
			var chirrido := sin(TAU * (410.0 + sin(t * 48.0) * 95.0) * t) * 0.42
			var ruido := randf_range(-1.0, 1.0) * 0.55 * exp(-t * 6.0)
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
