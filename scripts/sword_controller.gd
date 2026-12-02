class_name SwordController
extends Node3D
## Styrer sverdet med musen.
##
## Musen flytter et "sikte" i et tenkt vindu foran spilleren (fra -1 til 1 i
## begge retninger). Hånden og sverdet følger siktet mykt. Når sverdspissen
## beveger seg fortere enn [member swing_speed_threshold], regnes det som et
## hugg: da sveipes bladet mot treffsoner, og skaden skaleres etter farten.
##
## Treff finnes ved å skyte stråler fra der bladet var forrige fysikk-steg til
## der det er nå, fra flere punkter langs bladet. Slik mister vi ikke treff selv
## om sverdet beveger seg veldig fort, og vi får nøyaktig treffpunkt og vinkel.
##
## Ved rolige bevegelser er sverdet et ekte fysisk legeme (RigidBody3D) som
## følger hånden: det stopper mot ting, glir langs overflater og dytter løse
## ting. Under et hugg slipper det gjennom treffsonene og kutter i stedet.

signal swing_started
signal swing_ended
signal hit_landed(info: Dictionary)
signal blocked(info: Dictionary)

const SWORD_MODEL_PATH := "res://assets/models/sverd_01.glb"

## Hvor langt siktet flytter seg per piksel musen beveger seg.
@export var mouse_sensitivity := 0.0035
## Hvor raskt hånden følger siktet (høyere = strammere).
@export var follow_sharpness := 22.0
## Fart (meter/sekund) sverdspissen må over for at det skal regnes som hugg.
@export var swing_speed_threshold := 6.0
## Fart som gir full skade.
@export var max_swing_speed := 18.0
@export var min_damage := 5.0
@export var max_damage := 40.0
## Hvor lenge musen må være i ro før sverdet glir mot nærmeste stilling.
@export var stance_idle_time := 0.35
@export var stance_pull := 2.5
@export var blade_length := 1.0
## Hva et hugg kan treffe (treffsoner).
@export_flags_3d_physics var hurtbox_mask := 4
## Hva det fysiske sverdet stopper mot ved rolige bevegelser
## (verden + treffsoner + løse ting).
@export_flags_3d_physics var block_mask := 13
## Hva sverdet stopper mot midt i et hugg (bare bakken).
@export_flags_3d_physics var swing_mask := 1
## Sverdets vekt i kg. Tyngre sverd dytter hardere.
@export var blade_mass := 2.0
## Maks fart det fysiske sverdet kan bevege seg med (m/s).
@export var max_blade_speed := 45.0

## Skulderens plassering i forhold til spilleren (høyre skulder).
## Settes automatisk fra heltemodellen når den finnes.
@export var shoulder := Vector3(0.17, 1.38, 0.0)
## Hvor langt hånden er fra skulderen når armen er bøyd (midt foran) og strukket.
@export var reach_bent := 0.34
@export var reach_straight := 0.45
## Hvor langt armen kan svinge til høyre/venstre og opp/ned (grader).
@export var arm_right_deg := 60.0
@export var arm_left_deg := 45.0
@export var arm_up_deg := 60.0
@export var arm_down_deg := 50.0
## Hvor langt under bladets feste hånden holder rundt grepet (meter).
@export var grip_offset := 0.07
## Hvor mye overkroppen vrir seg med sverdet (grader).
@export var torso_twist_deg := 30.0

## Faste stillinger (stances) sverdet glir mot når musen er i ro.
## x: venstre(-)/høyre(+), y: ned(-)/opp(+).
const STANCES := {
	"Midtre vakt": Vector2(0.15, 0.0),
	"Høy vakt": Vector2(0.25, 0.9),
	"Venstre vakt": Vector2(-0.75, 0.35),
	"Høyre vakt": Vector2(0.85, 0.35),
	"Lav vakt": Vector2(0.3, -0.75),
}
const BLADE_SAMPLES := 6

var input_enabled := false
## Sant mens venstre museknapp holdes inne (angrepsmodus).
var attack_held := false
## Stillingen sverdet hviler i når du ikke er i angrepsmodus.
@export var rest_aim := Vector2(0.45, -0.25)
var aim := Vector2(0.15, 0.0)
## Farten til sverdspissen slik du styrer den (m/s).
var tip_speed := 0.0
var swinging := false
var current_stance := "Midtre vakt"
var is_blocked := false

## Det fysiske sverdet. Det prøver hele tiden å følge hånden, men fysikken
## stopper det mot ting og lar det gli langs overflater og dytte løse ting.
var blade: RigidBody3D

var _hand := Vector2(0.15, 0.0)
var _idle := 0.0
var _mouse_moved := false
var _target := Transform3D.IDENTITY
var _prev_rig_xf := Transform3D.IDENTITY
var _prev_target_tip := Vector3.ZERO
var _prev_target_hand := Vector3.ZERO
var _prev_global := PackedVector3Array()
var _hit_this_swing := {}
var _edge_dir := Vector3.RIGHT
var _peak_speed := 0.0

var _trail_mesh: ImmediateMesh
var _trail_pts: Array = []  # par av (rot, spiss) i verdens-koordinater
const TRAIL_LEN := 16

@onready var sword: Node3D = $Sword
@onready var arm: MeshInstance3D = $Arm


func _ready() -> void:
	_create_blade_body()
	_create_trail()
	_build_sword_visual()
	_update_target(0.0)
	reset_blade()


## Flytter det fysiske sverdet rett til hånden (brukes ved start og teleport).
func reset_blade() -> void:
	blade.global_transform = global_transform * _target
	blade.linear_velocity = Vector3.ZERO
	blade.angular_velocity = Vector3.ZERO
	blade.reset_physics_interpolation()
	_prev_rig_xf = global_transform
	_trail_pts.clear()
	_prev_global = _blade_points_global()
	_prev_target_tip = _target_tip()
	_prev_target_hand = _target.origin


func _input(event: InputEvent) -> void:
	if not input_enabled:
		attack_held = false
		return
	# Venstre museknapp holdt inne = angrepsmodus: musen styrer sverdet.
	# Ellers styrer musen bare kameraet, og sverdet hviler i vaktstilling.
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		attack_held = event.pressed
		_mouse_moved = true
	if event is InputEventMouseMotion and attack_held:
		var rel: Vector2 = event.screen_relative
		var share := Vector2.ZERO
		var p := get_parent()
		if p and p.has_method("camera_share_for"):
			share = p.camera_share_for(rel)
		aim += Vector2(rel.x * (1.0 - share.x), -rel.y * (1.0 - share.y)) * mouse_sensitivity
		aim = aim.limit_length(1.0)
		_mouse_moved = true


func _physics_process(delta: float) -> void:
	_update_stance(delta)
	_hand = _hand.lerp(aim, 1.0 - exp(-follow_sharpness * delta))
	_update_target(delta)

	# Farten måles på der du STYRER sverdet, i spillerens eget rom,
	# så gange og snuing ikke teller som hugg.
	var target_tip := _target_tip()
	tip_speed = (target_tip - _prev_target_tip).length() / maxf(delta, 0.0001)
	_prev_target_tip = target_tip

	if not swinging and tip_speed > swing_speed_threshold:
		swinging = true
		_hit_this_swing.clear()
		_peak_speed = tip_speed
		blade.collision_mask = swing_mask
		swing_started.emit()
	elif swinging and tip_speed < swing_speed_threshold * 0.6:
		swinging = false
		blade.collision_mask = block_mask
		swing_ended.emit()

	_drive_blade(delta)

	var global_pts := _blade_points_global()
	_update_trail(global_pts)
	if swinging:
		_peak_speed = maxf(_peak_speed, tip_speed)
		_sweep(_prev_global, global_pts)
	else:
		_handle_contacts()
	_prev_global = global_pts
	_update_arm()


## Skade for en gitt sverdfart. Under terskelen gir det ingen skade.
func damage_for_speed(speed: float) -> float:
	if speed < swing_speed_threshold:
		return 0.0
	var t := clampf((speed - swing_speed_threshold) / maxf(max_swing_speed - swing_speed_threshold, 0.01), 0.0, 1.0)
	return lerpf(min_damage, max_damage, t)


func _update_stance(delta: float) -> void:
	if _mouse_moved:
		_idle = 0.0
		_mouse_moved = false
	else:
		_idle += delta
	var best := ""
	var best_d := INF
	for s_name in STANCES:
		var d: float = aim.distance_to(STANCES[s_name])
		if d < best_d:
			best_d = d
			best = s_name
	current_stance = best
	if not attack_held:
		# Utenfor angrepsmodus senkes sverdet rolig til hvilestilling.
		current_stance = "Hviler"
		if not is_blocked:
			aim = aim.lerp(rest_aim, 1.0 - exp(-5.0 * delta))
	elif _idle > stance_idle_time and not is_blocked:
		aim = aim.lerp(STANCES[best], 1.0 - exp(-stance_pull * delta))


## Hvor mye overkroppen er vridd (radianer, positiv = mot venstre) for et sikte.
func torso_twist_for(h: Vector2) -> float:
	return -deg_to_rad(torso_twist_deg) * clampf(h.x, -1.0, 1.0)


## Overkroppens vridning akkurat nå (brukes av figuren).
func torso_twist() -> float:
	return torso_twist_for(_hand)


## Hånden beveger seg på en kuleflate rundt skulderen, så armen alltid rekker
## fram. Overkroppen vrir seg med, og det flytter skulderen litt.
func _hand_position(h: Vector2) -> Vector3:
	var sh := Basis(Vector3.UP, torso_twist_for(h)) * Vector3(shoulder.x, 0.0, shoulder.z) + Vector3(0.0, shoulder.y, 0.0)
	var side := deg_to_rad((arm_right_deg if h.x >= 0.0 else arm_left_deg) + torso_twist_deg) * h.x
	var up := deg_to_rad(arm_up_deg if h.y >= 0.0 else arm_down_deg) * h.y
	var radius := lerpf(reach_bent, reach_straight, clampf(h.length(), 0.0, 1.0))
	var dir := Vector3(sin(side) * cos(up), sin(up), -cos(side) * cos(up))
	return sh + dir * radius


## Omtrent hvilket sikte som gir en bestemt håndposisjon (motsatt av _hand_position).
func _aim_for_hand(pos: Vector3) -> Vector2:
	var d := pos - shoulder
	var side := atan2(d.x, -d.z)
	var up := asin(clampf(d.y / maxf(d.length(), 0.001), -1.0, 1.0))
	return Vector2(
		side / deg_to_rad((arm_right_deg if side >= 0.0 else arm_left_deg) + torso_twist_deg),
		up / deg_to_rad(arm_up_deg if up >= 0.0 else arm_down_deg))


## Regner ut hvor sverdet SKAL være (i spillerens rom), ut fra siktet.
func _update_target(delta: float) -> void:
	var hand := _hand_position(_hand)
	# Bladet peker bort fra brystet, gjennom hånden, litt oppover.
	# Bladet peker litt innover, så spissen havner midt foran deg når siktet er i midten.
	var pivot := Vector3(shoulder.x * 1.6, shoulder.y - 0.18, 0.3)
	var blade_dir := ((hand - pivot).normalized() + Vector3.UP * 0.12).normalized()

	# Eggen vendes i bevegelsesretningen, så sverdet "skjærer" riktig vei.
	if delta > 0.0:
		var motion := hand - _prev_target_hand
		motion -= blade_dir * motion.dot(blade_dir)
		if motion.length() > 0.002:
			_edge_dir = _edge_dir.slerp(motion.normalized(), 1.0 - exp(-12.0 * delta))
	_prev_target_hand = hand
	var x := _edge_dir - blade_dir * _edge_dir.dot(blade_dir)
	if x.length() < 0.01:
		x = Vector3.RIGHT - blade_dir * blade_dir.x
	x = x.normalized()
	var z := x.cross(blade_dir).normalized()
	_target = Transform3D(Basis(x, blade_dir, z), hand)
	sword.transform = _target


## Der du styrer sverdspissen, i verdens-koordinater (brukes av siktet på skjermen).
func target_tip_global() -> Vector3:
	return global_transform * _target_tip()


func _target_tip() -> Vector3:
	return _target.origin + _target.basis.y * blade_length


## Styrer det fysiske sverdet mot målet ved å sette farten hvert fysikk-steg.
## Fysikkmotoren tar seg av kollisjoner: sverdet stopper, glir og dytter.
func _drive_blade(delta: float) -> void:
	var goal := global_transform * _target
	# Har sverdet havnet langt unna (f.eks. spilleren ble flyttet), hent det rett tilbake.
	if blade.global_position.distance_to(goal.origin) > 1.5:
		reset_blade()
	var cur := blade.global_transform
	# Sverdet bæres med av kroppen: når du går eller snur deg, får sverdet samme
	# bevegelse "gratis", og henger ikke etter.
	var carry := global_transform * _prev_rig_xf.affine_inverse()
	_prev_rig_xf = global_transform
	var carry_lin := (carry * cur.origin - cur.origin) / delta
	var carry_q := carry.basis.orthonormalized().get_rotation_quaternion()
	var carry_angle := carry_q.get_angle()
	if carry_angle > PI:
		carry_angle -= TAU
	var carry_ang := (carry_q.get_axis() * carry_angle / delta) if absf(carry_angle) > 0.00001 else Vector3.ZERO
	# Utenfor hugg tar sverdet igjen hånden rolig (ikke med et rykk) når det slipper.
	var speed_cap := max_blade_speed if swinging else clampf(tip_speed * 1.5 + 2.5, 2.5, max_blade_speed)
	var gain := 1.0 if swinging else 0.6
	blade.linear_velocity = carry_lin + ((goal.origin - cur.origin) * gain / delta).limit_length(speed_cap)
	var q := (goal.basis.orthonormalized() * cur.basis.orthonormalized().inverse()).get_rotation_quaternion()
	var angle := q.get_angle()
	if angle > PI:
		angle -= TAU
	var axis := q.get_axis() if absf(angle) > 0.0001 else Vector3.UP
	var ang_cap := 60.0 if swinging else clampf(tip_speed * 2.0 + 4.0, 4.0, 60.0)
	blade.angular_velocity = carry_ang + (axis * angle * gain / delta).limit_length(ang_cap)

	# Hvor langt det fysiske sverdet henger etter der du styrer det.
	var lag := (goal.origin - cur.origin).length()
	var tip_lag := ((goal.origin + goal.basis.y * blade_length) - (cur.origin + cur.basis.y * blade_length)).length()
	is_blocked = not swinging and (lag > 0.04 or tip_lag > 0.08)

	# "Bånd" mellom mus og sverd: når sverdet står fast, kan ikke siktet dra
	# langt av gårde, ellers ville sverdet smelle gjennom når det slipper.
	if is_blocked and lag > 0.05:
		var actual := to_local(cur.origin)
		var actual_aim := _aim_for_hand(actual)
		aim = (actual_aim + (aim - actual_aim).limit_length(0.06)).limit_length(1.0)


func _handle_contacts() -> void:
	if not is_blocked:
		return
	var goal_tip := global_transform * _target_tip()
	var cur_tip := blade.global_transform.origin + blade.global_transform.basis.y * blade_length
	var dir := (goal_tip - cur_tip)
	var force := clampf(dir.length() * 300.0, 5.0, 60.0)
	for body in blade.get_colliding_bodies():
		var info := {"point": cur_tip, "direction": dir.normalized(), "force": force, "collider": body}
		if body.has_method("push"):
			body.push(info)
		blocked.emit(info)


func _update_arm() -> void:
	# Armen er en enkel sylinder fra skulder til der det fysiske sverdet er.
	var hand := to_local(blade.global_transform.origin)
	var arm_vec := hand - shoulder
	var arm_len := arm_vec.length()
	var up := arm_vec / maxf(arm_len, 0.001)
	var side := up.cross(Vector3.FORWARD)
	if side.length() < 0.01:
		side = up.cross(Vector3.RIGHT)
	side = side.normalized()
	arm.transform = Transform3D(Basis(side, up * arm_len, side.cross(up)), shoulder + arm_vec * 0.5)


func _blade_points_global() -> PackedVector3Array:
	var t := blade.global_transform
	var pts := PackedVector3Array()
	var base := t.origin + t.basis.y * 0.15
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
		_trail_pts.append([pts[2], pts[-1]])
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
		var col := Color(1.0, 0.95, 0.85, a * a * 0.55)
		_trail_mesh.surface_set_color(col)
		_trail_mesh.surface_add_vertex(_trail_pts[i][0])
		_trail_mesh.surface_set_color(col)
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
	blade.max_contacts_reported = 4
	var pm := PhysicsMaterial.new()
	pm.friction = 0.15
	blade.physics_material_override = pm
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.07, blade_length - 0.12, 0.03)
	shape.shape = box
	shape.position = Vector3(0, 0.12 + (blade_length - 0.12) / 2.0, 0)
	blade.add_child(shape)
	add_child(blade)


func _sweep(from_pts: PackedVector3Array, to_pts: PackedVector3Array) -> void:
	var space := get_world_3d().direct_space_state
	var owner_body := get_parent() as CollisionObject3D
	for i in to_pts.size():
		var query := PhysicsRayQueryParameters3D.create(from_pts[i], to_pts[i], hurtbox_mask)
		query.collide_with_areas = true
		query.hit_from_inside = true
		if owner_body:
			query.exclude = [owner_body.get_rid()]
		var res := space.intersect_ray(query)
		if res.is_empty():
			continue
		var collider: Object = res.collider
		var id := collider.get_instance_id()
		if _hit_this_swing.has(id):
			continue
		_hit_this_swing[id] = true
		var along := float(i) / float(to_pts.size() - 1)
		var info := {
			"point": res.position,
			"normal": res.normal,
			"direction": (to_pts[i] - from_pts[i]).normalized(),
			"blade_axis": blade.global_transform.basis.y,
			"speed": tip_speed,
			# Treff nær spissen gir litt mer skade enn treff nær hjaltet.
			"damage": damage_for_speed(_peak_speed) * lerpf(0.7, 1.0, along),
			"collider": collider,
			"attacker": get_parent(),
		}
		if collider is RigidBody3D:
			# Løse ting får en kraftig dytt av et hugg.
			var body := collider as RigidBody3D
			body.apply_impulse(info.direction * info.damage * 0.08, res.position - body.global_position)
		var target: Object = collider
		if not target.has_method("take_hit") and collider is Node and (collider as Node).owner:
			target = (collider as Node).owner
		if target.has_method("take_hit"):
			target.take_hit(info)
		hit_landed.emit(info)


func _build_sword_visual() -> void:
	# "Sword"-noden er bare et usynlig mål; selve sverdet henger på det fysiske bladet.
	for c in sword.get_children():
		c.queue_free()
	if ResourceLoader.exists(SWORD_MODEL_PATH):
		var scene := load(SWORD_MODEL_PATH) as PackedScene
		if scene:
			var model := scene.instantiate() as Node3D
			blade.add_child(model)
			_fit_model_to_blade(model)
			return
	_build_placeholder_sword()


## Skalerer og snur en importert sverdmodell så den lengste aksen blir bladet,
## og håndtaket havner i hånden.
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
	var total_len := blade_length + 0.25
	var s := total_len / aabb.size[axis]
	model.transform = Transform3D(rot.scaled(Vector3.ONE * s), Vector3.ZERO)
	var placed := _combined_aabb(model, model.transform)
	# Anta at håndtaket er i den nedre enden (Gemini-bildet viser sverdet med spissen opp).
	model.position -= Vector3(placed.get_center().x, placed.position.y + 0.25, placed.get_center().z)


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

	_add_box("Blad", Vector3(0.07, blade_length - 0.12, 0.015), Vector3(0, 0.12 + (blade_length - 0.12) / 2.0, 0), steel)
	_add_box("Hjalt", Vector3(0.28, 0.04, 0.05), Vector3(0, 0.1, 0), gold)
	_add_box("Grep", Vector3(0.035, 0.2, 0.035), Vector3(0, -0.02, 0), leather)
	_add_box("Knapp", Vector3(0.06, 0.05, 0.06), Vector3(0, -0.14, 0), gold)


func _add_box(n: String, size: Vector3, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = n
	var box := BoxMesh.new()
	box.size = size
	box.material = mat
	mi.mesh = box
	mi.position = pos
	blade.add_child(mi)
