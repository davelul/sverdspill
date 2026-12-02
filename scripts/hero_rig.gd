class_name HeroRig
extends SkeletonModifier3D
## Styrer overkroppen og sverdarmen til helten med kode, oppå animasjonene.
##
## Beina følger gå/løp-animasjonene. Deretter gjør denne to ting hvert bilde:
##  1. Vrir ryggraden, så overkroppen peker dit sverdet er (og holder seg
##     vendt framover selv om beina løper sidelengs).
##  2. Plasserer høyre arm slik at hånden holder rundt sverdgrepet
##     (to-ledds "invers kinematikk": skulder -> albue -> håndledd).

## Total vridning av overkroppen rundt loddrett akse (radianer, i spillerens rom).
var twist := 0.0
## Hvor hånden skal være (verdens-koordinater) og hvilken vei sverdet peker.
var hand_target := Vector3.ZERO
var blade_dir := Vector3.UP
var blade_edge := Vector3.RIGHT
## Avstand fra håndledd til midten av håndflaten (meter).
var palm_offset := 0.07
## 0 = bare animasjon, 1 = armen følger sverdet helt.
var arm_weight := 1.0
## Hvilken vei albuen peker (i spillerens rom).
var elbow_pole := Vector3(0.6, -1.0, 0.5)
var player: Node3D

var _spine: PackedInt32Array
var _arm := -1
var _forearm := -1
var _hand := -1
## Hvilken av håndbeinets akser som går på tvers av hånden (0 = X, 2 = Z).
var _hand_width_axis := 2


func setup(skeleton: Skeleton3D) -> void:
	_spine = PackedInt32Array()
	for n in ["Spine", "Spine1", "Spine2"]:
		var i := _find(skeleton, n)
		if i >= 0:
			_spine.append(i)
	_arm = _find(skeleton, "RightArm")
	_forearm = _find(skeleton, "RightForeArm")
	_hand = _find(skeleton, "RightHand")
	if _hand >= 0:
		# I T-positur peker håndflaten ned, så bredde-aksen er den som ligger vannrett.
		var rest := skeleton.get_bone_global_rest(_hand).basis.orthonormalized()
		_hand_width_axis = 0 if absf(rest.x.y) < absf(rest.z.y) else 2


## Finner et bein uansett om navnet er "mixamorig_RightArm", "RightArm" osv.
static func _find(skeleton: Skeleton3D, short_name: String) -> int:
	for i in skeleton.get_bone_count():
		var n := skeleton.get_bone_name(i)
		if n == short_name or n.ends_with("_" + short_name) or n.ends_with(":" + short_name):
			return i
	return -1


## Skulderleddets plassering og armlengden i hvilestilling (i skjelettets rom).
func measure(skeleton: Skeleton3D) -> Dictionary:
	if _arm < 0 or _forearm < 0 or _hand < 0:
		return {}
	var s := skeleton.get_bone_global_rest(_arm).origin
	var e := skeleton.get_bone_global_rest(_forearm).origin
	var h := skeleton.get_bone_global_rest(_hand).origin
	return {"shoulder": s, "upper": s.distance_to(e), "lower": e.distance_to(h)}


func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null or player == null:
		return
	var sk_xf := sk.get_global_transform_interpolated()
	var to_sk := sk_xf.affine_inverse()
	var unit := sk_xf.basis.get_scale().x  # meter per skjelett-enhet
	var player_basis := player.get_global_transform_interpolated().basis

	# 1) Vri ryggraden.
	if not _spine.is_empty() and absf(twist) > 0.0005:
		var axis := (to_sk.basis * player_basis.y).normalized()
		var step := Basis(axis, twist / float(_spine.size()))
		for i in _spine:
			var pose := sk.get_bone_global_pose(i)
			sk.set_bone_global_pose(i, Transform3D(step * pose.basis, pose.origin))

	# 2) Høyre arm mot sverdgrepet.
	if _arm < 0 or arm_weight <= 0.0:
		return
	var arm_pose := sk.get_bone_global_pose(_arm)
	var fore_pose := sk.get_bone_global_pose(_forearm)
	var hand_pose := sk.get_bone_global_pose(_hand)
	var s := arm_pose.origin
	var l1 := s.distance_to(fore_pose.origin)
	var l2 := fore_pose.origin.distance_to(hand_pose.origin)
	var target := to_sk * hand_target
	# Håndleddet stopper litt før grepet, så håndflaten havner på grepet.
	var to_target := target - s
	var palm := palm_offset / maxf(unit, 0.0001)
	var d := clampf(to_target.length() - palm, 0.05 * (l1 + l2), (l1 + l2) * 0.999)
	var n := to_target.normalized()
	var wrist := s + n * d

	var cos_a := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	var pole := (to_sk.basis * (player_basis * elbow_pole)).normalized()
	var bend := pole - n * pole.dot(n)
	if bend.length() < 0.001:
		bend = n.cross(Vector3.RIGHT)
	bend = bend.normalized()
	var elbow := s + n * (l1 * cos_a) + bend * (l1 * sqrt(maxf(1.0 - cos_a * cos_a, 0.0)))

	arm_pose.basis = _aim_basis(arm_pose.basis, fore_pose.origin - s, elbow - s)
	sk.set_bone_global_pose(_arm, arm_pose)
	fore_pose = sk.get_bone_global_pose(_forearm)
	hand_pose = sk.get_bone_global_pose(_hand)
	fore_pose.basis = _aim_basis(fore_pose.basis, hand_pose.origin - fore_pose.origin, wrist - fore_pose.origin)
	sk.set_bone_global_pose(_forearm, fore_pose)

	# Hånden: fingrene peker videre langs underarmen, og håndflaten vris
	# slik at den ligger rundt grepet (sverdet står på tvers av fingrene).
	hand_pose = sk.get_bone_global_pose(_hand)
	var fingers := (target - hand_pose.origin)
	var blade := (to_sk.basis * blade_dir).normalized()
	fingers -= blade * fingers.dot(blade)
	if fingers.length() > 0.001:
		fingers = fingers.normalized()
		# Beinets Y-akse peker mot fingrene. Håndens bredde-akse (tommel til
		# lillefinger) legges langs bladet, så håndflaten ligger mot grepet.
		var y := fingers
		var wanted: Basis
		var alt: Basis
		if _hand_width_axis == 2:
			wanted = Basis(y.cross(blade), y, blade)
			alt = Basis(y.cross(-blade), y, -blade)
		else:
			wanted = Basis(blade, y, blade.cross(y))
			alt = Basis(-blade, y, (-blade).cross(y))
		# Behold den varianten som ligger nærmest dagens stilling (unngår vridd håndledd).
		var cur := hand_pose.basis.orthonormalized()
		if cur.x.dot(alt.x) + cur.z.dot(alt.z) > cur.x.dot(wanted.x) + cur.z.dot(wanted.z):
			wanted = alt
		hand_pose.basis = wanted
		sk.set_bone_global_pose(_hand, hand_pose)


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
