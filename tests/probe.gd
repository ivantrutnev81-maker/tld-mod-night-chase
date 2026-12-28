extends Node
const MODE="TESTMODE"
var g
var wc
var fails=0
func _ready():
	process_mode=PROCESS_MODE_ALWAYS
	run.call_deferred()

func check(ok,msg):
	if not ok:fails+=1
	print("[NC TEST] " if ok else "[FAIL] ",msg)

func pause(t):
	await get_tree().create_timer(t).timeout

func shot(key):
	if MODE=="screen":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg("user://"+key+".jpg",.94)

func run():
	for i in 900:
		g=get_node_or_null("/root/NightChase")
		if g and is_instance_valid(g.player):break
		await get_tree().process_frame
	if not g or not is_instance_valid(g.player):
		print("[FAIL] entry")
		get_tree().quit(4)
		return
	wc=g.world
	await pause(1.5)
	print("[NC TEST] root ",wc.name," sleep ",g.sleep_node," car ",wc.get("car")," player ",g.player)
	check(g.audio.missing.size()==7,"silent")
	check(not g.sleep_node.is_processing(),"no sleep")
	check(g.sim.van.is_empty(),"day")
	# Test in open country. The starting house blocks shots and line of sight.
	var pt=g.absolute(g.player.global_position)+Vector3(43,0,29)
	pt.y=g.sim.floor_at(pt,65,125)+.21
	g.player.global_position=g.local(pt)
	g.player.velocity=Vector3.ZERO
	g.player.reset_physics_interpolation()
	await pause(.85)
	print("[NC TEST] field ",g.player.global_position," vel ",g.player.velocity)
	var it=g.interactor
	var item=RigidBody3D.new()
	item.name="ProbePick"
	var sh=CollisionShape3D.new()
	sh.shape=BoxShape3D.new()
	sh.shape.size=Vector3.ONE*.15
	item.add_child(sh)
	wc.add_child(item)
	item.global_position=g.player.global_position+Vector3.UP
	it.pick_up(item)
	await pause(.84)
	check(g.called and not it.held and g.hud.state=="ring","first pickup and drop "+str(g.hud.state))
	await shot("call")
	g.hud.elapsed=3.4
	await pause(.42)
	check(g.hud.state=="call","answered")
	g.hud.elapsed=6.4
	await pause(.52)
	check(g.hud.state=="" and it.process_mode!=Node.PROCESS_MODE_DISABLED,"unlock")
	it.pick_up(item)
	await pause(.26)
	check(it.held==item,"second pickup")
	it.drop()
	g.queued_key=KEY_B
	await pause(.63)
	check(g.sim.van.size()>0,"van in night "+str(g.sim.van.get("mode")))
	g.player.yaw+=PI
	await pause(.28)
	await shot("night")
	var tire=g.fx.van.get_node("Hit_wheel_0")
	if is_instance_valid(g.cs):
		g.cs.call("_apply_hit",tire,tire.global_position,Vector3.UP,Vector3.DOWN,55.0,false)
	else:tire.shot(Vector3.DOWN,tire.global_position,2.1)
	check(g.sim.van.tire!=0,"wheel puncture")
	await pause(.12)
	var driver=g.fx.crew[0].get_node("Hit_crew_0")
	driver.shot(Vector3.DOWN,driver.global_position,4)
	check(g.sim.van.repair>0,"driver hit stops van")
	g.queued_key=KEY_D
	await pause(1.35)
	check(g.hud.history.size()==1,"sms "+str(g.hud.state))
	await shot("sms")
	await pause(3.21)
	check(g.sim.air.size()>0,"drone launch")
	if not g.sim.air.is_empty():
		var a=g.sim.air.values()[0]
		var body=g.fx.air[a.id][0].get_node("Hit_air_"+str(a.id))
		if is_instance_valid(g.cs):
			g.cs.call("_apply_hit",body,g.local(a.p),Vector3.UP,Vector3.DOWN,97.0,false)
		else:body.shot(Vector3.DOWN,g.local(a.p),3.8)
		check(a.down,"drone shot "+str(a.down)+" CS "+str(is_instance_valid(g.cs)))
		if not a.down:g.queued_key=KEY_K
		for other in g.sim.air.values():
			if other.id!=a.id:
				other.down=true
				other.v=Vector3(25,-15,21)
	await pause(4)
	g.queued_key=KEY_N
	await pause(.45)
	check(g.sim.van.is_empty(),"dawn")
	var car=wc.get("car")
	if not car:
		for c in get_tree().get_nodes_in_group("vehicle"):
			if c.has_method("server_take_off") and c.mounts.size()>5:
				car=c
				break
	if car:
		var count=car.mounts.filter(func(m):return m.mounted).size()
		g.sim.blast(g.absolute(car.global_position+Vector3.RIGHT))
		await pause(.36)
		check(car.mounts.filter(func(m):return m.mounted).size()<count,"detachment")
	g.queued_key=KEY_L
	g.player.yaw+=PI
	await pause(1.14)
	print("[NC TEST] hold ",g.sim.van)
	await shot("detain")
	await pause(7.23)
	print("[NC TEST] escort ",g.sim.van)
	check(g.fx.riding and g.fx.crew.size()==3 and g.fx.animators[1].current_animation=="grab_detain" and g.fx.animators[0].current_animation=="sit_drive","two guards and driver")
	for c in g.player.get_children():
		if c.get_script() and c.get_script().resource_path.ends_with("/human_model.gd"):
			check(c.global_position.distance_to(g.player.global_position)<1.25,"model follows player")
	await shot("escort")
	await pause(4.0)
	check(g.hud.ended,"game over")
	await shot("over")
	if g.hud.ended:
		g.restart()
		await pause(2.5)
		check(is_instance_valid(g.player) and not g.hud.ended,"restart")
	print("[NC TEST] NC_DONE failures=",fails)
	get_tree().quit(fails)

