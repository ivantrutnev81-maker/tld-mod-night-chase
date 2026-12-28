extends Node
const MODE="TESTMODE"
var g
var net
var fails=0
var active=false
func _ready():
	process_mode=PROCESS_MODE_ALWAYS
	run.call_deferred()

func check(ok,msg):
	if not ok:fails+=1
	print("[SV] [OK] " if ok else "[FAIL] ",MODE," ",msg)

func pause(t):
	await get_tree().create_timer(t).timeout

func count_parts():
	var n=0
	for e in net.entities.values():
		if is_instance_valid(e.body) and e.body.scene_file_path.ends_with("vehicle_part.tscn"):n+=1
	return n

func run():
	for i in 1800:
		g=get_node_or_null("/root/NightChase")
		if g and is_instance_valid(g.player):break
		await get_tree().process_frame
	net=get_node("/root/Net")
	get_node("/root/Settings").set_value("net/port",29933)
	await pause(1.0)
	print("[SV] start ",MODE)
	if MODE=="host":
		var err=await net.host("lan")
		check(err==OK,"listening")
		await pause(1.0)
		for i in 550:
			if g.peers.size() and g.players().size()>=2:break
			await pause(.1)
		check(g.peers.size()>0,"handshake")
		if not g.peers.size():
			get_tree().quit(4)
			return
		var id=g.peers.keys()[0]
		var remote=net.player_node(id)
		for i in 180:
			if remote.global_position.distance_to(g.player.global_position)>32:break
			await pause(.1)
		await pause(1.0)
		g.day.minutes=21.4
		g.sim.cool[1]=10000.0
		check(g.sim.spawn({id:remote},7),"donor vehicle")
		for i in 3:g.sim.damage(i,200)
		var b=g.sim.unit
		for i in 140:
			if b.driver()==remote:break
			await pause(.1)
		check(b.driver()==remote,"remote seated on server")
		await pause(1.08)
		check(b.lights_on,"remote headlights")
		var pos=g.absolute(b.global_position)
		g.sim.retire()
		check(g.sim.spawn({id:remote},9.5),"active patrol")
		var last=""
		var success=false
		for i in 310:
			var v=g.sim.van
			if v.size() and last!=v.mode:
				last=v.mode
				print("[SV] host ",v.mode," ",v.target," ",v.p," vs ",pos)
			if g.peers.has(id) and g.peers[id].dead:
				success=true
				break
			await pause(.08)
		check(success and not b.driver(),"server release and arrest")
		await pause(2.4)
		check(g.peers.has(id) and not g.peers[id].dead,"remote rejoined")
		await pause(2.0)
	else:
		await pause(2)
		check(await net.join("127.0.0.1:29933","lan")==OK,"join")
		for i in 510:
			if g.joined:break
			await pause(.1)
		check(g.joined,"joined")
		var spot=g.absolute(g.player.global_position)+Vector3(45,0,29)
		spot.y=g.sim.floor_at(spot,65,125)+.21
		g.player.yaw=0
		g.put_upright(g.player,spot)
		for i in 140:
			if g.fx.van and g.fx.van.reclaimed:break
			await pause(.1)
		var b=g.fx.van
		check(is_instance_valid(b) and b.reclaimed,"donor visible")
		if not b:
			get_tree().quit(2)
			return
		g.put_upright(g.player,g.absolute(b.to_global(Vector3(-1.85,.13,-1.34))))
		await pause(.8)
		b.request_seat(g.player,0)
		await pause(.48)
		check(g.vehicle(g.player)==b,"remote reclaimed seat")
		b.set_lights(true)
		var stable=true
		var watched=false
		for i in 420:
			if not g.world:break
			if g.fx.riding:
				watched=true
				if g.vehicle(g.player) or g.human.global_position.distance_to(g.player.global_position)>.42:stable=false
			if g.hud.ended:break
			await pause(.071)
		check(watched and stable and g.hud.ended,"client unseated, mesh stable and detained")
		if g.hud.ended:
			await pause(.6)
			g.hud.button.pressed.emit()
			await pause(1)
			check(g.needs.health==100 and not g.vehicle(g.player) and not g.hud.ended and g.player.is_physics_processing(),"client restored")
		await pause(2.6)
	print("[SV] DONE ",MODE," failures ",fails)
	net.leave()
	await pause(.6)
	get_tree().quit(fails)
