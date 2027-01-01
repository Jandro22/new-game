extends Node
## The game has one persistent world. TestRange remains available as a standalone developer scene.

const WORLD_SCRIPT: GDScript = preload("res://scripts/world.gd")


func _ready() -> void:
	if not ClassDB.class_exists(&"BotCombatCore"):
		push_error("Bot core unavailable. Import the project and check native/bot_core/README.md.")
		get_tree().quit(1)
		return
	var world: Node = WORLD_SCRIPT.new()
	world.name = "World"
	add_child(world)
