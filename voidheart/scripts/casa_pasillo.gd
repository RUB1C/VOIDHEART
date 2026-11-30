extends Node2D

const RUTA_DIALOGO: String = "res://dialogs/npc_casa.dialogue"
const X_DISPARO_ALUCINACION: float = 820.0

@onready var player: CharacterBody2D = get_node_or_null("Capa_juego/Player")
@onready var capa_alucinacion: CanvasLayer = get_node_or_null("CapaAlucinacion")
@onready var rect_alucinacion: ColorRect = get_node_or_null("CapaAlucinacion/RectAlucinacion")

var _alucinacion_iniciada: bool = false
var _aviso_audifonos_mostrado: bool = false

func _ready() -> void:
	_posicionar_en_spawn()
	_resetear_shader_alucinacion()

	if GameManager.persecucion_completada and not GameManager.despertar_mostrado:
		_disparar_despertar_pasillo()

func _posicionar_en_spawn() -> void:
	if not player:
		return
	var marcador = get_node_or_null("Spawns/" + GameManager.spawn_id)
	if marcador:
		player.global_position = marcador.global_position
	if GameManager.spawn_id == "desde_calle":
		var spr: AnimatedSprite2D = player.get_node_or_null("AnimatedSprite2D")
		if spr:
			spr.flip_h = true

func _resetear_shader_alucinacion() -> void:
	if capa_alucinacion:
		capa_alucinacion.visible = false
	if rect_alucinacion and rect_alucinacion.material is ShaderMaterial:
		(rect_alucinacion.material as ShaderMaterial).set_shader_parameter("intensidad", 0.0)

func _process(_delta: float) -> void:
	if _alucinacion_iniciada or GameManager.persecucion_completada:
		return
	if GameManager.is_dialog or GameManager.esta_en_transicion or not player:
		return

	if GameManager.hablo_con_npc:
		if player.position.x >= X_DISPARO_ALUCINACION:
			if GameManager.tiene_audifonos:
				iniciar_alucinacion_si_pendiente()
			elif not _aviso_audifonos_mostrado:
				_aviso_audifonos_mostrado = true
				GameManager.mostrar_aviso_hud("Olvidé mis audífonos en mi habitación...")
		elif player.position.x < X_DISPARO_ALUCINACION - 60.0:
			_aviso_audifonos_mostrado = false

func iniciar_alucinacion_si_pendiente() -> void:
	if _alucinacion_iniciada or GameManager.persecucion_completada or GameManager.esta_en_transicion:
		return
	_alucinacion_iniciada = true

	if player:
		player.movimiento_bloqueado = true

	# Subir el estrés de golpe a 70% con destello visual
	GameManager.establecer_estres(70.0, true)
	GameManager.estres = 70.0

	if capa_alucinacion and rect_alucinacion and rect_alucinacion.material is ShaderMaterial:
		capa_alucinacion.visible = true
		var mat := rect_alucinacion.material as ShaderMaterial
		mat.set_shader_parameter("intensidad", 0.0)
		var tw = create_tween()
		tw.tween_method(func(v: float): mat.set_shader_parameter("intensidad", v), 0.0, 1.0, 1.5)
		await tw.finished
	else:
		await get_tree().create_timer(1.5).timeout

	GameManager.cambiar_escena("res://scenes/levels/calle_persecucion.tscn", "inicio", false)

func _disparar_despertar_pasillo() -> void:
	GameManager.despertar_mostrado = true
	_resetear_shader_alucinacion()

	if player:
		player.movimiento_bloqueado = true

	while GameManager.esta_en_transicion:
		await get_tree().process_frame

	var dm = get_node_or_null("/root/DialogueManager")
	if dm and ResourceLoader.exists(RUTA_DIALOGO):
		var recurso = load(RUTA_DIALOGO)
		if recurso:
			GameManager.is_dialog = true
			if player:
				player.movimiento_bloqueado = false
			dm.show_dialogue_balloon(recurso, "despertar_pasillo")
			await dm.dialogue_ended
			GameManager.fase_audifonos = "libres"
			await get_tree().create_timer(0.22).timeout
			GameManager.is_dialog = false
			return

	if player:
		player.movimiento_bloqueado = false
	GameManager.fase_audifonos = "libres"
