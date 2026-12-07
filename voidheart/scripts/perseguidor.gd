extends Node2D

signal jugador_alcanzado

@export var velocidad_persecucion: float = 330.0
@export var velocidad_alcance_lejano: float = 350.0
@export var distancia_inicial: float = 440.0
@export var distancia_maxima: float = 545.0
@export var distancia_captura: float = 42.0

@onready var sprite: AnimatedSprite2D = get_node_or_null("AnimatedSprite2D")

const INCREMENTO_VELOCIDAD_CABINA: float = 0.05

var objetivo: CharacterBody2D = null
var activo: bool = true
var modo_estado: String = "persiguiendo"

var _cabinas_superadas: int = 0
var _velocidad_persecucion_base: float = 330.0
var _velocidad_alcance_base: float = 350.0
var _pos_base_sprite: Vector2 = Vector2(0.0, -102.0)
var _escala_base: Vector2 = Vector2(0.80, 0.81)
var _tiempo_temblor: float = 0.0
var _tiempo_retroceso: float = 0.0

func _ready() -> void:
	_velocidad_persecucion_base = velocidad_persecucion
	_velocidad_alcance_base = velocidad_alcance_lejano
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
	var amplitud = 4.0 if modo_estado == "persiguiendo" else 2.5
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
		var pos_acecho_x = objetivo.global_position.x - 130.0
		global_position.x = move_toward(global_position.x, pos_acecho_x, 185.0 * delta)
		global_position.y = move_toward(global_position.y, objetivo.global_position.y, 140.0 * delta)
		if sprite:
			sprite.flip_h = global_position.x > objetivo.global_position.x
		return

	if modo_estado == "retrocediendo":
		_tiempo_retroceso += delta
		# Pasa ligeramente de largo y luego retrocede para dar margen al salir hacia la siguiente cabina
		if _tiempo_retroceso < 1.25:
			var pos_paso_x = objetivo.global_position.x + 75.0
			global_position.x = move_toward(global_position.x, pos_paso_x, 190.0 * delta)
		else:
			var pos_retirada_x = objetivo.global_position.x - distancia_inicial
			global_position.x = move_toward(global_position.x, pos_retirada_x, 260.0 * delta)
		global_position.y = move_toward(global_position.y, objetivo.global_position.y + 16.0, 120.0 * delta)
		if sprite:
			sprite.flip_h = _tiempo_retroceso >= 1.25
		return

	# Modo persecución activa: supera ligeramente el sprint de Jhonny (320 px/s -> 346 px/s)
	# para mantener presión constante y recortar distancia poco a poco si no usa las cabinas
	var dist_x = objetivo.global_position.x - global_position.x

	if dist_x > distancia_maxima:
		global_position.x = objetivo.global_position.x - distancia_maxima
		dist_x = distancia_maxima

	var dir_x = signf(objetivo.global_position.x - global_position.x)
	if is_zero_approx(dir_x):
		dir_x = 1.0

	var vel_actual = velocidad_alcance_lejano if dist_x > distancia_inicial + 20.0 else velocidad_persecucion
	global_position.x += dir_x * vel_actual * delta
	global_position.y = move_toward(global_position.y, objetivo.global_position.y, 195.0 * delta)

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
	modo_estado = "retrocediendo"

func registrar_cabina_superada() -> void:
	_cabinas_superadas += 1
	var factor_velocidad: float = 1.0 + float(_cabinas_superadas) * INCREMENTO_VELOCIDAD_CABINA
	velocidad_persecucion = _velocidad_persecucion_base * factor_velocidad
	velocidad_alcance_lejano = _velocidad_alcance_base * factor_velocidad

func acercar_por_fallo() -> void:
	if not objetivo:
		return
	modo_estado = "persiguiendo"
	var x_cercano = objetivo.global_position.x - 175.0
	if global_position.x < x_cercano:
		global_position.x = lerpf(global_position.x, x_cercano, 0.75)

func reanudar_persecucion() -> void:
	if not activo:
		return
	if objetivo and global_position.x > objetivo.global_position.x - distancia_inicial:
		global_position.x = objetivo.global_position.x - distancia_inicial
	modo_estado = "persiguiendo"

func detener() -> void:
	activo = false
	modo_estado = "detenido"
