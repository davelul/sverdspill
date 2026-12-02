extends SceneTree
## Automatisk test av sverdkampen, kampklar vakt, håndlås og overkropp-først snuing.
## Kjøres slik:
##   godot --headless -s res://tests/test_sword.gd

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
	game.player.position = Vector3(0, 0, 1.25)
	await _frames(10)
	game.spawn_enabled = false  # ingen goblins som forstyrrer sverdtesten
	game._set_playing(true)
	var dummy: TrainingDummy = game.dummy
	var sword: SwordController = game.player.sword
	var player: Player = game.player

	# 0) Uten venstre museknapp: to-hånds kampklar vaktstilling tett inntil kroppen (bladet peker opp).
	await _frames(40)
	var ready_blade_y: float = sword.blade.global_transform.basis.y.y
	print("Kampklar vakt: stilling=%s, blad-opp=%.2f, lengde=%.2f m" % [sword.current_stance, ready_blade_y, sword.blade_length])
	_check(sword.current_stance.begins_with("Kampklar"), "Uten venstreklikk skal sverdet være i 'Kampklar'-stilling (fikk '%s')" % sword.current_stance)
	_check(ready_blade_y > 0.5, "I kampklar stilling skal sverdbladet holdes oppover (fikk y=%.2f)" % ready_blade_y)
	_check(sword.blade_length >= 1.25, "To-håndssverdet skal ha lengre rekkevidde (>= 1.25 m, fikk %.2f m)" % sword.blade_length)
	_check(not sword.swinging, "Ingen hugg uten venstre museknapp")

	# 1) Hold venstre museknapp: rolige bevegelser skal ikke gi hugg-treff.
	_button(true)
	player.edge_turn_strength = 0.0
	player.mouse_turn_share = 0.0
	await _frames(30)
	sword.reset_blade()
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

	# 7) Half Sword-modus (standard): kameraet skal IKKE slåss mot et raskt hugg.
	player.position = Vector3(0, 0, 6)
	player.mouse_turn_share = 0.0
	player.edge_turn_strength = 0.0
	await physics_frame
	sword.reset_blade()
	await _settle_here(Vector2(0.85, 0.2), sword)
	var yaw_hs := player.rotation.y
	await _swipe(Vector2(-250, 0), 6)
	await _frames(30)
	var hs_spin := absf(angle_difference(yaw_hs, player.rotation.y))
	print("Kamera-bevegelse i ren Half Sword-sving: %.4f rad" % hs_spin)
	_check(hs_spin < 0.02, "I Half Sword-modus skal kameraet ikke stjele musen under hugg (fikk %.3f rad)" % hs_spin)

	# 8) Valgfri kant-snuing (når slått på): sverdet ut mot kanten snur kameraet, og står stille i ro.
	player.edge_turn_strength = 1.0
	player.mouse_turn_share = 0.4
	await physics_frame
	var yaw0 := player.rotation.y
	for i in 45:
		_move(Vector2(8, 0))
		await physics_frame
	var turned := angle_difference(yaw0, player.rotation.y)
	print("Kant-snudd: %.2f rad" % turned)
	_check(turned < -0.2, "Spilleren skal snu mot høyre når kant-snuing er aktiv")

	await _frames(40)
	var yaw1 := player.rotation.y
	await _frames(60)
	var drift := absf(angle_difference(yaw1, player.rotation.y))
	print("Snuing uten musebevegelse: %.3f rad" % drift)
	_check(drift < 0.01, "Kameraet skal ikke snu av seg selv når musen er i ro (%.3f)" % drift)

	# 9) Fritt kamera (slipp venstre museknapp) + overkropp-først snuing med beinskritt!
	_button(false)
	await _frames(60)
	# Nullstill vinkel-forskjellen fra forrige test før vi tester snuing på stedet.
	player.legs_world_yaw = player.global_rotation.y
	player.is_turning_in_place = false
	await _frames(6)
	var legs0 := player.legs_world_yaw
	var yaw3 := player.rotation.y
	# Liten snuing (~25 grader): kamera og overkropp snur, beina står plantet!
	for i in 15:
		_move(Vector2(10, 0))
		await physics_frame
	await _frames(6)
	var small_turn := angle_difference(yaw3, player.rotation.y)
	var legs_moved_small := absf(angle_difference(legs0, player.legs_world_yaw))
	print("Liten snuing: kamera=%.3f rad, bein-flytt=%.3f rad" % [small_turn, legs_moved_small])
	_check(absf(small_turn + 150.0 * player.turn_sensitivity_mouse) < 0.02, "Fritt kamera skal snu 1:1 med musen")
	_check(legs_moved_small < 0.05, "Ved liten snuing skal overkroppen snu først mens beina står plantet (beina flyttet %.3f rad)" % legs_moved_small)

	# Stor snuing (~75 grader): beina skal nå ta justeringsskritt etter overkroppen!
	for i in 30:
		_move(Vector2(10, 0))
		await physics_frame
	await _frames(90)
	var legs_diff_after := absf(angle_difference(player.legs_world_yaw, player.rotation.y))
	print("Stor snuing: gjenstående vinkel mellom bein og overkropp=%.3f rad" % legs_diff_after)
	_check(legs_diff_after < 0.15, "Etter stor snuing skal beina ha tatt skritt og tatt igjen overkroppen (diff=%.3f)" % legs_diff_after)
	_check(not sword.swinging, "Ingen hugg uten angrepsmodus")

	# 10) Sverd-lås: fysisk hjalte skal alltid være innenfor armens rekkevidde (ingen sveving).
	var sh_world := player.global_transform * sword.shoulder
	var hilt_dist := sword.blade.global_position.distance_to(sh_world)
	print("Hjalte-avstand fra skulder: %.3f m" % hilt_dist)
	_check(hilt_dist < 0.55, "Sverdhjaltet skal aldri sveve utenfor armens rekkevidde (%.3f m)" % hilt_dist)

	# 11) Lavt sikte: man skal kunne sikte helt ned mot goblin-bein (< 0.35 m over bakken).
	_button(true)
	await _frames(25)
	await _settle_here(Vector2(0.0, -1.0), sword)
	await _frames(15)
	var low_tip_y := sword.target_tip_global().y
	print("Laveste spiss-høyde (nøytralt kamera): %.2f m" % low_tip_y)
	_check(low_tip_y < 0.35, "Lavt sikte skal nå ned mot goblin-bein (< 0.35 m, fikk %.2f m)" % low_tip_y)
	_button(false)

	# 12) Dukking (C / Ctrl): senker hoftene og kollisjonskapselen for å komme enda lavere.
	var stand_h: float = (player.body_shape.shape as CapsuleShape3D).height
	Input.action_press("crouch")
	await _frames(45)
	var crouch_h: float = (player.body_shape.shape as CapsuleShape3D).height
	print("Dukking: kapsel-høyde %.2f m -> %.2f m, crouch=%.2f" % [stand_h, crouch_h, sword.crouch_amount()])
	_check(player.is_crouching and crouch_h < stand_h - 0.3, "Dukking skal senke spilleren (%.2f -> %.2f)" % [stand_h, crouch_h])
	Input.action_release("crouch")
	await _frames(45)

	# 13) Hopp, fall og landing (Space): spilleren letter fra bakken og lander mykt tilbake.
	var y0 := player.global_position.y
	var max_y := y0
	Input.action_press("jump")
	await physics_frame
	Input.action_release("jump")
	for i in 160:
		await physics_frame
		max_y = maxf(max_y, player.global_position.y)
	print("Hopp: maks høyde=%.2f m, landet y=%.2f m, on_floor=%s" % [max_y - y0, player.global_position.y - y0, player.is_on_floor()])
	_check(max_y > y0 + 0.5, "Hopp skal løfte helten over bakken (fikk %.2f m)" % (max_y - y0))
	_check(player.is_on_floor(), "Helten skal lande tilbake på bakken etter hopp")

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
	var p: Node3D = game.player
	p.position = Vector3(0, 0, 4.0)
	await physics_frame
	sword.reset_blade()
	await _frames(3)
	for i in 90:
		var d := (aim - sword.aim) / sword.mouse_sensitivity
		_move(d.limit_length(4.0) * Vector2(1, -1))
		await physics_frame
	p.position = Vector3(0, 0, 1.25)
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
