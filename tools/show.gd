extends SceneTree
const D = "res://mods/night_chase_mod/assets/"
func _initialize():
	call_deferred("go")
func go():
	var env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("ded7c9")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("f1f3ff")
	env.ambient_light_energy = 0.81
	root.world_3d.environment = env
	var light = DirectionalLight3D.new()
	root.add_child(light)
	light.rotation_degrees = Vector3(-49,-138,0)
	light.light_energy = 2.1
	light.shadow_enabled = true
	var cam = Camera3D.new()
	root.add_child(cam)
	cam.fov = 30
	cam.near = .001
	var plane = MeshInstance3D.new()
	plane.mesh = PlaneMesh.new()
	plane.mesh.size = Vector2(70,70)
	var mat = StandardMaterial3D.new()
	mat.albedo_color=Color("c4b8a7")
	plane.material_override=mat
	root.add_child(plane)
	var i = 0
	for key in ["smartphone","chase_van","npc_officer","drone"]:
		var o = load(D+"models/"+key+".scn").instantiate()
		root.add_child(o)
		plane.visible = i!=0
		if i==0:
			o.position.x=-.063
			o.rotation_degrees.y=14
			var other=o.duplicate()
			root.add_child(other)
			other.position.x=.063
			other.rotation_degrees.y=199
		if i==1:o.get_node("RearR").rotation.y=2.2
		if i==2:o.get_node("AnimationPlayer").play("idle")
		var pt = [Vector3.ZERO,Vector3(0,1.08,0),Vector3(0,.92,0),Vector3(0,.31,0)][i]
		cam.position = pt+[Vector3(0,.034,.405),Vector3(4.7,1.28,-5.195),Vector3(.874,.385,-3.884),Vector3(3.2,3.8,-3.79)][i]
		cam.look_at(pt)
		await process_frame
		await process_frame
		await RenderingServer.frame_post_draw
		var img = root.get_texture().get_image()
		img.save_jpg("res://tests/"+key+".jpg",.95)
		if i==0:
			for n in root.get_children():
				if n is Node3D and n.has_node("Handset") and n!=o:n.free()
		o.free()
		i+=1
	quit()

