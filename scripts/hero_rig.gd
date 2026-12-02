class_name HeroRig
extends SkeletonModifier3D
## Styrer overkroppen, hodet og armene til helten med kode, oppå animasjonene.
##
## Beina følger gå/løp/skritt-animasjonene. Deretter gjør denne fem ting hvert bilde:
##  1. Vrir og lener ryggraden (overkroppen snur først når du snur deg, og lener
##     seg inn i hugg).
##  2. Stabiliserer nakke og hode så helten ser dit du sikter.
##  3. Beveger høyre skulderblad (kragebein) litt mot sverdet for naturlig rekkevidde.
##  4. Løser to-ledds IK på høyre arm + riktig håndledd/håndflate-grep på sverdet,
##     og låser det visuelle sverdet eksakt til håndflaten (null sveving).
##  5. Holder venstre arm i en naturlig kamp-motvekt når helten ikke sprinter.

## Total vridning av overkroppen rundt loddrett akse (radianer, + = venstre).
var spine_yaw := 0.0
## Framover-/bakover-lening av overkroppen (radianer, - = framover, + = bakover).
var spine_pitch := 0.0
## Sidelening av overkroppen (radianer, + = høyre, - = venstre).
var spine_roll := 0.0
## Mot-vridning på nakke/hode så blikket holdes framover (radianer, + = venstre).
var head_yaw_counter := 0.0
## Opp/ned-vipp på hodet (radianer, + = opp, - = ned).
var head_pitch := 0.0

## Sverdets målgrep (verdens-koordinater) og orientering fra fysikk-bladet.
var hand_target := Vector3.ZERO
var blade_dir := Vector3.UP
var blade_edge := Vector3.RIGHT
var blade_world_basis := Basis.IDENTITY
## Det visuelle sverdet som låses eksakt til håndflaten etter IK.
var sword_visual: Node3D
## Nåværende sikte (-1..1) og kamp-blanding (0 = kampklar vakt, 1 = aktiv sving).
var aim_local := Vector2.ZERO
var combat_blend := 0.0

## Avstand fra håndledd til midten av håndflaten (meter).
var palm_offset := 0.065
## 0 = bare animasjon, 1 = høyre arm følger sverdet helt.
var arm_weight := 1.0
## 0 = bare animasjon, 1 = venstre arm i full kamp-motvekt.
var left_arm_weight := 0.8

var player: Node3D

## Levende verdensposisjoner lest ut etter ryggrad/arm-IK (brukes av SwordController).
var live_shoulder_world := Vector3.ZERO
var live_palm_world := Vector3.ZERO
var has_live_pose := false

var _spine: PackedInt32Array
var _neck := -1
var _head := -1
var _r_clavicle := -1
var _r_arm := -1
var _r_forearm := -1
var _r_hand := -1
var _l_arm := -1
var _l_forearm := -1
var _l_hand := -1

## Fast rotasjon fra kanonisk hånd-basis (back_of_hand, fingers, thumb) til
## modellens faktiske RightHand-bein i hvilestilling.
var _hand_rest_offset := Basis.IDENTITY


func setup(skeleton: Skeleton3D) -> void:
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
	_l_arm = _find(skeleton, "LeftArm")
	_l_forearm = _find(skeleton, "LeftForeArm")
	_l_hand = _find(skeleton, "LeftHand")

	if _r_hand >= 0:
		# I T-positur ser modellen mot +Z, fingrene peker langs beinets +Y (-X),
		# tommelen peker mot +Z og håndbaken peker mot +Y.
		var rest := skeleton.get_bone_global_rest(_r_hand).basis.orthonormalized()
		var finger := rest.y.normalized()
		var thumb := Vector3.BACK - finger * Vector3.BACK.dot(finger)
		if thumb.length() < 0.01:
			thumb = Vector3.UP - finger * Vector3.UP.dot(finger)
		thumb = thumb.normalized()
		var back := finger.cross(thumb).normalized()
		var canonical := Basis(back, finger, thumb)
		_hand_rest_offset = canonical.inverse() * rest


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
	var unit := maxf(sk_xf.basis.get_scale().x, 0.0001)  # meter per skjelett-enhet
	var player_basis := player.get_global_transform_interpolated().basis.orthonormalized()

	var up_axis := (to_sk.basis * player_basis.y).normalized()
	var right_axis := (to_sk.basis * player_basis.x).normalized()
	var fwd_axis := (to_sk.basis * (-player_basis.z)).normalized()

	# 1) Ryggrad: vri overkroppen, len lett framover i kampstilling og len inn i hugg.
	if not _spine.is_empty():
		var raw_w: Array[float] = [0.25, 0.35, 0.40]
		var w_sum := 0.0
		for idx in _spine.size():
			w_sum += raw_w[mini(idx, raw_w.size() - 1)]
		for idx in _spine.size():
			var w: float = raw_w[mini(idx, raw_w.size() - 1)] / maxf(w_sum, 0.001)
			var rot := Basis(up_axis, spine_yaw * w) \
				* Basis(right_axis, spine_pitch * w) \
				* Basis(fwd_axis, spine_roll * w)
			var bone := _spine[idx]
			var pose := sk.get_bone_global_pose(bone)
			sk.set_bone_global_pose(bone, Transform3D(rot * pose.basis, pose.origin))

	# 2) Nakke og hode: hold blikket rettet mot målet (motvirker ryggrad-vridning).
	var head_bones: Array[int] = []
	var head_weights: Array[float] = []
	if _neck >= 0:
		head_bones.append(_neck)
		head_weights.append(0.4 if _head >= 0 else 1.0)
	if _head >= 0:
		head_bones.append(_head)
		head_weights.append(0.6 if _neck >= 0 else 1.0)
	var pitch_delta := head_pitch - spine_pitch * 0.75
	var roll_counter := -spine_roll * 0.85
	for idx in head_bones.size():
		var w: float = head_weights[idx]
		var rot := Basis(up_axis, head_yaw_counter * w) \
			* Basis(right_axis, pitch_delta * w) \
			* Basis(fwd_axis, roll_counter * w)
		var bone := head_bones[idx]
		var pose := sk.get_bone_global_pose(bone)
		sk.set_bone_global_pose(bone, Transform3D(rot * pose.basis, pose.origin))

	# 3) Høyre kragebein (skulderblad) løftes/roteres mykt mot sverdet så skulderen
	#    ikke ser låst ut ved høye hugg eller sving over brystet.
	var grip_sk := to_sk * hand_target
	if _r_clavicle >= 0 and _r_arm >= 0 and arm_weight > 0.0:
		var clav_pose := sk.get_bone_global_pose(_r_clavicle)
		var sh_pose := sk.get_bone_global_pose(_r_arm)
		var rest_dir := (sh_pose.origin - clav_pose.origin).normalized()
		var to_grip := (grip_sk - clav_pose.origin).normalized()
		if rest_dir.length() > 0.001 and to_grip.length() > 0.001:
			var full_q := Quaternion(rest_dir, to_grip)
			var angle := clampf(full_q.get_angle() * 0.22 * arm_weight, 0.0, deg_to_rad(18.0))
			if angle > 0.001:
				var clav_rot := Basis(full_q.get_axis(), angle)
				clav_pose.basis = clav_rot * clav_pose.basis
				sk.set_bone_global_pose(_r_clavicle, clav_pose)

	# Lagre den levende skulderposisjonen i verden (brukes av SwordController).
	if _r_arm >= 0:
		live_shoulder_world = sk_xf * sk.get_bone_global_pose(_r_arm).origin

	# 4) Høyre arm + hånd: to-ledds IK med korrekt håndflate-til-håndledd offset.
	if _r_arm >= 0 and _r_forearm >= 0 and _r_hand >= 0 and arm_weight > 0.0:
		var arm_pose := sk.get_bone_global_pose(_r_arm)
		var fore_pose := sk.get_bone_global_pose(_r_forearm)
		var hand_pose := sk.get_bone_global_pose(_r_hand)
		var s := arm_pose.origin
		var l1 := s.distance_to(fore_pose.origin)
		var l2 := fore_pose.origin.distance_to(hand_pose.origin)
		var palm_sk := palm_offset / unit

		# Regn ut retningen fra håndledd -> håndflate -> knoker (vinkelrett på bladet,
		# langs eggen + litt mot hjaltet for et naturlig sverdgrep).
		var blade_sk := (to_sk.basis * blade_dir).normalized()
		var edge_sk := (to_sk.basis * blade_edge).normalized()
		edge_sk -= blade_sk * edge_sk.dot(blade_sk)
		if edge_sk.length() < 0.01:
			edge_sk = fwd_axis - blade_sk * fwd_axis.dot(blade_sk)
			if edge_sk.length() < 0.01:
				edge_sk = right_axis - blade_sk * right_axis.dot(blade_sk)
		edge_sk = edge_sk.normalized()

		# Håndflaten peker langs eggen (litt vinklet opp langs bladet, som et ekte håndgrep).
		var palm_dir := (edge_sk + blade_sk * 0.22).normalized()
		# Sørger for at håndflate-retningen er vinkelrett på bladet når vi bygger hånd-basen.
		var finger_dir := (palm_dir - blade_sk * palm_dir.dot(blade_sk)).normalized()

		# Håndleddet plasseres bak grepet langs -palm_dir, så midten av håndflaten
		# havner NØYAKTIG på sverdgrepet.
		var wrist_target := grip_sk - palm_dir * palm_sk
		var to_wrist := wrist_target - s
		var max_reach := (l1 + l2) * 0.985
		var min_reach := maxf(absf(l1 - l2) + 0.02 * (l1 + l2), 0.15 * (l1 + l2))
		var d := clampf(to_wrist.length(), min_reach, max_reach)
		var n := to_wrist.normalized() if to_wrist.length() > 0.0001 else fwd_axis
		var wrist := s + n * d

		# Dynamisk albue-retning: naturlig senket i kampklar stilling, løftet i høye hugg,
		# og trukket litt framover når armen svinger over til venstre.
		var pole_player := Vector3(0.65, -0.95, 0.35)
		pole_player += Vector3(0.35, 0.85, -0.15) * maxf(aim_local.y, 0.0) * combat_blend
		pole_player += Vector3(0.0, -0.20, -0.55) * maxf(-aim_local.x, 0.0) * combat_blend
		pole_player += Vector3(-0.15, -0.25, 0.15) * (1.0 - combat_blend)
		var pole := (to_sk.basis * (player_basis * pole_player)).normalized()
		var bend := pole - n * pole.dot(n)
		if bend.length() < 0.001:
			bend = n.cross(right_axis)
			if bend.length() < 0.001:
				bend = n.cross(up_axis)
		bend = bend.normalized()

		var cos_a := clampf((l1 * l1 + d * d - l2 * l2) / maxf(2.0 * l1 * d, 0.0001), -1.0, 1.0)
		var elbow := s + n * (l1 * cos_a) + bend * (l1 * sqrt(maxf(1.0 - cos_a * cos_a, 0.0)))

		arm_pose.basis = _aim_basis(arm_pose.basis, fore_pose.origin - s, elbow - s)
		sk.set_bone_global_pose(_r_arm, arm_pose)
		fore_pose = sk.get_bone_global_pose(_r_forearm)
		hand_pose = sk.get_bone_global_pose(_r_hand)
		fore_pose.basis = _aim_basis(fore_pose.basis, hand_pose.origin - fore_pose.origin, wrist - fore_pose.origin)
		sk.set_bone_global_pose(_r_forearm, fore_pose)

		# Orienter hånden med kanonisk ramme: fingrene rundt grepet, tommel langs bladet.
		hand_pose = sk.get_bone_global_pose(_r_hand)
		var back_of_hand := finger_dir.cross(blade_sk).normalized()
		var wanted_canonical := Basis(back_of_hand, finger_dir, blade_sk)
		hand_pose.basis = wanted_canonical * _hand_rest_offset
		sk.set_bone_global_pose(_r_hand, hand_pose)

		# Eksakt håndflate-posisjon i verden — låser det visuelle sverdet til hånden!
		var final_hand := sk.get_bone_global_pose(_r_hand)
		var palm_pos_sk := final_hand.origin + palm_dir * palm_sk
		live_palm_world = sk_xf * palm_pos_sk
		has_live_pose = true

		if sword_visual != null:
			sword_visual.global_transform = Transform3D(blade_world_basis, live_palm_world)

	# 5) Venstre arm: naturlig kamp-motvekt foran/til venstre for brystet.
	if _l_arm >= 0 and _l_forearm >= 0 and _l_hand >= 0 and left_arm_weight > 0.01:
		_solve_left_guard(sk, to_sk, player_basis, unit)


func _solve_left_guard(sk: Skeleton3D, to_sk: Transform3D, player_basis: Basis, unit: float) -> void:
	var arm_pose := sk.get_bone_global_pose(_l_arm)
	var fore_pose := sk.get_bone_global_pose(_l_forearm)
	var hand_pose := sk.get_bone_global_pose(_l_hand)
	var s := arm_pose.origin
	var l1 := s.distance_to(fore_pose.origin)
	var l2 := fore_pose.origin.distance_to(hand_pose.origin)

	# Off-hand plasseres bøyd og klart foran venstre side av brystet, og balanserer
	# svakt motsatt av sverdhånden under hugg.
	var offset_player := Vector3(
		-0.06 - aim_local.x * 0.06 * combat_blend,
		-0.21 + aim_local.y * 0.04 * combat_blend,
		-0.22 + aim_local.x * 0.04 * combat_blend
	)
	var target := s + (to_sk.basis * (player_basis * offset_player))
	var to_t := target - s
	var max_reach := (l1 + l2) * 0.90
	var min_reach := 0.25 * (l1 + l2)
	var d := clampf(to_t.length(), min_reach, max_reach)
	var n := to_t.normalized() if to_t.length() > 0.0001 else (to_sk.basis * (-player_basis.z)).normalized()
	var wrist := s + n * d

	var pole := (to_sk.basis * (player_basis * Vector3(-0.7, -0.9, 0.35))).normalized()
	var bend := pole - n * pole.dot(n)
	if bend.length() < 0.001:
		bend = n.cross((to_sk.basis * player_basis.x).normalized())
	bend = bend.normalized()

	var cos_a := clampf((l1 * l1 + d * d - l2 * l2) / maxf(2.0 * l1 * d, 0.0001), -1.0, 1.0)
	var elbow := s + n * (l1 * cos_a) + bend * (l1 * sqrt(maxf(1.0 - cos_a * cos_a, 0.0)))

	var target_arm_basis := _aim_basis(arm_pose.basis, fore_pose.origin - s, elbow - s)
	arm_pose.basis = arm_pose.basis.orthonormalized().slerp(target_arm_basis.orthonormalized(), left_arm_weight)
	sk.set_bone_global_pose(_l_arm, arm_pose)

	fore_pose = sk.get_bone_global_pose(_l_forearm)
	hand_pose = sk.get_bone_global_pose(_l_hand)
	var target_fore_basis := _aim_basis(fore_pose.basis, hand_pose.origin - fore_pose.origin, wrist - fore_pose.origin)
	fore_pose.basis = fore_pose.basis.orthonormalized().slerp(target_fore_basis.orthonormalized(), left_arm_weight)
	sk.set_bone_global_pose(_l_forearm, fore_pose)
	# Unngå ubrukt-parameter-advarsel.
	if unit <= 0.0:
		return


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
