extends Node3D
## Testscene for Milepæl 0: en kube som snurrer, for å sjekke at alt virker.

@export var spin_speed := 0.8

@onready var cube: MeshInstance3D = $Cube
@onready var info: Label = $UI/Info


func _ready() -> void:
	var platform := "nettleser" if OS.has_feature("web") else OS.get_name()
	info.text = "Sverdspill – Milepæl 0\nGodot %s · %s · renderer: %s" % [
		Engine.get_version_info().string,
		platform,
		ProjectSettings.get_setting("rendering/renderer/rendering_method"),
	]


func _process(delta: float) -> void:
	cube.rotate_y(spin_speed * delta)
