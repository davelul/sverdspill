extends Node3D
## Hovedscenen: treningsplassen med dukke, kasser og goblins.
## Håndterer startmenyen (Spill-knapp), pausemeny med innstillinger, visning
## av liv, sverdfart og treff, goblins som dukker opp, og "Du døde"-skjermen.

const SETTINGS_PATH := "user://innstillinger_v8.cfg"
const GOBLIN_SCENE := preload("res://scenes/goblin.tscn")

## Slå av for å få være i fred med treningsdukka (brukes også av testene).
var spawn_enabled := true
var goblins: Array = []
var kills := 0

@onready var player: Player = $Player
@onready var dummy: TrainingDummy = $TrainingDummy

var _overlay: Control
var _settings_panel: Control
var _hud: Control
var _speed_bar: ProgressBar
var _swing_label: Label
var _stance_label: Label
var _hit_label: Label
var _sliders := {}
var _aim_ui: Control
var _play_button: Button
var _sfx: Sfx
var _last_thud := 0.0
var _hitstop_until := 0
var _slowmo_until := 0
var _health_bar: ProgressBar
var _kills_label: Label
var _hurt_flash: ColorRect
var _death: Control
var _death_label: Label
var _started := false
var _spawn_timer := 0.0
var _player_start := Transform3D.IDENTITY


func _ready() -> void:
	_player_start = player.transform
	_build_ui()
	_load_settings()
	Goblin.preload_assets()
	player.health_changed.connect(_on_player_health)
	player.hurt.connect(_on_player_hurt)
	player.died.connect(_on_player_died)
	_sfx = Sfx.new()
	add_child(_sfx)
	player.footstep.connect(_sfx.footstep)
	player.jumped.connect(_sfx.jump)
	player.landed.connect(_sfx.land)
	player.sword.guard_engaged.connect(_sfx.guard_ready)
	dummy.hit_registered.connect(_on_hit)
	player.sword.hit_landed.connect(_on_any_hit)
	player.sword.swing_started.connect(_on_swing_started)
	player.sword.blocked.connect(_on_blocked)
	player.sword.swing_started.connect(func(): _swing_label.visible = true)
	player.sword.swing_ended.connect(func(): _swing_label.visible = false)
	_set_playing(false)
	_warm_up_effects()
	if _demo_requested():
		_start_demo()
		return
	# La spillet gå noen få bilder før det settes på pause bak menyen, så
	# kameraet og figuren rekker å komme på plass.
	get_tree().paused = false
	for i in 12:
		await get_tree().physics_frame
	if _overlay.visible:
		get_tree().paused = true


## Fanger opp Esc-tasten også mens spillet står på pause (menyen er åpen).
class EscCatcher extends Node:
	signal pressed

	func _input(event: InputEvent) -> void:
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
			pressed.emit()
			get_viewport().set_input_as_handled()


func _on_escape() -> void:
	# Esc åpner og lukker menyen (men ikke mens "Du døde" vises).
	if _death.visible:
		return
	_set_playing(_overlay.visible)


func _notification(what: int) -> void:
	# Hvis nettleseren slipper musen (f.eks. Esc), vis menyen igjen.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_inside_tree() and _overlay and not _overlay.visible:
		_set_playing(false)


func _process(_delta: float) -> void:
	var now_ms := Time.get_ticks_msec()
	if _hitstop_until != 0 and now_ms >= _hitstop_until:
		_hitstop_until = 0
		Engine.time_scale = 0.38 if _slowmo_until > now_ms else 1.0
	elif _hitstop_until == 0 and _slowmo_until != 0:
		if now_ms >= _slowmo_until:
			_slowmo_until = 0
			Engine.time_scale = 1.0
		else:
			var remain := float(_slowmo_until - now_ms) / 200.0
			Engine.time_scale = lerpf(1.0, 0.38, clampf(remain, 0.0, 1.0))
	if not _demo and not _overlay.visible and not _death.visible and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not DisplayServer.get_name() == "headless":
		_set_playing(false)
	var s := player.sword
	_speed_bar.max_value = s.max_swing_speed
	_speed_bar.value = s.tip_speed
	_speed_bar.modulate = Color(1, 0.35, 0.25) if s.tip_speed > s.swing_speed_threshold else Color(0.6, 0.8, 1.0)
	_stance_label.text = "%s: %s%s" % ["ANGREP" if s.attack_held else "Hold venstre museknapp for å angripe", s.current_stance, "  (presser mot noe)" if s.is_blocked else ""]


# Demo-modus: legg til ?demo på slutten av nettadressen (eller start med
# argumentet --demo). Da svinger spilleren sverdet automatisk, så du kan se
# hvordan det ser ut f.eks. på telefonen, som ikke har mus.
var _demo := false
var _demo_time := 0.0


func _demo_requested() -> bool:
	return _url_has("demo") or "--demo" in OS.get_cmdline_user_args()


## Sjekker om nettadressen inneholder et ord etter spørsmålstegnet (f.eks. ?demo).
func _url_has(word: String) -> bool:
	if OS.has_feature("web"):
		var search = JavaScriptBridge.eval("window.location.search", true)
		return search is String and word in search
	return false


func _start_demo() -> void:
	_demo = true
	get_tree().paused = false
	spawn_enabled = false
	player.sword.attack_held = true
	_overlay.visible = false
	_hud.visible = true
	_aim_ui.visible = true
	player.position = dummy.position + Vector3(0, 0, 1.9)
	player.mouse_turn_share = 0.0
	player.edge_turn_strength = 0.0
	player.sword.reset_blade.call_deferred()
	# ?demo&front viser figuren forfra, ?demo&side fra siden (for å sjekke animasjoner).
	if _url_has("front") or _url_has("side"):
		player.position = Vector3(4, 0, 6)
		var cam := Camera3D.new()
		player.add_child(cam)
		cam.position = Vector3(0.5, 1.5, -2.6) if _url_has("front") else Vector3(2.8, 1.4, -0.3)
		cam.look_at(player.global_position + Vector3(0, 1.2, -0.3))
		cam.current = true
		_aim_ui.camera = cam
	# ?demo&goblin: helten slåss mot goblins av seg selv.
	if _url_has("goblin") or "--goblin" in OS.get_cmdline_user_args():
		_demo_fight = true
		spawn_enabled = true
		_started = true
		_spawn_timer = 0.5
		player.max_health = 100000.0
		player.health = 100000.0
		player.position = Vector3(4, 0, 6)
	# ?demo&kutt: viser sår, blødning og avkapping på to goblins som står stille.
	if _url_has("kutt") or "--kutt" in OS.get_cmdline_user_args():
		_start_cut_demo()


var _demo_fight := false
var _cut_demo: Array = []
var _cut_step := 0


func _start_cut_demo() -> void:
	player.position = Vector3(10, 0, 14)
	player.sword.attack_held = false
	var a := spawn_goblin(Vector3(5.2, 0, 6))
	var b := spawn_goblin(Vector3(6.8, 0, 6))
	for g in [a, b]:
		g.passive = true
		g.target = null
		g.rotation.y = PI  # ser mot kameraet
	b.health = 45.0
	var cam := Camera3D.new()
	add_child(cam)
	cam.position = Vector3(6.0, 1.1, 8.6)
	cam.look_at(Vector3(6.0, 0.55, 6.0))
	cam.fov = 50.0
	cam.current = true
	_aim_ui.visible = false
	# [tid, goblin, sone, skade, hoggretning]
	_cut_demo = [
		[1.0, a, "torso", 16.0, Vector3(1, -0.4, 0)],
		[2.0, a, "arm_l", 40.0, Vector3(0.3, -1, 0)],
		[3.2, a, "leg_r", 42.0, Vector3(1, -0.2, 0)],
		[4.4, a, "head", 42.0, Vector3(1, 0.1, 0)],
		[5.5, b, "torso", 12.0, Vector3(-1, 0.5, 0)],
		[6.2, b, "leg_l", 20.0, Vector3(-1, 0.2, 0)],
		[8.0, b, "torso", 42.0, Vector3(-1, -0.2, -0.4)],
	]


func _run_cut_demo() -> void:
	while _cut_step < _cut_demo.size() and _demo_time >= _cut_demo[_cut_step][0]:
		var step: Array = _cut_demo[_cut_step]
		_cut_step += 1
		var g: Goblin = step[1]
		if not is_instance_valid(g):
			continue
		fake_hit(g, step[2], step[3], step[4])


## Later som om et hugg traff en bestemt sone (brukes i demo og tester).
func fake_hit(g: Goblin, zone: String, damage: float, dir: Vector3) -> Dictionary:
	var point := g.global_position + Vector3.UP * 0.75
	var normal := Vector3.BACK
	var bodies: Array = g._zone_bodies.get(zone, [])
	if not bodies.is_empty() and is_instance_valid(bodies[0]):
		var body := bodies[0] as Node3D
		var shape := (body.get_child(0) as CollisionShape3D).shape as CapsuleShape3D
		normal = (-dir.normalized() + Vector3.BACK * 0.8).normalized()
		point = body.global_position + normal * shape.radius
	var info := {"point": point, "normal": normal, "direction": dir.normalized(), "blade_axis": Vector3.UP,
		"speed": 10.0, "damage": damage, "zone": zone, "attacker": player}
	g.take_hit(info)
	_show_goblin_hit(info)
	return info


func _physics_process(delta: float) -> void:
	_tick_spawning(delta)
	if not _demo:
		return
	# Veksler mellom rolige bevegelser og raske hugg i forskjellige retninger.
	_demo_time += delta
	var sword := player.sword
	if not _cut_demo.is_empty():
		_run_cut_demo()
		return
	# Annenhver runde går figuren rundt (fram, sidelengs og bakover) med sverdet i ro.
	var walking := fmod(_demo_time, 12.0) >= 6.0 and not _demo_fight
	if _demo_fight:
		# Snur seg mot nærmeste goblin, så huggene treffer.
		var near := _nearest_goblin()
		if near:
			var to := near.global_position - player.global_position
			player.rotation.y = lerp_angle(player.rotation.y, atan2(-to.x, -to.z), 0.08)
	var phase := fmod(_demo_time, 6.0)
	sword.attack_held = not walking
	if walking:
		if phase < 1.5:
			player.auto_move = Vector2(1, 0)
		elif phase < 3.0:
			player.auto_move = Vector2(0, -1)
		elif phase < 4.5:
			player.auto_move = Vector2(-1, 0)
		else:
			player.auto_move = Vector2(0, 1)
		return
	player.auto_move = Vector2.ZERO
	if _demo_fight:
		# Lave hugg, siden goblins er små.
		if phase < 1.2:
			sword.aim = sword.aim.lerp(Vector2(0.9, -0.2), delta * 4.0)
		elif phase < 1.5:
			sword.aim = sword.aim.move_toward(Vector2(-0.9, -0.6), delta * 9.0)
		elif phase < 2.8:
			sword.aim = sword.aim.lerp(Vector2(0.0, 0.9), delta * 4.0)
		elif phase < 3.1:
			sword.aim = sword.aim.move_toward(Vector2(0.05, -0.9), delta * 9.0)
		elif phase < 4.6:
			sword.aim = sword.aim.lerp(Vector2(-0.9, -0.3), delta * 4.0)
		elif phase < 4.9:
			sword.aim = sword.aim.move_toward(Vector2(0.9, -0.6), delta * 9.0)
		return
	if phase < 1.5:
		sword.aim = sword.aim.lerp(Vector2(0.9, 0.4), delta * 3.0)
	elif phase < 1.8:
		sword.aim = sword.aim.move_toward(Vector2(-0.9, 0.1), delta * 8.0)
	elif phase < 3.3:
		sword.aim = sword.aim.lerp(Vector2(0.0, 0.95), delta * 3.0)
	elif phase < 3.6:
		sword.aim = sword.aim.move_toward(Vector2(0.1, -0.7), delta * 8.0)
	elif phase < 5.0:
		sword.aim = sword.aim.lerp(Vector2(-0.8, -0.3), delta * 3.0)
	else:
		sword.aim = sword.aim.move_toward(Vector2(0.8, 0.6), delta * 6.0)


func _set_playing(on: bool) -> void:
	if on and _play_button:
		_play_button.text = "Fortsett"
	_overlay.visible = not on
	_hud.visible = on
	if _aim_ui:
		_aim_ui.visible = on
	player.set_input_enabled(on and not player.dead)
	# Spillet står helt stille mens menyen er åpen.
	get_tree().paused = not on
	_hitstop_until = 0
	_slowmo_until = 0
	Engine.time_scale = 1.0
	if on and not _started:
		_started = true
		_spawn_timer = 2.5
	if DisplayServer.get_name() == "headless":
		return
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if on else Input.MOUSE_MODE_VISIBLE


# ------------------------------------------------------------ Goblins --------

func alive_goblins() -> int:
	var n := 0
	for g in goblins:
		if is_instance_valid(g) and not g.is_dead():
			n += 1
	return n


func _nearest_goblin() -> Goblin:
	var best: Goblin = null
	var best_d := INF
	for g in goblins:
		if is_instance_valid(g) and not g.is_dead():
			var d: float = g.global_position.distance_to(player.global_position)
			if d < best_d:
				best_d = d
				best = g
	return best


## Setter ut en goblin. Uten posisjon dukker den opp et stykke unna spilleren.
func spawn_goblin(pos: Vector3 = Vector3.INF) -> Goblin:
	var g := GOBLIN_SCENE.instantiate() as Goblin
	if pos == Vector3.INF:
		var angle := randf() * TAU
		var dist := randf_range(9.0, 12.0)
		pos = player.global_position + Vector3(cos(angle), 0, sin(angle)) * dist
		pos.x = clampf(pos.x, -17.0, 17.0)
		pos.z = clampf(pos.z, -17.0, 17.0)
		pos.y = 0.0
	g.target = player
	add_child(g)
	g.global_position = pos
	var to := player.global_position - pos
	g.rotation.y = atan2(-to.x, -to.z)
	g.reset_physics_interpolation()
	g.died.connect(_on_goblin_died)
	goblins.append(g)
	return g


func _tick_spawning(delta: float) -> void:
	if not spawn_enabled or not _started or player.dead:
		return
	# Én goblin om gangen i starten, to om gangen etter tre drepte.
	var wanted := 1 if kills < 3 else 2
	if alive_goblins() >= wanted:
		_spawn_timer = 3.0
		return
	_spawn_timer -= delta
	if _spawn_timer <= 0.0:
		_spawn_timer = 3.0
		spawn_goblin()


func _on_goblin_died(_g: Goblin) -> void:
	kills += 1
	_kills_label.text = "Goblins drept: %d" % kills
	goblins = goblins.filter(func(x): return is_instance_valid(x) and not x.is_dead())


func _show_goblin_hit(info: Dictionary) -> void:
	var zone: String = Goblin.ZONE_NAMES.get(info.get("zone", "torso"), "kroppen")
	var text := "Hugg i %s: %d skade" % [zone, roundi(info.get("damage_dealt", info.damage))]
	if info.has("burst"):
		text = "Goblinen ble hugget i biter!"
	elif info.has("severed"):
		var part: String = Goblin.ZONE_NAMES.get(info.severed, "en del")
		text = "%s ble kappet av!" % part.capitalize()
		if info.has("killed"):
			text += " Goblinen døde."
	elif info.has("killed"):
		text += "\nGoblinen døde!"
	_hit_label.text = text


# ------------------------------------------------------------ Helten ---------

func _on_player_health(health: float, max_health: float) -> void:
	_health_bar.max_value = max_health
	_health_bar.value = health


func _on_player_hurt(_amount: float) -> void:
	_sfx.thud()
	_hurt_flash.color.a = 0.22
	var tw := _hurt_flash.create_tween()
	tw.tween_property(_hurt_flash, "color:a", 0.0, 0.45)


func _on_player_died() -> void:
	player.set_input_enabled(false)
	_aim_ui.visible = false
	_death_label.text = "Du drepte %d %s." % [kills, "goblin" if kills == 1 else "goblins"]
	_death.visible = true
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## "Prøv igjen": rydder opp og starter kampen på nytt.
func restart() -> void:
	for g in goblins:
		if is_instance_valid(g):
			g.queue_free()
	goblins.clear()
	SeveredPart.clear_all()
	Blood.clear_splats()
	kills = 0
	_kills_label.text = "Goblins drept: 0"
	_hit_label.text = "Hugg treningsdukka eller en goblin!"
	dummy.reset_stats()
	player.transform = _player_start
	player.revive()
	player.reset_physics_interpolation()
	player.sword.reset_blade()
	_death.visible = false
	_spawn_timer = 2.5
	_set_playing(true)


## Viser alle treff-effektene én gang, usynlig, mens spillet starter.
## Da lages grafikk-programmene (shaderne) med en gang, og spillet fryser ikke
## ved første hugg (særlig merkbart i nettleseren).
func _warm_up_effects() -> void:
	var cam := player.get_node("CameraArm/Camera3D") as Camera3D
	var p := cam.global_position - cam.global_basis.z * 2.0
	var fake := {"point": p, "normal": cam.global_basis.z, "direction": Vector3.RIGHT, "damage": 30.0, "speed": 10.0}
	var big := fake.duplicate()
	big.damage = 5.0
	dummy.warm_up(fake)
	dummy.warm_up(big)
	# Goblin, løse deler og blod: tegnes bitte små foran kameraet i noen bilder.
	var holder := Node3D.new()
	add_child(holder)
	holder.global_position = p
	holder.scale = Vector3.ONE * 0.004
	Goblin.warm_up(holder)
	_swing_label.visible = true
	_swing_label.modulate.a = 0.01
	await get_tree().process_frame
	await get_tree().process_frame
	_swing_label.visible = false
	_swing_label.modulate.a = 1.0
	await get_tree().process_frame
	await get_tree().process_frame
	holder.queue_free()


func _on_swing_started() -> void:
	var s := player.sword
	_sfx.whoosh(clampf(s.tip_speed / s.max_swing_speed, 0.0, 1.0))


## Alt som gjør at et treff KJENNES: lyd, risting, FOV-dytt og skarpt kutt-bitt.
func _on_any_hit(info: Dictionary) -> void:
	var is_monster := info.has("target_name")
	if is_monster:
		_show_goblin_hit(info)
	var strength := clampf(info.damage / player.sword.max_damage, 0.0, 1.0)
	var dismembered: bool = info.has("severed") or info.has("burst")
	if dismembered:
		_sfx.sever()
	elif is_monster:
		_sfx.flesh_hit(strength)
	else:
		_sfx.hit(strength)
	if dismembered:
		player.add_shake(0.65)
		player.add_fov_punch(4.5)
	elif is_monster:
		player.add_shake(lerpf(0.18, 0.42, strength))
		player.add_fov_punch(lerpf(1.2, 2.5, strength))
	else:
		player.add_shake(lerpf(0.35, 0.85, strength))
		player.add_fov_punch(lerpf(0.8, 2.0, strength))
	if DisplayServer.get_name() != "headless":
		if dismembered:
			_hitstop(0.042)
			_slowmo_until = Time.get_ticks_msec() + 260
		elif is_monster:
			# Kort, skarpt skjære-bitt (føles som kniv gjennom kjøtt, ikke et tungt klunk).
			_hitstop(lerpf(0.016, 0.028, strength))
		else:
			_hitstop(lerpf(0.035, 0.075, strength))


func _on_blocked(_info: Dictionary) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now - _last_thud > 0.6 and player.sword.tip_speed > 0.8:
		_last_thud = now
		_sfx.thud()


## Fryser spillet et øyeblikk når et hugg treffer, så treffet får tyngde.
func _hitstop(seconds: float) -> void:
	_hitstop_until = maxi(_hitstop_until, Time.get_ticks_msec() + int(seconds * 1000.0))
	Engine.time_scale = 0.05


func _on_hit(info: Dictionary) -> void:
	var kind := "KRAFTIG HUGG" if info.damage >= TrainingDummy.HARD_HIT else "Hugg"
	_hit_label.text = "%s: %d skade (fart %.1f m/s)\nTotalt: %d skade på %d treff" % [
		kind, roundi(info.damage), info.speed, roundi(dummy.total_damage), dummy.hit_count]


# ---------------------------------------------------------------- UI ---------

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	# Menyen må virke også mens spillet står på pause.
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	var esc_catcher := EscCatcher.new()
	esc_catcher.pressed.connect(_on_escape)
	layer.add_child(esc_catcher)

	# Rødt blink over hele skjermen når helten blir truffet.
	_hurt_flash = ColorRect.new()
	_hurt_flash.color = Color(0.8, 0.0, 0.0, 0.0)
	_hurt_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hurt_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_hurt_flash)

	# HUD (vises mens du spiller) med ren, mørk bakgrunn så teksten er lett å lese.
	var hud_panel := PanelContainer.new()
	hud_panel.position = Vector2(18, 18)
	var hud_style := StyleBoxFlat.new()
	hud_style.bg_color = Color(0.06, 0.07, 0.09, 0.52)
	hud_style.set_corner_radius_all(8)
	hud_style.content_margin_left = 14
	hud_style.content_margin_right = 14
	hud_style.content_margin_top = 10
	hud_style.content_margin_bottom = 10
	hud_panel.add_theme_stylebox_override("panel", hud_style)
	layer.add_child(hud_panel)
	_hud = hud_panel
	var hud_box := VBoxContainer.new()
	hud_box.custom_minimum_size = Vector2(300, 0)
	hud_box.add_theme_constant_override("separation", 4)
	hud_panel.add_child(hud_box)
	var life := Label.new()
	life.text = "Liv"
	hud_box.add_child(life)
	_health_bar = ProgressBar.new()
	_health_bar.show_percentage = false
	_health_bar.custom_minimum_size = Vector2(280, 20)
	_health_bar.max_value = player.max_health
	_health_bar.value = player.max_health
	_health_bar.modulate = Color(1.0, 0.25, 0.25)
	hud_box.add_child(_health_bar)
	_kills_label = Label.new()
	_kills_label.text = "Goblins drept: 0"
	hud_box.add_child(_kills_label)
	var title := Label.new()
	title.text = "Sverdfart"
	hud_box.add_child(title)
	_speed_bar = ProgressBar.new()
	_speed_bar.show_percentage = false
	_speed_bar.custom_minimum_size = Vector2(280, 14)
	hud_box.add_child(_speed_bar)
	_stance_label = Label.new()
	hud_box.add_child(_stance_label)
	_hit_label = Label.new()
	_hit_label.text = "Hugg treningsdukka eller en goblin!"
	hud_box.add_child(_hit_label)
	_swing_label = Label.new()
	_swing_label.text = "HUGG!"
	_swing_label.add_theme_font_size_override("font_size", 32)
	_swing_label.add_theme_color_override("font_color", Color(1, 0.55, 0.22))
	_swing_label.visible = false
	hud_box.add_child(_swing_label)

	var esc := Label.new()
	esc.text = "Esc = meny og innstillinger"
	esc.modulate = Color(1, 1, 1, 0.55)
	hud_box.add_child(esc)

	var aim_ui := AimIndicator.new()
	aim_ui.sword = player.sword
	aim_ui.camera = player.get_node("CameraArm/Camera3D")
	aim_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	aim_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(aim_ui)
	_aim_ui = aim_ui

	# Meny med Spill-knapp og innstillinger
	_overlay = ColorRect.new()
	(_overlay as ColorRect).color = Color(0, 0, 0, 0.55)
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_overlay)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(center)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(460, 0)
	box.add_theme_constant_override("separation", 6)
	center.add_child(box)

	var game_title := Label.new()
	game_title.text = "Sverdspill"
	game_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	game_title.add_theme_font_size_override("font_size", 44)
	box.add_child(game_title)
	_play_button = Button.new()
	_play_button.text = "Spill"
	_play_button.custom_minimum_size = Vector2(0, 64)
	_play_button.add_theme_font_size_override("font_size", 32)
	# Musen fanges i selve klikket (nettleseren krever det).
	_play_button.pressed.connect(func(): _set_playing(true))
	box.add_child(_play_button)
	var help := Label.new()
	help.text = "Musen styrer kameraet. Hold venstre museknapp for to-håndshugg:\nrolig = vakt, raskt = hugg. Se/dra ned eller dukk for lave kutt!\nWASD = gå · Shift = løp · Space = hopp · Ctrl/C = dukk · Esc = meny"
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(help)

	_settings_panel = VBoxContainer.new()
	box.add_child(_settings_panel)
	var st := Label.new()
	st.text = "Innstillinger"
	st.add_theme_font_size_override("font_size", 24)
	_settings_panel.add_child(st)
	_add_slider("camera_distance", "Kamera-avstand (nærmere / lenger unna)", 0.9, 2.6, 0.05, player)
	_add_slider("mouse_sensitivity", "Musefølsomhet", 0.001, 0.01, 0.0005)
	_add_slider("swing_speed_threshold", "Hugg-terskel (hvor fort du må svinge)", 2.0, 14.0, 0.5)
	_add_slider("max_swing_speed", "Fart for full skade", 8.0, 30.0, 1.0)
	_add_slider("follow_sharpness", "Hvor stramt sverdet følger musen", 4.0, 40.0, 1.0)
	_add_slider("turn_sensitivity_mouse", "Kamerafølsomhet (fritt kamera)", 0.001, 0.008, 0.0005, player)
	_add_slider("mouse_turn_share", "I angrep: hvor mye musen snur kameraet", 0.0, 0.8, 0.05, player)
	_add_slider("mouse_pitch_share", "I angrep: hvor mye musen vipper kameraet", 0.0, 0.8, 0.05, player)
	_add_slider("camera_smoothing", "Kamera: stramt (høy) eller mykt (lav)", 4.0, 40.0, 1.0, player)
	_add_slider("camera_max_speed", "Kamera: maks snufart", 1.0, 12.0, 0.5, player)
	_add_slider("camera_follow_in_swing", "Kamera: hvor mye det følger med i hugg", 0.0, 1.0, 0.05, player)
	_add_slider("edge_turn_strength", "Kamera snur når du drar sverdet mot kanten (0 = av)", 0.0, 1.0, 0.05, player)

	var goblin_toggle := CheckButton.new()
	goblin_toggle.text = "Goblins kommer og angriper"
	goblin_toggle.button_pressed = spawn_enabled
	goblin_toggle.toggled.connect(func(on: bool): spawn_enabled = on)
	_settings_panel.add_child(goblin_toggle)

	var reset := Button.new()
	reset.text = "Nullstill skade-teller"
	reset.pressed.connect(func():
		dummy.reset_stats()
		_hit_label.text = "Hugg treningsdukka eller en goblin!")
	_settings_panel.add_child(reset)

	var version := Label.new()
	version.text = "Versjon: %s" % _read_version()
	version.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	version.modulate = Color(1, 1, 1, 0.5)
	box.add_child(version)

	# "Du døde"-skjermen
	_death = ColorRect.new()
	(_death as ColorRect).color = Color(0.25, 0.0, 0.0, 0.6)
	_death.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_death.visible = false
	layer.add_child(_death)
	var death_center := CenterContainer.new()
	death_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_death.add_child(death_center)
	var death_box := VBoxContainer.new()
	death_box.custom_minimum_size = Vector2(380, 0)
	death_box.add_theme_constant_override("separation", 14)
	death_center.add_child(death_box)
	var death_title := Label.new()
	death_title.text = "Du døde"
	death_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	death_title.add_theme_font_size_override("font_size", 56)
	death_box.add_child(death_title)
	_death_label = Label.new()
	_death_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	death_box.add_child(_death_label)
	var again := Button.new()
	again.text = "Prøv igjen"
	again.custom_minimum_size = Vector2(0, 64)
	again.add_theme_font_size_override("font_size", 32)
	again.pressed.connect(restart)
	death_box.add_child(again)


func _read_version() -> String:
	# version.txt lages automatisk av GitHub når nettversjonen bygges.
	if FileAccess.file_exists("res://version.txt"):
		return FileAccess.get_file_as_string("res://version.txt").strip_edges()
	return "lokal utvikling"


func _add_slider(prop: String, text: String, min_v: float, max_v: float, step: float, target: Object = null) -> void:
	if target == null:
		target = player.sword
	var row := HBoxContainer.new()
	var label := Label.new()
	label.custom_minimum_size = Vector2(300, 0)
	row.add_child(label)
	var slider := HSlider.new()
	slider.min_value = min_v
	slider.max_value = max_v
	slider.step = step
	slider.custom_minimum_size = Vector2(160, 0)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.value = target.get(prop)
	row.add_child(slider)
	_settings_panel.add_child(row)
	var update := func(v: float):
		target.set(prop, v)
		label.text = "%s: %s" % [text, String.num(v, 4)]
		_save_settings()
	slider.value_changed.connect(update)
	label.text = "%s: %s" % [text, String.num(slider.value, 4)]
	_sliders[prop] = slider


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	for prop in _sliders:
		cfg.set_value("sverd", prop, _sliders[prop].value)
	cfg.save(SETTINGS_PATH)


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	for prop in _sliders:
		if cfg.has_section_key("sverd", prop):
			_sliders[prop].value = cfg.get_value("sverd", prop)
