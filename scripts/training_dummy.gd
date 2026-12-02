class_name TrainingDummy
extends StaticBody3D
## Treningsdukke som tar imot hugg, viser skadetall og markerer treffpunktet.

signal hit_registered(info: Dictionary)

const HARD_HIT := 25.0

var total_damage := 0.0
var hit_count := 0
var last_hit: Dictionary = {}

@onready var visual: Node3D = $Visual


func take_hit(info: Dictionary) -> void:
	hit_count += 1
	total_damage += info.damage
	last_hit = info
	_spawn_marker(info)
	_spawn_number(info)
	_wobble(info.direction, info.damage)
	hit_registered.emit(info)


## Kalles når sverdet presses rolig mot dukka (ingen skade, bare en dytt).
var push_count := 0


func push(info: Dictionary) -> void:
	push_count += 1
	var local_dir := global_transform.basis.inverse() * (info.direction as Vector3)
	var lean := Vector3(local_dir.z, 0, -local_dir.x) * clampf(info.force * 0.0025, 0.02, 0.15)
	visual.rotation = visual.rotation.lerp(lean, 0.3)
	if _settle_tween:
		_settle_tween.kill()
	_settle_tween = visual.create_tween()
	_settle_tween.tween_interval(0.1)
	_settle_tween.tween_property(visual, "rotation", Vector3.ZERO, 0.4)


var _settle_tween: Tween


func reset_stats() -> void:
	total_damage = 0.0
	hit_count = 0
	last_hit = {}


## Lager effektene én gang (nesten usynlig) så shaderne er klare før første hugg.
func warm_up(info: Dictionary) -> void:
	var nodes := [_spawn_marker(info), _spawn_number(info)]
	for n in nodes:
		n.scale = Vector3.ONE * 0.01
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	for n in nodes:
		if is_instance_valid(n):
			n.queue_free()


func _spawn_marker(info: Dictionary) -> Node3D:
	# En liten rød skive som ligger flatt på overflaten der sverdet traff,
	# strukket i hoggretningen. (Forsmak på sår-systemet i Milepæl 3.)
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.5
	mesh.bottom_radius = 0.5
	mesh.height = 0.01
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.8, 0.05, 0.05)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mesh.material = mat
	mi.mesh = mesh
	add_child(mi)
	var n: Vector3 = info.normal
	var cut: Vector3 = info.direction - n * n.dot(info.direction)
	if cut.length() < 0.01:
		cut = n.cross(Vector3.UP)
	cut = cut.normalized()
	var side := n.cross(cut).normalized()
	var length := clampf(0.06 + info.damage * 0.004, 0.06, 0.25)
	mi.global_transform = Transform3D(Basis(cut * length, n, side * 0.025), info.point + n * 0.006)
	var tw := mi.create_tween()
	tw.tween_interval(2.5)
	tw.tween_property(mat, "albedo_color:a", 0.0, 1.0)
	tw.tween_callback(mi.queue_free)
	return mi


func _spawn_number(info: Dictionary) -> Node3D:
	var label := Label3D.new()
	var hard: bool = info.damage >= HARD_HIT
	label.text = ("%d!" if hard else "%d") % roundi(info.damage)
	label.font_size = 96 if hard else 64
	label.modulate = Color(1, 0.3, 0.2) if hard else Color(1, 0.9, 0.4)
	label.outline_size = 16
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.pixel_size = 0.004
	var scene := get_tree().current_scene
	(scene if scene else get_parent()).add_child(label)
	label.global_position = info.point + Vector3.UP * 0.2
	var tw := label.create_tween().set_parallel()
	tw.tween_property(label, "global_position", label.global_position + Vector3.UP * 0.8, 1.0)
	tw.tween_property(label, "modulate:a", 0.0, 1.0).set_delay(0.4)
	tw.chain().tween_callback(label.queue_free)
	return label


func _wobble(direction: Vector3, damage: float) -> void:
	var local_dir := global_transform.basis.inverse() * direction
	var amount := clampf(damage / 40.0, 0.1, 1.0) * 0.35
	var tilt := Vector3(local_dir.z, 0, -local_dir.x) * amount
	var tw := visual.create_tween()
	tw.tween_property(visual, "rotation", tilt, 0.06)
	tw.tween_property(visual, "rotation", -tilt * 0.4, 0.15)
	tw.tween_property(visual, "rotation", Vector3.ZERO, 0.25)
