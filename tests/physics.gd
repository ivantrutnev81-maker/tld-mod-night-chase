extends Node
const BASE="res://mods/night_chase_mod/"
var unit
var send_t=0.0
var failed=0
var site=Vector3(0,320,0)
var world
func _ready():
	process_mode=PROCESS_MODE_ALWAYS
	run.call_deferred()

func check(ok,text):
	if not ok:failed+=1
	print("[SV] ","[OK] " if ok else "[FAIL] ",text)

func prop(label,form,where,dimensions):
	var thing=StaticBody3D.new()
	thing.name=label
	var c=CollisionShape3D.new()
	c.shape=form
	if form is BoxShape3D:form.size=dimensions
	else:form.radius=dimensions.x
	thing.add_child(c)
	thing.position=site+where
	world.add_child(thing)
	return thing

func frames(n):
	for i in n:await get_tree().physics_frame

func run():
	var ok=ProjectSettings.load_resource_pack("user://night_chase_mod_pack/mod.pck",false)
	check(ok,"pack mounted")
	var van=load(BASE+"vehicle/tld_van.gd")
	if not van or not van.can_instantiate():
		print("[FAIL] TLD native class not loaded")
		get_tree().quit(4)
		return
	for i in 900:
		world=get_tree().current_scene
		if world and world.get("player") and world.get_node_or_null("DayNight"):break
		await get_tree().process_frame
	await frames(24)
	prop("FlatTrack",BoxShape3D.new(),Vector3(0,-.3,0),Vector3(100,.6,160))
	var wall=prop("Wall",BoxShape3D.new(),Vector3(0,1.9,-28),Vector3(16,3.8,.17))
	var rock=prop("Rock",SphereShape3D.new(),Vector3(13,.59,-28),Vector3(1.48,0,0))
	unit=van.new()
	unit.setup(self,1,load(BASE+"assets/models/chase_van.scn").instantiate(),false)
	unit.position=site+Vector3.UP*.13
	world.add_child(unit)
	await frames(80)
	check(unit.wheels.size()==4 and unit.seats.size()==4 and unit.openings.size()==3,"native wheels, seats, doors")
	print("[SV] at rest ",unit.position," contact ",unit.wheels.map(func(w):return w.contact)," layers ",unit.collision_layer,"/",unit.collision_mask)
	check(unit.collision_layer==16 and unit.collision_mask==19 and unit.continuous_cd,"TLD collision filter and CCD")
	unit.auto_drive(1,0,0)
	await frames(9)
	print("[SV] debug ",[unit.is_physics_processing(),unit._remote,unit.freeze,unit.sleeping,unit.gas_pedal,unit.gear_drive,unit.brake_pedal,unit.handbrake_input,unit.brakes_when_empty,unit.steer_stays,unit.command,unit.wheels[0].driven,unit.wheels[0].mounted,unit._terrain_wait,unit.process_mode,unit.is_inside_tree(),unit.can_process()])
	await frames(115)
	print("[SV] throttle ",unit.position,unit.linear_velocity," wheels ",unit.wheels.map(func(w):return w.contact))
	check(unit.forward_speed()>5.0,"traction")
	await frames(185)
	print("[SV] wall ",unit.position,unit.linear_velocity," contacts ",unit.obstacles)
	check(unit.position.z > -28 and unit.position.z < -23,"stopped at wall")
	unit.auto_drive(0,1,0)
	await frames(40)
	unit.global_transform=Transform3D(Basis.IDENTITY,site+Vector3(13,.11,0))
	unit.linear_velocity=Vector3.ZERO
	unit.angular_velocity=Vector3.ZERO
	unit.reset_physics_interpolation()
	unit.auto_drive(1,0,0)
	await frames(242)
	print("[SV] rock ",unit.position,unit.linear_velocity," contacts ",unit.obstacles)
	check(unit.position.z > -28 and unit.position.z < -21,"rock contact")
	unit.auto_drive(0,1,0)
	await frames(45)
	var other=load("res://addons/alapok_vehicle/vehicle.gd").new()
	other.saveable=false
	other.name="TestSedan"
	other.set_meta("keep_physics",true)
	other.position=site+Vector3(-12,.25,-18)
	world.add_child(other)
	unit.global_transform=Transform3D(Basis.IDENTITY,site+Vector3(-12,.16,0))
	unit.linear_velocity=Vector3.ZERO
	unit.angular_velocity=Vector3.ZERO
	unit.auto_drive(.86,0,0)
	await frames(177)
	print("[SV] car ",unit.position,other.position,other.linear_velocity)
	check(other.position.z < -18.35 and unit.position.z>other.position.z,"collision transfers momentum to another vehicle")
	unit.auto_drive(0,1,0)
	await frames(140)
	check(unit.linear_velocity.length()<1.45,"braking")
	print("[SV] DONE ",failed)
	get_tree().quit(failed)
