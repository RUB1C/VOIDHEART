extends Area2D

@export_file("*.tscn") var escena_destino: String = ""
@export var spawn_destino: String = "inicio"
@export var es_salida_final: bool = false

var jugador_en_zona: bool = false
@onready var indicador_e: Label = $Label

func _on_body_entered(body: Node2D) -> void:
	if body.name == "Player":
		jugador_en_zona = true
		indicador_e.visible = true

func _on_body_exited(body: Node2D) -> void:
	if body.name == "Player":
		jugador_en_zona = false
		indicador_e.visible = false

func _unhandled_input(event: InputEvent) -> void:
	if GameManager.is_dialog or GameManager.esta_en_transicion:
		return
	if jugador_en_zona and event.is_action_pressed("interactuar"):
		if es_salida_final:
			_intentar_salida_final()
		elif escena_destino != "":
			GameManager.cambiar_escena(escena_destino, spawn_destino, true)

func _intentar_salida_final() -> void:
	if not GameManager.persecucion_completada:
		if not GameManager.tiene_audifonos:
			GameManager.mostrar_aviso_hud("Olvidé mis audífonos en mi habitación...")
			return
		if not GameManager.hablo_con_npc:
			GameManager.mostrar_aviso_hud("Debería hablar con mamá antes de salir...")
			return
		var escena_actual = get_tree().current_scene
		if escena_actual and escena_actual.has_method("iniciar_alucinacion_si_pendiente"):
			escena_actual.iniciar_alucinacion_si_pendiente()
		return

	if GameManager.estres <= 0.0 or is_zero_approx(GameManager.estres):
		GameManager.mostrar_fin_prototipo()
	else:
		GameManager.mostrar_aviso_hud("Necesito calmarme del todo con mis audífonos [Q] antes de salir...")
