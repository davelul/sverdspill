class_name AimIndicator
extends Control
## Tegner et sikte på skjermen: en prikk der du styrer sverdspissen, og et
## spor bak den som viser hvilken vei sverdet beveger seg. Sporet blir rødt
## og tykkere når bevegelsen er rask nok til å være et hugg.

const TRAIL_POINTS := 14

var sword: SwordController
var camera: Camera3D

var _trail: Array[Vector2] = []
var _trail_hot: Array[bool] = []


func _process(_delta: float) -> void:
	if not visible or sword == null or camera == null:
		return
	if not sword.attack_held:
		if not _trail.is_empty():
			_trail.clear()
			_trail_hot.clear()
			queue_redraw()
		return
	var world := sword.target_tip_global()
	if camera.is_position_behind(world):
		return
	_trail.append(camera.unproject_position(world))
	_trail_hot.append(sword.swinging)
	while _trail.size() > TRAIL_POINTS:
		_trail.pop_front()
		_trail_hot.pop_front()
	queue_redraw()


func _draw() -> void:
	if _trail.is_empty():
		return
	var n := _trail.size()
	for i in range(1, n):
		var t := float(i) / float(n - 1)
		var hot := _trail_hot[i]
		var col := Color(1.0, 0.3, 0.2, t) if hot else Color(1, 1, 1, t * 0.5)
		draw_line(_trail[i - 1], _trail[i], col, (6.0 if hot else 2.5) * t, true)

	var head := _trail[n - 1]
	var hot_now := _trail_hot[n - 1]
	var dot_col := Color(1.0, 0.3, 0.2) if hot_now else Color(1, 1, 1, 0.9)
	draw_circle(head, 7.0 if hot_now else 5.0, Color(0, 0, 0, 0.5))
	draw_circle(head, 5.0 if hot_now else 3.5, dot_col)

	# Pil som viser retningen på hugget.
	if hot_now and n >= 3:
		var dir := (head - _trail[n - 3])
		if dir.length() > 4.0:
			dir = dir.normalized()
			var side := Vector2(-dir.y, dir.x)
			var tip := head + dir * 26.0
			draw_colored_polygon(PackedVector2Array([tip, head + dir * 8.0 + side * 9.0, head + dir * 8.0 - side * 9.0]), Color(1.0, 0.3, 0.2))
