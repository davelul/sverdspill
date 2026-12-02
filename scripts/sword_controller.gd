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

signal swing_started
signal swing_ended
signal hit_landed(info: Dictionary)
signal blocked(info: Dictionary)

const SWORD_MODEL_PATH := "res://assets/models/sverd_01.glb"

## Hvor langt siktet flytter seg per piksel musen beveger seg.
@export var mouse_sensitivity := 0.0035
## Hvor raskt hånden følger siktet (høyere = strammere).
@export var follow_sharpness := 18.0
## Fart (meter/sekund) sverdspissen må over for at det skal regnes som hugg.
@export var swing_speed_threshold := 6.0
## Fart som gir full skade.
@export var max_swing_speed := 18.0
@export var min_damage := 5.0
@export var max_damage := 40.0
## Hvor lenge musen må være i ro før sverdet glir mot nærmeste stilling.
@export var stance_idle_time := 0.25
@export var stance_pull := 3.0
@export var blade_length := 1.2
@export_flags_3d_physics var hurtbox_mask := 4
## Hva sverdet stopper mot når det IKKE hugges (verden + treffsoner).
@export_flags_3d_physics var block_mask := 5
## Hvor hardt sverdet dytter ting det presses mot (newton).
@export var push_strength := 60.0

## Skulderens plassering i forhold til spilleren (høyre skulder).
@export var shoulder := Vector3(0.28, 1.4, -0.05)
## Hvor langt fram hånden er når armen er midt foran.
@export var reach := 0.6
## Hvor langt hånden kan gå til sidene og opp/ned.
@export var range_x := 0.8
@export var range_y := 0.7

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
var aim := Vector2(0.15, 0.0)
var tip_speed := 0.0
var swinging := false
var current_stance := "Midtre vakt"
var last_damage_preview := 0.0

var _hand := Vector2(0.15, 0.0)
var _idle := 0.0
var _mouse_moved := false
var _prev_local := PackedVector3Array()
var _prev_global := PackedVector3Array()
var _hit_this_swing := {}
var _edge_dir := Vector3.RIGHT
var _peak_speed := 0.0
var is_blocked := false

@onready var sword: Node3D = $Sword
@onready var arm: MeshInstance3D = $Arm


func _ready() -> void:
	_build_sword_visual()
	_update_pose(0.0)
	_prev_local = _blade_points_local()
	_prev_global = _to_global(_prev_local)


func _input(event: InputEvent) -> void:
	if not input_enabled:
		return
	# Høyre museknapp holdt inne = snu kameraet i stedet for å flytte sverdet.
	if event is InputEventMouseMotion and not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		aim += Vector2(event.screen_relative.x, -event.screen_relative.y) * mouse_sensitivity
		aim = aim.limit_length(1.0)
		_mouse_moved = true


func _physics_process(delta: float) -> void:
	_update_stance(delta)
	var prev_hand := _hand
	var prev_xform := sword.transform
	_hand = _hand.lerp(aim, 1.0 - exp(-follow_sharpness * delta))
	_update_pose(delta)

	var local_pts := _blade_points_local()
	var global_pts := _to_global(local_pts)

	# Farten måles i spillerens eget rom, så gange og snuing ikke teller som hugg.
	tip_speed = (local_pts[-1] - _prev_local[-1]).length() / maxf(delta, 0.0001)
	last_damage_preview = damage_for_speed(tip_speed)

	# Rolig bevegelse inn i noe: sverdet stopper og dytter i stedet for å kutte.
	is_blocked = false
	if not swinging and tip_speed <= swing_speed_threshold:
		var block := _find_block(_prev_global, global_pts)
		if not block.is_empty():
			is_blocked = true
			_push(block, delta)
			_hand = prev_hand
			sword.transform = prev_xform
			_update_arm()
			# Siktet "presser" mot hindringen i stedet for å gå gjennom den.
			aim = _hand + (aim - _hand).limit_length(0.08)
			local_pts = _blade_points_local()
			global_pts = _to_global(local_pts)
			tip_speed = 0.0

	if not swinging and tip_speed > swing_speed_threshold:
		swinging = true
		_hit_this_swing.clear()
		_peak_speed = tip_speed
		swing_started.emit()
	elif swinging and tip_speed < swing_speed_threshold * 0.6:
		swinging = false
		swing_ended.emit()

	if swinging:
		_peak_speed = maxf(_peak_speed, tip_speed)
		_sweep(_prev_global, global_pts)

	_prev_local = local_pts
	_prev_global = global_pts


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
	if _idle > stance_idle_time:
		aim = aim.lerp(STANCES[best], 1.0 - exp(-stance_pull * delta))


func _hand_position() -> Vector3:
	var depth := reach + 0.15 * (1.0 - _hand.length())
	# Siktet midt på (x = 0) betyr hånden rett foran brystet, ikke foran skulderen.
	return Vector3(_hand.x * range_x, shoulder.y + _hand.y * range_y, shoulder.z - depth)


func _update_pose(delta: float) -> void:
	var hand := _hand_position()
	# Bladet peker bort fra brystet, gjennom hånden, litt oppover.
	var pivot := Vector3(0.0, 1.3, 0.35)
	var blade_dir := ((hand - pivot).normalized() + Vector3.UP * 0.12).normalized()

	# Eggen vendes i bevegelsesretningen, så sverdet "skjærer" riktig vei.
	if delta > 0.0 and _prev_local.size() > 0:
		var motion := hand - _prev_local[0]
		motion -= blade_dir * motion.dot(blade_dir)
		if motion.length() > 0.004:
			_edge_dir = _edge_dir.slerp(motion.normalized(), 1.0 - exp(-12.0 * delta))
	var x := _edge_dir - blade_dir * _edge_dir.dot(blade_dir)
	if x.length() < 0.01:
		x = Vector3.RIGHT - blade_dir * blade_dir.x
	x = x.normalized()
	var z := x.cross(blade_dir).normalized()
	sword.transform = Transform3D(Basis(x, blade_dir, z), hand)
	_update_arm()


func _update_arm() -> void:
	# Armen er en enkel sylinder fra skulder til hånd.
	var hand := sword.transform.origin
	var arm_vec := hand - shoulder
	var arm_len := arm_vec.length()
	var up := arm_vec / maxf(arm_len, 0.001)
	var side := up.cross(Vector3.FORWARD)
	if side.length() < 0.01:
		side = up.cross(Vector3.RIGHT)
	side = side.normalized()
	arm.transform = Transform3D(Basis(side, up * arm_len, side.cross(up)), shoulder + arm_vec * 0.5)


func _blade_points_local() -> PackedVector3Array:
	var pts := PackedVector3Array()
	var base := sword.transform.origin + sword.transform.basis.y * 0.15
	var tip := sword.transform.origin + sword.transform.basis.y * blade_length
	for i in BLADE_SAMPLES:
		pts.append(base.lerp(tip, float(i) / float(BLADE_SAMPLES - 1)))
	return pts


func _to_global(pts: PackedVector3Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	for p in pts:
		out.append(global_transform * p)
	return out


func _find_block(from_pts: PackedVector3Array, to_pts: PackedVector3Array) -> Dictionary:
	var space := get_world_3d().direct_space_state
	var owner_body := get_parent() as CollisionObject3D
	for i in to_pts.size():
		if from_pts[i].is_equal_approx(to_pts[i]):
			continue
		var query := PhysicsRayQueryParameters3D.create(from_pts[i], to_pts[i], block_mask)
		query.collide_with_areas = false
		query.hit_from_inside = false
		if owner_body:
			query.exclude = [owner_body.get_rid()]
		var res := space.intersect_ray(query)
		if not res.is_empty():
			res["direction"] = (to_pts[i] - from_pts[i]).normalized()
			res["move"] = (to_pts[i] - from_pts[i]).length()
			return res
	return {}


func _push(block: Dictionary, delta: float) -> void:
	var collider: Object = block.collider
	var dir: Vector3 = block.direction
	# Dyttekraften øker med hvor hardt du presser musen mot hindringen.
	var press := clampf((aim - _hand).length() / 0.08, 0.3, 1.0)
	var force := push_strength * press
	var info := {"point": block.position, "normal": block.normal, "direction": dir, "force": force, "collider": collider}
	if collider is RigidBody3D:
		var body := collider as RigidBody3D
		body.apply_impulse(dir * force * delta, block.position - body.global_position)
	elif collider.has_method("push"):
		collider.push(info)
	blocked.emit(info)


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
			"blade_axis": global_transform.basis * sword.transform.basis.y,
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
	for c in sword.get_children():
		c.queue_free()
	if ResourceLoader.exists(SWORD_MODEL_PATH):
		var scene := load(SWORD_MODEL_PATH) as PackedScene
		if scene:
			var model := scene.instantiate() as Node3D
			sword.add_child(model)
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
	sword.add_child(mi)
