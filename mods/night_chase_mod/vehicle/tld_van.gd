extends "res://addons/alapok_vehicle/vehicle.gd"
## Retail adapter. The base Vehicle owns suspension, contact, traction, collisions,
## character support, door interaction, entry/exit and the floating origin.
const PARTS = "res://addons/alapok_vehicle/"
const TYRES = ["WheelFL","WheelFR","WheelBL","WheelBR"]
const HINGES = ["RearL","RearR","SideDoor"]
const PLACES = [Vector3(-.51,1.665,-1.37),Vector3(.51,1.665,-1.37),Vector3(-.48,1.59,.66),Vector3(.48,1.59,.66)]
var manager
var unit_id:int
var reclaimed=false
var replica=false
var command=Vector3(0,1,0) # signed accelerator, independent brake, steering
var peer_axes=Vector3(0,1,0)
var peer_until=0
var impact=false
var obstacles=0
var speed_before=0.0
var rubber=[]
var hull
var lights=[]
var aim_sweep=0.0

func collision_part(label,dimensions,where):
	var c=CollisionShape3D.new()
	c.name=label
	c.position=where
	c.shape=BoxShape3D.new()
	c.shape.size=dimensions
	add_child(c)
	return c

func setup(owner_node,serial,model,client):
	manager=owner_node
	unit_id=serial
	name="Pursuer_"+str(unit_id)
	replica=client
	build_default_car=false
	saveable=false
	can_be_picked_up=false
	take_off_with_use=false
	exit_needs_look=false
	base_mass=1820.0
	center_of_mass_offset=Vector3(0,.545,-.045)
	suspension_length=.352
	suspension_rest=.228
	spring=36500.0
	damping=4150.0
	min_wheel_up=.31
	grip=1.19
	side_grip=1.09
	min_ground_grip=.64
	engine_force=17000.0
	engine_power=251000.0
	brake_force=26900.0
	max_steer=.58
	steer_speed=1.92
	steer_fade_speed=47
	top_speed=48.0
	max_speed=34.0
	air_drag=.82
	brakes_when_empty=false
	continuous_cd=true
	contact_monitor=true
	max_contacts_reported=16
	set_meta("svo_patrol",serial)
	set_meta("keep_physics",true)
	add_to_group("terrain_anchor")
	body_entered.connect(_impact)
	hull=model
	hull.name="Coachwork"
	add_child(hull)
	# Body and pillars surround the interior. Leave the glazing free for weapon rays.
	collision_part("Keel",Vector3(1.72,.31,4.27),Vector3(0,.545,0))
	collision_part("Floor",Vector3(1.94,.18,4.32),Vector3(0,.765,0))
	collision_part("Cab",Vector3(1.954,.61,.364),Vector3(0,1.06,-2.047))
	collision_part("Roof",Vector3(1.984,.184,4.214),Vector3(0,2.104,.061))
	collision_part("FrontBar",Vector3(2.07,.197,.20),Vector3(0,.471,-2.246))
	collision_part("RearBar",Vector3(2.07,.197,.20),Vector3(0,.471,2.246))
	for side in [-1,1]:
		var suffix="L" if side<0 else "R"
		collision_part("Lower"+suffix,Vector3(.121,.55,1.22),Vector3(side*.935,1.1,-1.455))
		collision_part("Quarter"+suffix,Vector3(.14,1.18,1.0),Vector3(side*.929,1.426,1.694))
		collision_part("Pillar"+suffix,Vector3(.13,.74,.121),Vector3(side*.9,1.675,-1.996)).rotation.x=-.31
		collision_part("Center"+suffix,Vector3(.122,1.179,.65),Vector3(side*.933,1.417,-.545))
		collision_part("Tail"+suffix,Vector3(.156,1.18,.12),Vector3(side*.913,1.415,2.135))
		var l=SpotLight3D.new()
		l.position=Vector3(side*.692,.978,-2.36)
		l.name="Beam"+suffix
		l.light_color=Color("ffdfad")
		l.light_energy=8.5
		l.spot_range=73
		l.spot_angle=28.5
		l.spot_attenuation=1.4
		add_child(l)
		lights.append(l)
	collision_part("LeftWall",Vector3(.12,.55,1.39),Vector3(-.939,1.1,.48))
	for i in PLACES.size():
		var seat=load(PARTS+"vehicle_seat.gd").new()
		seat.name="Seat"+str(i)
		seat.title=["Водитель","Пассажир","Сзади слева","Сзади справа"][i]
		seat.index=i
		seat.position=PLACES[i]
		var side=signf(PLACES[i].x)
		seat.exits=PackedVector3Array([Vector3(side*1.72,.12,PLACES[i].z),Vector3(side*2.35,.15,PLACES[i].z),Vector3(-side*1.71,.13,PLACES[i].z),Vector3(0,.15,3.55)])
		seat.window_x=.98
		add_child(seat)
	for i in 4:
		var mesh=hull.get_node(TYRES[i])
		var w=load(PARTS+"vehicle_wheel.gd").new()
		w.name=TYRES[i]
		w.position=mesh.position+Vector3.UP*.23
		w.radius=.387
		w.steers=i<2
		w.handbrake=i>=2
		w.driven=true
		w.removable=false
		add_child(w)
		mesh.reparent(w,false)
		mesh.position=Vector3.ZERO
		# Lateral tyre contact is solid. Leave vertical travel for native suspension.
		var guard=CollisionShape3D.new()
		guard.shape=CylinderShape3D.new()
		guard.shape.height=.251
		guard.shape.radius=.319
		guard.rotation.z=PI*.5
		guard.position=w.position-Vector3.UP*.214
		guard.name="Tyre"+str(i)
		add_child(guard)
		rubber.append(guard)
	for i in 3:
		var mesh=hull.get_node(HINGES[i])
		var door=load(PARTS+"vehicle_opening.gd").new()
		door.name=HINGES[i]
		door.position=mesh.position
		door.open_angle=[-1.82,1.82,1.32][i]
		door.title=["Левая створка","Правая створка","Боковая дверь"][i]
		door.part_type="door_l" if i==0 else "door_r"
		door.removable=false
		door.vehicle=self
		door.swing_speed=1.54
		door.handle=[Vector3(.68,.53,0),Vector3(-.68,.53,0),Vector3(0,.39,1.1)][i]
		door.exact_aim=false
		add_child(door)
		mesh.reparent(door,false)
		mesh.position=Vector3.ZERO
		if i<2:
			var x=.418 if i==0 else -.418
			door.add_box(Vector3(.812,.721,.12),Vector3(x,.362,-.06))
			door.add_box(Vector3(.812,.109,.12),Vector3(x,1.277,-.06))
		else:
			door.add_box(Vector3(.13,.543,1.366),Vector3(-.061,.266,.684))
			door.add_box(Vector3(.13,.115,1.353),Vector3(-.061,1.085,.684))
	lights_on=true

func _ready() -> void:
	super()
	if replica:
		set_remote(true)
		freeze_mode=RigidBody3D.FREEZE_MODE_KINEMATIC
		freeze=true
	physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF if replica else Node.PHYSICS_INTERPOLATION_MODE_INHERIT

func _impact(body):
	if replica or not is_instance_valid(body):return
	if body is RigidBody3D and body.mass<38:return
	# Terrain support is continuous, only treat forward contacts as obstacles.
	if speed_before>2.3 and (body is RigidBody3D or absf(linear_velocity.y)<2.1):
		impact=true
	obstacles+=1

func _park(dt:float)->bool:
	if not replica and not reclaimed and command.y<.96:
		_rest_t=0.0
		if sleeping:sleeping=false
		return false
	return super(dt)

func _read_driver()->void:
	if replica:return
	speed_before=absf(forward_speed())
	if reclaimed and is_instance_valid(driver()) and not driver().get("remote"):
		pedals_apart=false
		brakes_when_empty=true
		super()
		return
	var axes=command
	if reclaimed:
		axes=peer_axes if is_instance_valid(driver()) and Time.get_ticks_msec()<peer_until else Vector3(0,1,0)
	pedals_apart=true
	brakes_when_empty=reclaimed
	gas_pedal=absf(axes.x)
	gear_drive=1.0 if axes.x>=0 else -.66
	throttle_input=axes.x
	brake_pedal=axes.y
	handbrake_input=axes.y>.95 and absf(forward_speed())<.7
	steer_input=axes.z
	if gas_pedal>.01:sleeping=false

func auto_drive(accel,brake,turn):
	command=Vector3(clampf(accel,-1,1),clampf(brake,0,1),clampf(turn,-1,1))
	if absf(command.x)>.01:sleeping=false

func _physics_process(dt:float)->void:
	if replica:
		_sync_ghost(0.0)
		return
	super(dt)
	for i in wheels.size():
		var w=wheels[i]
		rubber[i].position.y=w.mount.y-w.distance
		rubber[i].rotation.y=steer if i<2 else 0.0

func set_hatches(open:bool):
	for o in openings:
		o.follow=false
		o.target=1.0 if open else 0.0

func is_free(seat:int)->bool:
	return reclaimed and super(seat)

func aim_of(by:Node3D)->Dictionary:
	if not reclaimed:return {}
	var result=super(by)
	if not result.is_empty() or seat_of(by)>=0:return result
	var p=to_local(by.global_position)
	if absf(p.x)<2.29 and absf(p.x)>1.0 and absf(p.z)<2.1:
		var i=(0 if p.z<-.51 else 2)+(1 if p.x>0 else 0)
		if is_free(i):return {"kind":"seat","index":i}
	return {}

func request_seat(character:Node3D,seat:int)->void:
	if not reclaimed or not is_instance_valid(manager):return
	if replica:
		manager.van_action.rpc_id(1,unit_id,"seat",seat,0.0)
	else:server_set_seat(character,seat)

func server_set_seat(character:Node3D,seat:int)->void:
	if not reclaimed or replica or not is_instance_valid(character):return
	if seat>=0 and (not is_free(seat) or character.global_position.distance_to(global_position)>4.4):return
	if seat<0 and seat_of(character)<0:return
	var previous=character.get("seat")
	if seat>=0 and is_instance_valid(previous) and previous.vehicle!=self:return
	var list=occupants.duplicate()
	for i in list.size():
		if list[i]==character:list[i]=null
	if seat>=0:list[seat]=character
	_apply_seats(list)
	peer_axes=Vector3(0,1,0)
	manager.send_t=0.0

func set_opening(i:int,amount:float,follow:bool=false,final:bool=false)->void:
	if not reclaimed or i<0 or i>=openings.size():return
	if replica:
		manager.van_action.rpc_id(1,unit_id,"hatch",i,clampf(amount,0,1))
	else:super(i,amount,follow,final)

func set_lights(on:bool)->void:
	if replica and reclaimed and is_instance_valid(manager):
		manager.van_action.rpc_id(1,unit_id,"lights",0,1.0 if on else 0.0)
	else:super(on)

func shot(dir:Vector3,at:Vector3,hits:float=1.0):
	if not is_instance_valid(manager) or reclaimed:return
	var local_point=to_local(at)
	var key="body"
	for i in wheels.size():
		var rel=local_point-rubber[i].position
		if absf(rel.x)<.24 and Vector2(rel.y,rel.z).length()<.406:
			key="wheel_"+str(i)
			break
	manager.register_shot(key,dir,at,hits)
