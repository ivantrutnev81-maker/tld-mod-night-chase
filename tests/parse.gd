extends SceneTree
func _initialize():
	var bad=0
	for f in DirAccess.get_files_at("res://mods/night_chase_mod/"):
		if f.ends_with(".gd"):
			var s=load("res://mods/night_chase_mod/"+f)
			print(f," ",s and s.can_instantiate())
			if not s or not s.can_instantiate():bad+=1
	quit(bad)

