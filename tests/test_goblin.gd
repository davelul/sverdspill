extends SceneTree
## Automatisk test av goblinen: angrep, sår, blødning, avkapping og "Du døde".
## Kjøres slik:
##   godot --headless -s res://tests/test_goblin.gd

var game: Node
var failures := 0
var _hits_seen := 0


func _initialize() -> void:
	var scene: PackedScene = load("res://scenes/main.tscn")
	game = scene.instantiate()
	root.add_child(game)
	_run.call_deferred()


func _run() -> void:
	await _frames(10)
	game.spawn_enabled = false
	game._set_playing(true)
	var player: Player = game.player
	var sword: SwordController = player.sword
	player.position = Vector3(8, 0, 8)
	await _frames(5)
	sword.reset_blade()

	# 1) Goblinen går mot spilleren og slår. Slagene skal gjøre skade.
	var g: Goblin = game.spawn_goblin(player.position + Vector3(0, 0, -6))
	await _frames(30)
	_check(g.state == Goblin.State.CHASE, "Goblinen skal begynne å gå mot spilleren (tilstand %d)" % g.state)
	var t := 0
	while t < 600 and g.global_position.distance_to(player.global_position) > 1.0:
		await physics_frame
		t += 1
	var dist := g.global_position.distance_to(player.global_position)
	print("Goblin framme etter %.1f s, avstand %.2f m" % [t / 120.0, dist])
	_check(dist <= 1.0, "Goblinen skal komme helt bort til spilleren (avstand %.2f)" % dist)
	t = 0
	while t < 720 and player.health >= player.max_health:
		await physics_frame
		t += 1
	print("Helten ble truffet etter %.1f s, liv %.0f" % [t / 120.0, player.health])
	_check(player.health < player.max_health, "Goblinens slag skal skade helten")
	await _frames(720)
	print("Liv etter seks sekunder til: %.0f" % player.health)
	_check(player.health < player.max_health - 9.0, "Goblinen skal fortsette å slå")
	_check(player.health > 40.0, "Goblinen skal ikke drepe helten på noen få sekunder (liv %.0f)" % player.health)
	g.queue_free()
	await _frames(5)

	# 2) Sår og blødning (tynn hud).
	var a: Goblin = game.spawn_goblin(Vector3(-8, 0, -8))
	a.passive = true
	a.target = null
	await _frames(20)
	var info: Dictionary = game.fake_hit(a, "torso", 16.0, Vector3(1, -0.3, 0))
	print("Hugg i kroppen: liv %.1f, sår %d, blødning %.2f per sekund" % [a.health, a.wound_count, a.bleed_rate()])
	_check(is_equal_approx(a.health, 84.0), "Hugg på 16 i kroppen skal ta 16 liv (liv %.1f)" % a.health)
	_check(a.wound_count == 1, "Hugget skal lage ett sår")
	_check(a._wounds.size() == 1 and is_instance_valid(a._wounds[0]), "Såret skal sitte på goblinen")
	if a._wounds.size() == 1:
		var wound_pos: Vector3 = a._wounds[0].global_position
		_check(wound_pos.distance_to(info.point) < 0.03, "Såret skal ligge der sverdet traff (%.3f m unna)" % wound_pos.distance_to(info.point))
	_check(a.bleed_rate() > 0.0, "Tynn hud skal blø")
	var before := a.health
	await _frames(240)
	print("Etter to sekunder blødning: liv %.1f" % a.health)
	_check(a.health < before - 1.0, "Blødning skal tappe liv over tid")
	_check(a.state != Goblin.State.DEAD, "Ett lite sår skal ikke drepe")

	# 3) Tykk hud blør ikke.
	var thick: Goblin = game.spawn_goblin(Vector3(-8, 0, -4))
	thick.passive = true
	thick.target = null
	thick.thin_skin = false
	await _frames(10)
	game.fake_hit(thick, "torso", 16.0, Vector3(1, 0, 0))
	_check(thick.bleed_rate() == 0.0, "Tykk hud skal ikke blø")
	thick.queue_free()

	# 4) Svake hugg kapper ikke, harde hugg kapper av armen.
	var parts_before := SeveredPart.count()
	for i in 4:
		game.fake_hit(a, "arm_r", 10.0, Vector3(0, -1, 0))
	_check(not a.severed.has("arm_r"), "Svake hugg skal ikke kappe av armen")
	var hit: Dictionary = game.fake_hit(a, "arm_l", 40.0, Vector3(0.3, -1, 0))
	await _frames(5)
	print("Hardt hugg i venstre arm: kappet=%s, løse deler=%d, armer igjen=%d" % [hit.has("severed"), SeveredPart.count() - parts_before, a.arms_left()])
	_check(a.severed.has("arm_l") and hit.get("severed", "") == "arm_l", "Hardt hugg skal kappe av venstre arm")
	_check(SeveredPart.count() == parts_before + 1, "En løs arm skal falle til bakken")
	_check(a.arms_left() == 1, "Goblinen skal ha én arm igjen")
	_check(a._zone_bodies["arm_l"].is_empty(), "Treffsonen for den avkappede armen skal være borte")
	var arm_scale := a._skel.get_bone_pose_scale(a._bone("LeftArm")).x
	_check(arm_scale < 0.01, "Armen skal være skjult på goblinen (skala %.3f)" % arm_scale)
	_check(a.state != Goblin.State.DEAD, "Goblinen skal overleve å miste en arm (liv %.0f)" % a.health)
	# Den løse armen skal falle ned og bli liggende på bakken.
	var part: SeveredPart = SeveredPart._all[-1]
	await _frames(240)
	print("Løs arm ligger i høyde %.2f m" % part.global_position.y)
	_check(part.global_position.y < 0.3 and part.global_position.y > -0.05, "Den løse armen skal ligge på bakken (y=%.2f)" % part.global_position.y)

	# 5) Mister et bein: halter. Mister hodet: dør.
	var b: Goblin = game.spawn_goblin(player.position + Vector3(0, 0, -7))
	await _frames(10)
	game.fake_hit(b, "leg_r", 42.0, Vector3(1, 0, 0))
	_check(b.severed.has("leg_r") and b.legs_left() == 1, "Hardt hugg skal kappe av beinet")
	await _frames(120)
	var p0 := b.global_position
	await _frames(120)
	var limp := b.global_position.distance_to(p0)
	print("Fart med ett bein: %.2f m/s" % limp)
	_check(limp > 0.3 and limp < 1.4, "Goblin med ett bein skal halte sakte (%.2f m/s)" % limp)
	var kills_before: int = game.kills
	game.fake_hit(b, "head", 42.0, Vector3(1, 0.1, 0))
	_check(b.severed.has("head"), "Hardt hugg mot hodet skal kappe det av")
	_check(b.is_dead(), "Goblin uten hode skal dø")
	_check(b._ragdoll != null, "Død goblin skal bli til en fysikk-ragdoll")
	if b._ragdoll and b._ragdoll._bodies.has("hips"):
		var hips_rb: RigidBody3D = b._ragdoll._bodies["hips"]
		var h0 := hips_rb.global_position
		await _frames(90)
		print("Ragdoll hofter falt: y=%.2f -> %.2f, flyttet=%.2f m" % [h0.y, hips_rb.global_position.y, hips_rb.global_position.distance_to(h0)])
		_check(hips_rb.global_position.y < h0.y - 0.15, "Ragdoll-kroppen skal falle mot bakken (y=%.2f -> %.2f)" % [h0.y, hips_rb.global_position.y])
	_check(game.kills == kills_before + 1, "Drepte goblins skal telles")

	# 6) Knusende siste hugg mot kroppen: goblinen går i biter.
	var c: Goblin = game.spawn_goblin(Vector3(-4, 0, -8))
	c.passive = true
	c.target = null
	c.health = 25.0
	await _frames(10)
	parts_before = SeveredPart.count()
	var burst: Dictionary = game.fake_hit(c, "torso", 40.0, Vector3(1, 0, 0))
	await _frames(3)
	print("Knusende hugg: biter=%d" % (SeveredPart.count() - parts_before))
	_check(burst.has("burst") and c.is_dead(), "Knusende hugg skal dele goblinen i biter")
	_check(SeveredPart.count() - parts_before == 6, "Det skal bli seks løse deler (fikk %d)" % (SeveredPart.count() - parts_before))

	# 7) Ekte sverdhugg mot en goblin: ett hugg = ett treff, med sår.
	a.queue_free()
	player.position = Vector3(8, 0, 0)
	player.velocity = Vector3.ZERO
	await _frames(5)
	sword.reset_blade()
	var d: Goblin = game.spawn_goblin(player.position + Vector3(0, 0, -1.2))
	d.passive = true
	d.target = null
	d.rotation.y = PI
	d.damaged.connect(func(_g, _i): _hits_seen += 1)
	await _frames(30)
	_button(true)
	await _frames(40)
	for i in 90:
		var want := (Vector2(0.9, -0.75) - sword.aim) / sword.mouse_sensitivity
		_move(want.limit_length(4.0) * Vector2(1, -1))
		await physics_frame
	_hits_seen = 0
	for i in 8:
		_move(Vector2(-60, 0))
		await physics_frame
	await _frames(40)
	_button(false)
	print("Sverdhugg mot goblin: treff=%d, liv %.0f, sår %d" % [_hits_seen, d.health, d.wound_count])
	_check(_hits_seen == 1, "Ett hugg skal gi nøyaktig ett treff på goblinen (fikk %d)" % _hits_seen)
	_check(d.health < d.max_health, "Hugget skal skade goblinen")
	_check(d.wound_count >= 1, "Hugget skal lage et sår")

	# 8) Pause: goblins står stille mens menyen er åpen.
	var e: Goblin = game.spawn_goblin(player.position + Vector3(6, 0, 6))
	await _frames(60)
	game._set_playing(false)
	var pos0 := e.global_position
	await _frames(60)
	_check(e.global_position.distance_to(pos0) < 0.01, "Goblins skal stå stille når menyen er åpen")
	game._set_playing(true)

	# 9) Helten dør, og "Prøv igjen" starter på nytt.
	player.take_damage(10000.0)
	await _frames(10)
	_check(player.dead, "Helten skal dø når livet er tomt")
	_check(game._death.visible, "'Du døde' skal vises")
	game.restart()
	await _frames(10)
	_check(not player.dead and player.health == player.max_health, "Prøv igjen skal gi fullt liv")
	_check(game.alive_goblins() == 0 and game.kills == 0, "Prøv igjen skal rydde bort goblins")
	_check(not game._death.visible, "'Du døde' skal forsvinne")

	# 10) Goblins dukker opp av seg selv mens man spiller, men ikke mens menyen er åpen.
	game.spawn_enabled = true
	game._spawn_timer = 0.2
	game._set_playing(false)
	await _frames(60)
	_check(game.alive_goblins() == 0, "Ingen goblins skal dukke opp mens menyen er åpen")
	game._set_playing(true)
	await _frames(60)
	_check(game.alive_goblins() == 1, "En goblin skal dukke opp av seg selv (fant %d)" % game.alive_goblins())
	if game.alive_goblins() == 1:
		var far: float = game.goblins[0].global_position.distance_to(player.global_position)
		_check(far > 6.0, "Nye goblins skal dukke opp et stykke unna (%.1f m)" % far)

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


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FEIL: ", message)
		print("FEIL: ", message)
