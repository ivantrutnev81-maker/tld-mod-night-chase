extends Node
const MODE="TESTMODE"
var g
var world
var p
var sim
var h
var errors=0
var car
var initial
var home
var cam
var seen=[]
var max_stretch=0.0
var place=Vector3(0,98,0)

func _ready():
	process_mode=PROCESS_MODE_ALWAYS
	run.call_deferred()

func check(ok,msg):
	if not ok:errors+=1
	print("[SV] ","[OK] " if ok else "[FAIL] ",msg)

func done():
	print("[SV] DONE ",errors)
	get_tree().quit(errors)

func frames(n):
	for i in n:await get_tree().physics_frame

func shot(key):
	if DisplayServer.get_name()=="headless":return
	await RenderingServer.frame_post_draw
	var img=get_viewport().get_texture().get_image()
	img.save_jpg("user://"+key+".jpg",.965)
	print("[SV] screenshot ",key)

func key(k):
	var e=InputEventKey.new()
	e.pressed=true
	e.physical_keycode=k
	e.keycode=k
	Input.parse_input_event(e)
	await frames(2)
	e=e.duplicate()
	e.pressed=false
	Input.parse_input_event(e)
	await frames(2)

func prop(pos,dimensions):
	var thing=StaticBody3D.new()
	var shape=CollisionShape3D.new()
	shape.shape=BoxShape3D.new()
	shape.shape.size=dimensions
	thing.add_child(shape)
	world.add_child(thing)
	thing.global_position=pos
	return thing

func road():
	prop(place-Vector3.UP*.3,Vector3(430,.6,455))
	p.yaw=0.0
	g.put_upright(p,place+Vector3.UP*.11)
	await frames(32)

func test_car():
	car=load("res://addons/alapok_vehicle/vehicle.gd").new()
	car.saveable=false
	car.name="TestDriverSeat"
	car.set_meta("keep_physics",true)
	car.position=place+Vector3.UP*.34
	world.add_child(car)
	await frames(60)
	car.server_set_seat(p,0)
	await frames(33)
	check(g.vehicle(p)==car,"entered native driver's seat")
	print("[SV] seated ",p.global_position," marked ",car.global_position," model ",g.human.global_position)

func start(distance):
	g.day.minutes=21.4
	sim.cool.clear()
	check(sim.spawn(g.players(),distance),"spawn "+str(distance))
	await frames(3)

func center(node):
	var delta=node.get_global_rect().get_center()-get_viewport().get_visible_rect().get_center()
	print("[SV] center ",node.name," ",delta," ",get_viewport().get_visible_rect().size)
	return delta.length()<1.52

func respawn():
	h.button.pressed.emit()
	await frames(21)
	check(g.needs.health==100 and not g.needs.is_dead(p) and not is_instance_valid(g.needs._corpse),"full HP and no ragdoll")
	check(not g.vehicle(p) and p.is_physics_processing() and not h.ended and not g.fx.riding,"no seat, control restored")
	check(not g.rig.third_person and g.rig.camera==get_viewport().get_camera_3d(),"first person")
	check(g.absolute(p.global_position).distance_to(home)<2.7,"safe at home "+str(p.global_position))

func arrest():
	var seated=MODE=="seated"
	if seated:
		await road()
		g.put_upright(p,place+Vector3(-1.84,.13,0))
		await test_car()
	else:
		var spot=g.absolute(p.global_position)+Vector3(43,0,29)
		spot.y=sim.floor_at(spot,65,125)+.21
		p.yaw=0
		g.put_upright(p,spot)
		await frames(48)
	await start(10.3)
	var captured=false
	var center_ok=false
	var measured=false
	var hold_start=0.0
	var sample=0
	var visited={}
	for k in 1110:
		await frames(1)
		if sim.van.is_empty():break
		var v=sim.van
		if not visited.has(v.mode) or k%150==0:
			visited[v.mode]=true
			print("[SV] ",k," ",v.mode," ",v.doors," crew ",v.crew[1].p," ",v.crew[2].p," p ",p.global_position," vel ",v.vel.length())
		if v.hold>0 and hold_start==0:hold_start=sim.clock
		if v.hold>.8 and not center_ok:
			center_ok=center(h.bar)
			if MODE=="screen":await shot("hold")
		if g.fx.riding:
			max_stretch=maxf(max_stretch,g.human.global_position.distance_to(p.global_position))
			if not captured:
				check(not g.vehicle(p) and (not seated or not car.driver()),"unseat before camera")
				check(p.hand_anchor==[null,null] and g.human._ik_w.max()<.05 and not g.human._was_seated,"IK released")
				check(p.scale.is_equal_approx(Vector3.ONE) and p.global_basis.y.dot(Vector3.UP)>.999,"unit scale and upright")
				check(sim.clock-hold_start>=g.config.detain_seconds-.05,"continuous hold "+str(sim.clock-hold_start))
				captured=true
			if not measured and v.scene>1.91:
				var ground=g.ray(g.absolute(p.global_position)+Vector3.UP*.42,g.absolute(p.global_position)-Vector3.UP*.46,1)
				check(ground.size()>0 and g.human.is_processing() and not p.is_physics_processing(),"on ground, mesh live, input locked")
				measured=true
				await shot("detention")
		if h.ended:break
	check(center_ok and captured and measured,"physical detention and centered gauge")
	check(captured and max_stretch<.36,"maximum HumanModel separation "+str(max_stretch))
	check(h.ended and h.end_type=="arrest","arrest game over")
	if not h.ended:return
	await frames(26)
	check(center(h.box),"centered banner")
	await shot("arrest")
	await respawn()

func run():
	for i in 1450:
		g=get_node_or_null("/root/NightChase")
		if g and g.sim and is_instance_valid(g.player) and g.needs:break
		await get_tree().process_frame
	if not g or not g.sim:
		check(false,"boot")
		done()
		return
	p=g.player
	sim=g.sim
	world=g.world
	h=g.hud
	await frames(94)
	home=g.needs.respawn_at
	check(g.audio.missing.size()==7 and not g.sleep_node.is_processing(),"7 silent slots and sleep locked")
	check(sim.van.is_empty() and g.config.detain_seconds<=4,"day, config migration")
	initial=g.absolute(p.global_position)
	match MODE:
		"cs":await firearms()
		"seated":await arrest()
		"screen":
			await phone()
			await waves()
			await arrest()
			await menu_test()
		"solo":
			await phone()
			await waves()
			await render_sizes()
			await menu_test()
	done()
func attack(i,part,power):
	var key_id="crew_"+str(i)+"_"+part
	var zone=g.fx.hitbox(sim.van.id,i,key_id)
	var point=zone.global_position
	if g.cs:
		g.cs.call("_apply_hit",zone,point,Vector3.UP,Vector3.DOWN,power,false)
	else:zone.shot(Vector3.DOWN,point,power/25.0)

func firearms():
	await road()
	await start(52)
	var b=sim.unit
	var v=sim.van
	await frames(92)
	check(g.cs!=null,"CS 1.6 controller present")
	check(absf(v.speed)>2 and v.mode=="TACTICAL_PURSUIT","target acquired "+v.mode+" "+str(v.speed))
	var skull=g.fx.hitbox(v.id,0,"crew_0_head")
	var nose=b.to_global(Vector3(-.51,1.8,-5.4))
	var r=g.ray(g.absolute(nose),g.absolute(skull.global_position),279)
	print("[SV] windshield target ",r.get("collider")," desired ",skull)
	check(r.size() and r.collider==skull,"head reachable through windshield")
	attack(0,"torso",35)
	await frames(4)
	check(v.crew[0].hp==65 and v.crew[1].hp==100,"isolated torso damage")
	attack(0,"head",44)
	await frames(2)
	check(v.driver==-1 and v.crew[0].state=="DEAD" and b.command.x==0 and skull.collision_layer==0,"dead driver, throttle cut")
	var started=-1.0
	var max_speed=0.0
	var moved=false
	var previous=Vector3.ZERO
	for i in 690:
		await frames(1)
		if sim.switcher>=0:
			var passenger=g.fx.groups[v.id].crew[sim.switcher].actor
			var loc=b.to_local(passenger.global_position)
			if started<0:
				started=sim.clock
				previous=loc
			if loc.distance_to(previous)>1.2:moved=true
			max_speed=maxf(max_speed,absf(v.speed))
		if v.driver==1:break
	var elapsed=sim.clock-started
	check(v.driver==1 and started>=0 and elapsed>=4 and elapsed<=6 and moved,"passenger switches in "+str(elapsed)+" seconds")
	check(max_speed<.45,"speed during switch "+str(max_speed))
	check(v.crew.size()==3 and v.crew[0].state=="DEAD" and g.fx.groups[v.id].crew[0].actor.visible,"body retained")
	attack(2,"head",65)
	await frames(5)
	attack(1,"head",65)
	await frames(132)
	check(v.free and b.reclaimed and v.crew.all(func(n):return n.state=="DEAD") and absf(v.speed)<.5,"all dead, physical van remains")
	g.put_upright(p,g.absolute(b.to_global(Vector3(-1.88,.12,-1.34))))
	await frames(10)
	b.request_seat(p,0)
	await frames(16)
	check(g.vehicle(p)==b and b.driver()==p,"reclaimed driver's seat")
	b.set_opening(0,1.0)
	b.set_lights(true)
	await frames(71)
	check(b.lights_on and b.openings[0].amount>.8,"working lights and doors")
	b.request_seat(p,-1)
	await frames(25)
	check(not g.vehicle(p) and v.crew.size()==3,"normal seat exit")
	g.day.minutes=4
	await frames(30)
	check(sim.parked.size()==1 and g.fx.units.has(v.id) and not sim.van.size(),"reclaimed van preserved at dawn")
	sim.alarm()
	await frames(232)
	if sim.air.size():
		var a=sim.air.values()[0]
		var body=g.fx.air[a.id][0].get_node("Hit_air_"+str(a.id))
		if g.cs:g.cs.call("_apply_hit",body,g.local(a.p),Vector3.UP,Vector3.DOWN,97.0,false)
		check(a.down,"CS shoot-down")
	else:check(false,"launch")
	var real=world.get("car")
	if is_instance_valid(real):
		var num=real.mounts.filter(func(m):return m.mounted).size()
		sim.blast(g.absolute(real.global_position+Vector3.RIGHT))
		await frames(26)
		check(real.mounts.filter(func(m):return m.mounted).size()<num,"parts detached from game car")
func phone():
	check(g.phone_key==KEY_Y and g.rig.zoom_action=="svo_camera_zoom" and not InputMap.action_get_events(g.rig.zoom_action).is_empty(),"Y handset, Z camera zoom")
	var it=g.interactor
	var item=RigidBody3D.new()
	item.name="ProbePick"
	var sh=CollisionShape3D.new()
	sh.shape=BoxShape3D.new()
	sh.shape.size=Vector3.ONE*.15
	item.add_child(sh)
	world.add_child(item)
	item.global_position=p.global_position+Vector3.UP
	it.pick_up(item)
	await frames(36)
	check(g.called and not it.held and h.state=="ring","first pickup triggers call")
	await key(KEY_Y)
	check(h.state=="ring","Y cannot interrupt ringing")
	await shot("call")
	h.elapsed=3.4
	await frames(16)
	await key(KEY_Y)
	check(h.state=="call","Y cannot interrupt conversation")
	h.elapsed=8.0
	await frames(32)
	for stamp in ["17:30","18:14","19:06","21:22","22:04"]:h.receive_sms(stamp,false)
	await key(KEY_Y)
	await frames(34)
	check(h.state=="inbox" and h.slide==1 and h.history[0]=="22:04","Y opens 3D inbox and recent first")
	await key(KEY_DOWN)
	await frames(14)
	check(h.index==1 and h.screen.messages[h.screen.index]=="21:22","scroll SMS timestamps")
	await shot("phone")
	await key(KEY_Y)
	await frames(27)
	check(h.state=="" and h.slide==0,"Y closes phone")
	item.queue_free()

func waves():
	var dangerous=0
	var count=0
	var used=0
	var fly=0
	var valid=true
	var origin=sim.point(p)
	for trial in 200:
		sim.launch(g.players())
		var near=0
		var previous=-1.0
		if sim.queue.size()<2 or sim.queue.size()>5:valid=false
		for a in sim.queue:
			var d=sim.flat(a.goal-origin).length()
			if d<11.99 or d>140.01:valid=false
			if d<35.0:near+=1
			if a.flyby:fly+=1
			if previous>=0 and (a.when-previous<2.999 or a.when-previous>6.001):valid=false
			previous=a.when
			count+=1
		if near>1:valid=false
		dangerous+=near
		sim.queue.clear()
	check(valid and fly>0,"200 waves "+str(count)+" aircraft, near "+str(dangerous)+", flybys "+str(fly))
	sim.alarm()
	await frames(9)
	check(h.state=="sms" and h.history[0]==sim.stamp,"alert before launch")
	await frames(211)
	if not sim.air.size():
		check(false,"no aircraft")
		return
	var a=sim.air.values()[0]
	var fixed=a.goal
	var before=p.global_position
	g.put_upright(p,g.absolute(before+Vector3.RIGHT*24))
	await frames(76)
	check(fixed==a.goal and sim.air.size()==1,"moved player, target unchanged and stagger intact")
	if MODE=="screen":
		var d=g.fx.air[a.id][0]
		var closeup=Camera3D.new()
		world.add_child(closeup)
		closeup.fov=52
		closeup.global_position=d.to_global(Vector3(3.1,2.4,-5.7))
		closeup.look_at(d.global_position+Vector3.UP*.3)
		closeup.make_current()
		await shot("flyby")
		closeup.queue_free()
		g.rig.camera.make_current()
	sim.air.clear()
	sim.queue.clear()
	g.put_upright(p,g.absolute(before))
	await frames(40)
	sim.blast(g.absolute(p.global_position)+Vector3.RIGHT*.52)
	await frames(52)
	check(h.ended and h.end_type=="blast" and g.needs.is_dead(p) and center(h.box),"blast death screen")
	if not h.ended:return
	await shot("death")
	await respawn()

func render_sizes():
	g.set_physics_process(false)
	h.detention(1.7,0)
	h.loss.show()
	h.heading.text="ВЫ ЗАДЕРЖАНЫ"
	var old=get_window().content_scale_size
	var accepted=true
	for dim in [Vector2i(1280,720),Vector2i(1024,768),Vector2i(2560,1080),Vector2i(640,360),Vector2i(1920,1080)]:
		get_window().size=dim
		await frames(4)
		accepted=center(h.box) and center(h.bar) and accepted
	check(accepted,"center at five window sizes")
	h.loss.hide()
	h.detention(0,0)
	g.set_physics_process(true)

func menu_test():
	sim.blast(g.absolute(p.global_position))
	await frames(34)
	if not h.ended:
		check(false,"second blast")
		return
	h.menu_button.pressed.emit()
	await frames(136)
	var w=get_tree().current_scene
	var menu=get_node("/root/Menu")
	print("[SV] menu ",[w.scene_file_path if w else "",menu.is_main_menu(),g.sim])
	check(not g.sim and w and w.scene_file_path==menu.main_menu_scene and menu.is_main_menu() and not InputMap.has_action("svo_camera_zoom"),"menu button, detached and unbound")
