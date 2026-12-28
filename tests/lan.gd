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
	print("[NC TEST] " if ok else "[FAIL] ",MODE," ",msg)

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
	print("[NC TEST] start ",MODE)
	if MODE=="host":
		var err=await net.host("lan")
		check(err==OK,"listening")
		await pause(1.0)
		g.queued_key=KEY_B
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
		g.queued_key=KEY_D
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
		print("[NC TEST] count ",net.entities.size()," players ",g.players().keys()," air ",g.sim.air.size())
		await pause(6)
	else:
		await pause(1.8)
		var err=await net.join("127.0.0.1:29936","lan")
		check(err==OK,"join")
		for i in 395:
			if is_instance_valid(g) and g.joined and g.state.size()==6 and g.state[1].size():break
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
		for i in 115:
			if is_instance_valid(g.world) and not saw_item:
				var item=g.world.find_child("*NormalItemTest*",true,false)
				if item:
					print("[NC TEST] found ",item.get_path()," ",item.get_node_or_null("NetEntity"))
					saw_item=item.has_node("NetEntity")
			if g.state.size()==6 and g.state[2].size()>0:saw_air=true
			if g.hud.history.size()>0:saw_sms=true
			if count_parts()>n:saw_part=true
			await pause(.09)
		check(saw_sms,"sms")
		check(saw_air,"replicated drone")
		check(saw_item,"vanilla item via _announce_item")
		check(saw_part,"replicated native vehicle part "+str(count_parts()-n))
		print("[NC TEST] client entities ",net.entities.size())
	print("[NC TEST] NC_DONE ",MODE," failures ",fails)
	net.leave()
	await pause(.6)
	get_tree().quit(fails)

