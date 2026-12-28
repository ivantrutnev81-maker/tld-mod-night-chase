extends Node
const BASE = "res://mods/night_chase_mod/"
const WORLD = "res://addons/tld_items/tld_world.tscn"
const USER = "user://night_chase_mod/"
const PROTOCOL=1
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
	print("[NightChase] v0.1.0 • J messages • Ctrl+Shift+F/N/B/D/K/X/M/L")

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

func vehicle(p):
	if not is_instance_valid(p):return null
	var seat=p.get("seat")
	if is_instance_valid(seat) and is_instance_valid(seat.get("vehicle")):return seat.vehicle
	return null

func absolute(pos:Vector3)->Vector3:
	return pos+origin

func local(pos:Vector3)->Vector3:
	return pos-origin

func ray(a:Vector3,b:Vector3,mask:int):
	if a.distance_squared_to(b)<.000001:return {}
	var q=PhysicsRayQueryParameters3D.create(local(a),local(b),mask)
	q.hit_from_inside=false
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
	print("[NightChase] Active peer=",my_id()," sleep=",sleep_node!=null," pickup=",interactor!=null," host=",host_before)

func detach_world():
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

func _input(e):
	if not is_instance_valid(player) or not e is InputEventKey or not e.pressed or e.echo:return
	if get_tree().paused or hud.ended:return
	var focus=get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit:return
	var key=e.physical_keycode if e.physical_keycode!=0 else e.keycode
	if key==KEY_J and not e.ctrl_pressed and not e.alt_pressed:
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
	origin=shift.offset() if is_instance_valid(shift) else Vector3.ZERO
	var minutes=int(day.hour()*60)
	hud.clock_string="%02d:%02d"%[(minutes/60)%24,minutes%60]
	if not called and is_instance_valid(interactor) and is_instance_valid(interactor.get("held")) and not hud.ended:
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
		peers.clear()
		joined=false
		host_before=server()
		last_clock=-1.0
		hello_t=0.0
	if server():
		sim.tick(dt,players())
		state=sim.snapshot()
		send_t-=dt
		if send_t<=0:
			send_t=.075 if not sim.van.is_empty() or not sim.air.is_empty() else .6
			if online():
				for id in peers.keys():
					if id not in multiplayer.get_peers():peers.erase(id)
					else:sync_frame.rpc_id(id,state)
	else:
		hello_t-=dt
		if online() and hello_t<=0 and multiplayer.get_peers().has(1) and not net.is_joining() and not net.get("_resyncing") and net.player_node(my_id())==player:
			hello_t=4.0 if joined else 1.5
			hello.rpc_id(1,PROTOCOL)
	if state.size()==6:
		fx.update_scene(state,dt)
		var v=state[1]
		if not v.is_empty() and v.target==my_id():hud.detention(v.hold,v.scene)
		else:
			hud.detention(0,0)
			if fx.riding and not hud.ended:fx.end_scene()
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
	if kind=="loss" and peers.has(data[0]):peers[data[0]].dead=true
	event(kind,data)
	if online():
		for id in peers:
			if id in multiplayer.get_peers():event.rpc_id(id,kind,data)

func restart():
	if not hud.ended:return
	if fx.riding:fx.end_scene()
	hud.clear()
	if online():
		var needs=world.get_node_or_null("Needs")
		if needs:needs.respawn()
		if not server():rejoined.rpc_id(1)
		else:sim.cool[my_id()]=sim.clock+34.0
	else:
		new_run()
		var core=get_node_or_null("/root/Core")
		if core and core.has_method("restart_scene"):core.restart_scene()
		else:get_tree().reload_current_scene()

@rpc("any_peer","call_remote","reliable")
func hello(protocol:int):
	if not server() or not sim or protocol!=PROTOCOL:return
	var id=multiplayer.get_remote_sender_id()
	if not net.player_node(id):return
	if id<=1 or sim.clock-last_ack.get(id,-5.0)<.6:return
	last_ack[id]=sim.clock
	if not peers.has(id):
		peers[id]={"dead":false}
		print("[NightChase] Joined ",id)
	welcome.rpc_id(id,sim.snapshot(),peers[id].dead)

@rpc("authority","call_remote","reliable")
func welcome(frame:Array,dead:bool):
	if server() or not sim:return
	if not joined:
		last_clock=-1.0
		joined=true
		print("[NightChase] Snapshot received")
		if frame[3]>0 and frame[3]!=last_alert:
			last_alert=frame[3]
			hud.receive_sms(frame[4],frame[5]>=0)
	if dead and not hud.ended:
		hud.freeze_player(player)
		hud.game_over()
	sync_frame(frame)

@rpc("authority","call_remote","unreliable_ordered")
func sync_frame(frame:Array):
	if not joined or server() or not sim or frame.size()!=6:return
	if frame[0]<last_clock:return
	last_clock=frame[0]
	state=frame
	if frame[3]>last_alert:
		last_alert=frame[3]
		hud.receive_sms(frame[4],frame[5]>=0)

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
			if data[0]==my_id():
				if interactor and interactor.get("held"):interactor.drop()
				player.global_position=local(data[1])
				player.velocity=Vector3.ZERO
				player.reset_physics_interpolation()
				if not fx.riding:fx.begin_scene()
		"loss":
			if data[0]==my_id():hud.game_over()

@rpc("any_peer","call_remote","reliable")
func rejoined():
	var id=multiplayer.get_remote_sender_id()
	if server() and sim and peers.has(id) and peers[id].dead:
		peers[id].dead=false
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

