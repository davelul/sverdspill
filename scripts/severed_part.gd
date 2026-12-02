class_name SeveredPart
extends RigidBody3D
## En løs kroppsdel (arm, bein, hode eller overkropp) som faller til bakken
## med fysikk når den kappes av, og blir liggende en stund.

const MAX_PARTS := 20
const LIFETIME := 45.0
## Delene fra Meshy er litt sterkere i fargen enn selve goblinen; demp dem litt.
const PART_TINT := Color(0.82, 0.76, 0.78)

static var _all: Array = []
static var _scene_cache := {}

## Retningen fra kuttflaten og utover langs delen (i delens eget rom).
var along := Vector3.UP
var length := 0.5


## Laster modellene på forhånd, så spillet ikke hakker første gang noe kappes av.
static func preload_model(path: String) -> void:
	if not _scene_cache.has(path) and ResourceLoader.exists(path):
		_scene_cache[path] = load(path)


## En kopi av bare utseendet til en modell (brukes til å varme opp grafikken).
static func visual_copy(path: String, tint: Color) -> Node3D:
	preload_model(path)
	var scene := _scene_cache.get(path) as PackedScene
	if scene == null:
		return null
	var model := scene.instantiate() as Node3D
	make_matte(model, tint)
	return model


## Lager en løs del.
##  path:   modellfilen (.glb)
##  axis:   hvilken akse i modellfila som går fra kuttflaten og utover:
##          "x" eller "z" for armer og bein, "" for hode/overkropp (står rett opp)
##  size:   hvor lang delen skal være i spillet (meter, lengste side)
##  radius: tykkelsen på kollisjonsformen (armer og bein)
##  box:    størrelsen på kollisjonsformen (hode og overkropp)
static func create(path: String, axis: String, size: float, radius: float, box_size: Vector3 = Vector3.ZERO) -> SeveredPart:
	var part := SeveredPart.new()
	part.length = size
	part.collision_layer = 8
	part.collision_mask = 1 | 8 | 16
	part.mass = 1.5
	part.angular_damp = 1.5
	part.linear_damp = 0.2
	var pm := PhysicsMaterial.new()
	pm.friction = 0.9
	pm.bounce = 0.15
	part.physics_material_override = pm

	var shape := CollisionShape3D.new()
	if axis == "":
		var box := BoxShape3D.new()
		box.size = box_size if box_size != Vector3.ZERO else Vector3(radius * 2.0, size * 0.8, radius * 1.6)
		shape.shape = box
	else:
		var cap := CapsuleShape3D.new()
		cap.radius = radius
		cap.height = maxf(size, radius * 2.0)
		shape.shape = cap
	part.add_child(shape)

	preload_model(path)
	var scene := _scene_cache.get(path) as PackedScene
	if scene:
		var model := scene.instantiate() as Node3D
		var rot := Basis.IDENTITY
		if axis == "x":
			rot = Basis(Vector3(0, 0, 1), PI / 2.0)
		elif axis == "z":
			rot = Basis(Vector3(1, 0, 0), -PI / 2.0)
		var aabb := _model_aabb(model, Transform3D.IDENTITY)
		var longest := maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z))
		var s := size / maxf(longest, 0.001)
		var basis := rot.scaled(Vector3.ONE * s)
		model.transform = Transform3D(basis, -(basis * aabb.get_center()))
		make_matte(model, PART_TINT)
		part.add_child(model)
	else:
		# Reserve hvis modellen mangler: en enkel grønn klump.
		var mi := MeshInstance3D.new()
		var mesh := CapsuleMesh.new()
		mesh.radius = radius
		mesh.height = maxf(size, radius * 2.0)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.4, 0.55, 0.2)
		mesh.material = mat
		mi.mesh = mesh
		part.add_child(mi)
	return part


## Slipper delen løs i verden med fart og spinn, og lar den blø litt.
func launch(root: Node, xform: Transform3D, vel: Vector3, cut_end_local: Vector3) -> void:
	root.add_child(self)
	global_transform = xform
	reset_physics_interpolation()
	linear_velocity = vel
	angular_velocity = Vector3(randf_range(-5, 5), randf_range(-3, 3), randf_range(-5, 5))
	Blood.drip(self, cut_end_local, 2.5, 14.0, 0.8)
	_all.append(self)
	while _all.size() > MAX_PARTS:
		var old = _all.pop_front()
		if is_instance_valid(old):
			old.queue_free()
	var tw := create_tween()
	tw.tween_interval(LIFETIME)
	tw.tween_property(self, "scale", Vector3.ONE * 0.01, 1.0)
	tw.tween_callback(queue_free)


static var _matte_cache := {}


## Gjør materialene på en modell matte (Meshy-modeller blir ofte blanke og
## bleke i sollys), og legger eventuelt på en fargetone.
static func make_matte(node: Node, tint: Color) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		for i in mi.get_surface_override_material_count():
			var src := mi.get_active_material(i) as BaseMaterial3D
			if src == null:
				continue
			var key := "%d_%s" % [src.get_instance_id(), tint.to_html()]
			if not _matte_cache.has(key):
				var mat := src.duplicate() as BaseMaterial3D
				mat.roughness_texture = null
				mat.roughness = 0.92
				mat.metallic_texture = null
				mat.metallic = 0.0
				mat.metallic_specular = 0.25
				mat.albedo_color = tint
				_matte_cache[key] = mat
			mi.set_surface_override_material(i, _matte_cache[key])
	for c in node.get_children():
		make_matte(c, tint)


## Fjerner alle løse deler (brukes når spillet starter på nytt).
static func clear_all() -> void:
	for p in _all:
		if is_instance_valid(p):
			p.queue_free()
	_all.clear()


static func count() -> int:
	var n := 0
	for p in _all:
		if is_instance_valid(p) and not p.is_queued_for_deletion():
			n += 1
	return n


static func _model_aabb(node: Node, xform: Transform3D) -> AABB:
	var result := AABB()
	var first := true
	if node is VisualInstance3D:
		result = xform * (node as VisualInstance3D).get_aabb()
		first = false
	for c in node.get_children():
		if c is Node3D:
			var child := _model_aabb(c, xform * (c as Node3D).transform)
			if child.size != Vector3.ZERO:
				result = child if first else result.merge(child)
				first = false
	return result
