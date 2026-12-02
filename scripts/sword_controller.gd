class_name SwordController
extends Node3D
## Styrer et langt to-håndssverd med musen (Half Sword-stil).
##
## - Uten venstre museknapp: sverdet holdes med begge hender i en levende,
##   kampklar vaktstilling tett inntil brystet mens musen styrer kameraet fritt.
## - Hold venstre museknapp: musen styrer sverdet direkte i en myk to-håndsbue
##   foran kroppen, koblet til kameravipp og dukking så du enkelt kan kappe
##   goblin-bein helt nede ved bakken eller hugge høyt ovenfra.
## - Tveegget egg-justering holder knokene naturlig utover (bruker for-egg og
##   bak-egg i stedet for å spinne håndleddene 180-360 grader).

signal swing_started
signal swing_ended
signal guard_engaged
signal hit_landed(info: Dictionary)
signal blocked(info: Dictionary)

const SWORD_MODEL_PATH := "res://assets/models/sverd_01.glb"
const NEUTRAL_CAMERA_PITCH := deg_to_rad(-10.0)

## Hvor langt siktet flytter seg per piksel musen beveger seg.
@export var mouse_sensitivity := 0.004
## Hvor raskt målhånden følger musen (høyere = strammere).
@export var follow_sharpness := 22.0
## Fart (meter/sekund) sverdspissen må over for at det skal regnes som hugg.
@export var swing_speed_threshold := 4.5
## Fart som gir full skade.
@export var max_swing_speed := 22.0
@export var min_damage := 6.0
@export var max_damage := 44.0
## Lengre to-hånds klinge for god rekkevidde!
@export var blade_length := 1.32
## Hva et hugg kan treffe (treffsoner på dukker og monstre).
@export_flags_3d_physics var hurtbox_mask := 68
## Hva det fysiske sverdet kolliderer med (verden + treffsoner + løse ting + monstre).
@export_flags_3d_physics var block_mask := 77
## Sverdets vekt i kg. Tyngre to-håndssverd gir mer tyngde og slagkraft.
@export var blade_mass := 2.6
## Maks fart det fysiske sverdet kan bevege seg med (m/s).
@export var max_blade_speed := 44.0

## Skulderens og brystets plassering i spillerens rom (oppdateres live fra heltemodellen).
@export var shoulder := Vector3(0.16, 1.36, -0.02)
## Hvor langt hendene er fra brystets sentrum i to-håndssving.
@export var reach_bent := 0.27
@export var reach_straight := 0.36
## Hvor langt to-håndsbuen svinger til sidene og opp/ned (grader).
@export var arm_right_deg := 56.0
@export var arm_left_deg := 54.0
@export var arm_up_deg := 54.0
@export var arm_down_deg := 66.0
## Avstand fra blade-origo til øvre håndgrep (0 siden _fit_model_to_blade legger grepet i origo).
@export var grip_offset := 0.0
## Hvor mye overkroppen vrir seg med to-håndssvingen (grader).
@export var torso_twist_deg := 38.0

const STANCES := {
	"Midtre vakt": Vector2(0.0, 0.0),
	"Høy vakt": Vector2(0.1, 0.85),
	"Venstre vakt": Vector2(-0.8, 0.15),
	"Høyre vakt": Vector2(0.8, 0.15),
	"Lav vakt": Vector2(0.1, -0.80),
}
const BLADE_SAMPLES := 9

var input_enabled := false
## Sant mens venstre museknapp holdes inne (aktiv sverdstyring / hugg).
var attack_held := false
## 0 = kampklar vakt tett inntil kroppen, 1 = aktiv Half Sword-sving.
var combat_blend := 0.0
## Stillingen siktet glir til i kampklar vakt.
@export var rest_aim := Vector2(0.14, 0.12)
var aim := Vector2(0.14, 0.12)
## Farten til sverdspissen (m/s) i spillerens rom.
var tip_speed := 0.0
var swinging := false
var current_stance := "Kampklar"
var is_blocked := false

## Det fysiske sverdet (RigidBody3D) som kolliderer med verden, dukker, kasser og monstre.
var blade: RigidBody3D
## Det visuelle sverdet (top_level Node3D) som låses eksakt til håndflatene via HeroRig.
var sword_visual: Node3D
var hero_rig: HeroRig

var _hand := Vector2(0.14, 0.12)
var _target := Transform3D.IDENTITY
var _active_tip_local := Vector3.ZERO
var _prev_rig_xf := Transform3D.IDENTITY
var _prev_active_tip := Vector3.ZERO
var _prev_target_hand := Vector3.ZERO
var _hand_vel := Vector3.ZERO
var _swing_whip := Vector2.ZERO
var _look_pitch := NEUTRAL_CAMERA_PITCH
var _move_norm := 0.0
var _manual_crouch := 0.0
var _time := 0.0
var _prev_global := PackedVector3Array()
var _hit_this_swing := {}
var _hit_cooldowns := {}
var _low_speed_time := 0.0
var _edge_dir := Vector3(0.45, 0.08, -0.89).normalized()
var _peak_speed := 0.0
var _live_shoulder_local := Vector3(0.16, 1.36, -0.02)
var _live_chest_local := Vector3(0.0, 1.34, -0.02)
var _live_shoulder_world := Vector3.ZERO
var _has_live_shoulder := false
var _max_tether := 0.45

var _trail_mesh: ImmediateMesh
var _trail_pts: Array = []  # [rot, spiss, styrke] i verdens-koordinater
const TRAIL_LEN := 20

@onready var sword: Node3D = $Sword
@onready var arm: MeshInstance3D = $Arm


func _ready() -> void:
	_live_shoulder_local = shoulder
	_live_chest_local = Vector3(0.0, shoulder.y - 0.02, shoulder.z)
	_create_blade_body()
	_create_visual_node()
	_create_trail()
	_build_sword_visual()
	_update_target(0.0)
	reset_blade()


## Oppdaterer to-hånds rekkevidde ut fra heltemodellens ekte skjelett.
func configure_from_arm_length(arm_len: float) -> void:
	reach_bent = arm_len * 0.58
	reach_straight = arm_len * 0.78
	_max_tether = arm_len * 0.94
	_live_shoulder_local = shoulder
	_live_chest_local = Vector3(0.0, shoulder.y - 0.02, shoulder.z)


## Mater inn levende skulder- og brystposisjon fra HeroRig hvert bilde.
func set_live_anchors(shoulder_local: Vector3, chest_local: Vector3, shoulder_world: Vector3) -> void:
	_live_shoulder_local = _live_shoulder_local.lerp(shoulder_local, 0.35)
	_live_chest_local = _live_chest_local.lerp(chest_local, 0.35)
	_live_shoulder_world = shoulder_world
	_has_live_shoulder = true


## Kobler spillerens blikkvinkel (kamera-pitch), gangfart og manuell dukking til sverdet.
func set_player_context(cam_pitch: float, move_norm: float, manual_crouch: float = 0.0) -> void:
	_look_pitch = cam_pitch
	_move_norm = clampf(move_norm, 0.0, 1.5)
	_manual_crouch = clampf(manual_crouch, 0.0, 1.0)


## Flytter det fysiske sverdet rett til målet (brukes ved start og teleport).
func reset_blade() -> void:
	_hand_vel = Vector3.ZERO
	_swing_whip = Vector2.ZERO
	swinging = false
	_low_speed_time = 0.0
	_peak_speed = 0.0
	_hit_this_swing.clear()
	_hit_cooldowns.clear()
	_update_target(0.0)
	blade.global_transform = global_transform * _target
	blade.collision_mask = block_mask
	blade.linear_velocity = Vector3.ZERO
	blade.angular_velocity = Vector3.ZERO
	blade.reset_physics_interpolation()
	if sword_visual:
		sword_visual.global_transform = blade.global_transform
	_prev_rig_xf = global_transform
	_trail_pts.clear()
	_prev_global = _blade_points_global()
	_prev_active_tip = _active_tip_local
	_prev_target_hand = _target.origin


func _input(event: InputEvent) -> void:
	if not input_enabled:
		attack_held = false
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var was_held := attack_held
		attack_held = event.pressed
		if attack_held and not was_held:
			guard_engaged.emit()
	if event is InputEventMouseMotion and attack_held:
		var rel: Vector2 = event.screen_relative
		var share := Vector2.ZERO
		var p := get_parent()
		if p and p.has_method("camera_share_for"):
			share = p.camera_share_for(rel)
		aim += Vector2(rel.x * (1.0 - share.x), -rel.y * (1.0 - share.y)) * mouse_sensitivity
		aim = aim.limit_length(1.0)


func _process(_delta: float) -> void:
	if sword_visual and (hero_rig == null or not hero_rig.has_live_pose):
		sword_visual.global_transform = blade.get_global_transform_interpolated()


func _physics_process(delta: float) -> void:
	_time += delta
	var expired: Array = []
	for id in _hit_cooldowns:
		_hit_cooldowns[id] -= delta
		if _hit_cooldowns[id] <= 0.0:
			expired.append(id)
	for id in expired:
		_hit_cooldowns.erase(id)

	_update_stance(delta)
	var blend_rate := 13.0 if attack_held else 6.0
	combat_blend = lerpf(combat_blend, 1.0 if attack_held else 0.0, 1.0 - exp(-blend_rate * delta))
	_hand = _hand.lerp(aim, 1.0 - exp(-follow_sharpness * delta))
	_update_target(delta)

	# Mål sverdfart ut fra aktiv musebevegelse (uavhengig av combat_blend),
	# så det å bare klikke venstre museknapp aldri utløser et falskt hugg.
	var active_speed := (_active_tip_local - _prev_active_tip).length() / maxf(delta, 0.0001)
	_prev_active_tip = _active_tip_local
	tip_speed = active_speed if (attack_held and combat_blend > 0.35) else 0.0

	if attack_held and not swinging and tip_speed > swing_speed_threshold:
		swinging = true
		_low_speed_time = 0.0
		_hit_this_swing.clear()
		_peak_speed = tip_speed
		# Skarpe hugg skjærer rett gjennom mykt monster-kjøtt (lag 64) i stedet for å sprette som en kølle!
		blade.collision_mask = block_mask & ~64
		swing_started.emit()
	elif swinging:
		if not attack_held:
			swinging = false
			blade.collision_mask = block_mask
			swing_ended.emit()
		elif tip_speed < swing_speed_threshold * 0.55:
			_low_speed_time += delta
			if _low_speed_time >= 0.06:
				swinging = false
				blade.collision_mask = block_mask
				swing_ended.emit()
		else:
			_low_speed_time = 0.0

	_drive_blade(delta)

	var global_pts := _blade_points_global()
	_update_trail(global_pts)
	if swinging:
		_peak_speed = maxf(_peak_speed, tip_speed)
		_check_swing_contacts()
		_sweep(_prev_global, global_pts)
	else:
		_handle_contacts(delta)
	_prev_global = global_pts
	if arm and arm.visible:
		_update_arm()


## Skade for en gitt sverdfart. Under terskelen gir det ingen skade.
func damage_for_speed(speed: float) -> float:
	if speed < swing_speed_threshold:
		return 0.0
	var t := clampf((speed - swing_speed_threshold) / maxf(max_swing_speed - swing_speed_threshold, 0.01), 0.0, 1.0)
	return lerpf(min_damage, max_damage, t)


func _update_stance(delta: float) -> void:
	if not attack_held:
		current_stance = "Kampklar (2H)"
		if not is_blocked:
			aim = aim.lerp(rest_aim, 1.0 - exp(-6.0 * delta))
		return
	var best := "Midtre vakt"
	var best_d := INF
	for s_name in STANCES:
		var d: float = aim.distance_to(STANCES[s_name])
		if d < best_d:
			best_d = d
			best = s_name
	current_stance = best


func get_hand_aim() -> Vector2:
	return _hand


func _rel_look_pitch() -> float:
	return clampf(_look_pitch - NEUTRAL_CAMERA_PITCH, deg_to_rad(-55.0), deg_to_rad(30.0))


## Hvor mye helten skal bøye knærne / dukke (0 = oppreist, ~0.48 = lavt sikte, 1.0 = full dukk).
func crouch_amount() -> float:
	var low_aim := maxf(-_hand.y, 0.0) * combat_blend
	var low_look := clampf(-_rel_look_pitch() / deg_to_rad(42.0), 0.0, 1.0)
	var auto_crouch := clampf(0.10 * combat_blend + low_aim * 0.36 + low_look * 0.30, 0.0, 0.52)
	return clampf(maxf(auto_crouch, _manual_crouch), 0.0, 1.0)


## Hvor mye overkroppen er vridd (radianer, + = venstre) for et sikte.
func torso_twist_for(h: Vector2) -> float:
	var active_twist := -deg_to_rad(torso_twist_deg) * clampf(h.x, -1.0, 1.0)
	var ready_twist := deg_to_rad(-12.0)
	return lerpf(ready_twist, active_twist, combat_blend)


## Overkroppens vridning med dynamisk to-hånds svingmoment.
func torso_twist() -> float:
	var whip := clampf(-_swing_whip.x * deg_to_rad(15.0), -deg_to_rad(18.0), deg_to_rad(18.0))
	return torso_twist_for(_hand) + whip * combat_blend


## Framover-/bakover-lening av overkroppen (- = framover).
func torso_lean_pitch() -> float:
	var look_lean := _rel_look_pitch() * 0.52
	var low_lean := -deg_to_rad(18.0) * maxf(-_hand.y, 0.0) * combat_blend
	var crouch_lean := -deg_to_rad(14.0) * _manual_crouch
	var high_lean := deg_to_rad(7.0) * maxf(_hand.y, 0.0) * combat_blend
	var swing_forward := -deg_to_rad(7.0) * clampf(_swing_whip.length(), 0.0, 1.0) * combat_blend
	return clampf(look_lean + low_lean + crouch_lean + high_lean + swing_forward, deg_to_rad(-38.0), deg_to_rad(14.0))


## Sidelening av overkroppen ved brede og diagonale to-håndshugg (+ = høyre).
func torso_lean_roll() -> float:
	var static_roll := deg_to_rad(9.0) * clampf(_hand.x, -1.0, 1.0)
	var dyn_roll := clampf(_swing_whip.x * deg_to_rad(7.0), -deg_to_rad(9.0), deg_to_rad(9.0))
	return (static_roll + dyn_roll) * combat_blend


func _chest_origin() -> Vector3:
	return _live_chest_local if _has_live_shoulder else Vector3(0.0, shoulder.y - 0.02, shoulder.z)


## Aktiv to-hånds håndposisjon i en bue foran brystet så BEGGE armer rekker komfortabelt.
func _active_hand_position(h: Vector2) -> Vector3:
	var chest := _chest_origin()
	var side := deg_to_rad(arm_right_deg if h.x >= 0.0 else arm_left_deg) * h.x
	var up := deg_to_rad(arm_up_deg if h.y >= 0.0 else arm_down_deg) * h.y + _rel_look_pitch() * 0.65
	up = clampf(up, deg_to_rad(-76.0), deg_to_rad(64.0))
	var ext := clampf(h.length(), 0.0, 1.0)
	var radius := lerpf(reach_bent, reach_straight, ext * 0.85 + 0.15 * (1.0 - absf(h.x)))
	var dir := Vector3(sin(side) * cos(up), sin(up), -cos(side) * cos(up))
	return chest + dir * radius


## Levende to-hånds kampklar vaktstilling tett inntil brystet (når venstreklikk ikke holdes).
func _ready_hand_position() -> Vector3:
	var chest := _chest_origin()
	var breath := Vector3(sin(_time * 1.05) * 0.008, sin(_time * 2.1) * 0.011, 0.0)
	var stride := Vector3(sin(_time * 6.5) * 0.016, absf(cos(_time * 6.5)) * 0.014, 0.0) * _move_norm
	return chest + Vector3(0.07, -0.15, -0.27) + breath + stride


## Regner ut sverdets målposisjon og orientering (i spillerens rom).
func _update_target(delta: float) -> void:
	var ready_hand := _ready_hand_position()
	var active_hand := _active_hand_position(_hand)
	# Myk S-kurve (smoothstep) på overgangen mellom kampklar vakt og aktiv kamp!
	var cb := smoothstep(0.0, 1.0, combat_blend)
	var hand := ready_hand.lerp(active_hand, cb)

	if delta > 0.0:
		var inst_vel := (hand - _prev_target_hand) / delta
		_hand_vel = _hand_vel.lerp(inst_vel, 1.0 - exp(-22.0 * delta))
		var target_whip := Vector2(clampf(_hand_vel.x * 0.38, -1.2, 1.2), clampf(_hand_vel.y * 0.35, -1.2, 1.2))
		_swing_whip = _swing_whip.lerp(target_whip, 1.0 - exp(-10.0 * delta))
	_prev_target_hand = hand

	# --- 1) To-hånds kampklar vakt (bladet skrått opp og framover) ---
	var sway_x := sin(_time * 1.1) * 0.028 + sin(_time * 6.5) * 0.045 * _move_norm
	var sway_y := cos(_time * 2.1) * 0.018
	var ready_blade := Vector3(-0.22 + sway_x, 0.78 + sway_y, -0.58).normalized()
	var ready_edge := Vector3(0.35, 0.05, -0.93)
	ready_edge = (ready_edge - ready_blade * ready_edge.dot(ready_blade)).normalized()
	var ready_basis := Basis(ready_edge, ready_blade, ready_edge.cross(ready_blade).normalized())

	# --- 2) Aktiv Half Sword to-hånds orientering med lavt sikte + blikk-kobling ---
	var rel_pitch := _rel_look_pitch()
	var guard_x := _hand.x * 0.54 - 0.04 * (1.0 - absf(_hand.x))
	var guard_y: float
	if _hand.y >= 0.0:
		guard_y = 0.22 + _hand.y * 0.62
	else:
		guard_y = 0.22 + _hand.y * 0.56 - (_hand.y * _hand.y) * 0.52
	var guard_z := -0.94 + 0.14 * absf(_hand.x)
	var guard_blade := Vector3(guard_x, guard_y, guard_z).normalized()

	var move_speed := _hand_vel.length()
	var swing_t := smoothstep(0.55, 2.6, move_speed)
	var sweep_y := clampf(guard_y * 0.78, -0.75, 0.58)
	var sweep_blade := Vector3(_hand.x * 0.42, sweep_y, -1.0).normalized()
	var active_blade := guard_blade.slerp(sweep_blade, swing_t * 0.45).normalized()

	if absf(rel_pitch) > 0.001:
		active_blade = (Basis(Vector3.RIGHT, rel_pitch * 0.85) * active_blade).normalized()

	# Myk gulv-klaring så spissen glir rett over bakken ved dype lave sveip og dukking.
	var tip_y := active_hand.y + active_blade.y * blade_length
	if tip_y < 0.07:
		var needed_y := clampf((0.07 - active_hand.y) / maxf(blade_length, 0.1), -0.95, 0.95)
		var horiz := Vector2(active_blade.x, active_blade.z)
		var h_len := sqrt(maxf(1.0 - needed_y * needed_y, 0.01))
		if horiz.length() > 0.001:
			horiz = horiz.normalized() * h_len
		else:
			horiz = Vector2(0.0, -h_len)
		active_blade = Vector3(horiz.x, needed_y, horiz.y).normalized()

	# Tveegget egg-justering UTEN 180°-spinning:
	# Knokene/hovedeggen holder seg alltid i den utovervendte halvkulen (foran kroppen),
	# så bakhåndsslag skjærer med den andre eggen uten at armene tvinnes rundt!
	var outward_ref := Vector3(_hand.x * 0.30, -0.25 if _hand.y > 0.4 else 0.10, -1.0)
	outward_ref -= active_blade * outward_ref.dot(active_blade)
	if outward_ref.length() < 0.05:
		outward_ref = Vector3.FORWARD - active_blade * active_blade.dot(Vector3.FORWARD)
		if outward_ref.length() < 0.05:
			outward_ref = Vector3.DOWN - active_blade * active_blade.dot(Vector3.DOWN)
	outward_ref = outward_ref.normalized()

	if delta > 0.0:
		var vel_perp := _hand_vel - active_blade * _hand_vel.dot(active_blade)
		if vel_perp.length() > 0.25:
			var cut_dir := vel_perp.normalized()
			# Hvis slaget går bakover/mot kroppen, bruk bak-eggen (-cut_dir) så håndleddet ikke spinner 180°!
			if cut_dir.dot(outward_ref) < -0.10:
				cut_dir = -cut_dir
			# Begrens vinkelen bort fra naturlig utoverretning til maks ~65° for rent to-håndsgrep.
			var target_edge := outward_ref.slerp(cut_dir, 0.72).normalized()
			var edge_rate := lerpf(12.0, 24.0, swing_t)
			_edge_dir = _edge_dir.slerp(target_edge, 1.0 - exp(-edge_rate * delta))
		else:
			_edge_dir = _edge_dir.slerp(outward_ref, 1.0 - exp(-5.0 * delta))

	var ax := _edge_dir - active_blade * _edge_dir.dot(active_blade)
	if ax.length() < 0.01:
		ax = outward_ref
	ax = ax.normalized()
	var az := ax.cross(active_blade).normalized()
	var active_basis := Basis(ax, active_blade, az)
	_active_tip_local = active_hand + active_blade * blade_length

	var final_basis := ready_basis.slerp(active_basis, cb).orthonormalized()
	_target = Transform3D(final_basis, hand)
	sword.transform = _target


## Der du styrer sverdspissen, i verdens-koordinater (brukes av siktet på skjermen).
func target_tip_global() -> Vector3:
	return global_transform * _target_tip()


func _target_tip() -> Vector3:
	return _target.origin + _target.basis.y * blade_length


## Styrer det fysiske sverdet med fjær-demper (PD-kontroller) med ekte vekt og snert.
func _drive_blade(delta: float) -> void:
	var goal := global_transform * _target
	if blade.global_position.distance_to(goal.origin) > 1.5:
		reset_blade()
	var cur := blade.global_transform

	var carry := global_transform * _prev_rig_xf.affine_inverse()
	_prev_rig_xf = global_transform
	var carry_lin := (carry * cur.origin - cur.origin) / delta
	var carry_q := carry.basis.orthonormalized().get_rotation_quaternion()
	var carry_angle := carry_q.get_angle()
	if carry_angle > PI:
		carry_angle -= TAU
	var carry_ang := (carry_q.get_axis() * carry_angle / delta) if absf(carry_angle) > 0.00001 else Vector3.ZERO

	var pos_err := goal.origin - cur.origin
	var rel_lin := blade.linear_velocity - carry_lin
	var k_pos := 440.0 if swinging else 380.0
	var d_pos := 33.0 if swinging else 30.0
	var speed_cap := max_blade_speed if swinging else clampf(tip_speed * 1.6 + 5.5, 5.5, max_blade_speed)
	var next_lin := rel_lin + (pos_err * k_pos - rel_lin * d_pos) * delta
	blade.linear_velocity = carry_lin + next_lin.limit_length(speed_cap)

	var q := (goal.basis.orthonormalized() * cur.basis.orthonormalized().inverse()).get_rotation_quaternion()
	var angle := q.get_angle()
	if angle > PI:
		angle -= TAU
	var rot_err := (q.get_axis() * angle) if absf(angle) > 0.0001 else Vector3.ZERO
	var rel_ang := blade.angular_velocity - carry_ang
	var k_rot := 285.0 if swinging else 260.0
	var d_rot := 19.0 if swinging else 21.0
	var ang_cap := 58.0 if swinging else clampf(tip_speed * 2.2 + 10.0, 10.0, 58.0)
	var next_ang := rel_ang + (rot_err * k_rot - rel_ang * d_rot) * delta
	blade.angular_velocity = carry_ang + next_ang.limit_length(ang_cap)

	# Arm-tether: hindrer det fysiske sverdet i å drive utenfor armens rekkevidde.
	var sh_world := _live_shoulder_world if _has_live_shoulder else (global_transform * shoulder)
	var from_sh := blade.global_position - sh_world
	var dist := from_sh.length()
	if dist > _max_tether:
		var dir := from_sh / dist
		blade.global_position = sh_world + dir * _max_tether
		var outward := (blade.linear_velocity - carry_lin).dot(dir)
		if outward > 0.0:
			blade.linear_velocity -= dir * outward

	var lag := (goal.origin - blade.global_position).length()
	var tip_lag := ((goal.origin + goal.basis.y * blade_length) - (cur.origin + cur.basis.y * blade_length)).length()
	is_blocked = not swinging and (lag > 0.045 or tip_lag > 0.09)


func _handle_contacts(delta: float) -> void:
	if not is_blocked:
		return
	var goal_tip := global_transform * _target_tip()
	var cur_tip := blade.global_transform.origin + blade.global_transform.basis.y * blade_length
	var dir := (goal_tip - cur_tip)
	if dir.length() < 0.001:
		return
	var force := clampf(dir.length() * 300.0, 5.0, 60.0)
	var push_dir := dir.normalized()
	for body in blade.get_colliding_bodies():
		var info := {"point": cur_tip, "direction": push_dir, "force": force, "collider": body}
		if body is RigidBody3D:
			var rb := body as RigidBody3D
			rb.apply_impulse(push_dir * force * 0.75 * delta, cur_tip - rb.global_position)
		if body.has_method("push"):
			body.push(info)
		blocked.emit(info)


func _check_swing_contacts() -> void:
	var state := PhysicsServer3D.body_get_direct_state(blade.get_rid())
	if state == null:
		return
	var count := state.get_contact_count()
	if count == 0:
		return
	var blade_xf := blade.global_transform
	var swing_dir := global_transform.basis * _hand_vel
	if swing_dir.length() < 0.01:
		swing_dir = blade.linear_velocity
	var fallback_dir := swing_dir.normalized() if swing_dir.length() > 0.01 else blade_xf.basis.x
	for i in count:
		var collider := state.get_contact_collider_object(i)
		if collider == null or collider == get_parent():
			continue
		if not (collider is CollisionObject3D):
			continue
		if ((collider as CollisionObject3D).collision_layer & hurtbox_mask) == 0:
			continue
		var pt := state.get_contact_collider_position(i)
		var n := state.get_contact_local_normal(i)
		if n.length() < 0.01:
			n = -fallback_dir
		var along := clampf((pt - blade_xf.origin).dot(blade_xf.basis.y) / maxf(blade_length, 0.01), 0.0, 1.0)
		_register_swing_hit(collider, pt, n.normalized(), fallback_dir, along)


func _sweep(from_pts: PackedVector3Array, to_pts: PackedVector3Array) -> void:
	var space := get_world_3d().direct_space_state
	var owner_body := get_parent() as CollisionObject3D
	for i in to_pts.size():
		var seg := to_pts[i] - from_pts[i]
		var probe_to := to_pts[i] + (seg.normalized() * 0.03 if seg.length() > 0.002 else Vector3.ZERO)
		var query := PhysicsRayQueryParameters3D.create(from_pts[i], probe_to, hurtbox_mask)
		query.collide_with_areas = true
		query.hit_from_inside = true
		if owner_body:
			query.exclude = [owner_body.get_rid()]
		var res := space.intersect_ray(query)
		if res.is_empty():
			continue
		var collider: Object = res.collider
		var along := float(i) / float(to_pts.size() - 1)
		var dir := seg.normalized() if seg.length() > 0.001 else blade.global_transform.basis.x
		_register_swing_hit(collider, res.position, res.normal, dir, along)


func _register_swing_hit(collider: Object, point: Vector3, normal: Vector3, direction: Vector3, along: float) -> void:
	var id: int = collider.hit_group_id() if collider.has_method("hit_group_id") else collider.get_instance_id()
	if _hit_this_swing.has(id) or _hit_cooldowns.has(id):
		return
	_hit_this_swing[id] = true
	_hit_cooldowns[id] = 0.25
	var info := {
		"point": point,
		"normal": normal,
		"direction": direction,
		"blade_axis": blade.global_transform.basis.y,
		"speed": maxf(tip_speed, _peak_speed),
		"damage": damage_for_speed(_peak_speed) * lerpf(0.75, 1.0, along),
		"collider": collider,
		"attacker": get_parent(),
	}
	if collider is RigidBody3D:
		var body := collider as RigidBody3D
		body.apply_impulse(info.direction * info.damage * 0.09, point - body.global_position)
	elif collider is HitZone:
		# Kjøttkutt: bare en bitte liten, skarp motstand så bladet skjærer rent tvers gjennom!
		blade.linear_velocity *= 0.88
		blade.angular_velocity *= 0.90
	elif collider is StaticBody3D:
		blade.linear_velocity *= 0.50
		blade.angular_velocity *= 0.50
	var target: Object = collider
	if not target.has_method("take_hit") and collider is Node and (collider as Node).owner:
		target = (collider as Node).owner
	if target.has_method("take_hit"):
		target.take_hit(info)
	hit_landed.emit(info)


func _update_arm() -> void:
	var hand := to_local(blade.global_transform.origin)
	var sh := _live_shoulder_local if _has_live_shoulder else shoulder
	var arm_vec := hand - sh
	var arm_len := arm_vec.length()
	var up := arm_vec / maxf(arm_len, 0.001)
	var side := up.cross(Vector3.FORWARD)
	if side.length() < 0.01:
		side = up.cross(Vector3.RIGHT)
	side = side.normalized()
	arm.transform = Transform3D(Basis(side, up * arm_len, side.cross(up)), sh + arm_vec * 0.5)


func _blade_points_global() -> PackedVector3Array:
	var t := blade.global_transform
	var pts := PackedVector3Array()
	var base := t.origin + t.basis.y * 0.16
	var tip := t.origin + t.basis.y * blade_length
	for i in BLADE_SAMPLES:
		pts.append(base.lerp(tip, float(i) / float(BLADE_SAMPLES - 1)))
	return pts


## Lysende spor etter bladet under hugg.
func _create_trail() -> void:
	_trail_mesh = ImmediateMesh.new()
	var mi := MeshInstance3D.new()
	mi.name = "Trail"
	mi.top_level = true
	mi.mesh = _trail_mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(1, 1, 1, 1)
	mi.material_override = mat
	add_child(mi)
	mi.global_transform = Transform3D.IDENTITY


func _update_trail(pts: PackedVector3Array) -> void:
	if swinging:
		var power := clampf((tip_speed - swing_speed_threshold) / maxf(max_swing_speed - swing_speed_threshold, 0.1), 0.0, 1.0)
		_trail_pts.append([pts[2], pts[-1], power])
		if _trail_pts.size() > TRAIL_LEN:
			_trail_pts.pop_front()
	elif not _trail_pts.is_empty():
		_trail_pts.pop_front()
	_trail_mesh.clear_surfaces()
	var n := _trail_pts.size()
	if n < 2:
		return
	_trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in n:
		var a := float(i) / float(n - 1)
		var power: float = _trail_pts[i][2]
		var base_col := Color(0.92, 0.96, 1.0).lerp(Color(1.0, 0.72, 0.35), power)
		var inner_col := Color(base_col.r, base_col.g, base_col.b, a * a * 0.25)
		var outer_col := Color(base_col.r, base_col.g, base_col.b, a * a * lerpf(0.45, 0.78, power))
		_trail_mesh.surface_set_color(inner_col)
		_trail_mesh.surface_add_vertex(_trail_pts[i][0])
		_trail_mesh.surface_set_color(outer_col)
		_trail_mesh.surface_add_vertex(_trail_pts[i][1])
	_trail_mesh.surface_end()


func _create_blade_body() -> void:
	blade = RigidBody3D.new()
	blade.name = "BladeBody"
	blade.top_level = true
	blade.gravity_scale = 0.0
	blade.mass = blade_mass
	blade.can_sleep = false
	blade.continuous_cd = true
	blade.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	blade.center_of_mass = Vector3.ZERO
	blade.collision_layer = 16
	blade.collision_mask = block_mask
	blade.contact_monitor = true
	blade.max_contacts_reported = 8
	var pm := PhysicsMaterial.new()
	pm.friction = 0.2
	pm.bounce = 0.08
	blade.physics_material_override = pm
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.08, blade_length - 0.16, 0.032)
	shape.shape = box
	shape.position = Vector3(0, 0.16 + (blade_length - 0.16) / 2.0, 0)
	blade.add_child(shape)
	add_child(blade)


func _create_visual_node() -> void:
	sword_visual = Node3D.new()
	sword_visual.name = "SwordVisual"
	sword_visual.top_level = true
	sword_visual.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(sword_visual)


func _build_sword_visual() -> void:
	for c in sword.get_children():
		c.queue_free()
	if ResourceLoader.exists(SWORD_MODEL_PATH):
		var scene := load(SWORD_MODEL_PATH) as PackedScene
		if scene:
			var model := scene.instantiate() as Node3D
			sword_visual.add_child(model)
			_fit_model_to_blade(model)
			return
	_build_placeholder_sword()


## Skalerer to-håndssverdet for god rekkevidde og plass til begge hender på grepet:
## øvre håndgrep (høyre hånd) ligger ved ~20 % opp fra knappen (rett under parerstangen),
## med plass til venstre hånd 14 cm lavere mot knappen.
func _fit_model_to_blade(model: Node3D) -> void:
	var aabb := _combined_aabb(model, Transform3D.IDENTITY)
	if aabb.size == Vector3.ZERO:
		return
	var axis := 1
	if aabb.size.x > aabb.size[axis]:
		axis = 0
	if aabb.size.z > aabb.size[axis]:
		axis = 2
	var rot := Basis.IDENTITY
	if axis == 0:
		rot = Basis(Vector3.FORWARD, -PI / 2.0)
	elif axis == 2:
		rot = Basis(Vector3.RIGHT, -PI / 2.0)
	var total_len := blade_length + 0.30
	var s := total_len / aabb.size[axis]
	model.transform = Transform3D(rot.scaled(Vector3.ONE * s), Vector3.ZERO)
	var placed := _combined_aabb(model, model.transform)
	var upper_grip_y := placed.position.y + placed.size.y * 0.20
	model.position -= Vector3(placed.get_center().x, upper_grip_y, placed.get_center().z)


func _combined_aabb(node: Node, xform: Transform3D) -> AABB:
	var result := AABB()
	var first := true
	if node is VisualInstance3D:
		result = xform * (node as VisualInstance3D).get_aabb()
		first = false
	for c in node.get_children():
		if c is Node3D:
			var child_aabb := _combined_aabb(c, xform * (c as Node3D).transform)
			if child_aabb.size != Vector3.ZERO:
				result = child_aabb if first else result.merge(child_aabb)
				first = false
	return result


func _build_placeholder_sword() -> void:
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.82, 0.86, 0.92)
	steel.metallic = 0.6
	steel.roughness = 0.3
	var leather := StandardMaterial3D.new()
	leather.albedo_color = Color(0.35, 0.2, 0.1)
	var gold := StandardMaterial3D.new()
	gold.albedo_color = Color(0.85, 0.65, 0.2)
	gold.metallic = 0.7

	_add_box("Blad", Vector3(0.08, blade_length - 0.14, 0.018), Vector3(0, 0.16 + (blade_length - 0.14) / 2.0, 0), steel)
	_add_box("Hjalt", Vector3(0.32, 0.045, 0.055), Vector3(0, 0.11, 0), gold)
	_add_box("Grep", Vector3(0.038, 0.30, 0.038), Vector3(0, -0.07, 0), leather)
	_add_box("Knapp", Vector3(0.065, 0.055, 0.065), Vector3(0, -0.24, 0), gold)


func _add_box(n: String, size: Vector3, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = n
	var box := BoxMesh.new()
	box.size = size
	box.material = mat
	mi.mesh = box
	mi.position = pos
	sword_visual.add_child(mi)
