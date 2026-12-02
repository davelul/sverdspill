class_name Player
extends CharacterBody3D
## Spilleren: går med WASD, løper med Shift, hopper med Space og dukker med Ctrl/C.
##
## - Uten venstre museknapp: fritt kamera 1:1 med musen, og to-håndssverdet holdes
##   med begge hender i en levende, kampklar vaktstilling tett inntil brystet.
## - Hold venstre museknapp: Half Sword-modus. Musen styrer sverdet direkte i 3D,
##   koblet til kameravipp og dukking så du kan sikte helt ned mot bakken.
## - Prosedurale overganger: overkropp-først snuing med beinskritt, myk dukk-fjær,
##   hopp/fall/landing-animasjoner, akselerasjons-lening og treff-rekyl.

signal health_changed(health: float, max_health: float)
signal hurt(amount: float)
signal died
signal footstep(running: bool)
signal jumped
signal landed(impact: float)

const HERO_MODEL_PATH := "res://assets/models/helt_01.glb"

## Hvor mye liv helten har.
@export var max_health := 100.0
## Etter så mange sekunder uten å bli truffet begynner livet å komme tilbake.
@export var regen_delay := 6.0
## Hvor mye liv som kommer tilbake per sekund.
@export var regen_per_second := 4.0

## Farten (m/s) der gå- og løpe-animasjonen passer med bakken.
@export var walk_anim_speed := 2.4
@export var run_anim_speed := 5.6
## Hvor langt beina kan vri seg i forhold til overkroppen når du går sidelengs.
@export var legs_turn_max_deg := 55.0
## Hvor langt overkroppen snur før beina tar skritt for å følge etter på stedet (grader).
@export var turn_in_place_angle_deg := 42.0
## Hvor raskt beina roterer inn mens de tar justeringsskritt (rad/s).
@export var turn_in_place_speed := 5.5
@export var crouch_speed := 2.0
@export var walk_speed := 3.2
@export var sprint_speed := 6.2
@export var jump_velocity := 4.8
@export var acceleration := 11.0
@export var air_acceleration := 3.8
@export var turn_speed_keys := 2.5
## Kamera-avstand bak skulderen (meter).
@export var camera_distance := 1.45
## Kamerafølsomhet i fritt kamera (når du ikke holder venstre museknapp).
@export var turn_sensitivity_mouse := 0.003
## Når sverdet er helt ute mot kanten og du drar rolig utover, kan kameraet følge litt.
@export var edge_turn_start := 0.80
## Hvor mye kanten snur kameraet i aktiv modus (0 = av, 1 = full).
@export var edge_turn_strength := 0.35
## Hvor stor del av sidelengs musebevegelse i aktiv modus som snur kameraet.
@export var mouse_turn_share := 0.0
## Hvor mye kameraet snur per piksel i aktiv modus.
@export var mouse_turn_sensitivity := 0.0035
## Hvor stor del av opp/ned-bevegelse i aktiv modus som vipper kameraet.
@export var mouse_pitch_share := 0.0
## Hvor raskt kameraet tar igjen musen (høyere = strammere, lavere = mykere).
@export var camera_smoothing := 16.0
## Maks fart kameraet kan snu med (radianer per sekund). Hindrer spinning.
@export var camera_max_speed := 5.0
## Hvor langt kameraet kan "henge etter" før resten av bevegelsen droppes.
@export var camera_max_backlog := 0.4
## Under raske hugg følger kameraet bare så mye (0 = står i ro, slåss ikke mot hugget).
@export var camera_follow_in_swing := 0.2
## Kameraet lener seg litt mot der sverdet er (0 = av).
@export var camera_lean := 0.06
## Grenser for hvor langt kameraet kan vippe ned og opp (grader).
@export var pitch_min_deg := -72.0
@export var pitch_max_deg := 42.0

var health := 100.0
var dead := false
var is_crouching := false
var _since_hurt := 99.0

var camera_pitch := 0.0
## Verdens-vinkelen (yaw) beina/hoftene faktisk står i akkurat nå.
var legs_world_yaw := 0.0
## Sant mens beina tar justeringsskritt for å ta igjen overkroppen.
var is_turning_in_place := false

var _model: Node3D
var _rig: HeroRig
var _anim_tree: AnimationTree
var _legs_yaw := 0.0
var _turn_step_blend := 0.0
var _turn_step_phase := 0.0
## 0 = står oppreist, 1 = ligger på bakken (død).
var _fall := 0.0
## Brukes av demo-modus til å la figuren gå av seg selv (x = sidelengs, y = framover).
var auto_move := Vector2.ZERO
var _yaw_todo := 0.0
var _free_yaw := 0.0
var _free_pitch := 0.0
var _pitch_todo := 0.0
var _lean := Vector2.ZERO
var _shake := 0.0
var _fov_punch := 0.0
var _base_fov := 74.0
var _base_cam_pos := Vector3(0.46, 1.56, 0.0)

# Fjær-dempede prosedurale overgangs-tilstander (dukk, landing, luft, akselerasjon, treff-rekyl).
var _crouch_smooth := 0.0
var _crouch_vel := 0.0
var _air_blend := 0.0
var _was_on_floor := true
var _last_air_vy := 0.0
var _coyote_time := 0.0
var _jump_buffer := 0.0
var _land_squash := 0.0
var _land_vel := 0.0
var _loco_pitch := 0.0
var _loco_roll := 0.0
var _prev_local_vel := Vector3.ZERO
var _accel_lean := Vector2.ZERO
var _flinch := Vector2.ZERO
var _flinch_vel := Vector2.ZERO
var _breath_time := 0.0
var _step_accum := 0.0
var _step_phase := 0.0
var _mouse_px_this_tick := 0.0
var _mouse_speed := 0.0

@onready var camera_arm: SpringArm3D = $CameraArm
@onready var camera: Camera3D = $CameraArm/Camera3D
@onready var body_shape: CollisionShape3D = $Shape

var input_enabled := false
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")

@onready var sword: SwordController = $SwordRig


func _ready() -> void:
	health = max_health
	camera_pitch = camera_arm.rotation.x
	_base_cam_pos = camera_arm.position
	_base_fov = camera.fov
	camera_distance = camera_arm.spring_length
	legs_world_yaw = global_rotation.y
	_setup_model()


## Laster heltemodellen (hvis den finnes) og kobler på animasjoner og to-hånds arm-IK.
func _setup_model() -> void:
	if not ResourceLoader.exists(HERO_MODEL_PATH):
		return
	var scene := load(HERO_MODEL_PATH) as PackedScene
	if scene == null:
		return
	_model = scene.instantiate() as Node3D
	add_child(_model)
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
	_rig.sword_visual = sword.sword_visual
	skeleton.add_child(_rig)
	_rig.setup(skeleton)
	_rig.curl_hands_into_fists(_model, skeleton)
	sword.hero_rig = _rig

	var m := _rig.measure(skeleton)
	if not m.is_empty():
		var sk_to_player := global_transform.affine_inverse() * skeleton.global_transform
		var unit := sk_to_player.basis.get_scale().x
		sword.shoulder = sk_to_player * (m.shoulder as Vector3)
		var arm_len: float = (m.upper + m.lower) * unit + _rig.palm_offset
		sword.configure_from_arm_length(arm_len)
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


## Oppdaterer animasjoner, prosedurale overganger, hopp/fall/landing, dukk og to-hånds IK.
func _update_model(delta: float) -> void:
	if _model == null:
		return
	var dt := minf(delta, 0.05)
	_breath_time += dt * 2.1
	var facing_yaw := global_rotation.y
	var local_vel := global_transform.basis.inverse() * Vector3(velocity.x, 0.0, velocity.z)
	var speed := local_vel.length()
	var forward := -local_vel.z
	var backwards := forward < -0.3 * speed and speed > 0.3

	# Prosedural start/stopp-akselerasjonslening + løpelening.
	var local_accel := (local_vel - _prev_local_vel) / maxf(dt, 0.001)
	_prev_local_vel = local_vel
	var target_accel_lean := Vector2(
		clampf(local_accel.x * 0.008, -deg_to_rad(6.0), deg_to_rad(6.0)),
		clampf(local_accel.z * 0.009, -deg_to_rad(7.0), deg_to_rad(7.0))
	)
	_accel_lean = _accel_lean.lerp(target_accel_lean, 1.0 - exp(-9.0 * dt))

	var want_loco_pitch := clampf(-forward / maxf(sprint_speed, 0.1) * deg_to_rad(9.0), -deg_to_rad(10.0), deg_to_rad(6.0))
	var want_loco_roll := clampf(local_vel.x / maxf(walk_speed, 0.1) * deg_to_rad(6.5), -deg_to_rad(8.0), deg_to_rad(8.0))
	var lean_k := 1.0 - exp(-8.0 * dt)
	_loco_pitch = lerpf(_loco_pitch, want_loco_pitch, lean_k)
	_loco_roll = lerpf(_loco_roll, want_loco_roll, lean_k)

	# Fjær-dempede overganger for dukk, landing-kompresjon og treff-rekyl.
	var want_crouch := 0.0 if dead else sword.crouch_amount()
	var crouch_acc := (want_crouch - _crouch_smooth) * 145.0 - _crouch_vel * 19.0
	_crouch_vel += crouch_acc * dt
	_crouch_smooth = clampf(_crouch_smooth + _crouch_vel * dt, 0.0, 1.15)

	var land_acc := (0.0 - _land_squash) * 170.0 - _land_vel * 18.0
	_land_vel += land_acc * dt
	_land_squash = clampf(_land_squash + _land_vel * dt, 0.0, 1.0)

	var flinch_acc := -_flinch * 160.0 - _flinch_vel * 18.0
	_flinch_vel += flinch_acc * dt
	_flinch += _flinch_vel * dt

	# Luft-blanding (hopp/fall).
	var in_air := not is_on_floor() and not dead
	var air_rate := 14.0 if in_air else 18.0
	_air_blend = lerpf(_air_blend, 1.0 if in_air else 0.0, 1.0 - exp(-air_rate * dt))

	# Skritt-rytme for fottrinnlyd og lett kamera-gange.
	if speed > 0.4 and is_on_floor() and not dead:
		var running := speed > walk_speed * 1.15 and not is_crouching
		var cadence := lerpf(1.7, 3.1, clampf((speed - crouch_speed * 0.5) / maxf(sprint_speed, 0.1), 0.0, 1.0))
		_step_phase += dt * cadence * PI
		_step_accum += dt * cadence
		if _step_accum >= 1.0:
			_step_accum -= 1.0
			footstep.emit(running)
	elif _turn_step_blend > 0.35 and is_on_floor() and not dead:
		_turn_step_phase += dt * 7.5
		_step_accum += dt * 2.2
		if _step_accum >= 1.0:
			_step_accum -= 1.0
			footstep.emit(false)
	else:
		_step_accum = minf(_step_accum, 0.65)

	if speed > 0.25 or in_air:
		is_turning_in_place = false
		var move_offset := 0.0
		if speed > 0.25:
			move_offset = atan2(local_vel.x, -forward) if backwards else atan2(-local_vel.x, forward)
			move_offset = clampf(move_offset, -deg_to_rad(legs_turn_max_deg), deg_to_rad(legs_turn_max_deg))
		var want_world_yaw := facing_yaw + move_offset
		legs_world_yaw = lerp_angle(legs_world_yaw, want_world_yaw, 1.0 - exp(-10.0 * dt))
		_turn_step_blend = lerpf(_turn_step_blend, 0.0, 1.0 - exp(-12.0 * dt))
	else:
		var lag := angle_difference(legs_world_yaw, facing_yaw)
		if absf(lag) > deg_to_rad(turn_in_place_angle_deg):
			is_turning_in_place = true
		if is_turning_in_place:
			var step_rate := maxf(turn_in_place_speed, absf(lag) * 5.0)
			legs_world_yaw = _move_angle_toward(legs_world_yaw, facing_yaw, step_rate * dt)
			_turn_step_blend = lerpf(_turn_step_blend, 1.0, 1.0 - exp(-14.0 * dt))
			if absf(angle_difference(legs_world_yaw, facing_yaw)) < deg_to_rad(4.0):
				is_turning_in_place = false
		else:
			_turn_step_blend = lerpf(_turn_step_blend, 0.0, 1.0 - exp(-10.0 * dt))

	_legs_yaw = angle_difference(facing_yaw, legs_world_yaw)
	_model.rotation = Vector3(_fall * PI * 0.5, PI + _legs_yaw, 0.0)
	_model.position.y = _fall * 0.12

	if _anim_tree:
		var anim_speed := 0.0 if in_air else speed
		if not in_air and _turn_step_blend > 0.01:
			anim_speed = maxf(anim_speed, walk_anim_speed * 0.85 * _turn_step_blend)
		_anim_tree.set("parameters/move/blend_position", clampf(anim_speed, 0.0, run_anim_speed))
		var scale := 1.0
		if not in_air and speed > 0.25:
			if speed <= walk_anim_speed * 1.15:
				scale = clampf(speed / maxf(walk_anim_speed, 0.1), 0.60, 1.35)
			else:
				scale = maxf(speed / maxf(run_anim_speed, 0.1), 1.0)
			if backwards:
				scale = -scale
		elif not in_air and _turn_step_blend > 0.05:
			scale = 1.15
		_anim_tree.set("parameters/speed/scale", scale)

	if _rig:
		var body_lag := angle_difference(legs_world_yaw, facing_yaw)
		var sword_twist := sword.torso_twist()
		var spine_max := deg_to_rad(72.0)
		var wanted_spine := body_lag + sword_twist
		var clamped_spine := clampf(wanted_spine, -spine_max, spine_max)
		_rig.spine_yaw = clamped_spine
		var lag_overflow := body_lag - clampf(body_lag, -deg_to_rad(48.0), deg_to_rad(48.0))
		_rig.head_yaw_counter = clampf(-sword_twist * 0.85 + lag_overflow, -deg_to_rad(52.0), deg_to_rad(52.0))
		_rig.spine_pitch = deg_to_rad(-6.0) + sword.torso_lean_pitch() + _loco_pitch + _accel_lean.y
		_rig.spine_roll = sword.torso_lean_roll() + _loco_roll + _accel_lean.x
		_rig.head_pitch = clampf(camera_pitch, deg_to_rad(-48.0), deg_to_rad(32.0)) * 0.62
		_rig.crouch_amount = _crouch_smooth
		_rig.air_blend = _air_blend
		_rig.air_vel_y = velocity.y
		_rig.land_squash = _land_squash
		_rig.turn_sway = sin(_turn_step_phase) * _turn_step_blend
		_rig.hit_flinch = _flinch
		_rig.breath_phase = _breath_time
		_rig.aim_local = sword.get_hand_aim()
		_rig.combat_blend = sword.combat_blend

		var blade_xf := sword.blade.get_global_transform_interpolated()
		_rig.blade_world_basis = blade_xf.basis.orthonormalized()
		_rig.blade_dir = _rig.blade_world_basis.y
		_rig.blade_edge = _rig.blade_world_basis.x
		_rig.hand_target = blade_xf.origin - _rig.blade_dir * sword.grip_offset

		if _rig.has_live_pose:
			var inv := global_transform.affine_inverse()
			sword.set_live_anchors(inv * _rig.live_shoulder_world, inv * _rig.live_chest_world, _rig.live_shoulder_world)


static func _move_angle_toward(from: float, to: float, max_delta: float) -> float:
	var diff := angle_difference(from, to)
	if absf(diff) <= max_delta:
		return to
	return from + signf(diff) * max_delta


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
			_free_yaw -= rel.x * turn_sensitivity_mouse
			_free_pitch -= rel.y * turn_sensitivity_mouse
		else:
			var share := camera_share_for(rel)
			_yaw_todo -= rel.x * share.x * mouse_turn_sensitivity
			_pitch_todo -= rel.y * share.y * mouse_turn_sensitivity
		_yaw_todo = clampf(_yaw_todo, -camera_max_backlog, camera_max_backlog)
		_pitch_todo = clampf(_pitch_todo, -camera_max_backlog, camera_max_backlog)


func camera_share_for(rel: Vector2) -> Vector2:
	var aim := Vector2(sword.aim.x, -sword.aim.y)
	var speed := maxf(_mouse_speed, rel.length() * 120.0)
	var scale := lerpf(1.0, camera_follow_in_swing, smoothstep(600.0, 2200.0, speed))
	return Vector2(
		_share_axis(rel.x, aim.x, mouse_turn_share),
		_share_axis(rel.y, aim.y, mouse_pitch_share)) * scale


func _share_axis(d: float, a: float, base: float) -> float:
	if signf(d) == signf(a) and absf(a) > edge_turn_start:
		var ramp := clampf((absf(a) - edge_turn_start) / maxf(1.0 - edge_turn_start, 0.01), 0.0, 1.0)
		return lerpf(base, 1.0, ramp * edge_turn_strength)
	return base


## Helten blir truffet. "from" er hvor slaget kom fra (verdens-koordinater).
func take_damage(amount: float, from: Vector3 = Vector3.ZERO) -> void:
	if dead or amount <= 0.0:
		return
	health = maxf(health - amount, 0.0)
	_since_hurt = 0.0
	add_shake(0.7)
	add_fov_punch(-3.0)
	# Prosedural treff-rekyl bort fra retningen slaget kom fra!
	var flinch_dir := Vector3.BACK
	if from != Vector3.ZERO:
		flinch_dir = (global_transform.basis.inverse() * (global_position - from)).normalized()
	_flinch_vel += Vector2(clampf(flinch_dir.x, -1.0, 1.0) * 3.8, clampf(flinch_dir.z, -1.0, 1.0) * 3.6)
	hurt.emit(amount)
	health_changed.emit(health, max_health)
	if health <= 0.0:
		dead = true
		is_crouching = false
		sword.attack_held = false
		died.emit()
		if _model:
			var tw := create_tween()
			tw.tween_property(self, "_fall", 1.0, 0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


## Gir helten fullt liv igjen og reiser den opp (brukes av "Prøv igjen").
func revive() -> void:
	dead = false
	is_crouching = false
	health = max_health
	_since_hurt = 99.0
	_fall = 0.0
	velocity = Vector3.ZERO
	health_changed.emit(health, max_health)


func add_shake(strength: float) -> void:
	_shake = minf(_shake + strength, 1.0)


func add_fov_punch(degrees: float) -> void:
	_fov_punch = clampf(_fov_punch + degrees, -6.0, 8.0)


func _process(delta: float) -> void:
	_update_model(delta)

	var horiz_speed := Vector2(velocity.x, velocity.z).length()
	var sprint_t := clampf((horiz_speed - walk_speed) / maxf(sprint_speed - walk_speed, 0.1), 0.0, 1.0)
	var look_down_t := clampf((-camera_pitch - deg_to_rad(14.0)) / deg_to_rad(45.0), 0.0, 1.0)
	var walk_t := clampf(horiz_speed / maxf(walk_speed, 0.1), 0.0, 1.0) * (1.0 - _air_blend)

	var want_dist := camera_distance - 0.14 * sword.combat_blend + 0.22 * sprint_t - 0.08 * look_down_t
	camera_arm.spring_length = lerpf(camera_arm.spring_length, maxf(want_dist, 0.8), 1.0 - exp(-8.0 * delta))

	var bob_y := sin(_step_phase * 2.0) * 0.020 * walk_t
	var bob_x := cos(_step_phase) * 0.013 * walk_t
	var crouch_cam_drop := -0.26 * _crouch_smooth - 0.09 * _land_squash
	var want_pos := _base_cam_pos + Vector3(
		0.06 * look_down_t + bob_x,
		crouch_cam_drop + 0.18 * look_down_t + bob_y,
		0.0
	)
	camera_arm.position = camera_arm.position.lerp(want_pos, 1.0 - exp(-11.0 * delta))

	_fov_punch = lerpf(_fov_punch, 0.0, 1.0 - exp(-10.0 * delta))
	var want_fov := _base_fov + 5.0 * sprint_t - 2.0 * sword.combat_blend + _fov_punch
	camera.fov = lerpf(camera.fov, want_fov, 1.0 - exp(-10.0 * delta))

	_shake = move_toward(_shake, 0.0, delta * 4.2)
	var amp := _shake * _shake * 0.11
	camera.h_offset = randf_range(-amp, amp)
	camera.v_offset = randf_range(-amp, amp)


func _physics_process(delta: float) -> void:
	var on_floor := is_on_floor()

	# Landing-deteksjon: utløs fjær-kompresjon i knærne og nedslagslyd!
	if on_floor and not _was_on_floor and _last_air_vy < -1.2:
		var impact := clampf(-_last_air_vy / 7.0, 0.22, 1.0)
		_land_vel = maxf(_land_vel, impact * 7.5)
		add_shake(impact * 0.25)
		landed.emit(impact)
	_was_on_floor = on_floor

	if on_floor:
		_coyote_time = 0.10
		_last_air_vy = 0.0
	else:
		_coyote_time = maxf(_coyote_time - delta, 0.0)
		velocity.y -= _gravity * delta
		_last_air_vy = minf(_last_air_vy, velocity.y)

	# Hopp-buffer (Space) og dukking (Ctrl / C).
	if input_enabled and not dead:
		if Input.is_action_just_pressed("jump"):
			_jump_buffer = 0.12
		is_crouching = Input.is_action_pressed("crouch")
	else:
		is_crouching = false
	_jump_buffer = maxf(_jump_buffer - delta, 0.0)

	if _jump_buffer > 0.0 and _coyote_time > 0.0 and not dead:
		velocity.y = jump_velocity
		_jump_buffer = 0.0
		_coyote_time = 0.0
		is_crouching = false
		_land_squash = 0.0
		_land_vel = 0.0
		jumped.emit()

	# Juster kollisjonskapselen mykt når helten dukker (så du kan dukke under slag!).
	if body_shape and body_shape.shape is CapsuleShape3D:
		var cap := body_shape.shape as CapsuleShape3D
		var target_h := 1.25 if is_crouching else 1.80
		cap.height = lerpf(cap.height, target_h, 1.0 - exp(-12.0 * delta))
		body_shape.position.y = cap.height * 0.5

	var inst := _mouse_px_this_tick / maxf(delta, 0.0001)
	_mouse_speed = maxf(inst, lerpf(_mouse_speed, inst, 1.0 - exp(-10.0 * delta)))
	_mouse_px_this_tick = 0.0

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

	var target_lean := Vector2(sword.aim.x, sword.aim.y) * camera_lean * sword.combat_blend
	_lean = _lean.lerp(target_lean, 1.0 - exp(-6.0 * delta))
	camera_arm.rotation = Vector3(camera_pitch + _lean.y, -_lean.x, 0.0)

	var move_norm := Vector2(velocity.x, velocity.z).length() / maxf(walk_speed, 0.1)
	sword.set_player_context(camera_pitch, move_norm, 1.0 if is_crouching else 0.0)

	_since_hurt += delta
	if not dead and health < max_health and _since_hurt > regen_delay:
		health = minf(health + regen_per_second * delta, max_health)
		health_changed.emit(health, max_health)

	var input := Vector2.ZERO
	if input_enabled and not dead:
		input = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		var turn := Input.get_axis("turn_right", "turn_left")
		rotate_y(turn * turn_speed_keys * delta)

	if auto_move != Vector2.ZERO and not dead:
		input = Vector2(auto_move.x, -auto_move.y)
	var speed := walk_speed
	if is_crouching:
		speed = crouch_speed
	elif input_enabled and Input.is_action_pressed("sprint") and on_floor:
		speed = sprint_speed
	var dir := (transform.basis * Vector3(input.x, 0, input.y))
	dir.y = 0
	dir = dir.normalized() * speed
	var accel := acceleration if on_floor else air_acceleration
	var blend := 1.0 - exp(-accel * delta)
	velocity.x = lerpf(velocity.x, dir.x, blend)
	velocity.z = lerpf(velocity.z, dir.z, blend)
	move_and_slide()
