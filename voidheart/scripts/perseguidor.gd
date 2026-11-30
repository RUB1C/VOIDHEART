extends Node2D

signal jugador_alcanzado

@export var distancia_equilibrio: float = 365.0
@export var distancia_maxima: float = 540.0
@export var distancia_captura: float = 42.0

@onready var sprite: AnimatedSprite2D = get_node_or_null("AnimatedSprite2D")

var objetivo: CharacterBody2D = null
var activo: bool = true
var modo_estado: String = "persiguiendo"

var _pos_base_sprite: Vector2 = Vector2(0.0, -102.0)
var _escala_base: Vector2 = Vector2(0.80, 0.81)
var _tiempo_temblor: float = 0.0
var _tiempo_retroceso: float = 0.0
var _penalizacion_acercamiento: float = 0.0

func _ready() -> void:
	if sprite:
		_pos_base_sprite = sprite.position
		_escala_base = sprite.scale
		sprite.modulate = Color(0.05, 0.05, 0.08, 0.9)
		if sprite.sprite_frames and sprite.sprite_frames.has_animation("idle"):
			sprite.play("idle")

func configurar_objetivo(nuevo_objetivo: CharacterBody2D) -> void:
	objetivo = nuevo_objetivo
	if sprite and objetivo:
		var sprite_jugador: AnimatedSprite2D = objetivo.get_node_or_null("AnimatedSprite2D")
		if sprite_jugador and sprite_jugador.sprite_frames:
			sprite.sprite_frames = sprite_jugador.sprite_frames
		if sprite.sprite_frames and sprite.sprite_frames.has_animation("idle"):
			sprite.play("idle")

func _process(delta: float) -> void:
	if not sprite:
		return
	_tiempo_temblor += delta
	var amplitud = 3.8 if modo_estado == "persiguiendo" else 2.4
	var jx = randf_range(-amplitud, amplitud) + sin(_tiempo_temblor * 37.0) * 2.2
	var jy = randf_range(-amplitud * 0.65, amplitud * 0.65) + cos(_tiempo_temblor * 29.0) * 1.6
	sprite.position = _pos_base_sprite + Vector2(jx, jy)
	sprite.scale = Vector2(
		_escala_base.x + sin(_tiempo_temblor * 21.0) * 0.025,
		_escala_base.y + cos(_tiempo_temblor * 17.0) * 0.03
	)
	sprite.modulate = Color(0.05, 0.05, 0.08, clampf(0.9 + randf_range(-0.06, 0.05), 0.78, 0.96))

func _physics_process(delta: float) -> void:
	if not activo or modo_estado == "detenido" or not objetivo or GameManager.esta_en_transicion:
		return

	if modo_estado == "acechando_cabina":
		var pos_acecho_x = objetivo.global_position.x - 135.0
		global_position.x = move_toward(global_position.x, pos_acecho_x, 155.0 * delta)
		global_position.y = move_toward(global_position.y, objetivo.global_position.y, 130.0 * delta)
		if sprite:
			sprite.flip_h = global_position.x > objetivo.global_position.x
		return

	if modo_estado == "retrocediendo":
		_tiempo_retroceso += delta
		# Pasa ligeramente cerca al inicio y luego retrocede a distancia segura antes de que Jhonny salga
		if _tiempo_retroceso < 1.35:
			var pos_paso_x = objetivo.global_position.x + 70.0
			global_position.x = move_toward(global_position.x, pos_paso_x, 175.0 * delta)
		else:
			var pos_retirada_x = objetivo.global_position.x - 435.0
			global_position.x = move_toward(global_position.x, pos_retirada_x, 235.0 * delta)
		global_position.y = move_toward(global_position.y, objetivo.global_position.y + 18.0, 110.0 * delta)
		if sprite:
			sprite.flip_h = _tiempo_retroceso >= 1.35
		return

	# Modo normal: persiguiendo con distancia dinámica
	_penalizacion_acercamiento = move_toward(_penalizacion_acercamiento, 0.0, 10.0 * delta)
	var meta_dist = maxf(140.0, distancia_equilibrio - _penalizacion_acercamiento)
	var dist_x = objetivo.global_position.x - global_position.x

	# Evitar que quede demasiado atrás fuera de cámara
	if dist_x > distancia_maxima:
		global_position.x = objetivo.global_position.x - distancia_maxima
		dist_x = distancia_maxima

	var vel_jugador_x = objetivo.velocity.x
	if vel_jugador_x >= 250.0:
		# Si el jugador corre sin parar hacia la derecha, se mantiene a cierta distancia dinámica
		var velocidad_x = vel_jugador_x
		if dist_x > meta_dist + 10.0:
			velocidad_x = vel_jugador_x + 60.0
		elif dist_x < meta_dist - 10.0:
			velocidad_x = vel_jugador_x - 32.0
		global_position.x += velocidad_x * delta
	else:
		# Si se queda quieto, retrocede o solo camina lento, el perseguidor acorta la distancia
		var dir_x = signf(objetivo.global_position.x - global_position.x)
		if is_zero_approx(dir_x):
			dir_x = 1.0
		global_position.x += dir_x * 248.0 * delta

	global_position.y = move_toward(global_position.y, objetivo.global_position.y, 175.0 * delta)

	if sprite:
		sprite.flip_h = objetivo.global_position.x < global_position.x

	if global_position.distance_to(objetivo.global_position) <= distancia_captura:
		activo = false
		modo_estado = "detenido"
		jugador_alcanzado.emit()

func iniciar_acecho_cabina() -> void:
	modo_estado = "acechando_cabina"

func iniciar_retroceso() -> void:
	_tiempo_retroceso = 0.0
	_penalizacion_acercamiento = maxf(0.0, _penalizacion_acercamiento - 70.0)
	modo_estado = "retrocediendo"

func acercar_por_fallo() -> void:
	if not objetivo:
		return
	modo_estado = "persiguiendo"
	_penalizacion_acercamiento = minf(195.0, _penalizacion_acercamiento + 115.0)
	var x_cercano = objetivo.global_position.x - 135.0
	if global_position.x < x_cercano:
		global_position.x = lerpf(global_position.x, x_cercano, 0.72)

func reanudar_persecucion() -> void:
	if not activo:
		return
	if objetivo and global_position.x > objetivo.global_position.x - 240.0:
		global_position.x = objetivo.global_position.x - 365.0
	modo_estado = "persiguiendo"

func detener() -> void:
	activo = false
	modo_estado = "detenido"
