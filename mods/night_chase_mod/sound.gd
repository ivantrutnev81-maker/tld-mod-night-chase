extends Node
const BASE = "res://mods/night_chase_mod/assets/audio/"
const USER = "user://night_chase_mod/assets/audio/"
var streams = {}
var missing = []
func _ready():
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(USER))
	var config = JSON.parse_string(FileAccess.get_file_as_string(BASE+"audio_config.json"))
	if not config is Dictionary:
		push_warning("[NightChase] No audio config, silent mode")
		return
	if FileAccess.file_exists(USER+"audio_config.json"):
		var override = JSON.parse_string(FileAccess.get_file_as_string(USER+"audio_config.json"))
		if override is Dictionary:
			config.merge(override,true)
	for key in config:
		var file = str(config[key]).get_file()
		if file.get_extension().to_lower()!="wav":
			continue
		var path = USER+file if FileAccess.file_exists(USER+file) else BASE+file
		var clip = AudioStreamWAV.load_from_file(path) if FileAccess.file_exists(path) else null
		if not clip or clip.get_length()<=0:
			missing.append(file)
			continue
		if key in ["drone_loop","van_engine","phone_ring"]:
			clip.loop_mode = AudioStreamWAV.LOOP_FORWARD
			clip.loop_begin = 0
			clip.loop_end = int(clip.get_length()*clip.mix_rate)
		else:
			clip.loop_mode = AudioStreamWAV.LOOP_DISABLED
		streams[key] = clip
	if missing.size():
		push_warning("[NightChase] Silent slots in "+ProjectSettings.globalize_path(USER)+": "+", ".join(missing))

func play(key:String,anchor=null):
	if not streams.has(key):
		return null
	var player
	if anchor:
		player = AudioStreamPlayer3D.new()
		player.unit_size = 13.0 if key=="van_engine" else 23.0
		player.max_distance = 420.0
		anchor.add_child(player)
	else:
		player = AudioStreamPlayer.new()
		add_child(player)
	player.stream = streams[key]
	player.bus = "Effects" if AudioServer.get_bus_index("Effects")>=0 else "Master"
	player.finished.connect(player.queue_free)
	player.play()
	return player

func stop_all():
	for p in get_children():
		p.stop()
		p.queue_free()

