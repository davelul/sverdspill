class_name Blood
extends RefCounted
## Blod og sår: blodsprut ved treff, drypp fra sår som blør, flekker på bakken
## og selve kutt-merket på monsteret.
##
## Alt lages med enkle former og vanlige materialer, så det fungerer likt på
## PC og i nettleser (Compatibility-rendereren har ikke "Decal").

const MAX_SPLATS := 70

static var _drop_mesh: Mesh
static var _drop_mat: StandardMaterial3D
static var _splat_mesh: Mesh
static var _splat_mat: StandardMaterial3D
static var _gash_mesh: Mesh
static var _gash_dark: StandardMaterial3D
static var _gash_bright: StandardMaterial3D
static var _bone_mat: StandardMaterial3D
static var _flesh: StandardMaterial3D
static var _splats: Array = []


static func _setup() -> void:
	if _drop_mesh != null:
		return
	_drop_mat = StandardMaterial3D.new()
	_drop_mat.albedo_color = Color(0.62, 0.03, 0.03)
	_drop_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var drop := SphereMesh.new()
	drop.radius = 0.5
	drop.height = 1.0
	drop.radial_segments = 6
	drop.rings = 3
	drop.material = _drop_mat
	_drop_mesh = drop

	_splat_mat = StandardMaterial3D.new()
	_splat_mat.albedo_color = Color(0.42, 0.02, 0.02)
	_splat_mat.roughness = 0.35
	var splat := CylinderMesh.new()
	splat.top_radius = 0.5
	splat.bottom_radius = 0.5
	splat.height = 0.004
	splat.radial_segments = 20
	splat.rings = 1
	splat.material = _splat_mat
	_splat_mesh = splat

	_gash_dark = StandardMaterial3D.new()
	_gash_dark.albedo_color = Color(0.28, 0.01, 0.02)
	_gash_dark.roughness = 0.4
	_gash_bright = StandardMaterial3D.new()
	_gash_bright.albedo_color = Color(0.78, 0.05, 0.05)
	_gash_bright.roughness = 0.25
	_flesh = StandardMaterial3D.new()
	_flesh.albedo_color = Color(0.5, 0.04, 0.04)
	_flesh.roughness = 0.7
	_bone_mat = StandardMaterial3D.new()
	_bone_mat.albedo_color = Color(0.92, 0.88, 0.78)
	var gash := SphereMesh.new()
	gash.radius = 0.5
	gash.height = 1.0
	gash.radial_segments = 10
	gash.rings = 5
	_gash_mesh = gash


## Blodsprut: en kort byge med dråper som flyr i hoggretningen og faller ned.
## Lager også noen flekker på bakken der dråpene lander.
static func spray(root: Node, pos: Vector3, dir: Vector3, amount: int = 14, speed: float = 3.5) -> CPUParticles3D:
	_setup()
	var p := _particles(amount)
	p.one_shot = true
	p.explosiveness = 0.92
	p.lifetime = 0.75
	p.spread = 28.0
	p.initial_velocity_min = speed * 0.45
	p.initial_velocity_max = speed
	var d := dir.normalized() if dir.length() > 0.01 else Vector3.UP
	p.direction = (d + Vector3.UP * 0.35).normalized()
	root.add_child(p)
	p.global_position = pos
	p.emitting = true
	var tw := p.create_tween()
	tw.tween_interval(1.6)
	tw.tween_callback(p.queue_free)
	# Flekker på bakken litt bortenfor, der dråpene lander.
	var count := clampi(amount / 5, 1, 4)
	for i in count:
		var reach := randf_range(0.25, 0.9) * clampf(speed / 3.5, 0.5, 1.6)
		var spot := pos + Vector3(d.x, 0.0, d.z) * reach + Vector3(randf_range(-0.25, 0.25), 0.0, randf_range(-0.25, 0.25))
		splat(root, spot, randf_range(0.05, 0.13), randf_range(0.3, 0.55))
	return p


## Drypp: en svak, jevn strøm av dråper fra et sår eller en stump.
static func drip(parent: Node3D, local_pos: Vector3, seconds: float, per_second: float = 8.0, speed: float = 0.6) -> CPUParticles3D:
	_setup()
	var p := _particles(maxi(int(per_second * 0.7), 2))
	p.lifetime = 0.7
	p.spread = 35.0
	p.initial_velocity_min = speed * 0.3
	p.initial_velocity_max = speed
	p.direction = Vector3.UP
	p.local_coords = false
	parent.add_child(p)
	p.position = local_pos
	p.emitting = true
	if seconds > 0.0:
		var tw := p.create_tween()
		tw.tween_interval(seconds)
		tw.tween_callback(p.set_emitting.bind(false))
		tw.tween_interval(1.0)
		tw.tween_callback(p.queue_free)
	return p


static func _particles(amount: int) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = amount
	p.mesh = _drop_mesh
	p.gravity = Vector3(0, -9.8, 0)
	p.scale_amount_min = 0.018
	p.scale_amount_max = 0.045
	p.emitting = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	return p


## En blodflekk på bakken rett under punktet (hvis det er bakke der).
static func splat(root: Node, pos: Vector3, radius: float, delay: float = 0.0) -> void:
	_setup()
	if not (root is Node3D):
		return
	var space := (root as Node3D).get_world_3d().direct_space_state
	if space == null:
		return
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 0.3, pos + Vector3.DOWN * 3.0, 1)
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return
	var mi := MeshInstance3D.new()
	mi.mesh = _splat_mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	root.add_child(mi)
	var n: Vector3 = hit.normal
	var x := n.cross(Vector3.FORWARD)
	if x.length() < 0.01:
		x = n.cross(Vector3.RIGHT)
	x = x.normalized().rotated(n, randf() * TAU)
	var z := x.cross(n).normalized()
	var stretch := randf_range(0.7, 1.4)
	var full := Basis(x * radius * 2.0 * stretch, n, z * radius * 2.0 / stretch)
	# Litt ulik høyde på hver flekk, så de ikke flimrer når de overlapper.
	mi.global_transform = Transform3D(full, (hit.position as Vector3) + n * randf_range(0.004, 0.014))
	# Flekken vokser fram når dråpene lander.
	var full_scale := mi.scale
	mi.scale = full_scale * Vector3(0.01, 1.0, 0.01)
	var tw := mi.create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
	tw.tween_property(mi, "scale", full_scale, 0.25)
	_splats.append(mi)
	while _splats.size() > MAX_SPLATS:
		var old = _splats.pop_front()
		if is_instance_valid(old):
			old.queue_free()


## Fjerner alle blodflekker (brukes når spillet starter på nytt).
static func clear_splats() -> void:
	for s in _splats:
		if is_instance_valid(s):
			s.queue_free()
	_splats.clear()


## Kutt-merket: et avlangt, mørkerødt sår som ligger nøyaktig der sverdet traff,
## i samme retning som hugget. Formen stikker litt inn i kroppen, så såret
## synes selv om treffpunktet ligger litt over eller under huden.
static func gash(parent: Node3D, point: Vector3, normal: Vector3, cut_dir: Vector3, length: float) -> Node3D:
	_setup()
	var n := normal.normalized() if normal.length() > 0.01 else Vector3.UP
	var cut := cut_dir - n * n.dot(cut_dir)
	if cut.length() < 0.05:
		cut = n.cross(Vector3.UP)
		if cut.length() < 0.05:
			cut = n.cross(Vector3.RIGHT)
	cut = cut.normalized()
	var side := n.cross(cut).normalized()
	var node := Node3D.new()
	parent.add_child(node)
	node.global_transform = Transform3D(Basis(cut, n, side), point)
	var outer := MeshInstance3D.new()
	outer.mesh = _gash_mesh
	outer.material_override = _gash_dark
	outer.scale = Vector3(length, 0.075, 0.034)
	outer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(outer)
	var inner := MeshInstance3D.new()
	inner.mesh = _gash_mesh
	inner.material_override = _gash_bright
	inner.scale = Vector3(length * 0.8, 0.085, 0.014)
	inner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(inner)
	return node


## Kutt-flaten på en stump: rødt kjøtt med en beinpipe i midten.
## "along" er retningen ut av stumpen (i parent sitt rom).
static func stump(parent: Node3D, local_pos: Vector3, along: Vector3, radius: float) -> Node3D:
	_setup()
	var y := along.normalized() if along.length() > 0.01 else Vector3.UP
	var x := y.cross(Vector3.FORWARD)
	if x.length() < 0.01:
		x = y.cross(Vector3.RIGHT)
	x = x.normalized()
	var node := Node3D.new()
	parent.add_child(node)
	node.transform = Transform3D(Basis(x, y, x.cross(y)), local_pos)
	var flesh := MeshInstance3D.new()
	flesh.mesh = _gash_mesh
	flesh.material_override = _flesh
	flesh.scale = Vector3(radius * 2.0, radius * 0.55, radius * 2.0)
	flesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(flesh)
	var rim := MeshInstance3D.new()
	rim.mesh = _gash_mesh
	rim.material_override = _gash_dark
	rim.scale = Vector3(radius * 2.2, radius * 0.5, radius * 2.2)
	rim.position = Vector3(0, -radius * 0.12, 0)
	rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(rim)
	var bone := MeshInstance3D.new()
	bone.mesh = _gash_mesh
	bone.material_override = _bone_mat
	bone.scale = Vector3(radius * 0.6, radius * 0.5, radius * 0.6)
	bone.position = Vector3(0, radius * 0.14, 0)
	bone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(bone)
	return node


## Tall som flyr opp fra treffpunktet og viser skaden.
static func number(root: Node, pos: Vector3, text: String, hard: bool) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font_size = 96 if hard else 64
	label.modulate = Color(1, 0.3, 0.2) if hard else Color(1, 0.9, 0.4)
	label.outline_size = 16
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.pixel_size = 0.004
	label.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	root.add_child(label)
	label.global_position = pos + Vector3.UP * 0.2
	var tw := label.create_tween().set_parallel()
	tw.tween_property(label, "global_position", label.global_position + Vector3.UP * 0.8, 1.0)
	tw.tween_property(label, "modulate:a", 0.0, 1.0).set_delay(0.4)
	tw.chain().tween_callback(label.queue_free)
	return label


## Tegner alle blod-effektene én gang, bitte små, så grafikk-programmene
## (shaderne) er klare før første hugg og spillet ikke hakker.
static func warm_up(holder: Node3D) -> void:
	_setup()
	var i := 0
	for mat in [_drop_mat, _splat_mat, _gash_dark, _gash_bright, _flesh, _bone_mat]:
		var mi := MeshInstance3D.new()
		mi.mesh = _gash_mesh
		mi.material_override = mat
		mi.position = Vector3(i * 1.2, 0, 0)
		holder.add_child(mi)
		i += 1
	var p := _particles(4)
	p.lifetime = 0.3
	p.gravity = Vector3.ZERO
	p.initial_velocity_max = 0.0
	p.local_coords = true
	holder.add_child(p)
	p.emitting = true
