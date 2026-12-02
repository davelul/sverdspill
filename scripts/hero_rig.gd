class_name HeroRig
extends SkeletonModifier3D
## Styrer hele kroppen proseduralt oppå bein-animasjonene:
##  1. Krøller de flate T-positur-fingrene på begge hender til lukkede sverdgrep-never
##     ved innlasting (så fingrene griper rundt skaftet i stedet for å stikke gjennom).
##  2. Dyp atletisk knebøy / dukking + landing-kompresjon med 2-ledds bein-IK.
##  3. Prosedural hopp- og fall-animasjon i lufta med myke overganger.
##  4. Ryggrad med vridning, lening, pust og treff-rekyl + hode som følger målet.
##  5. Tvinnfri to-hånds arm-IK på sverdgrepet (høyre hånd øverst, venstre nederst).

## Total vridning av overkroppen rundt loddrett akse (radianer, + = venstre).
var spine_yaw := 0.0
## Framover-/bakover-lening av overkroppen (radianer, - = framover, + = bakover).
var spine_pitch := 0.0
## Sidelening av overkroppen (radianer, + = høyre, - = venstre).
var spine_roll := 0.0
## Knebøy / dukking (0 = oppreist, 0.45 = lavt sikte, 1.0 = full dukk).
var crouch_amount := 0.0
## Prosedural hopp/fall-blanding (0 = på bakken, 1 = i lufta) og vertikal fart.
var air_blend := 0.0
var air_vel_y := 0.0
## Prosedural landing-kompresjon (0..1 fjærdempet etter nedslag).
var land_squash := 0.0
## Diskret hofte-vugg ved snuing på stedet.
var turn_sway := 0.0
## Kort rekyl-rykk i overkroppen når helten blir slått (x = side, y = fram/bak).
var hit_flinch := Vector2.ZERO
## Mot-vridning på nakke/hode så blikket holdes framover (radianer, + = venstre).
var head_yaw_counter := 0.0
## Opp/ned-vipp på hodet (radianer, + = opp, - = ned).
var head_pitch := 0.0
## Kontinuerlig pustefase (radianer).
var breath_phase := 0.0

## Sverdets målgrep (verdens-koordinater, øvre grep for høyre hånd) og orientering.
var hand_target := Vector3.ZERO
var blade_dir := Vector3.UP
var blade_edge := Vector3.RIGHT
var blade_world_basis := Basis.IDENTITY
## Avstand mellom høyre hånd (ved parerstangen) og venstre hånd (mot knappen) i meter.
var two_hand_spacing := 0.14
## Det visuelle sverdet som låses eksakt til høyre håndgrep etter IK.
var sword_visual: Node3D
## Nåværende sikte (-1..1) og kamp-blanding (0 = kampklar vakt, 1 = aktiv sving).
var aim_local := Vector2.ZERO
var combat_blend := 0.0

## Sentrum av den lukkede neven i kanonisk håndrom (meter):
## palm_offset langs fingrene (knokene) og fist_palm_depth inn i håndflaten.
var palm_offset := 0.080
var fist_palm_depth := 0.026
## 0 = bare animasjon, 1 = begge armer holder sverdet i to-håndsgrep.
var arm_weight := 1.0

var player: Node3D

## Levende verdensposisjoner lest ut etter hofte/ryggrad/arm-IK.
var live_shoulder_world := Vector3.ZERO
var live_chest_world := Vector3.ZERO
var live_palm_world := Vector3.ZERO
var has_live_pose := false

var _hips := -1
var _l_upleg := -1
var _l_leg := -1
var _l_foot := -1
var _r_upleg := -1
var _r_leg := -1
var _r_foot := -1
var _spine: PackedInt32Array
var _neck := -1
var _head := -1
var _r_clavicle := -1
var _r_arm := -1
var _r_forearm := -1
var _r_hand := -1
var _l_clavicle := -1
var _l_arm := -1
var _l_forearm := -1
var _l_hand := -1

## Kanoniske rest-offsets for alle seks armbein (gir 100 % tvinnfri arm-IK).
var _r_arm_off := Basis.IDENTITY
var _r_fore_off := Basis.IDENTITY
var _r_hand_off := Basis.IDENTITY
var _l_arm_off := Basis.IDENTITY
var _l_fore_off := Basis.IDENTITY
var _l_hand_off := Basis.IDENTITY


func setup(skeleton: Skeleton3D) -> void:
	_hips = _find(skeleton, "Hips")
	_l_upleg = _find(skeleton, "LeftUpLeg")
	_l_leg = _find(skeleton, "LeftLeg")
	_l_foot = _find(skeleton, "LeftFoot")
	_r_upleg = _find(skeleton, "RightUpLeg")
	_r_leg = _find(skeleton, "RightLeg")
	_r_foot = _find(skeleton, "RightFoot")

	_spine = PackedInt32Array()
	for n in ["Spine", "Spine1", "Spine2"]:
		var i := _find(skeleton, n)
		if i >= 0:
			_spine.append(i)
	_neck = _find(skeleton, "Neck")
	_head = _find(skeleton, "Head")
	_r_clavicle = _find(skeleton, "RightShoulder")
	_r_arm = _find(skeleton, "RightArm")
	_r_forearm = _find(skeleton, "RightForeArm")
	_r_hand = _find(skeleton, "RightHand")
	_l_clavicle = _find(skeleton, "LeftShoulder")
	_l_arm = _find(skeleton, "LeftArm")
	_l_forearm = _find(skeleton, "LeftForeArm")
	_l_hand = _find(skeleton, "LeftHand")

	if _r_arm >= 0:
		_r_arm_off = _compute_arm_rest_offset(skeleton, _r_arm, true)
	if _r_forearm >= 0:
		_r_fore_off = _compute_arm_rest_offset(skeleton, _r_forearm, true)
	if _r_hand >= 0:
		_r_hand_off = _compute_arm_rest_offset(skeleton, _r_hand, true)
	if _l_arm >= 0:
		_l_arm_off = _compute_arm_rest_offset(skeleton, _l_arm, false)
	if _l_forearm >= 0:
		_l_fore_off = _compute_arm_rest_offset(skeleton, _l_forearm, false)
	if _l_hand >= 0:
		_l_hand_off = _compute_arm_rest_offset(skeleton, _l_hand, false)


## Krøller finger- og tommel-verteksene på begge hender i mesh-en til lukkede never
## rundt en greps-sylinder (radius 2,6 cm), slik at hendene griper rundt sverdskaftet
## selv om heltemodellen ikke har egne finger-bein!
func curl_hands_into_fists(model: Node3D, skeleton: Skeleton3D) -> void:
	if _r_hand < 0 or _l_hand < 0:
		return
	var r_name := skeleton.get_bone_name(_r_hand)
	var l_name := skeleton.get_bone_name(_l_hand)
	var meshes := model.find_children("*", "MeshInstance3D", true, false)
	for node in meshes:
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null or not (mi.mesh is ArrayMesh):
			continue
		var src := mi.mesh as ArrayMesh
		var skin := mi.skin
		var r_bind := _find_skin_bind(skin, r_name, _r_hand)
		var l_bind := _find_skin_bind(skin, l_name, _l_hand)
		if r_bind < 0 and l_bind < 0:
			continue

		# Transformer fra mesh-rom direkte til kanonisk håndrom (i cm: Y=fingre, X=±håndbak, Z=tommel).
		var r_to_c := Transform3D(_r_hand_off, Vector3.ZERO) * (skin.get_bind_pose(r_bind) if (skin and r_bind >= 0) else skeleton.get_bone_global_rest(_r_hand).affine_inverse())
		var r_from_c := r_to_c.affine_inverse()
		var l_to_c := Transform3D(_l_hand_off, Vector3.ZERO) * (skin.get_bind_pose(l_bind) if (skin and l_bind >= 0) else skeleton.get_bone_global_rest(_l_hand).affine_inverse())
		var l_from_c := l_to_c.affine_inverse()

		var dst := ArrayMesh.new()
		var modified := false
		for surf in src.get_surface_count():
			var arrays := src.surface_get_arrays(surf)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var bones = arrays[Mesh.ARRAY_BONES]
			var weights = arrays[Mesh.ARRAY_WEIGHTS]
			if verts.is_empty() or bones == null or weights == null:
				dst.add_surface_from_arrays(src.surface_get_primitive_type(surf), arrays)
				dst.surface_set_material(surf, src.surface_get_material(surf))
				continue
			var bpv: int = bones.size() / verts.size()
			var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var has_norms := norms.size() == verts.size()
			for vi in verts.size():
				var rw := 0.0
				var lw := 0.0
				var base := vi * bpv
				for k in bpv:
					var bi: int = bones[base + k]
					if bi == r_bind:
						rw += float(weights[base + k])
					elif bi == l_bind:
						lw += float(weights[base + k])
				var use_r := rw > 0.25 and rw >= lw
				var use_l := lw > 0.25 and lw > rw
				if not use_r and not use_l:
					continue
				var to_c := r_to_c if use_r else l_to_c
				var from_c := r_from_c if use_r else l_from_c
				var sign_b := 1.0 if use_r else -1.0
				var p := to_c * verts[vi]
				var u := p.y            # cm fra håndledd mot fingertupper (0..19)
				var b := p.x * sign_b   # cm fra håndflate mot håndbak (-4..+4)
				var t := p.z            # cm fra lillefinger mot tommel (-4.8..+8.7)

				var finger_w := smoothstep(5.6, 4.7, t)
				var thumb_w := smoothstep(4.7, 5.6, t)
				var changed := false
				var rot_theta := 0.0

				# 1) Fire fingre (u > 7.8 cm): krøll 215° rundt greps-sylinderen inn i håndflaten!
				if u > 7.8 and finger_w > 0.001:
					var du := u - 7.8
					var r_grip := 2.6
					var r_eff := maxf(r_grip + b, 0.7)
					var theta := clampf(du / 2.65, 0.0, PI * 1.22)
					var u_curl := 7.8 + r_eff * sin(theta)
					var b_curl := -r_grip + r_eff * cos(theta)
					u = lerpf(u, u_curl, finger_w)
					b = lerpf(b, b_curl, finger_w)
					rot_theta = theta * finger_w
					changed = true

				# 2) Tommel (t > 4.7 cm, u > 3.5 cm): brett naturlig inn over grep og fingre!
				if t > 4.7 and u > 3.5 and thumb_w > 0.001:
					var dt := t - 4.7
					var u_f := smoothstep(3.5, 6.0, u)
					var tw := thumb_w * u_f
					b -= dt * 0.58 * tw
					t = lerpf(t, 4.7 + dt * 0.42, tw)
					u += dt * 0.22 * tw
					changed = true

				if changed:
					verts[vi] = from_c * Vector3(b * sign_b, u, t)
					if has_norms and absf(rot_theta) > 0.001:
						var nc := (to_c.basis * norms[vi]).normalized()
						var nb := nc.x * sign_b
						var nu := nc.y
						var cs := cos(rot_theta)
						var sn := sin(rot_theta)
						var nb2 := nb * cs - nu * sn
						var nu2 := nb * sn + nu * cs
						norms[vi] = (from_c.basis * Vector3(nb2 * sign_b, nu2, nc.z)).normalized()
					modified = true
			arrays[Mesh.ARRAY_VERTEX] = verts
			if has_norms:
				arrays[Mesh.ARRAY_NORMAL] = norms
			dst.add_surface_from_arrays(src.surface_get_primitive_type(surf), arrays)
			dst.surface_set_material(surf, src.surface_get_material(surf))
		if modified:
			mi.mesh = dst


static func _find_skin_bind(skin: Skin, bone_name: String, fallback_idx: int) -> int:
	if skin == null:
		return fallback_idx
	for i in skin.get_bind_count():
		if skin.get_bind_name(i) == bone_name or skin.get_bind_bone(i) == fallback_idx:
			return i
	return -1


## Beregner fast rotasjon fra kanonisk arm-basis til modellens rest-bein i T-positur.
static func _compute_arm_rest_offset(sk: Skeleton3D, bone_idx: int, is_right: bool) -> Basis:
	var rest := sk.get_bone_global_rest(bone_idx).basis.orthonormalized()
	var bone_y := rest.y.normalized()
	var thumb := Vector3.BACK - bone_y * Vector3.BACK.dot(bone_y)
	if thumb.length() < 0.01:
		thumb = Vector3.UP - bone_y * Vector3.UP.dot(bone_y)
	thumb = thumb.normalized()
	var back := bone_y.cross(thumb).normalized() if is_right else thumb.cross(bone_y).normalized()
	var canonical := Basis(back, bone_y, thumb) if is_right else Basis(-back, bone_y, thumb)
	return canonical.inverse() * rest


## Finner et bein uansett om navnet er "mixamorig_RightArm", "RightArm" osv.
static func _find(skeleton: Skeleton3D, short_name: String) -> int:
	for i in skeleton.get_bone_count():
		var n := skeleton.get_bone_name(i)
		if n == short_name or n.ends_with("_" + short_name) or n.ends_with(":" + short_name):
			return i
	return -1


## Skulderleddets plassering og armlengden i hvilestilling (i skjelettets rom).
func measure(skeleton: Skeleton3D) -> Dictionary:
	if _r_arm < 0 or _r_forearm < 0 or _r_hand < 0:
		return {}
	var s := skeleton.get_bone_global_rest(_r_arm).origin
	var e := skeleton.get_bone_global_rest(_r_forearm).origin
	var h := skeleton.get_bone_global_rest(_r_hand).origin
	return {"shoulder": s, "upper": s.distance_to(e), "lower": e.distance_to(h)}


func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null or player == null:
		return
	var sk_xf := sk.get_global_transform_interpolated()
	var to_sk := sk_xf.affine_inverse()
	var unit := maxf(sk_xf.basis.get_scale().x, 0.0001)
	var player_basis := player.get_global_transform_interpolated().basis.orthonormalized()

	var up_axis := (to_sk.basis * player_basis.y).normalized()
	var right_axis := (to_sk.basis * player_basis.x).normalized()
	var fwd_axis := (to_sk.basis * (-player_basis.z)).normalized()

	# 0) Underkropp: bakke-dukking / landing-kompresjon ELLER prosedural hopp/fall-positur!
	var air := clampf(air_blend, 0.0, 1.0)
	var ground_crouch := clampf(crouch_amount + land_squash * 0.45, 0.0, 1.15) * (1.0 - air)
	if ground_crouch > 0.005 and _hips >= 0:
		_apply_crouch_ik(sk, ground_crouch, up_axis, right_axis, fwd_axis, unit)
	if air > 0.01 and _hips >= 0:
		_apply_air_ik(sk, air, air_vel_y, up_axis, right_axis, fwd_axis, unit)
	elif absf(turn_sway) > 0.002 and _hips >= 0:
		var hp := sk.get_bone_global_pose(_hips)
		hp.origin += right_axis * (turn_sway * 0.025 / unit)
		sk.set_bone_global_pose(_hips, hp)

	# 1) Ryggrad: vridning, lening, pust, landing-dukk, hopp-tilt og treff-rekyl.
	var breath := sin(breath_phase)
	var air_pitch := clampf(air_vel_y * 0.03, -0.14, 0.12) * air
	var land_pitch := -land_squash * deg_to_rad(13.0)
	var live_pitch := spine_pitch + breath * 0.016 + air_pitch + land_pitch + hit_flinch.y
	var live_roll := spine_roll + hit_flinch.x
	if not _spine.is_empty():
		var raw_w: Array[float] = [0.25, 0.35, 0.40]
		var w_sum := 0.0
		for idx in _spine.size():
			w_sum += raw_w[mini(idx, raw_w.size() - 1)]
		for idx in _spine.size():
			var w: float = raw_w[mini(idx, raw_w.size() - 1)] / maxf(w_sum, 0.001)
			var rot := Basis(up_axis, spine_yaw * w) \
				* Basis(right_axis, live_pitch * w) \
				* Basis(fwd_axis, live_roll * w)
			var bone := _spine[idx]
			var pose := sk.get_bone_global_pose(bone)
			sk.set_bone_global_pose(bone, Transform3D(rot * pose.basis, pose.origin))

	# 2) Nakke og hode: hold blikket stabilt mot målet.
	var head_bones: Array[int] = []
	var head_weights: Array[float] = []
	if _neck >= 0:
		head_bones.append(_neck)
		head_weights.append(0.4 if _head >= 0 else 1.0)
	if _head >= 0:
		head_bones.append(_head)
		head_weights.append(0.6 if _neck >= 0 else 1.0)
	var pitch_delta := head_pitch - live_pitch * 0.72
	var roll_counter := -live_roll * 0.85
	for idx in head_bones.size():
		var w: float = head_weights[idx]
		var rot := Basis(up_axis, head_yaw_counter * w) \
			* Basis(right_axis, pitch_delta * w) \
			* Basis(fwd_axis, roll_counter * w)
		var bone := head_bones[idx]
		var pose := sk.get_bone_global_pose(bone)
		sk.set_bone_global_pose(bone, Transform3D(rot * pose.basis, pose.origin))

	# 3) To-hånds grep-punkter i skjelettets rom.
	var blade_sk := (to_sk.basis * blade_dir).normalized()
	var edge_sk := (to_sk.basis * blade_edge).normalized()
	edge_sk -= blade_sk * edge_sk.dot(blade_sk)
	if edge_sk.length() < 0.01:
		edge_sk = fwd_axis - blade_sk * fwd_axis.dot(blade_sk)
		if edge_sk.length() < 0.01:
			edge_sk = right_axis - blade_sk * right_axis.dot(blade_sk)
	edge_sk = edge_sk.normalized()

	var right_grip_sk := to_sk * hand_target
	var left_grip_sk := right_grip_sk - blade_sk * (two_hand_spacing / unit)

	# 4) Begge kragebein følger mykt mot sverdet for ledig to-håndssving.
	if arm_weight > 0.0:
		_articulate_clavicle(sk, _r_clavicle, _r_arm, right_grip_sk, 0.24 * arm_weight)
		_articulate_clavicle(sk, _l_clavicle, _l_arm, left_grip_sk, 0.24 * arm_weight)

	if _r_arm >= 0:
		live_shoulder_world = sk_xf * sk.get_bone_global_pose(_r_arm).origin
		if _l_arm >= 0:
			var l_sh_world := sk_xf * sk.get_bone_global_pose(_l_arm).origin
			live_chest_world = (live_shoulder_world + l_sh_world) * 0.5
		else:
			live_chest_world = live_shoulder_world

	# 5) Begge armer løses med tvinnfri to-hånds IK, og sverdskaftet plasseres
	#    MIDT INNI det lukkede greps-hulrommet på begge nevene!
	var palm_sk := palm_offset / unit
	var depth_sk := fist_palm_depth / unit
	if arm_weight > 0.0:
		if _r_arm >= 0 and _r_forearm >= 0 and _r_hand >= 0:
			var r_pole_p := Vector3(0.75, -0.88, 0.30)
			r_pole_p += Vector3(0.35, 0.85, -0.15) * maxf(aim_local.y, 0.0) * combat_blend
			r_pole_p += Vector3(0.30, 0.15, 0.35) * maxf(-aim_local.y, 0.0) * combat_blend
			r_pole_p += Vector3(0.05, -0.15, -0.55) * maxf(-aim_local.x, 0.0) * combat_blend
			var r_pole_sk := (to_sk.basis * (player_basis * r_pole_p)).normalized()
			var r_fist_center_sk := _solve_arm_no_twist(
				sk, _r_arm, _r_forearm, _r_hand,
				_r_arm_off, _r_fore_off, _r_hand_off,
				right_grip_sk, blade_sk, edge_sk, r_pole_sk,
				palm_sk, depth_sk, true, right_axis, up_axis
			)
			live_palm_world = sk_xf * r_fist_center_sk
			has_live_pose = true
			if sword_visual != null:
				sword_visual.global_transform = Transform3D(blade_world_basis, live_palm_world)

		if _l_arm >= 0 and _l_forearm >= 0 and _l_hand >= 0:
			var l_pole_p := Vector3(-0.78, -0.88, 0.30)
			l_pole_p += Vector3(-0.35, 0.80, -0.15) * maxf(aim_local.y, 0.0) * combat_blend
			l_pole_p += Vector3(-0.30, 0.15, 0.35) * maxf(-aim_local.y, 0.0) * combat_blend
			l_pole_p += Vector3(-0.05, -0.15, -0.55) * maxf(aim_local.x, 0.0) * combat_blend
			var l_pole_sk := (to_sk.basis * (player_basis * l_pole_p)).normalized()
			var actual_left_sk := (to_sk * live_palm_world) - blade_sk * (two_hand_spacing / unit) if has_live_pose else left_grip_sk
			_solve_arm_no_twist(
				sk, _l_arm, _l_forearm, _l_hand,
				_l_arm_off, _l_fore_off, _l_hand_off,
				actual_left_sk, blade_sk, edge_sk, l_pole_sk,
				palm_sk, depth_sk, false, right_axis, up_axis
			)


func _articulate_clavicle(sk: Skeleton3D, clav_idx: int, sh_idx: int, grip_sk: Vector3, weight: float) -> void:
	if clav_idx < 0 or sh_idx < 0 or weight <= 0.001:
		return
	var clav_pose := sk.get_bone_global_pose(clav_idx)
	var sh_pose := sk.get_bone_global_pose(sh_idx)
	var rest_dir := (sh_pose.origin - clav_pose.origin).normalized()
	var to_grip := (grip_sk - clav_pose.origin).normalized()
	if rest_dir.length() > 0.001 and to_grip.length() > 0.001 and rest_dir.dot(to_grip) > -0.99:
		var full_q := Quaternion(rest_dir, to_grip)
		var angle := clampf(full_q.get_angle() * weight, 0.0, deg_to_rad(22.0))
		if angle > 0.001:
			clav_pose.basis = Basis(full_q.get_axis(), angle) * clav_pose.basis
			sk.set_bone_global_pose(clav_idx, clav_pose)


## Tvinnfri arm-IK som plasserer sentrum av den krøllede neven (u=palm_sk, b=-depth_sk)
## nøyaktig på sverdskaftet, med anatomisk fordelt underarmsrotasjon (maks ±80°).
func _solve_arm_no_twist(
	sk: Skeleton3D,
	arm_idx: int, fore_idx: int, hand_idx: int,
	arm_off: Basis, fore_off: Basis, hand_off: Basis,
	grip_sk: Vector3, blade_sk: Vector3, edge_sk: Vector3, pole_sk: Vector3,
	palm_sk: float, depth_sk: float, is_right: bool, right_axis: Vector3, up_axis: Vector3
) -> Vector3:
	var arm_pose := sk.get_bone_global_pose(arm_idx)
	var fore_pose := sk.get_bone_global_pose(fore_idx)
	var hand_pose := sk.get_bone_global_pose(hand_idx)
	var s := arm_pose.origin
	var l1 := s.distance_to(fore_pose.origin)
	var l2 := fore_pose.origin.distance_to(hand_pose.origin)

	# Beregn omtrentlig håndbak-retning så håndleddet plasseres slik at sverdskaftet
	# havner INNI den krøllede neven (bak knokene, i håndflaten).
	var palm_dir := (edge_sk + blade_sk * 0.16).normalized()
	var approx_back := palm_dir.cross(blade_sk).normalized() if is_right else blade_sk.cross(palm_dir).normalized()
	var wrist_target := grip_sk - palm_dir * palm_sk + approx_back * depth_sk
	var to_wrist := wrist_target - s
	var max_reach := (l1 + l2) * 0.98
	var min_reach := maxf(absf(l1 - l2) + 0.02 * (l1 + l2), 0.16 * (l1 + l2))
	var d := clampf(to_wrist.length(), min_reach, max_reach)
	var n := to_wrist.normalized() if to_wrist.length() > 0.0001 else pole_sk
	var wrist := s + n * d

	var bend := pole_sk - n * pole_sk.dot(n)
	if bend.length() < 0.001:
		bend = n.cross(right_axis)
		if bend.length() < 0.001:
			bend = n.cross(up_axis)
	bend = bend.normalized()

	var cos_a := clampf((l1 * l1 + d * d - l2 * l2) / maxf(2.0 * l1 * d, 0.0001), -1.0, 1.0)
	var elbow := s + n * (l1 * cos_a) + bend * (l1 * sqrt(maxf(1.0 - cos_a * cos_a, 0.0)))

	var upper_dir := (elbow - s).normalized()
	var fore_dir := (wrist - elbow).normalized()

	var hinge_raw := upper_dir.cross(fore_dir) if is_right else fore_dir.cross(upper_dir)
	if hinge_raw.length() < 0.001:
		hinge_raw = bend.cross(upper_dir) if is_right else upper_dir.cross(bend)
	var back_hinge := hinge_raw.normalized()

	# 1) Overarm
	var thumb_upper := back_hinge.cross(upper_dir).normalized() if is_right else upper_dir.cross(back_hinge).normalized()
	var c_upper := Basis(back_hinge, upper_dir, thumb_upper) if is_right else Basis(-back_hinge, upper_dir, thumb_upper)
	arm_pose.basis = c_upper * arm_off
	sk.set_bone_global_pose(arm_idx, arm_pose)

	# 2) Underarm (60 % av pronasjon/supinasjon, maks ±80° totalt)
	var thumb_fore0 := back_hinge.cross(fore_dir).normalized() if is_right else fore_dir.cross(back_hinge).normalized()
	var wanted_thumb := blade_sk - fore_dir * blade_sk.dot(fore_dir)
	var roll := 0.0
	if wanted_thumb.length() > 0.01:
		wanted_thumb = wanted_thumb.normalized()
		var sin_r := fore_dir.dot(thumb_fore0.cross(wanted_thumb))
		var cos_r := clampf(thumb_fore0.dot(wanted_thumb), -1.0, 1.0)
		roll = clampf(atan2(sin_r, cos_r), deg_to_rad(-80.0), deg_to_rad(80.0))

	var fore_roll := Basis(fore_dir, roll * 0.60)
	var back_fore := (fore_roll * back_hinge).normalized()
	var thumb_fore := (fore_roll * thumb_fore0).normalized()
	var c_fore := Basis(back_fore, fore_dir, thumb_fore) if is_right else Basis(-back_fore, fore_dir, thumb_fore)
	fore_pose = sk.get_bone_global_pose(fore_idx)
	fore_pose.basis = c_fore * fore_off
	sk.set_bone_global_pose(fore_idx, fore_pose)

	# 3) Hånd (resterende 40 % rotasjon + myk håndleddsbøy)
	var hand_roll := Basis(fore_dir, roll)
	var back_h := (hand_roll * back_hinge).normalized()
	var thumb_h := (hand_roll * thumb_fore0).normalized()
	var flex_rot := Basis.IDENTITY
	if fore_dir.dot(palm_dir) > -0.99:
		var flex_q := Quaternion(fore_dir, palm_dir)
		var flex_ang := clampf(flex_q.get_angle(), 0.0, deg_to_rad(38.0))
		if flex_ang > 0.001:
			flex_rot = Basis(flex_q.get_axis(), flex_ang)
	var hand_y := (flex_rot * fore_dir).normalized()
	var hand_back := (flex_rot * back_h).normalized()
	var hand_thumb := (flex_rot * thumb_h).normalized()
	var c_hand := Basis(hand_back, hand_y, hand_thumb) if is_right else Basis(-hand_back, hand_y, hand_thumb)
	hand_pose = sk.get_bone_global_pose(hand_idx)
	hand_pose.basis = c_hand * hand_off
	sk.set_bone_global_pose(hand_idx, hand_pose)

	var final_hand := sk.get_bone_global_pose(hand_idx)
	# Returner eksakt sentrum av den lukkede neven (midt inni de krøllede fingrene!).
	return final_hand.origin + hand_y * palm_sk - hand_back * depth_sk


## Senker hoftene mykt (opptil 30 cm ved full dukk) og holder føttene flatt på bakken.
func _apply_crouch_ik(sk: Skeleton3D, crouch: float, up_axis: Vector3, right_axis: Vector3, fwd_axis: Vector3, unit: float) -> void:
	var has_l := _l_upleg >= 0 and _l_leg >= 0 and _l_foot >= 0
	var has_r := _r_upleg >= 0 and _r_leg >= 0 and _r_foot >= 0
	var l_foot_saved := sk.get_bone_global_pose(_l_foot) if has_l else Transform3D.IDENTITY
	var r_foot_saved := sk.get_bone_global_pose(_r_foot) if has_r else Transform3D.IDENTITY

	var drop_sk := (minf(crouch, 1.1) * 0.30) / unit
	var back_sk := (minf(crouch, 1.1) * 0.09) / unit
	var sway_sk := (turn_sway * 0.025) / unit
	var hips_pose := sk.get_bone_global_pose(_hips)
	hips_pose.origin += right_axis * sway_sk - up_axis * drop_sk - fwd_axis * back_sk
	sk.set_bone_global_pose(_hips, hips_pose)

	if has_l:
		var l_pole := (fwd_axis - right_axis * 0.25).normalized()
		_solve_leg_ik(sk, _l_upleg, _l_leg, _l_foot, l_foot_saved.origin, l_foot_saved.basis, l_pole, 1.0)
	if has_r:
		var r_pole := (fwd_axis + right_axis * 0.25).normalized()
		_solve_leg_ik(sk, _r_upleg, _r_leg, _r_foot, r_foot_saved.origin, r_foot_saved.basis, r_pole, 1.0)


## Prosedural hopp- og fall-animasjon.
func _apply_air_ik(sk: Skeleton3D, air: float, vel_y: float, up_axis: Vector3, right_axis: Vector3, fwd_axis: Vector3, unit: float) -> void:
	var has_l := _l_upleg >= 0 and _l_leg >= 0 and _l_foot >= 0
	var has_r := _r_upleg >= 0 and _r_leg >= 0 and _r_foot >= 0
	if not (has_l and has_r):
		return
	var rise_t := smoothstep(-1.5, 3.5, vel_y)
	var hips_pose := sk.get_bone_global_pose(_hips)
	var hip_pos := hips_pose.origin
	var sway := sin(breath_phase * 2.2) * (0.025 / unit) * (1.0 - rise_t)

	var r_jump := hip_pos + right_axis * (0.14 / unit) - up_axis * (0.44 / unit) + fwd_axis * (0.12 / unit)
	var l_jump := hip_pos - right_axis * (0.13 / unit) - up_axis * (0.68 / unit) - fwd_axis * (0.18 / unit)

	var r_fall := hip_pos + right_axis * (0.16 / unit) - up_axis * (0.58 / unit) - fwd_axis * (0.04 / unit) + fwd_axis * sway
	var l_fall := hip_pos - right_axis * (0.15 / unit) - up_axis * (0.54 / unit) + fwd_axis * (0.16 / unit) - fwd_axis * sway

	var r_target := r_fall.lerp(r_jump, rise_t)
	var l_target := l_fall.lerp(l_jump, rise_t)

	var r_foot_cur := sk.get_bone_global_pose(_r_foot)
	var l_foot_cur := sk.get_bone_global_pose(_l_foot)
	var r_toe_rot := Basis(right_axis, lerpf(deg_to_rad(10.0), deg_to_rad(-24.0), rise_t))
	var l_toe_rot := Basis(right_axis, lerpf(deg_to_rad(14.0), deg_to_rad(-30.0), rise_t))

	_solve_leg_ik(sk, _r_upleg, _r_leg, _r_foot, r_target, r_toe_rot * r_foot_cur.basis, (fwd_axis + right_axis * 0.28).normalized(), air)
	_solve_leg_ik(sk, _l_upleg, _l_leg, _l_foot, l_target, l_toe_rot * l_foot_cur.basis, (fwd_axis - right_axis * 0.25).normalized(), air)


func _solve_leg_ik(sk: Skeleton3D, upleg_idx: int, leg_idx: int, foot_idx: int, target_pos: Vector3, target_foot_basis: Basis, knee_pole: Vector3, weight: float) -> void:
	var up_pose := sk.get_bone_global_pose(upleg_idx)
	var leg_pose := sk.get_bone_global_pose(leg_idx)
	var foot_pose := sk.get_bone_global_pose(foot_idx)
	var hip := up_pose.origin
	var l1 := hip.distance_to(leg_pose.origin)
	var l2 := leg_pose.origin.distance_to(foot_pose.origin)
	var to_foot := target_pos - hip
	var max_len := (l1 + l2) * 0.992
	var min_len := maxf(absf(l1 - l2) + 0.03 * (l1 + l2), 0.22 * (l1 + l2))
	var d := clampf(to_foot.length(), min_len, max_len)
	if to_foot.length() < 0.0001:
		return
	var n := to_foot.normalized()
	var ankle := hip + n * d

	var bend := knee_pole - n * knee_pole.dot(n)
	if bend.length() < 0.001:
		return
	bend = bend.normalized()
	var cos_a := clampf((l1 * l1 + d * d - l2 * l2) / maxf(2.0 * l1 * d, 0.0001), -1.0, 1.0)
	var knee := hip + n * (l1 * cos_a) + bend * (l1 * sqrt(maxf(1.0 - cos_a * cos_a, 0.0)))

	var wanted_up := _aim_basis(up_pose.basis, leg_pose.origin - hip, knee - hip)
	up_pose.basis = up_pose.basis.orthonormalized().slerp(wanted_up.orthonormalized(), weight)
	sk.set_bone_global_pose(upleg_idx, up_pose)

	leg_pose = sk.get_bone_global_pose(leg_idx)
	foot_pose = sk.get_bone_global_pose(foot_idx)
	var wanted_leg := _aim_basis(leg_pose.basis, foot_pose.origin - leg_pose.origin, ankle - leg_pose.origin)
	leg_pose.basis = leg_pose.basis.orthonormalized().slerp(wanted_leg.orthonormalized(), weight)
	sk.set_bone_global_pose(leg_idx, leg_pose)

	foot_pose = sk.get_bone_global_pose(foot_idx)
	foot_pose.basis = foot_pose.basis.orthonormalized().slerp(target_foot_basis.orthonormalized(), weight)
	sk.set_bone_global_pose(foot_idx, foot_pose)


## Roterer en bein-orientering slik at retningen "from" peker mot "to".
static func _aim_basis(basis: Basis, from: Vector3, to: Vector3) -> Basis:
	if from.length() < 0.0001 or to.length() < 0.0001:
		return basis
	var a := from.normalized()
	var b := to.normalized()
	if a.dot(b) > 0.99999:
		return basis
	if a.dot(b) < -0.99999:
		return basis
	return Basis(Quaternion(a, b)) * basis
