extends Node3D
const BASE = "res://mods/night_chase_mod/"
const WHEELS=["WheelFL","WheelFR","WheelBL","WheelBR"]
const HINGES=["RearL","RearR","SideDoor"]
var game
var van
var number=-1
var wheels=[]
var doors=[]
var spots=[]
var crew=[]
var air={}
var animators=[]
var idle_motor
var shake=0.0
var shake_camera
var base_offset=Vector2.ZERO
var cache={}
var target_script
var cut_camera
var previous_camera
var riding=false
var cargo_lamp
var sky_fill
var rim
const COSTUME_LAYER = 1 << 14

func fill_at(where,color,power,radius,private_light=false):
	var l=OmniLight3D.new()
	l.position=where
	l.light_color=color
	l.light_energy=power
	l.omni_range=radius
	l.omni_attenuation=1.18
	l.light_specular=.36
	if private_light:l.light_cull_mask=COSTUME_LAYER
	van.add_child(l)
	return l

func _ready():
	target_script=load(BASE+"target.gd")
	for key in ["chase_van","drone","npc_officer"]:
		cache[key]=load(BASE+"assets/models/"+key+".scn")

func target(parent,key,where,size):
	var b=target_script.new()
	b.manager=game
	b.key=key
	b.name="Hit_"+key
	b.collision_layer=256
	b.collision_mask=0
	var shape=CollisionShape3D.new()
	shape.shape=BoxShape3D.new()
	shape.shape.size=size
	b.add_child(shape)
	parent.add_child(b)
	b.position=where
	return b

func new_van(v):
	remove_van()
	number=v.id
	van=cache.chase_van.instantiate()
	add_child(van)
	van.global_position=game.local(v.p)
	van.rotation.y=v.yaw
	# Split torso hit volumes keep windscreen, tyres and driver independently hittable.
	target(van,"body",Vector3(0,.852,0),Vector3(1.86,.82,4.32))
	target(van,"body",Vector3(0,1.655,.59),Vector3(1.89,.94,2.88))
	for i in 4:
		var wheel=van.get_node(WHEELS[i])
		wheels.append(wheel)
		target(van,"wheel_"+str(i),wheel.position+Vector3(signf(wheel.position.x)*.07,0,0),Vector3(.32,.82,.77))
	for k in HINGES:doors.append(van.get_node(k))
	for s in [-1,1]:
		var light=SpotLight3D.new()
		light.position=Vector3(s*.692,.978,-2.36)
		light.light_color=Color("ffdfad")
		light.light_energy=8.5
		light.spot_range=73
		light.spot_angle=23
		light.spot_attenuation=1.42
		light.shadow_enabled=false
		van.add_child(light)
		spots.append(light)
	for i in 3:
		var person=cache.npc_officer.instantiate()
		person.name="Officer"+str(i)
		van.add_child(person)
		crew.append(person)
		animators.append(person.get_node("AnimationPlayer"))
		target(person,"crew_"+str(i),Vector3(0,1.36,-.03),Vector3(.52,.96,.49))
	for geometry in van.find_children("*","MeshInstance3D",true,false):
		geometry.layers=geometry.layers | COSTUME_LAYER
	sky_fill=fill_at(Vector3(-3.9,5.1,-3.3),Color("c4d7ff"),2.6,13.4,true)
	rim=fill_at(Vector3(4.6,4.2,3.8),Color("b1ccff"),2.1,13.8,true)
	cargo_lamp=fill_at(Vector3(0,2.4,2.55),Color("ffd19a"),0,6.7)
	fill_at(Vector3(0,1.81,-1.69),Color("ffcd93"),.36,1.92)
	fill_at(Vector3(0,1.04,-2.61),Color("ffce91"),.51,2.44)
	idle_motor=game.audio.play("van_engine",van)

func remove_van():
	if is_instance_valid(van):
		van.queue_free()
	van=null
	number=-1
	crew.clear()
	doors.clear()
	wheels.clear()
	spots.clear()
	animators.clear()
	idle_motor=null

func animate(i,clip):
	if animators[i].current_animation!=clip:
		animators[i].play(clip,.18)

func walk_scene(v):
	var t=v.scene
	var victim=van.to_local(game.local(v.grab))
	for i in 3:
		var officer=crew[i]
		var side=1 if i==1 else -1
		officer.visible=v.crew[i]>0.0
		if i==0 or t<.24:
			officer.position=Vector3(-.51,.167,-1.398) if i==0 else Vector3(side*.48,.139,.627)
			officer.rotation=Vector3(0,0 if i==0 else PI,0)
			animate(i,"sit_drive")
			continue
		var seat=Vector3(side*.48,.139,.627)
		var rear=Vector3(side*.49,0,2.88)
		var corner=Vector3(signf(victim.x)*(1.96 if i==2 else 2.45),0,3.04+(i-1)*.52)
		var beside=victim+Vector3(-signf(victim.x)*.36,-.16,side*.67)
		var pos=seat
		var look=rear
		var clip="run"
		if t<1.28:
			pos=seat.lerp(rear,smoothstep(.24,1.28,t))
		elif t<2.1:
			pos=rear.lerp(corner,smoothstep(1.28,2.1,t))
			look=corner
		elif t<3.36:
			pos=corner.lerp(beside,smoothstep(2.1,3.36,t))
			look=victim
		elif t<4.21:
			pos=beside
			look=victim
			clip="grab_detain"
		elif t<5.24:
			pos=beside.lerp(corner,smoothstep(4.21,5.24,t))
			look=corner
			clip="grab_detain"
		else:
			pos=corner.lerp(rear,smoothstep(5.24,5.9,t)).lerp(seat,smoothstep(5.84,6.17,t))
			look=seat
			clip="grab_detain"
		officer.position=pos
		if pos.distance_to(look)>.05:officer.rotation.y=atan2(pos.x-look.x,pos.z-look.z)
		animate(i,clip)
	if game.my_id()==v.target and t>0 and not game.hud.ended:
		if not riding:begin_scene()
		var p=game.player
		if t>4.21:
			victim=victim.lerp(Vector3(signf(victim.x)*2.32,.16,3.24),smoothstep(4.21,5.24,t))
			victim=victim.lerp(Vector3(0,.3,2.88),smoothstep(5.24,5.9,t))
			victim=victim.lerp(Vector3(0,.97,1.11),smoothstep(5.84,6.17,t))
		if is_instance_valid(p):
			var facing=van.to_global(Vector3(0,0,1.65))-van.to_global(victim)
			if facing.length_squared()>.02:p.yaw=atan2(-facing.x,-facing.z)
			p.global_position=van.to_global(victim)
			p.velocity=Vector3.ZERO
		var sign_x=signf(van.to_local(game.local(v.grab)).x)
		var eye=van.to_global(Vector3(sign_x*(5.4+minf(t,4.0)*.43),2.54,4.56-t*.45))
		var focus=van.to_global(victim.lerp(Vector3(0,0,1.32),.34)+Vector3.UP*.94)
		var hit=game.ray(game.absolute(focus),game.absolute(eye),1)
		if hit.size():eye=game.local(hit.position)+hit.normal*.15
		cut_camera.global_position=eye
		if eye.distance_to(focus)>.05:cut_camera.look_at(focus)

func begin_scene():
	riding=true
	game.hud.release_call()
	game.hud.freeze_player(game.player)
	previous_camera=get_viewport().get_camera_3d()
	cut_camera=Camera3D.new()
	cut_camera.fov=61
	add_child(cut_camera)
	cut_camera.make_current()

func end_scene():
	riding=false
	if is_instance_valid(cut_camera):
		cut_camera.queue_free()
	if is_instance_valid(previous_camera) and previous_camera.is_inside_tree():
		previous_camera.make_current()
	previous_camera=null
	cut_camera=null
	game.hud.thaw()

func show_van(v,dt):
	if v.is_empty():
		if van:remove_van()
		return
	if v.id!=number:new_van(v)
	var to=game.local(v.p)
	var alpha=1.0 if game.server() or van.global_position.distance_to(to)>8 else 1.0-exp(-dt*17.0)
	van.global_position=van.global_position.lerp(to,alpha)
	van.rotation=Vector3(lerpf(van.rotation.x,v.pitch,alpha),lerp_angle(van.rotation.y,v.yaw,alpha),lerpf(van.rotation.z,v.bank,alpha))
	for i in 4:
		wheels[i].rotation=Vector3(-v.roll,v.steer if i<2 else 0.0,0)
		wheels[i].scale.y=.66 if (v.tire & (1<<i)) else 1.0
	for i in 3:doors[i].rotation.y=v.doors*[-1.85,1.85,1.33][i]
	cargo_lamp.light_energy=v.doors*2.35
	if v.scene>0:
		var s=signf(van.to_local(game.local(v.grab)).x)
		cargo_lamp.position=Vector3(s*2.7,2.75,2.45)
		rim.position=Vector3(s*5.7,3.21,1.81)
		rim.light_energy=3.1
	else:
		rim.position=Vector3(4.6,4.2,3.8)
		rim.light_energy=2.1
	for light in spots:
		light.visible=v.lamps
		light.rotation=Vector3(-.083,v.sweep,0)
	if is_instance_valid(idle_motor):
		idle_motor.pitch_scale=.72+absf(v.speed)*.024
		idle_motor.volume_db=-38 if v.repair>0 else -4
	walk_scene(v)

func show_air(fleet,dt,clock):
	var live={}
	for a in fleet:
		var id=a[0]
		live[id]=true
		var to=game.local(a[1])
		if not air.has(id):
			var o=cache.drone.instantiate()
			add_child(o)
			o.global_position=to
			target(o,"air_"+str(id),Vector3(0,.34,0),Vector3(.72,.64,2.99))
			target(o,"air_"+str(id),Vector3(0,.34,.743),Vector3(3.83,.32,.94))
			var light=OmniLight3D.new()
			light.light_color=Color("ff2d1f")
			light.omni_range=3.0
			o.add_child(light)
			light.position=Vector3(0,.624,.719)
			air[id]=[o,o.get_node("Propeller"),light,game.audio.play("drone_loop",o)]
		var data=air[id]
		var body=data[0]
		body.global_position=body.global_position.lerp(to,1.0 if game.server() or to.distance_to(body.global_position)>10 else 1-exp(-dt*20.0))
		var dir=a[2].normalized()
		if absf(dir.y)<.999 and dir.length_squared()>.8:body.look_at(body.global_position+dir)
		if a[3]:body.rotate_object_local(Vector3.FORWARD,clock*5.0)
		data[1].rotation.z+=dt*(11 if a[3] else 59)
		data[2].light_energy=5.0 if fmod(clock+id*.16,.71)<.14 else .01
		if is_instance_valid(data[3]):data[3].pitch_scale=.69 if a[3] else 1.08
	for id in air.keys():
		if not live.has(id):
			air[id][0].queue_free()
			air.erase(id)

func explosion(pos):
	var fx=Node3D.new()
	add_child(fx)
	fx.global_position=game.local(pos)
	var sound=game.audio.play("explosion",fx)
	var light=OmniLight3D.new()
	fx.add_child(light)
	light.position.y=1.0
	light.light_energy=24
	light.omni_range=22
	light.light_color=Color("ffb762")
	var tw=fx.create_tween()
	tw.tween_property(light,"light_energy",0.0,.48)
	for i in 3:
		var emitter=CPUParticles3D.new()
		emitter.one_shot=true
		emitter.amount=[28,37,64][i]
		emitter.explosiveness=[.86,.52,1.0][i]
		emitter.lifetime=[.82,3.8,1.21][i]
		emitter.direction=Vector3.UP
		emitter.spread=[78,64,88][i]
		emitter.gravity=Vector3.UP*[1.8,1.6,-14][i]
		emitter.initial_velocity_min=[2,1,7][i]
		emitter.initial_velocity_max=[7,3.6,22][i]
		emitter.local_coords=true
		emitter.scale_amount_min=.5
		emitter.scale_amount_max=1.4
		var m=SphereMesh.new()
		m.radial_segments=9
		m.rings=5
		m.radius=[.86,1.23,.055][i]
		m.height=m.radius*2.15
		var material=StandardMaterial3D.new()
		material.vertex_color_use_as_albedo=true
		material.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
		m.material=material
		emitter.mesh=m
		var ramp=Gradient.new()
		ramp.colors=PackedColorArray([Color("fff1bd"),Color("f75918"),Color("4c1c0c00")] if i!=1 else [Color("241d1bc0"),Color("51494383"),Color("928a7b00")])
		ramp.offsets=PackedFloat32Array([0.0,.4,1.0])
		emitter.color_ramp=ramp
		fx.add_child(emitter)
		emitter.emitting=true
	tw.tween_interval(maxf(6,sound.stream.get_length() if sound else 0))
	tw.tween_callback(fx.queue_free)
	var cam=get_viewport().get_camera_3d()
	if cam and cam.global_position.distance_to(fx.global_position)<40:
		if shake<=0:
			shake_camera=cam
			base_offset=Vector2(cam.h_offset,cam.v_offset)
		shake=maxf(shake,.61*(1-cam.global_position.distance_to(fx.global_position)/40.0))

func unshake():
	if is_instance_valid(shake_camera):
		shake_camera.h_offset=base_offset.x
		shake_camera.v_offset=base_offset.y
	shake_camera=null
	shake=0.0

func update_scene(frame,dt):
	show_van(frame[1],dt)
	show_air(frame[2],dt,frame[0])
	if shake>0 and is_instance_valid(shake_camera):
		shake-=dt
		shake_camera.h_offset=base_offset.x+randf_range(-.138,.138)*shake
		shake_camera.v_offset=base_offset.y+randf_range(-.112,.112)*shake
		if shake<=0:unshake()

