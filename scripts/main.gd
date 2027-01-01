extends Node
## The game has one persistent world. TestRange remains available as a standalone developer scene.

const WORLD_SCRIPT: GDScript = preload("res://scripts/world.gd")


func _ready() -> void:
	var world: Node = WORLD_SCRIPT.new()
	world.name = "World"
	add_child(world)
