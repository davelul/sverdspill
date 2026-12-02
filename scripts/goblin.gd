class_name Goblin
extends CharacterBody3D
## Goblin: første monster.
##
## - Går mot spilleren og slår når den er nær nok. Slagene treffer bare hvis
##   hånden faktisk når fram til deg.
## - Har egne treffsoner for hode, kropp, armer og bein. Hugg lager et sår
##   akkurat der sverdet traff, med blodsprut.
## - "Tynn hud": hvert sår blør og tapper liv over tid.
## - Harde hugg mot en arm, et bein eller hodet kan kappe delen av. Da faller
##   en løs kroppsdel til bakken, stumpen blør, og goblinen merker det:
##   uten arm kan den ikke slå med den, uten bein halter den, uten hode dør den.

signal died(goblin: Goblin)
signal limb_severed(goblin: Goblin, zone: String)
signal damaged(goblin: Goblin, info: Dictionary)

enum State { IDLE, CHASE, ATTACK, STAGGER, DEAD }

const MODEL_PATH := "res://assets/models/goblin_01.glb"
const PART_DIR := "res://assets/models/"
## Litt mørkere og grønnere enn modellfila, så kroppen passer til de løse delene.
const BODY_TINT := Color(0.66, 0.8, 0.55)

## Navn som vises på skjermen.
const ZONE_NAMES := {
	"head": "hodet", "torso": "kroppen",
	"arm_l": "venstre arm", "arm_r": "høyre arm",
	"leg_l": "venstre bein", "leg_r": "høyre bein",
}

## Treffsoner. mult = hvor mye skade et hugg der gjør på goblinens liv.
## limb_hp = hvor mye delen tåler før den kan kappes av. cut = beinet delen
## kappes ved. shapes = [bein, radius, høyde, midtpunkt langs beinet] i meter.
const ZONES := {
	"head": {"mult": 1.5, "limb_hp": 45.0, "cut": "Head", "stump_r": 0.055,
		"shapes": [["Head", 0.14, 0.28, 0.09]]},
	"torso": {"mult": 1.0,
		"shapes": [["Spine", 0.125, 0.40, 0.045]]},
	"arm_l": {"mult": 0.6, "limb_hp": 30.0, "cut": "LeftArm", "end": "LeftHand", "stump_r": 0.05,
		"shapes": [["LeftArm", 0.05, 0.22, 0.087], ["LeftForeArm", 0.045, 0.38, 0.19]]},
	"arm_r": {"mult": 0.6, "limb_hp": 30.0, "cut": "RightArm", "end": "RightHand", "stump_r": 0.05,
		"shapes": [["RightArm", 0.05, 0.22, 0.087], ["RightForeArm", 0.045, 0.38, 0.19]]},
	"leg_l": {"mult": 0.7, "limb_hp": 40.0, "cut": "LeftUpLeg", "end": "LeftFoot", "stump_r": 0.065,
		"shapes": [["LeftUpLeg", 0.065, 0.30, 0.12], ["LeftLeg", 0.05, 0.32, 0.15]]},
	"leg_r": {"mult": 0.7, "limb_hp": 40.0, "cut": "RightUpLeg", "end": "RightFoot", "stump_r": 0.065,
		"shapes": [["RightUpLeg", 0.065, 0.30, 0.12], ["RightLeg", 0.05, 0.32, 0.15]]},
}

## De løse kroppsdelene: [fil, akse fra kuttflaten og utover, lengde i meter, tykkelse, boks].
const PARTS := {
	"arm_l": ["goblin_arm_venstre.glb", "x", 0.56, 0.055, Vector3.ZERO],
	"arm_r": ["goblin_arm_hoyre.glb", "z", 0.56, 0.055, Vector3.ZERO],
	"leg_l": ["goblin_bein_venstre.glb", "z", 0.62, 0.065, Vector3.ZERO],
	"leg_r": ["goblin_bein_hoyre.glb", "z", 0.62, 0.065, Vector3.ZERO],
	"head": ["goblin_hode.glb", "", 0.55, 0.15, Vector3(0.28, 0.32, 0.34)],
	"torso": ["goblin_overkropp.glb", "", 0.54, 0.16, Vector3(0.34, 0.50, 0.20)],
}

@export var max_health := 100.0
## Hvor stor goblinen er i forhold til modellfila (1.0 = 1,2 meter høy).
@export var body_scale := 1.2
## Tynn hud = sårene blør og tapper liv over tid. Tykk hud/rustning blør ikke.
@export var thin_skin := true
@export var run_speed := 3.2
@export var limp_speed := 0.9
## Hvor nær goblinen går før den begynner å slå (meter mellom midtpunktene).
@export var attack_range := 1.05
@export var punch_damage := 7.0
## Så nær presser goblinen seg mens den slår.
@export var press_distance := 0.8
## Hvor nær spillerens midtpunkt hånden må komme for at slaget skal treffe.
@export var punch_reach := 0.6
## Hvor langt unna goblinen oppdager spilleren.
@export var sight_range := 40.0
## Et hugg må gjøre minst så mye skade for å kunne kappe av noe.
@export var sever_min_damage := 14.0
## Så hardt hugg kapper av en del med en gang når goblinen er svekket.
@export var hard_hit := 25.0
## Et så hardt siste hugg mot kroppen deler goblinen i biter.
@export var burst_damage := 30.0
## Hvor mye liv et sår tapper per sekund, per skadepoeng i hugget.
@export var bleed_per_damage := 0.05
@export var bleed_seconds := 6.0
## Hvor mye liv en avkappet stump tapper per sekund.
@export var stump_bleed := 5.0
## Slår av angrep og gange (brukes i tester og demo).
@export var passive := false

static var debug_show_zones := false

var health := 100.0
var state: State = State.IDLE
var target: Node3D
var wound_count := 0
var severed := {}

var _model: Node3D
var _skel: Skeleton3D
var _anim: AnimationPlayer
var _anims := {}
var _anchors := {}  # bein-nummer -> Node3D som følger beinet
var _zone_bodies := {}  # sone -> Array[HitZone]
var _limb_hp := {}
var _bleeds: Array = []
var _wounds: Array = []
var _state_time := 0.0
var _attack_cooldown := 0.0
var _knock := Vector3.ZERO
var _tilt := Vector2.ZERO
var _hand_prev := {}
var _hand_cooldown := {}
var _drip_timer := 0.0
var _attack_move := Vector3.ZERO
var _stuck_time := 0.0
var _sidestep := 0.0
var _sidestep_dir := 1.0
var _stump_drips: Array = []
var _bar: Node3D
var _bar_fill: QuadMesh
var _ragdoll: GoblinRagdoll
var _unit := 1.0
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")


## Laster goblinen og de løse delene på forhånd (unngår hakk midt i kampen).
static func preload_assets() -> void:
	SeveredPart.preload_model(MODEL_PATH)
	for zone in PARTS:
		SeveredPart.preload_model(PART_DIR + PARTS[zone][0])


## Tegner goblinen og delene én gang, bitte små, så grafikken er klar før
## første goblin dukker opp (ellers hakker spillet i nettleseren).
static func warm_up(holder: Node3D) -> void:
	var body := SeveredPart.visual_copy(MODEL_PATH, BODY_TINT)
	if body:
		holder.add_child(body)
	for zone in PARTS:
		var part := SeveredPart.visual_copy(PART_DIR + PARTS[zone][0], SeveredPart.PART_TINT)
		if part:
			holder.add_child(part)
	Blood.warm_up(holder)


func _ready() -> void:
	health = max_health
	collision_layer = 32
	collision_mask = 1 | 2 | 4 | 8 | 32
	var shape := get_node_or_null("Shape") as CollisionShape3D
	if shape == null:
		shape = CollisionShape3D.new()
		shape.name = "Shape"
		add_child(shape)
	var cap := CapsuleShape3D.new()
	cap.radius = 0.24 * body_scale
	cap.height = 1.15 * body_scale
	shape.shape = cap
	shape.position = Vector3(0, 0.575 * body_scale, 0)
	_setup_model()
	_build_health_bar()
	_play("idle")


func _setup_model() -> void:
	if not ResourceLoader.exists(MODEL_PATH):
		return
	var scene := load(MODEL_PATH) as PackedScene
	if scene == null:
		return
	_model = scene.instantiate() as Node3D
	add_child(_model)
	# Meshy-figurer ser mot +Z, mens "framover" i spillet er -Z.
	_model.rotation.y = PI
	_model.scale = Vector3.ONE * body_scale
	var skeletons := _model.find_children("*", "Skeleton3D", true, false)
	var players := _model.find_children("*", "AnimationPlayer", true, false)
	if skeletons.is_empty():
		return
	_skel = skeletons[0] as Skeleton3D
	SeveredPart.make_matte(_model, BODY_TINT)
	_unit = maxf(_skel.global_transform.basis.get_scale().x, 0.0001)
	if not players.is_empty():
		_anim = players[0] as AnimationPlayer
		for a in _anim.get_animation_list():
			var low := a.to_lower()
			var key := ""
			if "idle" in low:
				key = "idle"
			elif "walk" in low:
				key = "walk"
			elif "run" in low:
				key = "run"
			elif "punch" in low or "attack" in low:
				key = "attack"
			elif "dead" in low or "death" in low or "die" in low:
				key = "dead"
			if key != "" and not _anims.has(key):
				_anims[key] = a
				_anim.get_animation(a).loop_mode = Animation.LOOP_NONE if key in ["attack", "dead"] else Animation.LOOP_LINEAR
	_build_zones()
	_skel.skeleton_updated.connect(_update_anchors)
	_update_anchors()


## Finner et bein uansett om navnet er "mixamorig:Head", "mixamorig_Head" eller "Head".
func _bone(short_name: String) -> int:
	if _skel == null:
		return -1
	for i in _skel.get_bone_count():
		var n := _skel.get_bone_name(i)
		if n == short_name or n.ends_with("_" + short_name) or n.ends_with(":" + short_name):
			return i
	return -1


## En usynlig node som følger et bein (i meter, uten skjelettets skalering).
func _anchor(bone_name: String) -> Node3D:
	var idx := _bone(bone_name)
	if idx < 0:
		return null
	if _anchors.has(idx):
		return _anchors[idx]
	var node := Node3D.new()
	node.name = "Anker_" + bone_name
	node.top_level = true
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(node)
	_anchors[idx] = node
	return node


func _bone_transform(idx: int, sk_xf: Transform3D) -> Transform3D:
	var pose := _skel.get_bone_global_pose(idx)
	return Transform3D((sk_xf.basis * pose.basis).orthonormalized(), sk_xf * pose.origin)


func _update_anchors() -> void:
	if _skel == null or not is_inside_tree():
		return
	var sk_xf := _skel.get_global_transform_interpolated()
	for idx in _anchors:
		(_anchors[idx] as Node3D).global_transform = _bone_transform(idx, sk_xf)


func _build_zones() -> void:
	for zone in ZONES:
		var def: Dictionary = ZONES[zone]
		_zone_bodies[zone] = []
		if def.has("limb_hp"):
			_limb_hp[zone] = def.limb_hp
		for s in def.shapes:
			var anchor := _anchor(s[0])
			if anchor == null:
				continue
			var body := HitZone.new()
			body.monster = self
			body.zone = zone
			body.sync_to_physics = false
			body.collision_layer = 64
			body.collision_mask = 0
			var cs := CollisionShape3D.new()
			var cap := CapsuleShape3D.new()
			cap.radius = s[1] * body_scale
			cap.height = maxf(s[2], s[1] * 2.0) * body_scale
			cs.shape = cap
			body.add_child(cs)
			anchor.add_child(body)
			body.position = Vector3(0, s[3] * body_scale, 0)
			_zone_bodies[zone].append(body)
			if debug_show_zones:
				var mi := MeshInstance3D.new()
				var mesh := CapsuleMesh.new()
				mesh.radius = cap.radius
				mesh.height = cap.height
				var mat := StandardMaterial3D.new()
				mat.albedo_color = Color(1, 1, 0, 0.35)
				mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				mesh.material = mat
				mi.mesh = mesh
				body.add_child(mi)
		if def.has("cut"):
			_anchor(def.cut)
		if def.has("end"):
			_anchor(def.end)


func _build_health_bar() -> void:
	_bar = Node3D.new()
	_bar.position = Vector3(0, 1.38 * body_scale, 0)
	_bar.visible = false
	add_child(_bar)
	var back := MeshInstance3D.new()
	var back_mesh := QuadMesh.new()
	back_mesh.size = Vector2(0.44, 0.06)
	back_mesh.material = _bar_material(Color(0, 0, 0, 0.6))
	back.mesh = back_mesh
	back.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bar.add_child(back)
	var fill := MeshInstance3D.new()
	_bar_fill = QuadMesh.new()
	_bar_fill.size = Vector2(0.4, 0.034)
	_bar_fill.center_offset = Vector3(0, 0, 0.002)
	_bar_fill.material = _bar_material(Color(0.9, 0.12, 0.1))
	fill.mesh = _bar_fill
	fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bar.add_child(fill)


func _bar_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	if color.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return mat


func _update_health_bar() -> void:
	if _bar == null:
		return
	var ratio := clampf(health / max_health, 0.0, 1.0)
	_bar.visible = state != State.DEAD and ratio < 1.0
	_bar_fill.size = Vector2(0.4 * ratio, 0.034)
	_bar_fill.center_offset = Vector3(-0.2 * (1.0 - ratio), 0, 0.002)


func is_dead() -> bool:
	return state == State.DEAD


func arms_left() -> int:
	return (0 if severed.has("arm_l") else 1) + (0 if severed.has("arm_r") else 1)


func legs_left() -> int:
	return (0 if severed.has("leg_l") else 1) + (0 if severed.has("leg_r") else 1)


## Hvor mye liv goblinen taper per sekund av blødning akkurat nå.
func bleed_rate() -> float:
	var total := 0.0
	for b in _bleeds:
		total += b.rate
	return total


func _play(key: String, speed: float = 1.0, blend: float = 0.2) -> void:
	if _anim == null or not _anims.has(key):
		return
	if _anim.current_animation == _anims[key] and _anim.is_playing():
		_anim.speed_scale = speed
		return
	_anim.play(_anims[key], blend)
	_anim.speed_scale = speed


func _set_state(s: State) -> void:
	state = s
	_state_time = 0.0


func _process(delta: float) -> void:
	# Holder avkappede deler skjult (beinet krympes til ingenting).
	if _skel:
		for zone in severed:
			var idx: int = severed[zone]
			if idx >= 0:
				_skel.set_bone_pose_scale(idx, Vector3.ONE * 0.001)
	_update_anchors()
	if _model and _ragdoll == null:
		_tilt = _tilt.lerp(Vector2.ZERO, 1.0 - exp(-7.0 * delta))
		_model.rotation = Vector3(_tilt.y, PI, _tilt.x)


func _physics_process(delta: float) -> void:
	if state == State.DEAD and _ragdoll != null:
		return
	_state_time += delta
	_attack_cooldown = maxf(_attack_cooldown - delta, 0.0)
	if not is_on_floor():
		velocity.y -= _gravity * delta
	_knock = _knock.lerp(Vector3.ZERO, 1.0 - exp(-6.0 * delta))
	var want := Vector3.ZERO

	if state != State.DEAD:
		_tick_bleeding(delta)

	match state:
		State.IDLE:
			_play("idle")
			if not passive and _target_alive() and _target_distance() < sight_range:
				_set_state(State.CHASE)
		State.CHASE:
			want = _chase(delta)
		State.ATTACK:
			_attack_move = Vector3.ZERO
			_attack(delta)
			want = _attack_move
		State.STAGGER:
			if _state_time > 0.28:
				_set_state(State.IDLE if passive else State.CHASE)
		State.DEAD:
			pass

	velocity.x = want.x + _knock.x
	velocity.z = want.z + _knock.z
	var before := global_position
	move_and_slide()
	# Står goblinen fast bak noe (en kasse), går den et par skritt sidelengs.
	if state == State.CHASE and want.length() > 0.5:
		var moved := global_position.distance_to(before) / maxf(delta, 0.0001)
		_stuck_time = _stuck_time + delta if moved < want.length() * 0.3 else 0.0
		if _stuck_time > 0.4:
			_stuck_time = 0.0
			_sidestep = 0.7
			_sidestep_dir = 1.0 if randf() < 0.5 else -1.0


func _target_alive() -> bool:
	return is_instance_valid(target) and not (target.get("dead") == true)


func _target_distance() -> float:
	var d := target.global_position - global_position
	d.y = 0.0
	return d.length()


func _face(dir: Vector3, delta: float, rate: float) -> void:
	if dir.length() < 0.01:
		return
	rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), 1.0 - exp(-rate * delta))


func _chase(delta: float) -> Vector3:
	if passive or not _target_alive():
		_set_state(State.IDLE)
		return Vector3.ZERO
	var to := target.global_position - global_position
	to.y = 0.0
	var dist := to.length()
	var dir := to / maxf(dist, 0.001)
	_face(dir, delta, 9.0)
	if dist <= attack_range:
		if arms_left() > 0 and _attack_cooldown <= 0.0:
			_set_state(State.ATTACK)
			_hand_cooldown.clear()
			_hand_prev.clear()
			_play("attack", 1.15, 0.12)
		else:
			_play("idle")
		return Vector3.ZERO
	if _sidestep > 0.0:
		_sidestep -= delta
		dir = (dir * 0.3 + Vector3(-dir.z, 0.0, dir.x) * _sidestep_dir).normalized()
	# Med ett bein halter goblinen sakte av gårde.
	if legs_left() < 2:
		_play("walk", 0.75)
		return dir * limp_speed
	_play("run", 1.0)
	return dir * run_speed


func _attack(delta: float) -> void:
	if not _target_alive():
		_set_state(State.IDLE)
		return
	var to := target.global_position - global_position
	to.y = 0.0
	_face(to.normalized(), delta, 4.0)
	# Presser seg litt nærmere mens den slår, så slagene når fram.
	if to.length() > press_distance:
		_attack_move = to.normalized() * 0.9
	_check_punches(delta)
	var done: bool = _anim == null or not _anim.is_playing() or _anim.current_animation != _anims.get("attack", "")
	var fled := to.length() > attack_range * 1.9 and _state_time > 0.5
	if done or fled or arms_left() == 0:
		_attack_cooldown = 1.0
		_set_state(State.CHASE)


## Et slag treffer når en hånd som er i fart kommer helt bort til spilleren.
func _check_punches(delta: float) -> void:
	if _skel == null:
		return
	var sk_xf := _skel.global_transform
	for hand in ["LeftHand", "RightHand"]:
		var zone := "arm_l" if hand == "LeftHand" else "arm_r"
		if severed.has(zone):
			continue
		var idx := _bone(hand)
		if idx < 0:
			continue
		var pos: Vector3 = sk_xf * _skel.get_bone_global_pose(idx).origin
		var prev: Vector3 = _hand_prev.get(hand, pos)
		_hand_prev[hand] = pos
		_hand_cooldown[hand] = maxf(_hand_cooldown.get(hand, 0.0) - delta, 0.0)
		# Bare hender som er på vei MOT spilleren teller (ikke når armen trekkes tilbake),
		# og ikke helt i starten mens goblinen går over i slag-stillingen.
		var rel := pos - target.global_position
		var toward := Vector3(-rel.x, 0.0, -rel.z).normalized()
		var speed := (pos - prev).dot(toward) / maxf(delta, 0.0001)
		if speed < 1.2 or _hand_cooldown[hand] > 0.0 or _state_time < 0.25:
			continue
		var side := Vector2(rel.x, rel.z).length()
		if side < punch_reach and rel.y > 0.1 and rel.y < 1.9:
			_hand_cooldown[hand] = 0.8
			if target.has_method("take_damage"):
				target.take_damage(punch_damage, global_position)


func _tick_bleeding(delta: float) -> void:
	if _bleeds.is_empty():
		return
	var loss := 0.0
	for b in _bleeds:
		loss += b.rate * delta
		b.time -= delta
	_bleeds = _bleeds.filter(func(b): return b.time > 0.0)
	health -= loss
	_update_health_bar()
	# Blodflekker på bakken under en goblin som blør.
	_drip_timer -= delta
	if _drip_timer <= 0.0:
		_drip_timer = randf_range(0.35, 0.8)
		Blood.splat(_fx_root(), global_position + Vector3(randf_range(-0.2, 0.2), 0.3, randf_range(-0.2, 0.2)), randf_range(0.04, 0.09))
	if health <= 0.0:
		_die({})


func _fx_root() -> Node:
	var scene := get_tree().current_scene
	return scene if scene else get_parent()


## Sverdet presses rolig mot goblinen: den blir dyttet litt, men tar ikke skade.
func push(info: Dictionary) -> void:
	if state == State.DEAD:
		return
	var dir: Vector3 = info.get("direction", Vector3.ZERO)
	dir.y = 0.0
	_knock += dir.normalized() * 0.05 if dir.length() > 0.01 else Vector3.ZERO
	_knock = _knock.limit_length(1.2)


## Et hugg traff. info kommer fra sverdet (punkt, retning, skade) pluss sonen.
func take_hit(info: Dictionary) -> void:
	if state == State.DEAD:
		return
	var zone: String = info.get("zone", "torso")
	if not ZONES.has(zone):
		zone = "torso"
	var def: Dictionary = ZONES[zone]
	var raw: float = info.get("damage", 0.0)
	var dealt: float = raw * def.mult
	var point: Vector3 = info.get("point", global_position + Vector3.UP * 0.8)
	var dir: Vector3 = info.get("direction", -global_basis.z)
	var normal: Vector3 = info.get("normal", -dir)
	info["damage_dealt"] = dealt
	info["target_name"] = "goblin"

	# Sår og blod akkurat der sverdet traff, i hoggretningen.
	_add_wound(zone, point, normal, dir, raw)
	Blood.spray(_fx_root(), point, dir, clampi(int(6 + raw * 0.5), 6, 26), lerpf(2.0, 5.0, clampf(raw / 40.0, 0.0, 1.0)))
	Blood.number(_fx_root(), point, ("%d!" if raw >= hard_hit else "%d") % roundi(dealt), raw >= hard_hit)
	if thin_skin:
		_bleeds.append({"rate": raw * bleed_per_damage, "time": bleed_seconds})

	health -= dealt

	# Avkapping: delen er utslitt, eller goblinen er svekket og hugget er hardt.
	var cut_off := false
	if def.has("limb_hp") and not severed.has(zone):
		_limb_hp[zone] -= raw
		var weakened := health <= max_health * 0.5
		if raw >= sever_min_damage and (_limb_hp[zone] <= 0.0 or (weakened and raw >= hard_hit)):
			cut_off = true
	var killing := health <= 0.0
	# Et hardt nok dødshugg mot hodet tar alltid hodet av.
	if zone == "head" and killing and raw >= sever_min_damage:
		cut_off = true

	if cut_off:
		_sever(zone, dir)
		info["severed"] = zone
	if zone == "torso" and killing and raw >= burst_damage:
		info["burst"] = true
		_burst(dir)

	damaged.emit(self, info)
	_update_health_bar()

	if health <= 0.0 or severed.has("head") or legs_left() == 0:
		info["killed"] = true
		_die(info)
	else:
		# Rykker til og blir dyttet litt bakover av hugget.
		var flat := Vector3(dir.x, 0.0, dir.z)
		_knock += flat.normalized() * clampf(raw * 0.09, 0.6, 3.2) if flat.length() > 0.01 else Vector3.ZERO
		var local := global_basis.inverse() * dir
		_tilt = Vector2(local.x, -local.z) * clampf(raw / 40.0, 0.2, 1.0) * 0.5
		_set_state(State.STAGGER)
		_play("idle", 1.0, 0.1)


func _add_wound(zone: String, point: Vector3, normal: Vector3, dir: Vector3, raw: float) -> void:
	wound_count += 1
	var bodies: Array = _zone_bodies.get(zone, [])
	# Såret festes til det beinet i sonen som er nærmest treffpunktet.
	var parent: Node3D = null
	var best := INF
	for b in bodies:
		if not is_instance_valid(b):
			continue
		var d: float = (b as Node3D).global_position.distance_to(point)
		if d < best:
			best = d
			parent = (b as Node3D).get_parent() as Node3D
	if parent == null:
		return
	var length := clampf(0.09 + raw * 0.006, 0.09, 0.32)
	var wound := Blood.gash(parent, point, normal, dir, length)
	if thin_skin:
		Blood.drip(wound, Vector3.ZERO, bleed_seconds, 5.0, 0.35)
	_wounds.append(wound)
	while _wounds.size() > 14:
		var old = _wounds.pop_front()
		if is_instance_valid(old):
			old.queue_free()


## Kapper av en del: skjuler den på goblinen og slipper en løs del i bakken.
func _sever(zone: String, dir: Vector3) -> void:
	if severed.has(zone) or not ZONES[zone].has("cut"):
		return
	var def: Dictionary = ZONES[zone]
	var cut_idx := _bone(def.cut)
	severed[zone] = cut_idx
	for b in _zone_bodies.get(zone, []):
		if is_instance_valid(b):
			(b as HitZone).collision_layer = 0
			b.queue_free()
	_zone_bodies[zone] = []

	var joint_xf := _spawn_part(zone, dir)

	# Skjul delen på goblinen og sett en blodig stump der den satt.
	if cut_idx >= 0:
		_skel.set_bone_pose_scale(cut_idx, Vector3.ONE * 0.001)
	# Sår som satt på delen som forsvant, fjernes.
	for s in def.shapes:
		var limb_anchor := _anchor(s[0])
		if limb_anchor:
			for c in limb_anchor.get_children():
				_wounds.erase(c)
				c.queue_free()
	var anchor := _anchor(def.cut)
	if anchor:
		Blood.stump(anchor, Vector3.ZERO, Vector3.UP, def.stump_r * body_scale)
		_stump_drips.append(Blood.drip(anchor, Vector3.ZERO, 0.0, 16.0, 1.4))
	Blood.spray(_fx_root(), joint_xf.origin, dir + Vector3.UP * 0.6, 26, 5.0)
	_bleeds.append({"rate": stump_bleed, "time": 9999.0})
	limb_severed.emit(self, zone)


## Lager den løse delen der den satt på kroppen. Returnerer leddets plassering.
func _spawn_part(zone: String, dir: Vector3) -> Transform3D:
	var def: Dictionary = ZONES[zone] if ZONES.has(zone) else {}
	var p: Array = PARTS[zone]
	var sk_xf := _skel.global_transform
	var forward := -global_basis.z
	var joint := global_position + Vector3.UP * 0.7
	var y := Vector3.UP
	var center := joint
	var z := forward
	if zone == "head":
		var head := _bone_transform(_bone("Head"), sk_xf)
		joint = head.origin
		y = head.basis.y
		center = joint + y * 0.09 * body_scale
	elif zone == "torso":
		var spine := _bone_transform(_bone("Spine"), sk_xf)
		joint = spine.origin
		y = spine.basis.y
		center = joint - y * 0.02 * body_scale
	else:
		joint = (sk_xf * _skel.get_bone_global_pose(_bone(def.cut)).origin)
		var tip: Vector3 = sk_xf * _skel.get_bone_global_pose(_bone(def.end)).origin
		y = (tip - joint).normalized() if tip.distance_to(joint) > 0.01 else Vector3.DOWN
		center = joint + y * (p[2] as float) * body_scale * 0.5
		z = -forward  # kneet/albuen peker framover
	z = z - y * z.dot(y)
	if z.length() < 0.05:
		z = y.cross(Vector3.RIGHT)
	z = z.normalized()
	var x := y.cross(z).normalized()
	var part := SeveredPart.create(PART_DIR + p[0], p[1], (p[2] as float) * body_scale, (p[3] as float) * body_scale, (p[4] as Vector3) * body_scale)
	var flat := Vector3(dir.x, 0.0, dir.z)
	flat = flat.normalized() if flat.length() > 0.01 else forward
	var vel := velocity + flat * randf_range(1.6, 2.8) + Vector3.UP * randf_range(1.5, 2.6)
	var cut_end := Vector3(0, -(p[2] as float) * 0.5, 0) * body_scale if p[1] != "" else Vector3(0, -0.12, 0) * body_scale
	part.launch(_fx_root(), Transform3D(Basis(x, y, z), center), vel, cut_end)
	return Transform3D(Basis(x, y, z), joint)


## Et knusende siste hugg mot kroppen: goblinen går i biter.
func _burst(dir: Vector3) -> void:
	for zone in ["head", "arm_l", "arm_r", "leg_l", "leg_r"]:
		if not severed.has(zone):
			severed[zone] = -1
			_spawn_part(zone, dir + Vector3(randf_range(-0.6, 0.6), 0, randf_range(-0.6, 0.6)))
	severed["torso"] = -1
	_spawn_part("torso", dir)
	Blood.spray(_fx_root(), global_position + Vector3.UP * 0.75, dir + Vector3.UP, 30, 5.5)
	Blood.splat(_fx_root(), global_position, 0.3, 0.3)
	if _model:
		_model.visible = false
	for idx in _anchors:
		for c in (_anchors[idx] as Node3D).get_children():
			c.queue_free()


func _stop_stump_drips() -> void:
	for d in _stump_drips:
		if is_instance_valid(d):
			d.emitting = false


func _die(info: Dictionary) -> void:
	if state == State.DEAD:
		return
	var death_vel := velocity
	_set_state(State.DEAD)
	health = 0.0
	_bleeds.clear()
	_knock = Vector3.ZERO
	velocity = Vector3.ZERO
	if _bar:
		_bar.visible = false
	collision_layer = 0
	collision_mask = 0
	for zone in _zone_bodies:
		for b in _zone_bodies[zone]:
			if is_instance_valid(b):
				(b as HitZone).collision_layer = 0
	if _model and _model.visible:
		if _skel:
			if _anim:
				_anim.stop()
			_ragdoll = GoblinRagdoll.activate(self, _skel, severed, body_scale, death_vel, info)
		else:
			_play("dead", 1.0, 0.15)
		# Blodpøl som brer seg under kroppen.
		Blood.splat(_fx_root(), global_position - global_basis.z * 0.2, 0.3, 1.4)
	died.emit(self)
	# Stumpene slutter å sprute etter noen sekunder.
	var stop := create_tween()
	stop.tween_interval(4.0)
	stop.tween_callback(_stop_stump_drips)
	# Liket blir liggende en stund, og synker så ned i bakken.
	var tw := create_tween()
	tw.tween_interval(25.0)
	tw.tween_callback(func(): set_physics_process(false))
	if _ragdoll:
		tw.tween_callback(func(): _ragdoll.begin_sink(2.5))
		tw.tween_interval(2.6)
	else:
		tw.tween_property(self, "position:y", position.y - 1.2, 2.5)
	tw.tween_callback(queue_free)
