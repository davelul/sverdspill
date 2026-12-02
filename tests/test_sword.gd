extends SceneTree
## Automatisk test av sverdkampen. Kjøres slik:
##   godot --headless -s res://tests/test_sword.gd
## Simulerer musebevegelser og sjekker at rolige bevegelser ikke gjør skade,
## mens raske hugg treffer dukka med skade som øker med farten.

var game: Node
var failures := 0


func _initialize() -> void:
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	_run.call_deferred()


func _run() -> void:
	await _frames(10)
	# Still spilleren opp rett foran dukka (dukka står i origo).
	game.player.position = Vector3(0, 0, 1.5)
	await _frames(10)
	game._set_playing(true)
	_button(true)  # hold venstre museknapp: angrepsmodus
	var dummy: TrainingDummy = game.dummy
	var sword: SwordController = game.player.sword
	var player: Player = game.player
	player.edge_turn_strength = 0.0  # skru av kamera-snuing mens vi tester hugg
	player.mouse_turn_share = 0.0
	sword.reset_blade()

	# 1) Rolige bevegelser: frem og tilbake sakte i 2 sekunder.
	for i in 120:
		_move(Vector2(3 if (i / 30) % 2 == 0 else -3, 0))
		await physics_frame
	_check(dummy.hit_count == 0, "Rolige bevegelser skal ikke gi treff (fikk %d)" % dummy.hit_count)
	print("Rolig: maks-fart ok, stilling = ", sword.current_stance)

	# 2) Middels raskt hugg fra høyre mot venstre.
	await _settle(Vector2(0.9, 0.2), sword)
	await _swipe(Vector2(-11, 0), 36)
	var medium := dummy.total_damage
	print("Middels hugg: treff=%d skade=%.1f" % [dummy.hit_count, medium])
	_check(dummy.hit_count == 1, "Middels hugg skal gi nøyaktig ett treff (fikk %d)" % dummy.hit_count)
	if dummy.last_hit:
		print("  treffpunkt=", dummy.last_hit.point, " normal=", dummy.last_hit.normal, " retning=", dummy.last_hit.direction)

	# 3) Kraftig hugg fra venstre mot høyre.
	await _settle(Vector2(-0.9, 0.2), sword)
	var before := dummy.total_damage
	await _swipe(Vector2(90, 0), 4)
	var hard := dummy.total_damage - before
	print("Kraftig hugg: skade=%.1f" % hard)
	_check(hard > medium, "Kraftig hugg skal gjøre mer skade enn middels (%.1f vs %.1f)" % [hard, medium])

	# 4) Hugg ovenfra og ned.
	await _settle(Vector2(0.0, 0.95), sword)
	before = dummy.total_damage
	await _swipe(Vector2(0, 70), 4)
	print("Hugg ovenfra: skade=%.1f" % (dummy.total_damage - before))
	_check(dummy.total_damage > before, "Hugg ovenfra skal treffe")

	# 5) Rolig press mot dukka: sverdet skal stoppe og dytte, ikke kutte.
	await _settle(Vector2(0.9, 0.1), sword)
	before = dummy.total_damage
	var hits_before := dummy.hit_count
	for i in 120:
		_move(Vector2(-3, 0))
		await physics_frame
	print("Rolig press: dytt=%d, sverd-sikte x=%.2f" % [dummy.push_count, sword.aim.x])
	_check(dummy.hit_count == hits_before, "Rolig press skal ikke gi hugg-treff")
	_check(dummy.push_count > 0, "Rolig press skal dytte dukka")
	_check(sword.aim.x > -0.3, "Sverdet skal stoppe mot dukka, ikke gå gjennom (x=%.2f)" % sword.aim.x)

	# 6) Rolig press mot en kasse: kassen skal flytte seg.
	var crate: RigidBody3D = game.get_node("Crate2")
	player.position = Vector3(crate.position.x + 0.3, 0, crate.position.z + 1.6)
	player.velocity = Vector3.ZERO
	await physics_frame
	sword.reset_blade()
	var crate_start := crate.position
	await _settle_here(Vector2(0.6, -0.55), sword)
	for i in 150:
		_move(Vector2(-4, 0))
		await physics_frame
	await _frames(30)
	var moved := crate.position.distance_to(crate_start)
	print("Kasse dyttet: %.2f m" % moved)
	_check(moved > 0.05, "Kassen skal bli dyttet av sverdet (flyttet %.2f m)" % moved)

	# 7) Kamera-snuing: sverdet helt ut til siden skal snu spilleren.
	player.edge_turn_strength = 1.0
	player.mouse_turn_share = 0.4
	player.position = Vector3(0, 0, 6)
	await physics_frame
	sword.reset_blade()
	var yaw0 := player.rotation.y
	for i in 40:
		_move(Vector2(8, 0))
		await physics_frame
	var turned := angle_difference(yaw0, player.rotation.y)
	print("Snudd: %.2f rad" % turned)
	_check(turned < -0.2, "Spilleren skal snu mot høyre når sverdet er ute ved kanten")

	# 8) Sverdet holdt ute ved kanten UTEN å bevege musen: kameraet skal stå stille.
	await _frames(40)  # la kameraet gli ferdig etter siste musebevegelse
	var yaw1 := player.rotation.y
	await _frames(60)
	var drift := absf(angle_difference(yaw1, player.rotation.y))
	print("Snuing uten musebevegelse: %.3f rad" % drift)
	_check(drift < 0.01, "Kameraet skal ikke snu av seg selv når musen er i ro (%.3f)" % drift)

	# 9) Raskt hugg: kameraet følger med, men spinner ikke.
	await _settle_here(Vector2(0.9, 0.2), sword)
	var yaw2 := player.rotation.y
	await _swipe(Vector2(-300, 0), 6)
	await _frames(60)
	var spin := absf(angle_difference(yaw2, player.rotation.y))
	print("Kamera-snuing under voldsomt hugg: %.3f rad" % spin)
	_check(spin > 0.05, "Kameraet skal følge med på hugget (%.3f)" % spin)
	_check(spin < 0.6, "Kameraet skal ikke spinne under raske hugg (%.3f)" % spin)

	# 10) Rolig bevegelse opp/ned skal vippe kameraet.
	var pitch0 := player.camera_pitch
	for i in 40:
		_move(Vector2(0, -6))
		await physics_frame
	print("Kamera vippet: %.3f rad" % (player.camera_pitch - pitch0))
	_check(player.camera_pitch > pitch0 + 0.1, "Kameraet skal vippe opp når musen dras opp")

	# 11) Slipp museknappen: fritt kamera. Musen snur kameraet, ikke sverdet.
	_button(false)
	await _frames(120)
	var rest := sword.aim
	var yaw3 := player.rotation.y
	for i in 20:
		_move(Vector2(10, 0))
		await physics_frame
	await _frames(5)
	var free_turn := angle_difference(yaw3, player.rotation.y)
	print("Fritt kamera snudd: %.3f rad, sverd flyttet: %.3f" % [free_turn, sword.aim.distance_to(rest)])
	_check(absf(free_turn + 200.0 * player.turn_sensitivity_mouse) < 0.02, "Fritt kamera skal snu 1:1 med musen")
	_check(sword.aim.distance_to(rest) < 0.05, "Sverdet skal hvile når museknappen ikke holdes")
	_check(not sword.swinging, "Ingen hugg uten angrepsmodus")

	print("RESULTAT: ", "ALT OK" if failures == 0 else "%d FEIL" % failures)
	quit(failures)


func _button(pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	root.push_input(ev)


func _move(rel: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.relative = rel
	ev.screen_relative = rel
	root.push_input(ev)


func _swipe(per_frame: Vector2, frames: int) -> void:
	for i in frames:
		_move(per_frame)
		await physics_frame
	await _frames(20)


func _settle(aim: Vector2, sword: SwordController) -> void:
	# Gå et skritt bakover (ellers stopper sverdet mot dukka), flytt siktet
	# rolig dit hugget skal starte, og gå fram igjen.
	var p: Node3D = game.player
	p.position = Vector3(0, 0, 4.0)
	await physics_frame
	sword.reset_blade()
	await _frames(3)
	for i in 90:
		var d := (aim - sword.aim) / sword.mouse_sensitivity
		_move(d.limit_length(4.0) * Vector2(1, -1))
		await physics_frame
	p.position = Vector3(0, 0, 1.5)
	p.velocity = Vector3.ZERO
	await physics_frame
	sword.reset_blade()
	await _frames(3)


func _settle_here(aim: Vector2, sword: SwordController) -> void:
	for i in 90:
		var d := (aim - sword.aim) / sword.mouse_sensitivity
		_move(d.limit_length(4.0) * Vector2(1, -1))
		await physics_frame


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _check(ok: bool, msg: String) -> void:
	if not ok:
		failures += 1
		printerr("FEIL: ", msg)
