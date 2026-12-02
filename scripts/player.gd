class_name Player
extends CharacterBody3D
## Spilleren: går med WASD, snur med Q/E eller ved å holde inne høyre museknapp.
## Sverdet styres av SwordController (barnet "SwordRig").

@export var walk_speed := 4.0
@export var sprint_speed := 7.0
@export var acceleration := 12.0
@export var turn_speed_keys := 2.5
@export var turn_sensitivity_mouse := 0.004
## Når sverdet er ute mot kanten (lengre enn dette fra midten) og du fortsetter
## å dra musen utover, går mer og mer av bevegelsen til å snu kameraet.
@export var edge_turn_start := 0.6
## Hvor mye kanten snur kameraet (0 = av, 1 = full). Krever alltid at du drar musen.
@export var edge_turn_strength := 1.0
## Hvor stor del av sidelengs musebevegelse som snur kameraet direkte
## (resten flytter sverdet). 0 = bare sverdet, 1 = bare kameraet.
@export var mouse_turn_share := 0.4
## Hvor mye kameraet snur per piksel.
@export var mouse_turn_sensitivity := 0.0035
## Hvor stor del av opp/ned-bevegelse som vipper kameraet opp og ned.
@export var mouse_pitch_share := 0.35
## Raske musebevegelser (hugg) over denne farten (piksler per sekund) snur ikke
## kameraet, så det ikke spinner rundt når du hugger.
@export var fast_mouse_speed := 1200.0
## Grenser for hvor langt kameraet kan vippe ned og opp (grader).
@export var pitch_min_deg := -65.0
@export var pitch_max_deg := 15.0

var _pending_yaw := 0.0
var _pending_pitch := 0.0
var camera_pitch := 0.0
var _mouse_px_this_tick := 0.0
var _mouse_speed := 0.0

@onready var camera_arm: SpringArm3D = $CameraArm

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
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
			_pending_yaw -= rel.x * turn_sensitivity_mouse
			_pending_pitch -= rel.y * turn_sensitivity_mouse
		else:
			var share := camera_share_for(rel)
			_pending_yaw -= rel.x * share.x * mouse_turn_sensitivity
			_pending_pitch -= rel.y * share.y * mouse_turn_sensitivity


## Hvor stor del av en musebevegelse som skal flytte kameraet (x = sidelengs,
## y = opp/ned). Resten går til sverdet. Ved kanten, når du drar utover,
## flytter kameraet seg mer. Raske bevegelser (hugg) flytter ikke kameraet.
func camera_share_for(rel: Vector2) -> Vector2:
	# Farten måles over litt tid, så det virker også med mus som sender
	# mange små bevegelser (1000 Hz-mus).
	var speed_now := maxf(_mouse_speed, rel.length() * 120.0)
	if sword.swinging or speed_now > fast_mouse_speed:
		return Vector2.ZERO
	# Siktet har y opp, skjermen har y ned.
	var aim := Vector2(sword.aim.x, -sword.aim.y)
	return Vector2(
		_share_axis(rel.x, aim.x, mouse_turn_share),
		_share_axis(rel.y, aim.y, mouse_pitch_share))


func _share_axis(d: float, a: float, base: float) -> float:
	if signf(d) == signf(a) and absf(a) > edge_turn_start:
		var ramp := clampf((absf(a) - edge_turn_start) / maxf(1.0 - edge_turn_start, 0.01), 0.0, 1.0)
		return lerpf(base, 1.0, ramp * edge_turn_strength)
	return base


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= _gravity * delta

	# Snuing fra musen samles opp og brukes her, i takt med fysikken (glatt bilde).
	var inst := _mouse_px_this_tick / maxf(delta, 0.0001)
	_mouse_speed = maxf(inst, lerpf(_mouse_speed, inst, 1.0 - exp(-10.0 * delta)))
	_mouse_px_this_tick = 0.0
	# (begrenset per steg, så kameraet aldri kan spinne løpsk)
	rotate_y(clampf(_pending_yaw, -0.08, 0.08))
	_pending_yaw = 0.0
	camera_pitch = clampf(camera_pitch + clampf(_pending_pitch, -0.08, 0.08), deg_to_rad(pitch_min_deg), deg_to_rad(pitch_max_deg))
	_pending_pitch = 0.0
	camera_arm.rotation.x = camera_pitch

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
