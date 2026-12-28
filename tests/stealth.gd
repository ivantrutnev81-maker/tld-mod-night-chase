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

func detection():
	await road()
	g.put_upright(p,place+Vector3(-1.88,.13,0))
	await test_car()
	car.set_lights(false)
	await start(93)
	var b=sim.unit
	var v=sim.van
	await frames(32)
	check(v.mode=="PATROL" and not sim.sees(p),"dark parked car invisible at 93m")
	car.set_lights(true)
	await frames(14)
	check(v.mode=="TACTICAL_PURSUIT" and sim.sees(p),"headlights visible")
	var wall=prop(place+Vector3(0,3,-40),Vector3(52,6,.25))
	await frames(14)
	check(not sim.sees(p) and v.mode=="INVESTIGATE","LOS blocked by wall")
	var cached=sim.last_known_pos
	car.set_lights(false)
	car.global_position+=Vector3.RIGHT*21
	car.reset_physics_interpolation()
	await frames(47)
	check(not sim.sees(p) and v.mode=="INVESTIGATE" and sim.last_known_pos==cached,"no tracking of hidden car")
	var until=sim.alert_until
	wall.queue_free()
	await frames(21)
	check(not sim.sees(p) and sim.last_known_pos==cached,"silent target outside range")
	sim.noise(g.my_id())
	check(sim.last_known_pos.distance_to(g.absolute(car.global_position))<.2 and sim.alert_until>until,"gunshot alerts and updates search")
	var window=sim.alert_until-sim.clock
	check(window>=20 and window<=30,"search duration "+str(window))
	sim.clock+=window+.1
	await frames(8)
	check(v.mode=="PATROL" and not v.target,"calm after lost contact")
	car.server_set_seat(p,-1)
	await frames(25)
	car.queue_free()
	await frames(4)
	g.put_upright(p,place+Vector3.UP*.13)
	p.yaw=0.0
	await frames(18)
	await start(46)
	var seen={}
	var closest=INF
	var escape=false
	var returned=false
	var stopped=false
	var reset=false
	var anchor=g.absolute(p.global_position)
	for k in 1330:
		await frames(1)
		v=sim.van
		if not seen.has(v.mode) or k%200==0:
			seen[v.mode]=true
			print("[SV] pursuit ",k," ",v.mode," ",v.p," speed ",v.speed," hold ",v.hold," steps ",v.crew[1].gate,"/",v.crew[2].gate)
		closest=minf(closest,(v.p-anchor).length())
		if v.mode=="BLOCK_AND_DEPLOY" and absf(v.speed)<.5:stopped=true
		if not escape and v.hold>.8:
			escape=true
			g.put_upright(p,place+Vector3(28,.12,31))
		if escape and v.mode=="RETURN" and v.hold<=0:reset=true
		if escape and v.mode in ["TACTICAL_PURSUIT","INVESTIGATE","PATROL"] and v.doors.max()<=.05 and v.crew.all(func(n):return n.state=="ALIVE"):
			returned=true
			break
	check(seen.has("TACTICAL_PURSUIT") and seen.has("ON_FOOT_CHASE") and stopped and closest>2.65,"physical approach and stop, closest "+str(closest))
	check(escape and reset and not h.ended,"break hold from under 2.2m")
	check(returned,"two officers reboard, doors close and pursuit resumes")
	sim.retire()
	await frames(4)
	g.put_upright(p,place+Vector3.UP*.14)
	p.yaw=0.0
	await frames(9)
	await start(27)
	b=sim.unit
	var obs=prop(place+Vector3(0,2,-23.5),Vector3(12,4,.32))
	var backing=false
	for i in 310:
		await frames(1)
		if b.command.x<0 and b.forward_speed()<-.36:
			backing=true
			break
	check(backing,"reverse maneuver at obstacle")

func run():
	for i in 1300:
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
	await frames(65)
	await detection()
	done()
