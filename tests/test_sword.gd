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
	var dummy: TrainingDummy = game.dummy
	var sword: SwordController = game.player.sword

	# 1) Rolige bevegelser: frem og tilbake sakte i 2 sekunder.
	for i in 120:
		_move(Vector2(3 if (i / 30) % 2 == 0 else -3, 0))
		await physics_frame
	_check(dummy.hit_count == 0, "Rolige bevegelser skal ikke gi treff (fikk %d)" % dummy.hit_count)
	print("Rolig: maks-fart ok, stilling = ", sword.current_stance)

	# 2) Middels raskt hugg fra høyre mot venstre.
	await _settle(Vector2(0.9, 0.2), sword)
	await _swipe(Vector2(-22, 0), 18)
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

	print("RESULTAT: ", "ALT OK" if failures == 0 else "%d FEIL" % failures)
	quit(failures)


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
	# Flytt siktet rolig dit vi vil starte hugget fra.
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
