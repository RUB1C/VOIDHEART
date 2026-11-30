extends Area2D

signal solicitar_escondite(cabina: Area2D)

var jugador_en_zona: bool = false
var usada: bool = false

@onready var indicador_e: Label = get_node_or_null("Label")
@onready var luz_cabina: PointLight2D = get_node_or_null("LuzCabina")
@onready var sprite: Sprite2D = get_node_or_null("Sprite2D")

func _ready() -> void:
	if indicador_e:
		indicador_e.visible = false

func _on_body_entered(body: Node2D) -> void:
	if body.name == "Player":
		jugador_en_zona = true
		if not usada and not GameManager.en_escondite and indicador_e:
			indicador_e.visible = true

func _on_body_exited(body: Node2D) -> void:
	if body.name == "Player":
		jugador_en_zona = false
		if indicador_e:
			indicador_e.visible = false

func _unhandled_input(event: InputEvent) -> void:
	if usada or GameManager.is_dialog or GameManager.esta_en_transicion or GameManager.en_escondite:
		return
	if jugador_en_zona and event.is_action_pressed("interactuar"):
		get_viewport().set_input_as_handled()
		if indicador_e:
			indicador_e.visible = false
		solicitar_escondite.emit(self)

func marcar_usada() -> void:
	usada = true
	if indicador_e:
		indicador_e.visible = false
	if luz_cabina:
		var tween = create_tween()
		tween.tween_property(luz_cabina, "energy", 0.28, 0.4)
	if sprite:
		sprite.modulate = Color(0.62, 0.68, 0.75, 1.0)
