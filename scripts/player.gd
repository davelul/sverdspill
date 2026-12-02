class_name Player
extends CharacterBody3D
## Spilleren: går med WASD, snur med Q/E eller ved å holde inne høyre museknapp.
## Sverdet styres av SwordController (barnet "SwordRig").

@export var walk_speed := 4.0
@export var sprint_speed := 7.0
@export var acceleration := 12.0
@export var turn_speed_keys := 2.5
@export var turn_sensitivity_mouse := 0.004
## Når sverdet føres ut mot kanten (lengre enn dette fra midten), snur
## spilleren og kameraet seg etter.
@export var edge_turn_start := 0.55
## Hvor fort spilleren snur seg når sverdet er helt ute ved kanten (0 = av).
@export var edge_turn_speed := 1.2
## Hvor stor del av sidelengs musebevegelse som snur kameraet direkte
## (resten flytter sverdet). 0 = bare sverdet, 1 = bare kameraet.
@export var mouse_turn_share := 0.4
## Hvor mye kameraet snur per piksel.
@export var mouse_turn_sensitivity := 0.0035

var _pending_yaw := 0.0

var input_enabled := false
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")

@onready var sword: SwordController = $SwordRig


func set_input_enabled(on: bool) -> void:
	input_enabled = on
	sword.input_enabled = on


func _input(event: InputEvent) -> void:
	if not input_enabled:
		return
	if event is InputEventMouseMotion:
		var dx: float = event.screen_relative.x
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
			_pending_yaw -= dx * turn_sensitivity_mouse
		else:
			_pending_yaw -= dx * mouse_turn_share * mouse_turn_sensitivity


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= _gravity * delta

	# Snuing fra musen samles opp og brukes her, i takt med fysikken (glatt bilde).
	rotate_y(_pending_yaw)
	_pending_yaw = 0.0

	var input := Vector2.ZERO
	if input_enabled:
		input = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		var turn := Input.get_axis("turn_right", "turn_left")
		rotate_y(turn * turn_speed_keys * delta)
		# Kameraet følger sverdet: jo lenger ut mot kanten, jo fortere snur vi.
		var ax := sword.aim.x
		var excess := maxf(absf(ax) - edge_turn_start, 0.0) / maxf(1.0 - edge_turn_start, 0.01)
		rotate_y(-signf(ax) * excess * excess * edge_turn_speed * delta)

	var speed := sprint_speed if input_enabled and Input.is_action_pressed("sprint") else walk_speed
	var dir := (transform.basis * Vector3(input.x, 0, input.y))
	dir.y = 0
	dir = dir.normalized() * speed
	var blend := 1.0 - exp(-acceleration * delta)
	velocity.x = lerpf(velocity.x, dir.x, blend)
	velocity.z = lerpf(velocity.z, dir.z, blend)
	move_and_slide()
