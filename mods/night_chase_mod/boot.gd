extends Node
const VERSION = "0.1.0"
const BASE = "res://mods/night_chase_mod/"
const PCK = "user://night_chase_mod_pack/mod.pck"
var instance

func _ready():
	var v = Engine.get_version_info()
	if v.major != 4 or v.minor != 8:
		push_warning("[NightChase] Expected Godot 4.8")
		return
	if get_script().resource_path.begins_with("user://") and not ResourceLoader.exists(BASE+"chase.gd"):
		if not FileAccess.file_exists(PCK) or not ProjectSettings.load_resource_pack(PCK,false):
			push_warning("[NightChase] Missing mod.pck")
			return
	call_deferred("_start")

func _start():
	if has_node("/root/NightChase"):
		return
	var entry = load(BASE+"chase.gd")
	if entry and entry.can_instantiate():
		instance = entry.new()
		instance.name = "NightChase"
		get_tree().root.add_child(instance)

func _exit_tree():
	if is_instance_valid(instance):
		instance.queue_free()

