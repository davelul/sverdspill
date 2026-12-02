extends Node3D
## Hovedscenen for Milepæl 1: treningsplassen.
## Håndterer startmenyen (Spill-knapp), pausemeny med innstillinger, og visning
## av sverdfart og treff.

const SETTINGS_PATH := "user://innstillinger_v6.cfg"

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


func _ready() -> void:
	_build_ui()
	_load_settings()
	_sfx = Sfx.new()
	add_child(_sfx)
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


func _input(event: InputEvent) -> void:
	# Esc åpner og lukker menyen.
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		_set_playing(_overlay.visible)
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	# Hvis nettleseren slipper musen (f.eks. Esc), vis menyen igjen.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_inside_tree() and _overlay and not _overlay.visible:
		_set_playing(false)


func _process(_delta: float) -> void:
	if _hitstop_until != 0 and Time.get_ticks_msec() >= _hitstop_until:
		_hitstop_until = 0
		Engine.time_scale = 1.0
	if not _demo and not _overlay.visible and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not DisplayServer.get_name() == "headless":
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


func _physics_process(delta: float) -> void:
	if not _demo:
		return
	# Veksler mellom rolige bevegelser og raske hugg i forskjellige retninger.
	_demo_time += delta
	var sword := player.sword
	# Annenhver runde går figuren rundt (fram, sidelengs og bakover) med sverdet i ro.
	var walking := fmod(_demo_time, 12.0) >= 6.0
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
	player.set_input_enabled(on)
	if DisplayServer.get_name() == "headless":
		return
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if on else Input.MOUSE_MODE_VISIBLE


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
	_swing_label.visible = true
	_swing_label.modulate.a = 0.01
	await get_tree().process_frame
	await get_tree().process_frame
	_swing_label.visible = false
	_swing_label.modulate.a = 1.0


func _on_swing_started() -> void:
	var s := player.sword
	_sfx.whoosh(clampf(s.tip_speed / s.max_swing_speed, 0.0, 1.0))


## Alt som gjør at et treff KJENNES: lyd, risting og et bitte lite stopp.
func _on_any_hit(info: Dictionary) -> void:
	var strength := clampf(info.damage / player.sword.max_damage, 0.0, 1.0)
	_sfx.hit(strength)
	player.add_shake(lerpf(0.35, 1.0, strength))
	if DisplayServer.get_name() != "headless":
		_hitstop(lerpf(0.03, 0.09, strength))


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
	add_child(layer)

	# HUD (vises mens du spiller)
	_hud = VBoxContainer.new()
	_hud.position = Vector2(20, 20)
	_hud.custom_minimum_size = Vector2(340, 0)
	layer.add_child(_hud)
	var title := Label.new()
	title.text = "Sverdfart"
	_hud.add_child(title)
	_speed_bar = ProgressBar.new()
	_speed_bar.show_percentage = false
	_speed_bar.custom_minimum_size = Vector2(320, 18)
	_hud.add_child(_speed_bar)
	_stance_label = Label.new()
	_hud.add_child(_stance_label)
	_hit_label = Label.new()
	_hit_label.text = "Hugg treningsdukka!"
	_hud.add_child(_hit_label)
	_swing_label = Label.new()
	_swing_label.text = "HUGG!"
	_swing_label.add_theme_font_size_override("font_size", 40)
	_swing_label.add_theme_color_override("font_color", Color(1, 0.35, 0.25))
	_swing_label.visible = false
	_hud.add_child(_swing_label)

	var esc := Label.new()
	esc.text = "Esc = meny og innstillinger"
	esc.modulate = Color(1, 1, 1, 0.6)
	_hud.add_child(esc)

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
	box.add_theme_constant_override("separation", 10)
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
	help.text = "Musen styrer kameraet.\nHold venstre museknapp for å styre sverdet:\nrolig = flytte sverdet, raskt = hugge.\nWASD = gå · Shift = løp · Esc = åpne og lukke menyen"
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(help)

	_settings_panel = VBoxContainer.new()
	box.add_child(_settings_panel)
	var st := Label.new()
	st.text = "\nInnstillinger"
	st.add_theme_font_size_override("font_size", 24)
	_settings_panel.add_child(st)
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

	var reset := Button.new()
	reset.text = "Nullstill skade-teller"
	reset.pressed.connect(func():
		dummy.reset_stats()
		_hit_label.text = "Hugg treningsdukka!")
	_settings_panel.add_child(reset)

	var version := Label.new()
	version.text = "Versjon: %s" % _read_version()
	version.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	version.modulate = Color(1, 1, 1, 0.5)
	box.add_child(version)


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
