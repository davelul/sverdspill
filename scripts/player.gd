class_name Player
extends CharacterBody3D
## Spilleren: går med WASD. Musen styrer kameraet fritt. Hold venstre museknapp
## for angrepsmodus: da styrer musen sverdet, og kameraet følger mykt etter.
## Sverdet styres av SwordController (barnet "SwordRig").

@export var walk_speed := 4.0
@export var sprint_speed := 7.0
@export var acceleration := 12.0
@export var turn_speed_keys := 2.5
## Kamerafølsomhet i fritt kamera (når du ikke holder venstre museknapp).
@export var turn_sensitivity_mouse := 0.003
## Når sverdet er ute mot kanten (lengre enn dette fra midten) og du fortsetter
## å dra musen utover, går mer og mer av bevegelsen til å snu kameraet.
@export var edge_turn_start := 0.6
## Hvor mye kanten snur kameraet (0 = av, 1 = full). Krever alltid at du drar musen.
@export var edge_turn_strength := 1.0
## Hvor stor del av sidelengs musebevegelse som snur kameraet
## (resten flytter sverdet). 0 = bare sverdet, 1 = bare kameraet.
@export var mouse_turn_share := 0.4
## Hvor mye kameraet snur per piksel.
@export var mouse_turn_sensitivity := 0.0035
## Hvor stor del av opp/ned-bevegelse som vipper kameraet opp og ned.
@export var mouse_pitch_share := 0.3
## Hvor raskt kameraet tar igjen musen (høyere = strammere, lavere = mykere).
@export var camera_smoothing := 16.0
## Maks fart kameraet kan snu med (radianer per sekund). Hindrer spinning.
@export var camera_max_speed := 5.0
## Hvor langt kameraet kan "henge etter" før resten av bevegelsen droppes.
@export var camera_max_backlog := 0.4
## Under raske hugg følger kameraet bare så mye av musen (0 = står stille,
## 1 = like mye som ved rolige bevegelser).
@export var camera_follow_in_swing := 0.45
## Kameraet lener seg litt mot der sverdet er (0 = av).
@export var camera_lean := 0.1
## Grenser for hvor langt kameraet kan vippe ned og opp (grader).
@export var pitch_min_deg := -65.0
@export var pitch_max_deg := 35.0

var camera_pitch := 0.0
var _yaw_todo := 0.0
var _free_yaw := 0.0
var _free_pitch := 0.0
var _pitch_todo := 0.0
var _lean := Vector2.ZERO
var _shake := 0.0
var _mouse_px_this_tick := 0.0
var _mouse_speed := 0.0

@onready var camera_arm: SpringArm3D = $CameraArm
@onready var camera: Camera3D = $CameraArm/Camera3D

var input_enabled := false
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")

@onready var sword: SwordController = $SwordRig


func _ready() -> void:
	camera_pitch = camera_arm.rotation.x


func set_input_enabled(on: bool) -> void:
	input_enabled = on
	sword.input_enabled = on


func _input(event: InputEvent) -> void:
	if not input_enabled:
		return
	if event is InputEventMouseMotion:
		var rel: Vector2 = event.screen_relative
		_mouse_px_this_tick += rel.length()
		if not sword.attack_held:
			# Fritt kamera: musen styrer kameraet direkte, som i et vanlig spill.
			_free_yaw -= rel.x * turn_sensitivity_mouse
			_free_pitch -= rel.y * turn_sensitivity_mouse
		else:
			var share := camera_share_for(rel)
			_yaw_todo -= rel.x * share.x * mouse_turn_sensitivity
			_pitch_todo -= rel.y * share.y * mouse_turn_sensitivity
		_yaw_todo = clampf(_yaw_todo, -camera_max_backlog, camera_max_backlog)
		_pitch_todo = clampf(_pitch_todo, -camera_max_backlog, camera_max_backlog)


## Hvor stor del av en musebevegelse som skal flytte kameraet (x = sidelengs,
## y = opp/ned). Resten går til sverdet. Ved kanten, når du drar utover,
## flytter kameraet seg mer. Kameraet følger alltid musen, også under hugg,
## men mykt og med en fartsgrense så det aldri spinner.
func camera_share_for(rel: Vector2) -> Vector2:
	# Siktet har y opp, skjermen har y ned.
	var aim := Vector2(sword.aim.x, -sword.aim.y)
	# Jo raskere musen går (hugg), jo mindre av bevegelsen går til kameraet.
	var speed := maxf(_mouse_speed, rel.length() * 120.0)
	var scale := lerpf(1.0, camera_follow_in_swing, smoothstep(700.0, 2500.0, speed))
	return Vector2(
		_share_axis(rel.x, aim.x, mouse_turn_share),
		_share_axis(rel.y, aim.y, mouse_pitch_share)) * scale


func _share_axis(d: float, a: float, base: float) -> float:
	if signf(d) == signf(a) and absf(a) > edge_turn_start:
		var ramp := clampf((absf(a) - edge_turn_start) / maxf(1.0 - edge_turn_start, 0.01), 0.0, 1.0)
		return lerpf(base, 1.0, ramp * edge_turn_strength)
	return base


## Rister kameraet (brukes når et hugg treffer). styrke 0..1.
func add_shake(strength: float) -> void:
	_shake = minf(_shake + strength, 1.0)


func _process(delta: float) -> void:
	_shake = move_toward(_shake, 0.0, delta * 4.0)
	var amp := _shake * _shake * 0.12
	camera.h_offset = randf_range(-amp, amp)
	camera.v_offset = randf_range(-amp, amp)


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= _gravity * delta

	var inst := _mouse_px_this_tick / maxf(delta, 0.0001)
	_mouse_speed = maxf(inst, lerpf(_mouse_speed, inst, 1.0 - exp(-10.0 * delta)))
	_mouse_px_this_tick = 0.0

	# Kameraet tar mykt igjen det musen har bedt om, med en fartsgrense.
	var k := 1.0 - exp(-camera_smoothing * delta)
	var max_step := camera_max_speed * delta
	var yaw_step := clampf(_yaw_todo * k, -max_step, max_step)
	_yaw_todo -= yaw_step
	rotate_y(yaw_step + _free_yaw)
	camera_pitch += _free_pitch
	_free_yaw = 0.0
	_free_pitch = 0.0
	var pitch_step := clampf(_pitch_todo * k, -max_step, max_step)
	_pitch_todo -= pitch_step
	camera_pitch = clampf(camera_pitch + pitch_step, deg_to_rad(pitch_min_deg), deg_to_rad(pitch_max_deg))

	# Kameraet lener seg litt mot sverdet, så blikket følger hugget.
	_lean = _lean.lerp(Vector2(sword.aim.x, sword.aim.y) * camera_lean, 1.0 - exp(-6.0 * delta))
	camera_arm.rotation = Vector3(camera_pitch + _lean.y, -_lean.x, 0.0)

	var input := Vector2.ZERO
	if input_enabled:
		input = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		var turn := Input.get_axis("turn_right", "turn_left")
		rotate_y(turn * turn_speed_keys * delta)

	var speed := sprint_speed if input_enabled and Input.is_action_pressed("sprint") else walk_speed
	var dir := (transform.basis * Vector3(input.x, 0, input.y))
	dir.y = 0
	dir = dir.normalized() * speed
	var blend := 1.0 - exp(-acceleration * delta)
	velocity.x = lerpf(velocity.x, dir.x, blend)
	velocity.z = lerpf(velocity.z, dir.z, blend)
	move_and_slide()
