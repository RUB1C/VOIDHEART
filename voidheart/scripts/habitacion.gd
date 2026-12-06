extends Node2D

enum PasoTutorial {
	CAMINAR,
	CORRER,
	RECOGER_AUDIFONOS,
	AUDIFONOS_Y_DIALOGOS,
	COMPLETADO,
	INACTIVO
}

const TIEMPO_META_CAMINAR: float = 1.0
const TIEMPO_META_CORRER: float = 1.0
const TIEMPO_VISIBLE_COMPLETADO: float = 3.0

@onready var player: CharacterBody2D = get_node_or_null("Capa_juego/Player")
@onready var panel_tutorial: PanelContainer = get_node_or_null("CapaTutorial/PanelTutorial")
@onready var label_progreso: Label = get_node_or_null("CapaTutorial/PanelTutorial/VBoxTutorial/LabelProgreso")
@onready var label_instruccion: Label = get_node_or_null("CapaTutorial/PanelTutorial/VBoxTutorial/LabelInstruccion")

var _paso_actual: PasoTutorial = PasoTutorial.INACTIVO
var _tiempo_caminando: float = 0.0
var _tiempo_corriendo: float = 0.0
var _tween_pulso: Tween
var _tween_desvanecer: Tween
var _desvaneciendo_salida: bool = false

func _ready() -> void:
	_posicionar_en_spawn()

	if not GameManager.audifonos_equipados.is_connected(_on_audifonos_equipados):
		GameManager.audifonos_equipados.connect(_on_audifonos_equipados)

	if GameManager.tutorial_completado:
		_paso_actual = PasoTutorial.INACTIVO
		if panel_tutorial:
			panel_tutorial.visible = false
	else:
		_iniciar_paso(PasoTutorial.CAMINAR, false)

func _exit_tree() -> void:
	if GameManager.audifonos_equipados.is_connected(_on_audifonos_equipados):
		GameManager.audifonos_equipados.disconnect(_on_audifonos_equipados)

func _posicionar_en_spawn() -> void:
	if not player:
		return
	var marcador = get_node_or_null("Spawns/" + GameManager.spawn_id)
	if marcador:
		player.global_position = marcador.global_position

func _process(delta: float) -> void:
	if _paso_actual == PasoTutorial.INACTIVO:
		return

	if _paso_actual == PasoTutorial.COMPLETADO:
		if GameManager.esta_en_transicion and not _desvaneciendo_salida:
			_desvanecer_panel_inmediato()
		return

	if GameManager.esta_en_transicion or GameManager.is_dialog:
		return

	match _paso_actual:
		PasoTutorial.CAMINAR:
			if _jugador_moviendose():
				_tiempo_caminando += delta
				if _tiempo_caminando >= TIEMPO_META_CAMINAR:
					_iniciar_paso(PasoTutorial.CORRER)
		PasoTutorial.CORRER:
			if _jugador_moviendose() and Input.is_action_pressed("correr"):
				_tiempo_corriendo += delta
				if _tiempo_corriendo >= TIEMPO_META_CORRER:
					_iniciar_paso(PasoTutorial.RECOGER_AUDIFONOS)
		PasoTutorial.RECOGER_AUDIFONOS:
			if GameManager.tiene_audifonos:
				_iniciar_paso(PasoTutorial.AUDIFONOS_Y_DIALOGOS)

func _unhandled_input(event: InputEvent) -> void:
	if _paso_actual != PasoTutorial.AUDIFONOS_Y_DIALOGOS:
		return
	if GameManager.is_dialog or GameManager.esta_en_transicion:
		return
	if event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_Q or event.physical_keycode == KEY_Q):
		if not GameManager.persecucion_completada:
			GameManager.fase_audifonos = "bloqueados"
		_iniciar_paso(PasoTutorial.COMPLETADO)

func _on_audifonos_equipados() -> void:
	if _paso_actual == PasoTutorial.RECOGER_AUDIFONOS:
		_iniciar_paso(PasoTutorial.AUDIFONOS_Y_DIALOGOS)

func _jugador_moviendose() -> bool:
	var dx := Input.get_axis("izquierda", "derecha")
	var dy := Input.get_axis("arriba", "abajo")
	if dx == 0.0 and dy == 0.0:
		return false
	if player:
		return player.velocity.length() > 15.0
	return true

func _iniciar_paso(nuevo_paso: PasoTutorial, animar_cambio: bool = true) -> void:
	if nuevo_paso == PasoTutorial.RECOGER_AUDIFONOS and GameManager.tiene_audifonos:
		nuevo_paso = PasoTutorial.AUDIFONOS_Y_DIALOGOS

	_paso_actual = nuevo_paso
	if not panel_tutorial or not label_progreso or not label_instruccion:
		if nuevo_paso == PasoTutorial.COMPLETADO:
			GameManager.tutorial_completado = true
		return

	panel_tutorial.visible = true
	panel_tutorial.modulate.a = 1.0

	match nuevo_paso:
		PasoTutorial.CAMINAR:
			label_progreso.text = "Paso 1/4"
			label_instruccion.text = "Usa [WASD] o [Flechas] para moverte por la habitación."
		PasoTutorial.CORRER:
			label_progreso.text = "Paso 2/4"
			label_instruccion.text = "Mantén [Shift] mientras caminas para correr y escapar del peligro."
		PasoTutorial.RECOGER_AUDIFONOS:
			label_progreso.text = "Paso 3/4"
			label_instruccion.text = "Acércate a tus audífonos en la mesa y presiona [E] para recogerlos."
		PasoTutorial.AUDIFONOS_Y_DIALOGOS:
			label_progreso.text = "Paso 4/4"
			label_instruccion.text = "Presiona [Q] para revisar tus audífonos. En escondites o lugares seguros reducen el estrés; ten en cuenta que el estrés alto afecta tus diálogos."
		PasoTutorial.COMPLETADO:
			GameManager.tutorial_completado = true
			label_progreso.text = "Paso 4/4 • Completado"
			label_instruccion.text = "Tutorial completado. Acércate a la puerta y presiona [E] para salir al pasillo."
			_programar_desvanecimiento_completado()

	if animar_cambio and label_progreso:
		if _tween_pulso and _tween_pulso.is_valid():
			_tween_pulso.kill()
		label_progreso.modulate = Color(1.35, 1.35, 1.35, 1.0)
		_tween_pulso = create_tween()
		_tween_pulso.tween_property(label_progreso, "modulate", Color(1.0, 1.0, 1.0, 1.0), 0.28)

func _programar_desvanecimiento_completado() -> void:
	if not panel_tutorial:
		return
	if _tween_desvanecer and _tween_desvanecer.is_valid():
		_tween_desvanecer.kill()
	_tween_desvanecer = create_tween()
	_tween_desvanecer.tween_interval(TIEMPO_VISIBLE_COMPLETADO)
	_tween_desvanecer.tween_property(panel_tutorial, "modulate:a", 0.0, 0.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_tween_desvanecer.tween_callback(func():
		panel_tutorial.visible = false
		_paso_actual = PasoTutorial.INACTIVO
	)

func _desvanecer_panel_inmediato() -> void:
	_desvaneciendo_salida = true
	if not panel_tutorial:
		return
	if _tween_desvanecer and _tween_desvanecer.is_valid():
		_tween_desvanecer.kill()
	_tween_desvanecer = create_tween()
	_tween_desvanecer.tween_property(panel_tutorial, "modulate:a", 0.0, 0.25)
	_tween_desvanecer.tween_callback(func():
		panel_tutorial.visible = false
		_paso_actual = PasoTutorial.INACTIVO
	)
