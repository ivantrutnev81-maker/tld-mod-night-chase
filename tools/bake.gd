extends SceneTree
const BASE = "res://mods/night_chase_mod/assets/models/"
func _initialize():
	call_deferred("bake")

func fix(n,owner_node):
	for kid in n.get_children():
		if kid is ImporterMeshInstance3D:
			var m = MeshInstance3D.new()
			m.name = kid.name
			m.transform = kid.transform
			m.mesh = kid.mesh.get_mesh()
			m.skin = kid.skin
			m.skeleton = kid.skeleton_path
			for c in kid.get_children():
				c.reparent(m,false)
			kid.free()
			n.add_child(m)
			kid = m
		kid.owner = owner_node
		fix(kid,owner_node)

func bake():
	for fn in ["smartphone","npc_officer","chase_van","drone"]:
		var doc = GLTFDocument.new()
		var st = GLTFState.new()
		st.handle_binary_image = GLTFState.HANDLE_BINARY_EMBED_AS_UNCOMPRESSED
		var err = doc.append_from_file(BASE+fn+".glb",st)
		if err != OK:
			quit(1)
			return
		var obj = doc.generate_scene(st)
		fix(obj,obj)
		var pack = PackedScene.new()
		var anim = obj.find_child("AnimationPlayer",true,false)
		if anim:
			print(anim.get_animation_list())
			for key in anim.get_animation_list():
				anim.get_animation(key).loop_mode = Animation.LOOP_LINEAR
		var path = BASE+fn+".scn"
		if pack.pack(obj)!=OK or ResourceSaver.save(pack,path,ResourceSaver.FLAG_BUNDLE_RESOURCES|ResourceSaver.FLAG_COMPRESS)!=OK:
			quit(2)
			return
		obj.free()
		var n = load(path).instantiate()
		root.add_child(n)
		n.print_tree()
		for mi in n.find_children("*","MeshInstance3D",true,false):
			print(mi.name," skin ",mi.skin!=null," skeleton ",mi.skeleton, " mesh ",mi.mesh.get_surface_count())
		n.free()
	quit()

