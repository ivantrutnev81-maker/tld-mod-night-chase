extends Node
const BASE = "res://mods/night_chase_mod/"
const WORLD = "res://addons/tld_items/tld_world.tscn"
const USER = "user://night_chase_mod/"
const PROTOCOL=2
const ZOOM_TEMP=&"svo_camera_zoom"
var phone_name="Y"
var phone_key=KEY_Y
var zoom_prev=""
var rig
var needs
var human
var pending=0
var life=0
var home=Vector3.ZERO
var resetting=false
var warned=false
var key_time=0.0
var config
var audio
var hud
var fx
var sim
var world
var player
var day
var sleep_node
var sleep_prev=true
var interactor
var net
var shift
var origin=Vector3.ZERO
var called=false
var peers={}
var joined=false
var hello_t=0.0
var send_t=0.0
var state=[]
var last_alert=0
var last_clock=-1.0
var history_seeded=false
var last_burst=0
var flash_state=false
var cs
var weapon
var check_t=0.0
var queued_key=0
var host_before=true
var previous_id=1
var last_ack={}
var debug_overlay=false
var debug_t=0.0

func _ready():
	process_physics_priority=42
	net=get_node_or_null("/root/Net")
	config=JSON.parse_string(FileAccess.get_file_as_string(BASE+"config.json"))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(USER))
	if FileAccess.file_exists(USER+"config.json"):
		var opts=JSON.parse_string(FileAccess.get_file_as_string(USER+"config.json"))
		if opts is Dictionary:
			for k in config:
				if opts.has(k) and typeof(opts[k])==typeof(config[k]):config[k]=opts[k]
	else:
		var file=FileAccess.open(USER+"config.json",FileAccess.WRITE)
		if file:file.store_string(JSON.stringify(config,"  "))
	config.detain_seconds=clampf(float(config.detain_seconds),3,4)
	phone_key=OS.find_keycode_from_string(str(config.phone_key).to_upper())
	if phone_key in [KEY_NONE,KEY_UNKNOWN]:phone_key=KEY_Y
	phone_name=OS.get_keycode_string(phone_key)
	audio=load(BASE+"sound.gd").new()
	audio.name="Sound"
	add_child(audio)
	hud=load(BASE+"hud.gd").new()
	hud.game=self
	hud.name="HandsetUI"
	add_child(hud)
	var menu=get_node_or_null("/root/Menu")
	if menu and menu.has_signal("start_pressed"):
		menu.start_pressed.connect(new_run)
	if net and net.has_signal("session_ended"):
		net.session_ended.connect(session_ended)
	print("[SVO] The SVO Drive 0.2.0 • ",phone_name," messages")

func new_run():
	called=false
	last_alert=0
	hud.history.clear()

func session_ended(_why):
	peers.clear()
	joined=false
	last_alert=0
	last_clock=-1.0
	state=[]
	history_seeded=false
	hello_t=0
	last_ack.clear()

func server():
	return not net or net.is_server()

func online():
	return net!=null and net.is_connected_session()

func my_id():
	return net.my_id() if online() else 1

func players():
	var out={}
	if is_instance_valid(player) and not hud.ended:
		out[my_id()]=player
	if online() and server():
		for id in peers:
			if id not in multiplayer.get_peers():continue
			var p=net.player_node(id)
			if is_instance_valid(p) and p.is_inside_tree() and not peers[id].dead:out[id]=p
	return out

func peer_for(p):
	if not is_instance_valid(p):return 0
	if p==player:return my_id()
	if online():
		for id in peers:
			if net.player_node(id)==p:return id
	return 0

func vehicle(p):
	if not is_instance_valid(p):return null
	var seat=p.get("seat")
	if is_instance_valid(seat) and is_instance_valid(seat.get("vehicle")):return seat.vehicle
	return null

func absolute(pos:Vector3)->Vector3:
	return pos+origin

func local(pos:Vector3)->Vector3:
	return pos-origin

func ray(a:Vector3,b:Vector3,mask:int,skip=[]):
	if a.distance_squared_to(b)<.000001:return {}
	var q=PhysicsRayQueryParameters3D.create(local(a),local(b),mask)
	q.hit_from_inside=false
	if skip.size():q.exclude=skip
	var hit=world.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.size():hit.position=absolute(hit.position)
	return hit

func kick(car,dv,offset):
	if not is_instance_valid(car) or not server():return
	var impulse=dv*car.mass
	if car.get("_remote") and car.has_meta("net_push"):
		var push=car.get_meta("net_push")
		if push is Callable and push.is_valid():
			push.call(impulse,offset)
			return
	car.sleeping=false
	car.apply_impulse(impulse,offset)

func attach(w,p):
	world=w
	player=p
	day=w.get_node("DayNight")
	shift=get_tree().get_first_node_in_group("floating_origin")
	origin=shift.offset() if shift else Vector3.ZERO
	interactor=player.get_node_or_null("Interactor")
	needs=w.get_node_or_null("Needs")
	home=needs.respawn_at if needs else absolute(p.global_position)
	rig=p.get("_rig")
	human=null
	for c in p.get_children():
		var script=c.get_script()
		if script and script.resource_path.ends_with("/human_model.gd"):human=c
	bind_key()
	resetting=false
	pending=0
	life+=1
	sleep_node=w.get_node_or_null("Sleep")
	if sleep_node:
		sleep_prev=sleep_node.is_processing()
		sleep_node.set_process(false)
	weapon=w.get_node_or_null("Firearm")
	fx=load(BASE+"visuals.gd").new()
	fx.name="NightChaseActors"
	fx.game=self
	w.add_child(fx)
	sim=load(BASE+"simulation.gd").new()
	sim.setup(self)
	state=sim.snapshot()
	joined=false
	hello_t=0
	last_clock=-1.0
	peers.clear()
	host_before=server()
	previous_id=my_id()
	print("[NightChase] Active peer=",my_id()," sleep=",sleep_node!=null," pickup=",interactor!=null," host=",host_before)

func detach_world():
	life+=1
	pending=0
	unbind_key()
	needs=null
	human=null
	if is_instance_valid(sleep_node) and sleep_node.is_inside_tree():sleep_node.set_process(sleep_prev)
	if is_instance_valid(fx):
		fx.unshake()
		if fx.riding:fx.end_scene()
		fx.queue_free()
	if is_instance_valid(hud):hud.clear()
	if is_instance_valid(audio):audio.stop_all()
	world=null
	fx=null
	day=null
	player=null
	sim=null
	sleep_node=null
	interactor=null
	peers.clear()
	state=[]
	joined=false
	queued_key=0
	last_ack.clear()

func _exit_tree():
	if is_instance_valid(world):detach_world()

func bind_key():
	if not is_instance_valid(rig):rig=player.get("_rig")
	if not rig or zoom_prev!="":return
	var original=rig.zoom_action
	if not InputMap.has_action(original) or InputMap.has_action(ZOOM_TEMP):return
	var keep=[]
	var collision=false
	for e in InputMap.action_get_events(original):
		if e is InputEventKey and (e.keycode==phone_key or e.physical_keycode==phone_key):
			collision=true
		else:keep.append(e)
	if collision and keep.size():
		InputMap.add_action(ZOOM_TEMP,InputMap.action_get_deadzone(original))
		for e in keep:InputMap.action_add_event(ZOOM_TEMP,e)
		zoom_prev=original
		rig.zoom_action=ZOOM_TEMP
		if not warned:
			hud.notice(phone_name+"   •   Телефон        "+keep[0].as_text().split(" ")[0]+"   •   Приближение",4.4)
			warned=true
	elif collision and not warned:
		hud.notice(phone_name+" также используется для приближения. Измените phone_key в config.json.",5)
		warned=true

func unbind_key():
	if zoom_prev!="":
		if is_instance_valid(rig) and rig.zoom_action==ZOOM_TEMP:rig.zoom_action=zoom_prev
		if InputMap.has_action(ZOOM_TEMP):InputMap.erase_action(ZOOM_TEMP)
	zoom_prev=""
	rig=null

func _input(e):
	if not is_instance_valid(player) or get_tree().paused or hud.ended or pending or (fx and fx.riding):return
	if e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN] and hud.state in ["inbox","sms"]:
		hud.scroll(1 if e.button_index==MOUSE_BUTTON_WHEEL_DOWN else -1)
		get_viewport().set_input_as_handled()
		return
	if not e is InputEventKey or not e.pressed or e.echo:return
	var focus=get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit:return
	var key=e.physical_keycode if e.physical_keycode!=0 else e.keycode
	if key in [KEY_UP,KEY_DOWN,KEY_PAGEUP,KEY_PAGEDOWN] and hud.state in ["inbox","sms"]:
		hud.scroll(1 if key in [KEY_DOWN,KEY_PAGEDOWN] else -1)
		get_viewport().set_input_as_handled()
	elif key==phone_key and not e.ctrl_pressed and not e.alt_pressed:
		hud.toggle()
		get_viewport().set_input_as_handled()
	elif config.debug_hotkeys and e.ctrl_pressed and e.shift_pressed and key in [KEY_F,KEY_N,KEY_B,KEY_D,KEY_K,KEY_X,KEY_M,KEY_L]:
		queued_key=key
		get_viewport().set_input_as_handled()

func debug_command(key):
	if key==KEY_F:
		called=true
		hud.start_call(interactor)
		return
	if key==KEY_M:
		debug_overlay=not debug_overlay
		return
	if not server():
		hud.notice("Эта команда доступна только хосту")
		return
	match key:
		KEY_N:
			day.minutes=4.0 if day.is_night() else 21.3
			hud.notice("Ночь" if day.is_night() else "Рассвет")
		KEY_B,KEY_L:
			day.minutes=21.4
			sim.cool.clear()
			sim.spawn({my_id():player},4.75 if key==KEY_L else 31.0)
			sim.noise(my_id())
			hud.notice("Экипаж 452   •   Близкий контакт")
		KEY_D:
			sim.alarm()
		KEY_K:
			if sim.air.size():
				var a=sim.air.values()[0]
				a.down=true
				a.v=Vector3(18,-6,9)
			else:hud.notice("В воздухе нет дронов")
		KEY_X:
			var car=vehicle(player)
			if not car:
				var closest=INF
				for c in get_tree().get_nodes_in_group("vehicle"):
					if not c is RigidBody3D or not c.has_method("server_take_off"):continue
					var d=player.global_position.distance_squared_to(c.global_position)
					if d<closest:
						closest=d
						car=c
			if is_instance_valid(car):
				sim.blast(absolute(car.global_position+Vector3.RIGHT*1.35))
			else:hud.notice("Машина не найдена")

func _physics_process(dt):
	var w=get_tree().current_scene
	if not is_instance_valid(w) or not (w is Node3D) or w.get("menu_mode")!=false or not w.has_node("DayNight") or not is_instance_valid(w.get("player")):
		if sim!=null:detach_world()
		return
	if w!=world or w.player!=player or not is_instance_valid(day):
		if sim!=null:detach_world()
		attach(w,w.player)
	if not is_instance_valid(fx):return
	key_time-=dt
	if key_time<=0:
		key_time=2.0
		bind_key()
	observe_health()
	origin=shift.offset() if is_instance_valid(shift) else Vector3.ZERO
	var minutes=int(day.hour()*60)
	hud.clock_string="%02d:%02d"%[(minutes/60)%24,minutes%60]
	if not called and not pending and not fx.riding and is_instance_valid(interactor) and is_instance_valid(interactor.get("held")) and not hud.ended:
		called=true
		hud.start_call(interactor)
	elif hud.state in ["ring","call"] and is_instance_valid(interactor) and is_instance_valid(interactor.get("held")):
		interactor.drop()
	if sleep_node:
		if sleep_node.is_processing():sleep_node.set_process(false)
		if InputMap.has_action("tld_sleep") and Input.is_action_just_pressed("tld_sleep"):
			hud.notice("Сейчас спать нельзя")
	if queued_key:
		debug_command(queued_key)
		queued_key=0
	track_fire(dt)
	if server()!=host_before:
		if server() and state.size()==9:sim.promote(state,previous_id)
		elif not server():
			for id in fx.units.keys():fx.discard(id)
			sim=load(BASE+"simulation.gd").new()
			sim.setup(self)
			state=[]
		peers.clear()
		joined=false
		host_before=server()
		last_clock=-1.0
		hello_t=0.0
	previous_id=my_id()
	if server():
		sim.tick(dt,players())
		state=sim.snapshot()
		send_t-=dt
		if send_t<=0:
			send_t=.066 if sim.van.size() or sim.air.size() or sim.parked.size() else .6
			if online() and peers.size():
				var packed=var_to_bytes(state).compress(FileAccess.COMPRESSION_DEFLATE)
				for id in peers.keys():
					if id not in multiplayer.get_peers():peers.erase(id)
					else:receive_frame.rpc_id(id,packed)
	else:
		hello_t-=dt
		if online() and hello_t<=0 and multiplayer.get_peers().has(1) and not net.is_joining() and not net.get("_resyncing") and net.player_node(my_id())==player:
			hello_t=4.0 if joined else 1.5
			hello.rpc_id(1,PROTOCOL)
	if state.size()==9:
		fx.update_scene(state,dt)
		var v=state[1]
		if not v.is_empty() and v.target==my_id():hud.detention(v.hold,v.scene)
		else:
			hud.detention(0,0)
			if fx.riding and not hud.ended and not pending:fx.end_scene()
		if debug_overlay:
			debug_t-=dt
			if debug_t<=0:
				debug_t=.33
				var info="%s   •   %s   •   БПЛА %d"%["ХОСТ" if server() else "КЛИЕНТ",v.mode if v.size() else "ДЕНЬ",state[2].size()]
				hud.notice(info,.49)
	hud.tick(dt)

func track_fire(dt):
	check_t-=dt
	if check_t<=0:
		check_t=2.0
		cs=get_node_or_null("/root/CsShopMod/CsWeaponController")
	var count=int(cs.get("_shots_fired")) if is_instance_valid(cs) and cs.get("_shots_fired")!=null else 0
	var flash=weapon.get("_flash") if is_instance_valid(weapon) else null
	var now=is_instance_valid(flash) and flash.visible
	if count>last_burst or (now and not flash_state):
		if server():sim.noise(my_id())
		elif online() and joined:gun_noise.rpc_id(1)
	last_burst=count
	flash_state=now

func register_shot(key,dir,point,amount):
	if not sim or not dir.is_finite():return
	if server():sim.hit(my_id(),key,absolute(point),amount)
	elif online() and joined:report_hit.rpc_id(1,key,absolute(point),amount)

func signal_event(kind,data):
	if not server():return
	if kind=="loss" and peers.has(data[0]):
		peers[data[0]].dead=true
		peers[data[0]].reason=data[1]
	event(kind,data)
	if online():
		for id in peers:
			if id in multiplayer.get_peers():event.rpc_id(id,kind,data)

func standing_spot(near,skip=[],depth=4.0):
	var floor_hit=ray(near+Vector3.UP*.94,near-Vector3.UP*depth,1)
	if not floor_hit.size() or floor_hit.normal.y<.63:return Vector3.INF
	var pos=floor_hit.position+Vector3.UP*.064
	var q=PhysicsShapeQueryParameters3D.new()
	q.shape=CapsuleShape3D.new()
	q.shape.radius=.36
	q.shape.height=1.81
	q.transform=Transform3D(Basis.IDENTITY,local(pos)+Vector3.UP*.94)
	q.collision_mask=19
	if skip.size():q.exclude=skip
	if world.get_world_3d().direct_space_state.intersect_shape(q,1).size():return Vector3.INF
	return pos

func safe_exit(p,pursuer):
	var car=vehicle(p)
	var start=absolute(car.global_position if car else p.global_position)
	var away=start-pursuer
	away.y=0
	if not car:
		var here=standing_spot(start)
		if here.is_finite():return here
		if away.is_zero_approx():away=Vector3.RIGHT
	else:
		var seat=car.to_local(p.global_position)
		away=car.global_basis.x*(-1 if seat.x<=0 else 1)
		away.y=0
		start+=car.global_basis.z*seat.z
	for r in ([1.83,2.4,3.35,4.2] if car else [.74,1.52,2.4,3.5]):
		for a in [0,.54,-.54,PI,2.45,-2.45,1.57,-1.57]:
			var probe=start+away.normalized().rotated(Vector3.UP,a)*r
			var result=standing_spot(probe)
			if not result.is_finite():continue
			if ray(start+Vector3.UP*1.1,result+Vector3.UP*1.1,1).size():continue
			return result
	return Vector3.INF

func reset_pose(p):
	if vehicle(p):return false
	p.velocity=Vector3.ZERO
	p._ride=null
	p._ride_air=false
	p._platform_velocity=Vector3.ZERO
	p._glide_ref=null
	p._glide_t=1.0
	p._visual_glide_t=1.0
	p._mom=Vector3.ZERO
	p._mom_prev=Vector3.ZERO
	p._mom_acc=Vector3.ZERO
	p._mom_vel=Vector3.ZERO
	p._mom_init=true
	p._view_offset=0.0
	p._view_offset_prev=0.0
	p.head_offset=Vector3.ZERO
	p.wheel_drop=0.0
	p.leaning=false
	for i in 2:
		p.hand_anchor[i]=null
		p.hand_local[i]=Vector3.ZERO
	var body=human if p==player else p.get_node_or_null("HumanModel")
	if is_instance_valid(body):
		body._glide_t=1.0
		body._was_seated=false
		body._glide_off=Transform3D.IDENTITY
		for i in 2:body._ik_w[i]=0.0
		for side in ["l","r"]:body._reset_arm_scale(side)
	p.scale=Vector3.ONE
	p._update_visuals()
	return true

func put_upright(p,where):
	if not where.is_finite() or not reset_pose(p):return false
	p.global_transform=Transform3D(Basis(Vector3.UP,p.yaw),local(where))
	p.reset_physics_interpolation()
	if p==player and is_instance_valid(human):
		human._place(false,.016)
		human.reset_physics_interpolation()
	return true

func release_hold():
	pending=0
	if is_instance_valid(fx) and fx.riding:fx.end_scene()
	if is_instance_valid(hud):hud.thaw()

func capture(where,id):
	if pending or hud.ended or not where.is_finite():return
	pending=id
	var generation=life
	if interactor and interactor.get("held"):interactor.drop()
	var frames=0
	for i in 142:
		await get_tree().physics_frame
		if generation!=life or pending!=id or not is_instance_valid(player) or hud.ended:return
		if vehicle(player):
			frames=0
			continue
		frames+=1
		if frames>=2:break
	if frames<2 or vehicle(player):
		release_hold()
		return
	var ground=standing_spot(where)
	if not ground.is_finite():ground=safe_exit(player,where)
	if not ground.is_finite() or ground.distance_to(where)>4 or not put_upright(player,ground):
		release_hold()
		return
	fx.begin_scene()
	pending=0
	if server():sim.confirm_exit(my_id(),ground,id)
	elif online():unseated.rpc_id(1,ground,id)

func observe_health():
	if not is_instance_valid(needs) or hud.ended or resetting:return
	if needs._dead_t<0 or needs._killed_by!="Взрыв дрона":return
	pending=0
	if fx.riding:fx.end_scene()
	if needs._death_screen==null:
		var guard=Node.new()
		guard.name="SvoDeathHandled"
		needs.add_child(guard)
		needs._death_screen=guard
	hud.game_over("blast")
	if not server() and joined:fallen.rpc_id(1)
	elif server():sim.cool[my_id()]=sim.clock+36.0

func restart():
	if not hud.ended or resetting or not is_instance_valid(needs):return
	resetting=true
	hud.button.disabled=true
	var generation=life
	var car=vehicle(player)
	if car:car.request_seat(player,-1)
	for i in 120:
		await get_tree().physics_frame
		if life!=generation or not is_instance_valid(player):return
		if i>=2 and not vehicle(player):break
	if vehicle(player):
		resetting=false
		hud.button.disabled=false
		hud.reason.text="Выход из машины ещё не подтверждён"
		return
	release_hold()
	hud.clear()
	needs.respawn()
	player.set_physics_process(true)
	var destination=needs.respawn_at
	if not destination.is_finite():destination=home
	var floor_spot=standing_spot(destination,[],3.0)
	if floor_spot.is_finite():destination=floor_spot
	player.yaw=needs.respawn_yaw
	player.pitch=0.0
	put_upright(player,destination)
	if is_instance_valid(rig):
		rig.set_third_person(false)
		rig._blend=0.0
		if is_instance_valid(rig.camera):rig.camera.make_current()
	if server():sim.cool[my_id()]=sim.clock+36.0
	elif online():rejoined.rpc_id(1)
	resetting=false
	print("[SVO] Respawn ",destination," HP ",needs.health)

func leave_world():
	if resetting:return
	release_hold()
	hud.clear()
	detach_world()
	if net and net.is_online():net.leave()
	var menu=get_node_or_null("/root/Menu")
	if menu:menu.go_to_main_menu()

@rpc("any_peer","call_remote","reliable")
func hello(protocol:int):
	if not server() or not sim or protocol!=PROTOCOL:return
	var id=multiplayer.get_remote_sender_id()
	if not net.player_node(id):return
	if id<=1 or sim.clock-last_ack.get(id,-5.0)<.6:return
	last_ack[id]=sim.clock
	if not peers.has(id):
		peers[id]={"dead":false,"reason":""}
		print("[NightChase] Joined ",id)
	welcome.rpc_id(id,sim.snapshot(),peers[id].reason)

@rpc("authority","call_remote","reliable")
func welcome(frame:Array,reason:String):
	if server() or not sim:return
	if not joined:
		last_clock=-1.0
		joined=true
		print("[NightChase] Snapshot received")
		for msg in frame[7]:
			if msg[0]<=last_alert:continue
			last_alert=msg[0]
			hud.receive_sms(msg[1],msg[0]==frame[3] and frame[5]>=0)
	if reason!="" and not hud.ended and not resetting:
		if reason=="arrest":hud.freeze_player(player)
		hud.game_over(reason)
	sync_frame(frame)

@rpc("authority","call_remote","unreliable_ordered")
func receive_frame(packed:PackedByteArray):
	if not joined or server() or not sim:return
	var decoded=bytes_to_var(packed.decompress_dynamic(4194304,FileAccess.COMPRESSION_DEFLATE))
	if decoded is Array:sync_frame(decoded)

func sync_frame(frame:Array):
	if not joined or server() or not sim or frame.size()!=9:return
	if frame[0]<last_clock:return
	last_clock=frame[0]
	state=frame
	for msg in frame[7]:
		if msg[0]<=last_alert:continue
		last_alert=msg[0]
		hud.receive_sms(msg[1],msg[0]==frame[3] and frame[5]>=0)

@rpc("authority","call_remote","reliable")
func event(kind:String,data:Array):
	if not sim or not is_instance_valid(fx):return
	match kind:
		"sms":
			if data[0]==last_alert:return
			last_alert=data[0]
			hud.receive_sms(data[1])
		"siren":audio.play("air_raid_alert")
		"blast":fx.explosion(data[0])
		"capture":
			if data[0]==my_id():capture(data[1],data[2])
		"release":
			if data[0]==my_id() and not hud.ended:release_hold()
		"loss":
			if data[0]==my_id():hud.game_over(data[1])

@rpc("any_peer","call_remote","reliable")
func rejoined():
	var id=multiplayer.get_remote_sender_id()
	if server() and sim and peers.has(id) and peers[id].dead:
		peers[id].dead=false
		peers[id].reason=""
		sim.cool[id]=sim.clock+34.0

@rpc("any_peer","call_remote","unreliable")
func gun_noise():
	var id=multiplayer.get_remote_sender_id()
	if server() and sim and peers.has(id):sim.noise(id)

@rpc("any_peer","call_remote","reliable")
func report_hit(key:String,pt:Vector3,strength:float):
	var id=multiplayer.get_remote_sender_id()
	if not server() or not sim or not peers.has(id) or key.length()>16:return
	sim.hit(id,key,pt,strength)

@rpc("any_peer","call_remote","reliable")
func fallen():
	var id=multiplayer.get_remote_sender_id()
	if server() and sim and peers.has(id) and is_instance_valid(needs) and needs.is_dead(net.player_node(id)):
		peers[id].dead=true
		peers[id].reason="blast"

@rpc("any_peer","call_remote","reliable")
func unseated(where:Vector3,serial_id:int):
	var id=multiplayer.get_remote_sender_id()
	if server() and sim and peers.has(id):sim.confirm_exit(id,where,serial_id)

@rpc("any_peer","call_remote","reliable")
func van_action(serial_id:int,action:String,index:int,amount:float):
	var id=multiplayer.get_remote_sender_id()
	if not server() or not sim or not peers.has(id) or not is_finite(amount):return
	var b=fx.units.get(serial_id)
	var p=players().get(id)
	if not p or not is_instance_valid(b) or not b.reclaimed:return
	if p.global_position.distance_to(b.global_position)>5.0:return
	if action=="seat" and index>=-1 and index<4:b.server_set_seat(p,index)
	if action=="hatch" and index>=0 and index<3:b.set_opening(index,clampf(amount,0,1),false,true)
	if action=="lights" and b.driver()==p:b.set_lights(amount>.5)

@rpc("any_peer","call_remote","unreliable_ordered")
func van_axes(serial_id:int,axes:Vector3):
	var id=multiplayer.get_remote_sender_id()
	if not server() or not sim or not peers.has(id) or not axes.is_finite():return
	var b=fx.units.get(serial_id)
	if not is_instance_valid(b) or not b.reclaimed or b.driver()!=net.player_node(id):return
	b.peer_axes=axes.clamp(Vector3(-1,0,-1),Vector3.ONE)
	b.peer_until=Time.get_ticks_msec()+350

