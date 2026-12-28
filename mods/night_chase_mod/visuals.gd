extends Node3D
const BASE = "res://mods/night_chase_mod/"
const COSTUME_LAYER = 1 << 14
var game
var van
var units={}
var groups={}
var air={}
var shake=0.0
var shake_camera
var base_offset=Vector2.ZERO
var cache={}
var target_script
var cut_camera
var previous_camera
var riding=false
var initial_view
var key_light
var side_light
var capture_axis=Vector3.RIGHT
var axes_time=0.0


func fill_at(parent,where,color,power,radius,private_light=false):
	var l=OmniLight3D.new()
	l.position=where
	l.light_color=color
	l.light_energy=power
	l.omni_range=radius
	l.omni_attenuation=1.18
	l.light_specular=.36
	if private_light:l.light_cull_mask=COSTUME_LAYER
	parent.add_child(l)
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

func ensure_unit(v):
	if units.has(v.id):return units[v.id]
	var b=load(BASE+"vehicle/tld_van.gd").new()
	b.setup(game,v.id,cache.chase_van.instantiate(),not game.server())
	b.transform=Transform3D(Basis(v.q),game.local(v.p))
	add_child(b)
	units[v.id]=b
	var pack=[]
	for i in 3:
		var actor=cache.npc_officer.instantiate()
		actor.name=v.crew[i].role
		b.add_child(actor)
		actor.top_level=true
		var anim=actor.get_node("AnimationPlayer")
		anim.play("sit_drive" if i==0 else "sit_passenger")
		var skull=target(actor,"crew_"+str(i)+"_head",Vector3(0,1.674,-.012),Vector3(.247,.279,.261))
		var torso=target(actor,"crew_"+str(i)+"_torso",Vector3(0,1.247,-.038),Vector3(.495,.555,.365))
		var rig=actor.get_node("Officer/Skeleton3D")
		pack.append({"actor":actor,"anim":anim,"rig":rig,"skull":skull,"torso":torso,
			"head":rig.find_bone("Head"),"chest":rig.find_bone("Chest"),"init":true})
	for geometry in b.find_children("*","MeshInstance3D",true,false):
		geometry.layers=geometry.layers | COSTUME_LAYER
	fill_at(b,Vector3(-3.9,5.1,-3.3),Color("c4d7ff"),2.6,13.4,true)
	fill_at(b,Vector3(4.6,4.2,3.8),Color("b1ccff"),2.1,13.8,true)
	fill_at(b,Vector3(0,1.81,-1.69),Color("ffcd93"),.36,1.92)
	fill_at(b,Vector3(0,1.04,-2.61),Color("ffce91"),.51,2.44)
	var lamp=fill_at(b,Vector3(0,2.4,2.55),Color("ffd19a"),0,6.7)
	groups[v.id]={"crew":pack,"lamp":lamp,"motor":game.audio.play("van_engine",b)}
	return b

func hitbox(id,i,key):
	if not groups.has(id):return null
	return groups[id].crew[i].skull if key.ends_with("head") else groups[id].crew[i].torso

func discard(id):
	var b=units.get(id)
	if is_instance_valid(b):b.queue_free()
	units.erase(id)
	groups.erase(id)

func replica_pose(b,v,dt):
	var to=game.local(v.p)
	var alpha=1.0 if b.global_position.distance_to(to)>8 else 1.0-exp(-dt*20.0)
	b.global_transform=b.global_transform.interpolate_with(Transform3D(Basis(v.q),to),alpha)
	b.linear_velocity=v.vel
	b._net_steer=v.steer
	b.lights_on=v.lamps
	for i in v.wheels.size():
		var w=b.wheels[i]
		w.spin=lerp_angle(w.spin,v.wheels[i].x,alpha)
		w.distance=lerpf(w.distance,v.wheels[i].y,alpha)
	for i in 3:
		var o=b.openings[i]
		o.follow=false
		o.target=v.doors[i]
	if not v.free:return
	var list=[]
	for peer in v.seats:
		var p=game.net.player_node(peer) if peer else null
		if peer!=0 and not is_instance_valid(p):return
		list.append(p)
	if b.occupants!=list:b._apply_seats(list)
	if b.driver()==game.player and axes_time<=0:
		axes_time=.055
		var intent=game.player.get("intent")
		if intent:
			var gas=clampf(intent.move.y+Input.get_action_strength(b.action_throttle)-Input.get_action_strength(b.action_brake),-1,1)
			game.van_axes.rpc_id(1,v.id,Vector3(gas,1.0 if intent.jump else 0.0,-intent.move.x))

func person_pose(b,v,i,person,dt,clock):
	var n=v.crew[i]
	var actor=person.actor
	var s=1.0 if i==1 else -1.0
	var driver=Vector3(-.51,.167,-1.398)
	var seat=Vector3(s*.48,.139,.627) if n.seat!=0 else driver
	var yaw=PI if n.seat!=0 else 0.0
	var clip="sit_drive" if n.seat==0 else "sit_passenger"
	var dead=n.state=="DEAD"
	var where=b.global_transform*Transform3D(Basis(Vector3.UP,yaw),seat)
	if n.state=="SWITCHING_SEAT" or (dead and n.blend>0 and n.seat!=0):
		var t=smoothstep(.0,1.0,n.blend)
		var center=Vector3(.04,.04,-.72)
		seat=seat.lerp(center,t).lerp(center.lerp(driver,t),t)
		yaw=lerp_angle(PI,0.0,smoothstep(.05,.69,t))
		where=b.global_transform*Transform3D(Basis(Vector3.UP,yaw),seat)
		if t>.75:clip="sit_drive"
	if n.state=="ON_FOOT" or n.fallen:
		var up=n.normal.normalized()
		var basis=Basis(Quaternion(Vector3.UP,up))*Basis(Vector3.UP,n.yaw)
		var stance=Transform3D(basis,game.local(n.p))
		var stage=smoothstep(.0,1.0,n.step)
		var threshold=b.global_transform*Transform3D(Basis(Vector3.UP,PI),Vector3(.435*s,.165,2.19))
		if stage<.52:where=where.interpolate_with(threshold,stage/.52)
		else:where=threshold.interpolate_with(stance,(stage-.52)/.48)
		if stage>.45:
			clip="grab_detain" if n.touch else ("run" if n.pace>.31 or stage<.98 else "idle")
		if stage>.995 and not game.server() and not person.init and actor.global_position.distance_to(where.origin)<2.5:
			where=actor.global_transform.interpolate_with(where,1.0-exp(-dt*22))
	if dead:
		var t=smoothstep(0,.81,clock-n.death)
		if n.fallen:
			clip="idle"
			where.origin+=Vector3.UP*.205*t
			where.basis*=Basis(Vector3.RIGHT,1.568*t)
		else:
			var pivot=Vector3.UP*.914
			var turn=Basis(Vector3.RIGHT,-.92*t)*Basis(Vector3.FORWARD,t*.35*s)
			where.origin+=where.basis*(pivot-turn*pivot+Vector3(.16*s,-.223,.13)*t)
			where.basis*=turn
			if n.seat==0:
				var settle=smoothstep(.8,2.9,clock-n.death)
				where.origin+=b.global_basis*Vector3(.49,-.09,.575+i*.435)*settle
	actor.global_transform=where
	if person.init:
		person.init=false
		actor.reset_physics_interpolation()
	if person.anim.current_animation!=clip:person.anim.play(clip,.21)
	person.anim.speed_scale=clampf(n.pace/5.5,.76,1.24) if clip=="run" else 1.0
	var layer_mask=0 if dead else 256
	person.skull.collision_layer=layer_mask
	person.torso.collision_layer=layer_mask
	if not dead:
		if person.head>=0:
			var skull=person.rig.get_bone_global_pose(person.head)
			person.skull.position=skull.origin+skull.basis.y*.134
		if person.chest>=0:
			var torso=person.rig.get_bone_global_pose(person.chest)
			person.torso.position=torso.origin+torso.basis.y*.23

func show_unit(v,dt,clock):
	var b=ensure_unit(v)
	b.reclaimed=v.free
	if b.replica:replica_pose(b,v,dt)
	var pack=groups[v.id]
	pack.lamp.light_energy=v.doors[0]*2.05
	for light in b.lights:
		light.visible=v.lamps
		light.rotation=Vector3(-.083,v.sweep,0)
	if is_instance_valid(pack.motor):
		pack.motor.pitch_scale=.72+absf(v.speed)*.024
		pack.motor.volume_db=-4 if v.engine else -70
	for i in 3:person_pose(b,v,i,pack.crew[i],dt,clock)
	return b

func begin_scene():
	if riding:return
	riding=true
	game.hud.release_call()
	game.hud.freeze_player(game.player)
	previous_camera=get_viewport().get_camera_3d()
	cut_camera=Camera3D.new()
	cut_camera.fov=61
	cut_camera.near=.045
	add_child(cut_camera)
	initial_view=previous_camera.global_transform if previous_camera else game.player.global_transform
	cut_camera.global_transform=initial_view
	cut_camera.make_current()
	key_light=fill_at(self,Vector3.ZERO,Color("c4d7f0"),2.6,7.8)
	side_light=fill_at(self,Vector3.ZERO,Color("ffe1bb"),1.25,5.3)
	capture_axis=Vector3.RIGHT
	var pos=game.absolute(game.player.global_position)+Vector3.UP*1.25
	var best=-INF
	for i in 12:
		var dir=Vector3.FORWARD.rotated(Vector3.UP,i*TAU/12.0)
		var ray=game.ray(pos,pos+dir*4.8+Vector3.UP*.82,19)
		var score=pos.distance_to(ray.position) if ray.size() else 5.0
		if is_instance_valid(van):score+=.64*dir.dot((game.player.global_position-van.global_position).normalized())
		if score>best:
			capture_axis=dir
			best=score

func camera_move(v):
	var focus=game.player.global_position+Vector3.UP*1.03
	var eye=focus+capture_axis.rotated(Vector3.UP,v.scene*.082)*(3.52+v.scene*.18)+Vector3.UP*1.07
	key_light.global_position=focus+capture_axis*2.35+Vector3.UP*2.7
	side_light.global_position=focus+capture_axis.cross(Vector3.UP)*2.65+Vector3.UP*1.41
	var hit=game.ray(game.absolute(focus),game.absolute(eye),19)
	if hit.size():eye=game.local(hit.position)+hit.normal*.16
	if eye.distance_to(focus)<.21:return
	var target_view=Transform3D(Basis.looking_at(focus-eye,Vector3.UP),eye)
	cut_camera.global_transform=initial_view.interpolate_with(target_view,smoothstep(0,.69,v.scene))

func end_scene():
	riding=false
	for l in [key_light,side_light]:
		if is_instance_valid(l):l.queue_free()
	if is_instance_valid(cut_camera):
		cut_camera.queue_free()
	if is_instance_valid(previous_camera) and previous_camera.is_inside_tree():
		previous_camera.make_current()
	previous_camera=null
	cut_camera=null
	game.hud.thaw()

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
	axes_time-=dt
	var active={}
	for data in frame[6]:
		active[data.id]=true
		show_unit(data,dt,frame[0])
	var v=frame[1]
	if v.size():
		active[v.id]=true
		van=show_unit(v,dt,frame[0])
		if riding and v.target==game.my_id() and v.scene>0:camera_move(v)
	else:van=null
	for id in units.keys():
		if not active.has(id):discard(id)
	show_air(frame[2],dt,frame[0])
	if shake>0 and is_instance_valid(shake_camera):
		shake-=dt
		shake_camera.h_offset=base_offset.x+randf_range(-.138,.138)*shake
		shake_camera.v_offset=base_offset.y+randf_range(-.112,.112)*shake
		if shake<=0:unshake()

