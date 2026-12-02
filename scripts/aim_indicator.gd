class_name AimIndicator
extends Control
## Viser et diskret siktepunkt i midten i fritt kamera, og et levende sverdspor
## når du holder venstre museknapp for å hugge (gløder gyllen-rødt på harde hugg).

const TRAIL_POINTS := 14

var sword: SwordController
var camera: Camera3D

var _trail: Array[Vector2] = []
var _trail_hot: Array[bool] = []
var _trail_power: Array[float] = []


func _process(_delta: float) -> void:
	if not visible or sword == null or camera == null:
		return
	if not sword.attack_held:
		if not _trail.is_empty():
			_trail.clear()
			_trail_hot.clear()
			_trail_power.clear()
		queue_redraw()
		return
	var world := sword.target_tip_global()
	if camera.is_position_behind(world):
		return
	_trail.append(camera.unproject_position(world))
	_trail_hot.append(sword.swinging)
	var power := clampf((sword.tip_speed - sword.swing_speed_threshold) / maxf(sword.max_swing_speed - sword.swing_speed_threshold, 0.1), 0.0, 1.0)
	_trail_power.append(power)
	while _trail.size() > TRAIL_POINTS:
		_trail.pop_front()
		_trail_hot.pop_front()
		_trail_power.pop_front()
	queue_redraw()


func _draw() -> void:
	# Diskret sikteprikk i midten i fritt kamera, så du alltid vet hvor du sikter før du klikker.
	if sword != null and not sword.attack_held:
		var c := size * 0.5
		draw_circle(c, 3.2, Color(0, 0, 0, 0.35))
		draw_circle(c, 1.8, Color(1, 1, 1, 0.55))
		return

	if _trail.is_empty():
		return
	var n := _trail.size()
	for i in range(1, n):
		var t := float(i) / float(n - 1)
		var hot := _trail_hot[i]
		var power := _trail_power[i]
		var hot_col := Color(1.0, 0.72, 0.25, t * 0.85).lerp(Color(1.0, 0.25, 0.18, t), power)
		var col := hot_col if hot else Color(0.95, 0.97, 1.0, t * 0.42)
		draw_line(_trail[i - 1], _trail[i], col, (lerpf(3.5, 6.5, power) if hot else 2.0) * t, true)

	var head := _trail[n - 1]
	var hot_now := _trail_hot[n - 1]
	var p_now := _trail_power[n - 1]
	var dot_col := Color(1.0, 0.72, 0.25).lerp(Color(1.0, 0.25, 0.18), p_now) if hot_now else Color(1, 1, 1, 0.88)
	draw_circle(head, 6.5 if hot_now else 4.5, Color(0, 0, 0, 0.45))
	draw_circle(head, 4.5 if hot_now else 3.0, dot_col)

	if hot_now and n >= 3:
		var dir := (head - _trail[n - 3])
		if dir.length() > 4.0:
			dir = dir.normalized()
			var side := Vector2(-dir.y, dir.x)
			var tip := head + dir * 24.0
			draw_colored_polygon(PackedVector2Array([tip, head + dir * 8.0 + side * 8.0, head + dir * 8.0 - side * 8.0]), dot_col)
