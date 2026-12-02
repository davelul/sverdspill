class_name GoblinRagdoll
extends Node3D
## Ekte fysikk-ragdoll for døde goblins (Jolt-vennlig, 1:1 meter-skala).
##
## Bygger sammenkoblede RigidBody3D-kapsler + ConeTwistJoint3D-ledd for alle
## intakte kroppsdeler, tar over skjelettet sømløst fra dødsøyeblikket, og tar
## imot kraften fra dødshugget akkurat på kroppsdelen som ble truffet.

var _skel: Skeleton3D
var _severed_bones: Array[int] = []
var _bodies: Dictionary = {}  # navn -> RigidBody3D
var _joints: Array[Joint3D] = []
## [bone_idx, body, local_offset_in_body] i forelder->barn rekkefølge.
var _bindings: Array = []
var _sinking := false


## Oppretter og starter ragdollen fra goblinens nåværende skjelett-positur.
static func activate(
	owner_goblin: Node3D,
	skel: Skeleton3D,
	severed: Dictionary,
	body_scale: float,
	base_vel: Vector3,
	hit_info: Dictionary
) -> GoblinRagdoll:
	var rag := GoblinRagdoll.new()
	rag.name = "GoblinRagdoll"
	owner_goblin.add_child(rag)
	rag._build(skel, severed, body_scale, base_vel, hit_info)
	return rag


func _build(skel: Skeleton3D, severed: Dictionary, body_scale: float, base_vel: Vector3, hit_info: Dictionary) -> void:
	_skel = skel
	for zone in severed:
		var idx: int = severed[zone]
		if idx >= 0:
			_severed_bones.append(idx)

	var sk_xf := _skel.global_transform
	var phys_mat := PhysicsMaterial.new()
	phys_mat.friction = 0.72
	phys_mat.bounce = 0.08

	# 1) Kjerne: hofter og brystkasse.
	var hips_body := _add_part("hips", "Hips", "Spine", 0.13 * body_scale, 5.5, sk_xf, phys_mat)
	var torso_body := _add_part("torso", "Spine", "Spine2", 0.14 * body_scale, 6.5, sk_xf, phys_mat)
	_bind_extra_bone("Spine1", torso_body, sk_xf)
	_bind_extra_bone("Spine2", torso_body, sk_xf)
	_join(hips_body, torso_body, _bone_world_pos("Spine", sk_xf), 42.0, 28.0)

	# 2) Hode (hvis det ikke er kappet av).
	if not severed.has("head"):
		var head_body := _add_part("head", "Head", "HeadTop_End", 0.125 * body_scale, 2.2, sk_xf, phys_mat)
		_bind_extra_bone("Neck", torso_body, sk_xf)
		_join(torso_body, head_body, _bone_world_pos("Head", sk_xf), 52.0, 38.0)

	# 3) Armer (bare intakte armer får ragdoll-ledd).
	if not severed.has("arm_l"):
		var al := _add_part("arm_l", "LeftArm", "LeftForeArm", 0.055 * body_scale, 1.4, sk_xf, phys_mat)
		var fl := _add_part("forearm_l", "LeftForeArm", "LeftHand", 0.048 * body_scale, 1.0, sk_xf, phys_mat)
		_join(torso_body, al, _bone_world_pos("LeftArm", sk_xf), 82.0, 45.0)
		_join(al, fl, _bone_world_pos("LeftForeArm", sk_xf), 65.0, 25.0)

	if not severed.has("arm_r"):
		var ar := _add_part("arm_r", "RightArm", "RightForeArm", 0.055 * body_scale, 1.4, sk_xf, phys_mat)
		var fr := _add_part("forearm_r", "RightForeArm", "RightHand", 0.048 * body_scale, 1.0, sk_xf, phys_mat)
		_join(torso_body, ar, _bone_world_pos("RightArm", sk_xf), 82.0, 45.0)
		_join(ar, fr, _bone_world_pos("RightForeArm", sk_xf), 65.0, 25.0)

	# 4) Bein (bare intakte bein får ragdoll-ledd).
	if not severed.has("leg_l"):
		var ll := _add_part("leg_l", "LeftUpLeg", "LeftLeg", 0.068 * body_scale, 2.4, sk_xf, phys_mat)
		var sl := _add_part("shin_l", "LeftLeg", "LeftFoot", 0.055 * body_scale, 1.6, sk_xf, phys_mat)
		_join(hips_body, ll, _bone_world_pos("LeftUpLeg", sk_xf), 68.0, 25.0)
		_join(ll, sl, _bone_world_pos("LeftLeg", sk_xf), 62.0, 15.0)

	if not severed.has("leg_r"):
		var lr := _add_part("leg_r", "RightUpLeg", "RightLeg", 0.068 * body_scale, 2.4, sk_xf, phys_mat)
		var sr := _add_part("shin_r", "RightLeg", "RightFoot", 0.055 * body_scale, 1.6, sk_xf, phys_mat)
		_join(hips_body, lr, _bone_world_pos("RightUpLeg", sk_xf), 68.0, 25.0)
		_join(lr, sr, _bone_world_pos("RightLeg", sk_xf), 62.0, 15.0)

	# 5) Gi hele kroppen farten goblinen hadde + liten tilfeldig variasjon,
	#    og send kraften fra dødshugget rett inn i kroppsdelen som ble truffet!
	var rng_spin := Vector3(randf_range(-1.8, 1.8), randf_range(-2.2, 2.2), randf_range(-1.8, 1.8))
	for name_key in _bodies:
		var rb: RigidBody3D = _bodies[name_key]
		rb.linear_velocity = base_vel * 0.75 + Vector3(randf_range(-0.35, 0.35), randf_range(0.0, 0.3), randf_range(-0.35, 0.35))
		rb.angular_velocity = rng_spin * randf_range(0.4, 1.0)

	var dir: Vector3 = hit_info.get("direction", Vector3.ZERO)
	var dmg: float = hit_info.get("damage", 0.0)
	var zone: String = hit_info.get("zone", "torso")
	if dir.length() > 0.01 and dmg > 1.0:
		var target_rb: RigidBody3D = _bodies.get(zone, _bodies.get("torso", hips_body))
		if target_rb:
			var imp_dir := (dir.normalized() + Vector3.UP * 0.25).normalized()
			var imp_mag := clampf(dmg * 0.32, 3.0, 13.0)
			target_rb.apply_central_impulse(imp_dir * imp_mag)
			# Ekstra liten dytt på hoftene så hele goblinen kastes naturlig med hugget.
			if hips_body and hips_body != target_rb:
				hips_body.apply_central_impulse(imp_dir * imp_mag * 0.45)
	elif torso_body:
		# Døde av blødning: synk livløst sammen i en tilfeldig retning.
		var slump := Vector3(randf_range(-1.0, 1.0), -0.3, randf_range(-1.0, 1.0)).normalized()
		torso_body.apply_central_impulse(slump * 2.5)


func _process(_delta: float) -> void:
	if _skel == null or not is_instance_valid(_skel):
		return
	var sk_xf := _skel.global_transform
	var to_sk := sk_xf.affine_inverse()
	for entry in _bindings:
		var bone_idx: int = entry[0]
		var rb: RigidBody3D = entry[1]
		var offset: Transform3D = entry[2]
		if not is_instance_valid(rb):
			continue
		var body_xf := rb.global_transform if _sinking else rb.get_global_transform_interpolated()
		var bone_world := body_xf * offset
		var pose_origin := to_sk * bone_world.origin
		var pose_basis := (to_sk.basis * bone_world.basis).orthonormalized()
		_skel.set_bone_global_pose(bone_idx, Transform3D(pose_basis, pose_origin))
	for cut_idx in _severed_bones:
		_skel.set_bone_pose_scale(cut_idx, Vector3.ONE * 0.001)


## Fryser ragdollen og senker den mykt ned i bakken før opprydding.
func begin_sink(duration: float) -> void:
	_sinking = true
	for j in _joints:
		if is_instance_valid(j):
			j.queue_free()
	_joints.clear()
	var tw := create_tween().set_parallel()
	for name_key in _bodies:
		var rb: RigidBody3D = _bodies[name_key]
		if not is_instance_valid(rb):
			continue
		rb.freeze = true
		rb.collision_layer = 0
		rb.collision_mask = 0
		tw.tween_property(rb, "global_position:y", rb.global_position.y - 1.2, duration)


func _add_part(part_name: String, start_bone: String, end_bone: String, radius: float, mass: float, sk_xf: Transform3D, phys_mat: PhysicsMaterial) -> RigidBody3D:
	var b_idx := _find_bone(start_bone)
	if b_idx < 0:
		return null
	var p0 := _bone_world_pos(start_bone, sk_xf)
	var p1 := _bone_world_pos(end_bone, sk_xf) if _find_bone(end_bone) >= 0 else (p0 + Vector3.UP * radius * 2.2)
	var seg := p1 - p0
	var seg_len := maxf(seg.length(), radius * 1.4)
	var up := seg.normalized() if seg.length() > 0.005 else Vector3.UP
	var side := up.cross(Vector3.FORWARD)
	if side.length() < 0.01:
		side = up.cross(Vector3.RIGHT)
	side = side.normalized()
	var body_xf := Transform3D(Basis(side, up, side.cross(up).normalized()), p0 + up * (seg_len * 0.5))

	var rb := RigidBody3D.new()
	rb.name = "Rag_" + part_name
	rb.top_level = true
	rb.mass = mass
	rb.linear_damp = 0.35
	rb.angular_damp = 0.85
	rb.collision_layer = 8
	rb.collision_mask = 1 | 16  # bakken + spillerens sverd (kan dyttes/sparkles rundt!)
	rb.physics_material_override = phys_mat

	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = radius
	cap.height = maxf(seg_len, radius * 2.05)
	cs.shape = cap
	rb.add_child(cs)
	add_child(rb)
	rb.global_transform = body_xf
	rb.reset_physics_interpolation()

	_bodies[part_name] = rb
	_bind_bone_to_body(b_idx, rb, body_xf, sk_xf)
	return rb


func _bind_extra_bone(bone_name: String, rb: RigidBody3D, sk_xf: Transform3D) -> void:
	if rb == null:
		return
	var idx := _find_bone(bone_name)
	if idx >= 0:
		_bind_bone_to_body(idx, rb, rb.global_transform, sk_xf)


func _bind_bone_to_body(bone_idx: int, rb: RigidBody3D, body_xf: Transform3D, sk_xf: Transform3D) -> void:
	var pose := _skel.get_bone_global_pose(bone_idx)
	var bone_world := Transform3D((sk_xf.basis * pose.basis).orthonormalized(), sk_xf * pose.origin)
	var local_offset := body_xf.affine_inverse() * bone_world
	_bindings.append([bone_idx, rb, local_offset])


func _join(parent_rb: RigidBody3D, child_rb: RigidBody3D, world_pos: Vector3, swing_deg: float, twist_deg: float) -> void:
	if parent_rb == null or child_rb == null:
		return
	var joint := ConeTwistJoint3D.new()
	joint.top_level = true
	joint.exclude_nodes_from_collision = true
	add_child(joint)
	var dir := (child_rb.global_position - parent_rb.global_position)
	var x_axis := dir.normalized() if dir.length() > 0.005 else Vector3.UP
	var y_axis := x_axis.cross(Vector3.FORWARD)
	if y_axis.length() < 0.01:
		y_axis = x_axis.cross(Vector3.RIGHT)
	y_axis = y_axis.normalized()
	joint.global_transform = Transform3D(Basis(x_axis, y_axis, x_axis.cross(y_axis).normalized()), world_pos)
	joint.node_a = joint.get_path_to(parent_rb)
	joint.node_b = joint.get_path_to(child_rb)
	joint.set_param(ConeTwistJoint3D.PARAM_SWING_SPAN, deg_to_rad(swing_deg))
	joint.set_param(ConeTwistJoint3D.PARAM_TWIST_SPAN, deg_to_rad(twist_deg))
	joint.set_param(ConeTwistJoint3D.PARAM_SOFTNESS, 0.8)
	joint.set_param(ConeTwistJoint3D.PARAM_BIAS, 0.3)
	joint.set_param(ConeTwistJoint3D.PARAM_RELAXATION, 1.0)
	_joints.append(joint)


func _find_bone(short_name: String) -> int:
	if _skel == null:
		return -1
	for i in _skel.get_bone_count():
		var n := _skel.get_bone_name(i)
		if n == short_name or n.ends_with("_" + short_name) or n.ends_with(":" + short_name):
			return i
	return -1


func _bone_world_pos(short_name: String, sk_xf: Transform3D) -> Vector3:
	var idx := _find_bone(short_name)
	if idx < 0:
		return global_position
	return sk_xf * _skel.get_bone_global_pose(idx).origin
