class_name HitZone
extends AnimatableBody3D
## En treffsone på et monster (hode, kropp, en arm eller et bein).
## Sonen følger et bein i skjelettet. Sverdet stopper mot den ved rolig press,
## og hugg som treffer den sendes videre til monsteret med beskjed om hvor.

var monster: Node
var zone := "torso"


func take_hit(info: Dictionary) -> void:
	info["zone"] = zone
	if is_instance_valid(monster):
		monster.take_hit(info)


func push(info: Dictionary) -> void:
	if is_instance_valid(monster) and monster.has_method("push"):
		monster.push(info)


## Alle soner på samme monster teller som ett mål, så ett hugg gir bare ett treff.
func hit_group_id() -> int:
	return monster.get_instance_id() if is_instance_valid(monster) else get_instance_id()
