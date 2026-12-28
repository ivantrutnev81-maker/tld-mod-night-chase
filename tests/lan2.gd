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
	get_node("/root/Settings").set_value("net/port",29936)
	await pause(1.0)
	print("[SV] start ",MODE)
	if MODE=="host":
		var err=await net.host("lan")
		check(err==OK,"listening")
		await pause(1.0)
		g.day.minutes=21.4
		g.sim.spawn({1:g.player},157.0)
		for i in 430:
			if g.peers.size() and g.players().size()>=2:break
			await pause(.1)
		check(g.peers.size()>0,"handshake "+str(g.peers))
		await pause(2.4)
		var scene=g.world
		var path=""
		for f in scene.item_scenes():
			if f.ends_with("/oil_can.tscn") or f.ends_with("/benzineskanna.tscn"):
				path=f
				break
		if path!="":
			var body=scene._make_item(path,path.get_file().get_basename(),"NC_NormalItemTest")
			if body:
				var parent=scene.get_node_or_null("Items")
				if not parent:parent=scene
				parent.add_child(body)
				body.global_position=g.player.global_position+Vector3(2,1.3,1)
				scene._announce_item(body,path,path.get_file().get_basename())
				check(true,"ordinary item announced "+path+" node="+str(body.get_path()))
		else:check(false,"missing source item")
		g.sim.alarm()
		g.sim.damage(0,125)
		await pause(2)
		var car=g.world.get("car")
		if not car:
			for c in get_tree().get_nodes_in_group("vehicle"):
				if c.has_method("server_take_off") and c.mounts.size()>5:
					car=c
					break
		var n=count_parts()
		if car:
			g.sim.blast(g.absolute(car.global_position+Vector3.RIGHT))
			await pause(.72)
			check(count_parts()>n,"native parts "+str(count_parts()-n))
		await pause(5)
		print("[SV] count ",net.entities.size()," players ",g.players().keys()," air ",g.sim.air.size())
		check(g.sim.van.driver==1,"host confirms driver 1")
		var remote_id=g.peers.keys()[0] if g.peers.size() else 0
		if remote_id and is_instance_valid(net.player_node(remote_id)):
			var other=net.player_node(remote_id)
			g.sim.blast(g.absolute(other.global_position))
			await pause(1.0)
			check(g.peers[remote_id].dead,"remote death registered")
			await pause(4.5)
			check(not g.peers[remote_id].dead and not g.needs.is_dead(other),"host confirms remote respawn")
		await pause(3.5)
	else:
		await pause(1.8)
		var err=await net.join("127.0.0.1:29936","lan")
		check(err==OK,"join")
		for i in 395:
			if is_instance_valid(g) and g.joined and g.state.size()==9 and g.state[1].size():break
			await pause(.1)
		check(g.joined,"late join snapshot")
		for i in 45:
			if g.fx and g.fx.van!=null:break
			await pause(.1)
		check(g.fx and g.fx.van!=null,"replicated van")
		var n=count_parts()
		var saw_item=false
		var saw_air=false
		var saw_sms=false
		var saw_part=false
		var only_proxy=g.fx and g.fx.van and g.fx.van.replica and g.fx.van.freeze and g.sim.van.is_empty()
		var original=g.state[1].id
		var saw_swap=false
		var saw_driver=false
		var saw_loss=false
		var respawned=false
		var pressed=false
		for i in 242:
			if is_instance_valid(g.world) and not saw_item:
				var item=g.world.find_child("*NormalItemTest*",true,false)
				if item:
					print("[SV] found ",item.get_path()," ",item.get_node_or_null("NetEntity"))
					saw_item=item.has_node("NetEntity")
			if g.state.size()==9 and g.state[2].size()>0:saw_air=true
			if g.hud.history.size()>0:saw_sms=true
			if g.state.size()==9 and g.state[1].size():
				var v=g.state[1]
				if v.crew[1].state=="SWITCHING_SEAT":saw_swap=true
				if v.driver==1 and v.crew.size()==3:saw_driver=true
			if g.hud.ended and g.hud.end_type=="blast" and not pressed:
				saw_loss=true
				await pause(1.56)
				g.hud.button.pressed.emit()
				pressed=true
			if pressed and not g.hud.ended and g.needs.health==100 and g.player.is_physics_processing():respawned=true
			if count_parts()>n:saw_part=true
			await pause(.09)
		check(saw_sms,"sms")
		check(saw_swap and saw_driver,"replicated switch from driver 0 to 1")
		check(saw_loss and respawned,"remote blast and respawn")
		check(only_proxy,"no client AI")
		check(g.server() and g.sim.van.size() and g.sim.van.id==original and g.sim.van.crew[0].state=="DEAD" and g.sim.van.driver==1 and not g.fx.van.replica,"promote existing vehicle on migration")
		check(saw_air,"replicated drone")
		check(saw_item,"vanilla item via _announce_item")
		check(saw_part,"replicated native vehicle part "+str(count_parts()-n))
		print("[SV] client entities ",net.entities.size())
	print("[SV] DONE ",MODE," failures ",fails)
	net.leave()
	await pause(.6)
	get_tree().quit(fails)
