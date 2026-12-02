class_name Player
extends CharacterBody3D
## Spilleren: går med WASD. Musen styrer kameraet fritt. Hold venstre museknapp
## for angrepsmodus: da styrer musen sverdet, og kameraet følger mykt etter.
## Sverdet styres av SwordController (barnet "SwordRig").

const HERO_MODEL_PATH := "res://assets/models/helt_01.glb"

## Farten (m/s) der gå- og løpe-animasjonen passer med bakken.
@export var walk_anim_speed := 1.6
@export var run_anim_speed := 4.0
## Hvor langt beina kan vri seg i forhold til overkroppen når du går sidelengs.
@export var legs_turn_max_deg := 55.0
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
var _model: Node3D
var _rig: HeroRig
var _anim_tree: AnimationTree
var _legs_yaw := 0.0
## Brukes av demo-modus til å la figuren gå av seg selv (x = sidelengs, y = framover).
var auto_move := Vector2.ZERO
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
	_setup_model()


## Laster heltemodellen (hvis den finnes) og kobler på animasjoner og arm-styring.
## Finnes ikke modellen, brukes den enkle kapsel-figuren.
func _setup_model() -> void:
	if not ResourceLoader.exists(HERO_MODEL_PATH):
		return
	var scene := load(HERO_MODEL_PATH) as PackedScene
	if scene == null:
		return
	_model = scene.instantiate() as Node3D
	add_child(_model)
	# Meshy-figurer ser mot +Z, mens "framover" i spillet er -Z.
	_model.rotation.y = PI
	$Body.visible = false
	$Visor.visible = false
	sword.arm.visible = false

	var skeletons := _model.find_children("*", "Skeleton3D", true, false)
	var players := _model.find_children("*", "AnimationPlayer", true, false)
	if skeletons.is_empty():
		return
	var skeleton := skeletons[0] as Skeleton3D

	_rig = HeroRig.new()
	_rig.name = "HeroRig"
	_rig.player = self
	skeleton.add_child(_rig)
	_rig.setup(skeleton)

	# Mål skulder og armlengde på modellen, så sverdet alltid er innen rekkevidde.
	var m := _rig.measure(skeleton)
	if not m.is_empty():
		var sk_to_player := global_transform.affine_inverse() * skeleton.global_transform
		var unit := sk_to_player.basis.get_scale().x
		sword.shoulder = sk_to_player * (m.shoulder as Vector3)
		var arm_len: float = (m.upper + m.lower) * unit + _rig.palm_offset
		sword.reach_straight = arm_len * 0.96
		sword.reach_bent = arm_len * 0.72
		sword.reset_blade()

	if not players.is_empty():
		_setup_animations(players[0] as AnimationPlayer)


func _setup_animations(ap: AnimationPlayer) -> void:
	var idle := ""
	var walk := ""
	var run := ""
	for a in ap.get_animation_list():
		var low := a.to_lower()
		if a == "RESET":
			continue
		ap.get_animation(a).loop_mode = Animation.LOOP_LINEAR
		if "idle" in low and idle == "":
			idle = a
		elif "walk" in low and walk == "":
			walk = a
		elif "run" in low and run == "":
			run = a
	if idle == "":
		return
	# Blander mykt mellom stå, gå og løp ut fra farten.
	var space := AnimationNodeBlendSpace1D.new()
	space.min_space = 0.0
	space.max_space = run_anim_speed
	space.add_blend_point(_anim_node(idle), 0.0, -1, "idle")
	if walk != "":
		space.add_blend_point(_anim_node(walk), walk_anim_speed, -1, "walk")
	if run != "":
		space.add_blend_point(_anim_node(run), run_anim_speed, -1, "run")
	var tree := AnimationNodeBlendTree.new()
	tree.add_node("move", space)
	tree.add_node("speed", AnimationNodeTimeScale.new())
	tree.connect_node("speed", 0, "move")
	tree.connect_node("output", 0, "speed")
	_anim_tree = AnimationTree.new()
	_anim_tree.name = "AnimationTree"
	_anim_tree.tree_root = tree
	_model.add_child(_anim_tree)
	_anim_tree.anim_player = _anim_tree.get_path_to(ap)
	_anim_tree.active = true


func _anim_node(anim_name: String) -> AnimationNodeAnimation:
	var n := AnimationNodeAnimation.new()
	n.animation = anim_name
	return n


## Oppdaterer animasjon, hvilken vei beina peker, og arm/overkropp.
func _update_model(delta: float) -> void:
	if _model == null:
		return
	var local_vel := global_transform.basis.inverse() * Vector3(velocity.x, 0.0, velocity.z)
	var speed := local_vel.length()
	var forward := -local_vel.z
	var backwards := forward < -0.3 * speed and speed > 0.3

	# Beina vender dit du går. Går du bakover, spilles animasjonen baklengs.
	var want_yaw := 0.0
	if speed > 0.3:
		want_yaw = atan2(local_vel.x, -forward) if backwards else atan2(-local_vel.x, forward)
		want_yaw = clampf(want_yaw, -deg_to_rad(legs_turn_max_deg), deg_to_rad(legs_turn_max_deg))
	_legs_yaw = lerp_angle(_legs_yaw, want_yaw, 1.0 - exp(-10.0 * delta))
	_model.rotation.y = PI + _legs_yaw

	if _anim_tree:
		_anim_tree.set("parameters/move/blend_position", minf(speed, run_anim_speed))
		var scale := maxf(speed / run_anim_speed, 1.0)
		_anim_tree.set("parameters/speed/scale", -scale if backwards else scale)

	if _rig:
		# Overkroppen vender framover (motvirker beina) og vrir seg med sverdet.
		_rig.twist = -_legs_yaw + sword.torso_twist()
		var blade_xf := sword.blade.get_global_transform_interpolated()
		_rig.blade_dir = blade_xf.basis.y
		_rig.hand_target = blade_xf.origin - blade_xf.basis.y * sword.grip_offset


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
	_update_model(delta)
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

	if auto_move != Vector2.ZERO:
		input = Vector2(auto_move.x, -auto_move.y)
	var speed := sprint_speed if input_enabled and Input.is_action_pressed("sprint") else walk_speed
	var dir := (transform.basis * Vector3(input.x, 0, input.y))
	dir.y = 0
	dir = dir.normalized() * speed
	var blend := 1.0 - exp(-acceleration * delta)
	velocity.x = lerpf(velocity.x, dir.x, blend)
	velocity.z = lerpf(velocity.z, dir.z, blend)
	move_and_slide()
