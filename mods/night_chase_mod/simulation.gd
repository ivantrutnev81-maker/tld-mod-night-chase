extends RefCounted
# Simulation positions are in persistent world coordinates. Only the server advances this file.
var game
var van={}
var air={}
var clock=0.0
var next_attack=0.0
var warning=-1.0
var alert_id=0
var stamp=""
var wave_id=0
var serial=0
var night=false
var lost=0.0
var search_time=0.0
var steering_time=0.0
var dodge=0.0
var ram_t=0.0
var stuck=0.0
var last_known_pos=Vector3.ZERO
var contact=0
var seen_until={}
var shot_at={}
var cool={}
var last_noise={}
var last_hit={}
var first_contact=false
var last_target=0

func setup(controller):
	game=controller
	next_attack=interval()

func interval():
	var low=clampf(float(game.config.attack_min_seconds),8,86400)
	return randf_range(low,clampf(float(game.config.attack_max_seconds),low,86400))

func flat(p:Vector3)->Vector3:
	return Vector3(p.x,0,p.z)

func heading(v:Vector3)->float:
	return atan2(-v.x,-v.z)

func forward()->Vector3:
	return Vector3.FORWARD.rotated(Vector3.UP,van.yaw)

func point(p):
	var car=game.vehicle(p)
	return game.absolute(car.global_position if car else p.global_position)

func velocity(p):
	var car=game.vehicle(p)
	return car.linear_velocity if car else p.velocity

func floor_at(pos:Vector3,above=2.7,below=9.0):
	var hit=game.ray(pos+Vector3.UP*above,pos-Vector3.UP*below,1)
	return hit.position.y if not hit.is_empty() else pos.y

func choose(players):
	var candidates=[]
	for id in players:
		if cool.get(id,0.0)<=clock:
			candidates.append(id)
	return candidates.pick_random() if candidates.size() else 0

func spawn(players,dist=83.0):
	var id=choose(players)
	if not id:return
	var p=players[id]
	var base=point(p)
	var dir=flat(-p.global_basis.z).normalized()
	var car=game.vehicle(p)
	if car and flat(car.linear_velocity).length()>3:
		dir=flat(car.linear_velocity).normalized()
	if dir.is_zero_approx():dir=Vector3.FORWARD
	var pos=base-dir*dist+dir.cross(Vector3.UP)*minf(4.0,dist*.32)
	pos.y=floor_at(pos,13,35)
	wave_id+=1
	last_known_pos=base
	last_target=id
	lost=0
	search_time=0
	contact=0
	ram_t=0
	stuck=0
	dodge=0
	first_contact=false
	van={"id":wave_id,"p":pos,"yaw":heading(base-pos),"speed":0.0,"roll":0.0,"steer":0.0,"pitch":0.0,"bank":0.0,
	"mode":"SEARCH","target":0,"hold":0.0,"scene":0.0,"doors":0.0,"hp":360.0,"tire":0,"crew":[85.0,85.0,85.0],
	"repair":0.0,"lamps":true,"sweep":0.0,"grab":Vector3.ZERO}
	print("[NightChase] Van ",wave_id," started")

func noise(id):
	if clock-last_noise.get(id,-5.0)<.1:return
	last_noise[id]=clock
	shot_at[id]=clock+3.0

func scan(players):
	var best=INF
	contact=0
	var eye=van.p+Vector3.UP*1.52
	for id in players:
		if cool.get(id,0)>clock:continue
		var p=players[id]
		var car=game.vehicle(p)
		var pos=point(p)
		var delta=flat(pos-van.p)
		var d=delta.length()
		var lights=car!=null and bool(car.get("lights_on"))
		var engine=car!=null and bool(car.get("engine_on"))
		var loud=(shot_at.get(id,0)>clock and d<189) or (engine and d<109)
		var cone=forward().rotated(Vector3.UP,van.sweep).dot(delta.normalized())>.85
		var lit=lights and d<295
		var potential=lit or d<16 or (cone and d<49)
		if not loud and (not potential or not game.ray(eye,pos+Vector3.UP*(.83 if car else 1.13),1).is_empty()):continue
		var score=d*(.78 if id==last_target else 1.0)
		if score>=best:continue
		contact=id
		best=score
	if contact!=0:
		last_known_pos=point(players[contact])
		last_target=contact
		first_contact=true
		lost=0
		search_time=0

func obstruct(dt,dist):
	steering_time-=dt
	if steering_time>0:return
	steering_time=.14
	var f=forward()
	var side=f.cross(Vector3.UP)
	var eye=van.p+Vector3.UP*.83
	var length=clampf(4.0+van.speed*.47,5,21)
	var left=game.ray(eye-side*.91,eye+f*length-side*1.48,1)
	var right=game.ray(eye+side*.91,eye+f*length+side*1.48,1)
	dodge=0
	if not left.is_empty() or not right.is_empty():
		var a=eye.distance_to(left.position) if left.size() else 999.0
		var b=eye.distance_to(right.position) if right.size() else 999.0
		dodge=-1.0 if a<b else 1.0
		if minf(a,b)<3.15 and dist>3:stuck=1.35

func cancel_hold():
	van.hold=0.0
	van.scene=0.0
	van.target=0
	van.doors=0.0
	van.mode="SEARCH"
	contact=0

func detain(id,p,dt):
	if van.target!=id:van.hold=0.0
	van.target=id
	van.mode="DETAIN"
	van.speed=move_toward(van.speed,0,dt*22)
	van.hold=minf(1,van.hold+dt/clampf(float(game.config.detain_seconds),2,18))
	if van.hold<1:return
	var car=game.vehicle(p)
	if car and car.has_method("server_set_seat"):
		car.server_set_seat(p,-1)
	var f=forward()
	var side=f.cross(Vector3.UP)
	if side.dot(point(p)-van.p)<0:side=-side
	van.grab=van.p+side*3.25+f*.08
	van.grab.y=floor_at(van.grab)+.16
	van.scene=.001
	van.speed=0
	game.signal_event("capture",[id,van.grab])

func escort(players,dt):
	var id=van.target
	if not players.has(id):
		cancel_hold()
		return
	van.scene+=dt
	van.doors=clampf(van.scene*1.75,0,1)
	if van.scene>=6.15:
		cool[id]=clock+45.0
		game.signal_event("loss",[id])
		cancel_hold()
		search_time=0.0

func drive(dt,players):
	if van.is_empty():return
	if van.scene>0:
		escort(players,dt)
		return
	if van.repair>0:
		van.repair=maxf(0,van.repair-dt)
		van.speed=move_toward(van.speed,0,dt*9.0)
		van.mode="REPAIR"
		van.lamps=false
		if van.repair<=0:
			van.hp=360.0
			van.tire=0
			van.crew=[85.0,85.0,85.0]
			van.lamps=true
		return
	if van.tire and clock>seen_until.get("tire",0.0):van.tire=0
	ram_t=maxf(0,ram_t-dt)
	lost+=dt
	if clock>=seen_until.get("scan",0.0):
		scan(players)
		seen_until.scan=clock+.14
	if not players.has(contact):contact=0
	var goal=last_known_pos
	var max_speed=clampf(float(game.config.van_speed),12,66)
	var desired=max_speed
	var range_to_goal=flat(goal-van.p).length()
	var f=forward()
	van.sweep=0
	if contact:
		var p=players[contact]
		var car=game.vehicle(p)
		var velocity_p=flat(velocity(p))
		var speed=velocity_p.length()
		var toward=flat(goal-van.p).normalized()
		van.mode="PURSUIT"
		van.target=contact
		if range_to_goal<8.0 and speed<1.38 and van.crew.min()>0 and absf(goal.y-van.p.y)<3.4 and game.ray(van.p+Vector3.UP*1.5,goal+Vector3.UP*1.1,1).is_empty():
			detain(contact,p,dt)
			return
		if range_to_goal<23 and car and speed>3.0:
			var parallel=velocity_p.normalized().dot(f)>.56
			var flank=absf(toward.dot(f))<.80
			if parallel and flank and range_to_goal>5.0 and f.dot(toward)>-.32:
				van.mode="CUTOFF"
				goal+=velocity_p.normalized()*clampf(speed*.73,5,13)
			else:
				van.mode="RAM"
				goal+=velocity_p*.105
			desired=minf(max_speed+5.0,maxf(17,speed+9.0))
			if range_to_goal<4.6 and ram_t<=0 and absf(goal.y-van.p.y)<2.7:
				var dv=(toward*8.6+Vector3.UP*1.38-velocity_p*.49).limit_length(19)
				game.kick(car,dv,Vector3(0,.29,-.65))
				ram_t=2.2
				van.speed*=.46
		elif range_to_goal<14:
			desired=clampf((range_to_goal-5)*1.3,1.3,12)
		elif range_to_goal<41:
			desired=clampf(range_to_goal*.68+speed,9,max_speed)
	else:
		van.target=0
		van.mode="SEARCH"
		van.sweep=sin(clock*1.31)*.72
		desired=12.4 if range_to_goal>27 and search_time<=0 else 6.7
		if range_to_goal<9 or search_time>0:
			search_time+=dt
			var phase=search_time*.39
			var radius=8.0+fmod(search_time*.71,49)
			goal=last_known_pos+Vector3(cos(phase)*radius,0,sin(phase)*radius)
			if search_time>90:
				search_time=0.0
	van.hold=0
	obstruct(dt,range_to_goal)
	if van.tire:desired*=.46
	if absf(dodge)>0:desired=minf(desired,8)
	var dir=flat(goal-van.p).normalized()
	var angle=wrapf(heading(dir)-van.yaw,-PI,PI)
	if absf(angle)>1.04:desired=minf(desired,6)
	if stuck>0:
		stuck-=dt
		desired=-5.0
		angle=-1.0 if dodge>=0 else 1.0
	else:angle+=dodge*1.37
	van.steer=move_toward(van.steer,clampf(angle,-.48,.48),dt*2.39)
	var rate=clampf(2.44-absf(van.speed)*.049,.77,2.38)
	van.yaw=wrapf(van.yaw+clampf(angle,-1,1)*rate*dt,-PI,PI)
	van.speed=move_toward(van.speed,desired,dt*(6.6 if desired>van.speed else 14.0))
	f=forward()
	var proposed=van.p+f*van.speed*dt
	var y=floor_at(proposed,1.49,4.0)
	var slope=y-van.p.y
	if slope>.62 or not game.ray(van.p+Vector3.UP*.88,proposed+Vector3.UP*.88+f*(2.14 if van.speed>=0 else -2.04),1).is_empty():
		van.speed=0
		if stuck<=0:stuck=1.67
	else:
		proposed.y=lerpf(van.p.y,y,minf(1,dt*19))
		van.p=proposed
		van.roll=fmod(van.roll+van.speed*dt/.387,TAU)
		if clock>seen_until.get("slope",0.0):
			var side=f.cross(Vector3.UP)
			van.pitch=clampf(atan2(floor_at(van.p+f*1.3)-floor_at(van.p-f*1.3),2.6),-.38,.38)
			van.bank=clampf(atan2(floor_at(van.p+side)-floor_at(van.p-side),2.0),-.27,.27)
			seen_until.slope=clock+.13

func alarm():
	if warning>=0 or air.size()>0:return
	warning=0.0
	stamp=game.hud.clock_string
	alert_id+=1
	next_attack=interval()
	game.signal_event("sms",[alert_id,stamp])

func launch(players):
	var id=choose(players)
	if id==0:return
	var p=players[id]
	var base=point(p)
	var dir=flat(-p.global_basis.z).normalized().rotated(Vector3.UP,randf_range(-.65,.65))
	if dir.is_zero_approx():dir=Vector3.FORWARD
	for i in randi_range(1,3):
		serial+=1
		var pos=base+dir.rotated(Vector3.UP,(i-1)*.43)*(173+i*24)+Vector3.UP*(56+i*8)
		air[serial]={"p":pos,"v":(base-pos).normalized()*27.0,"id":serial,"target":id,"goal":base,"age":0.0,"hp":42.0,"down":false}
	print("[NightChase] Flight ",air.size())

func tick_air(dt,players):
	if warning>=0:
		var old=warning
		warning+=dt
		if old<1.6 and warning>=1.6:game.signal_event("siren",[])
		if warning>=3.55:
			warning=-1.0
			launch(players)
	else:
		next_attack-=dt
		if next_attack<=0:alarm()
	for id in air.keys():
		var a=air[id]
		a.age+=dt
		if a.down:
			a.v.y-=18.0*dt
		else:
			if players.has(a.target) and a.age<14.0:
				var p=players[a.target]
				a.goal=point(p)+Vector3.UP*.43
			var dist=flat(a.goal-a.p).length()
			var aim=a.goal+Vector3.UP*minf(43.0,maxf(0,(dist-35.0)*.44))
			var speed=lerpf(28.0,45.0,clampf(a.age/6.0,0,1))
			a.v=a.v.lerp((aim-a.p).normalized()*speed,1.0-exp(-dt*(5 if dist>22 else 12)))
		var to=a.p+a.v*dt
		var hit=game.ray(a.p,to,1|16)
		if hit.size() or (not a.down and to.distance_to(a.goal)<1.25) or a.age>23.0:
			blast(hit.position if hit.size() else to)
			air.erase(id)
		else:a.p=to

func detach(car,at,strength):
	if not car.has_method("server_take_off"):return
	var buckets=[[],[],[]]
	var mounts=car.get("mounts")
	if not mounts is Array:return
	for i in mounts.size():
		var m=mounts[i]
		if not is_instance_valid(m) or not m.mounted or not m.removable or m.has_meta("engine"):continue
		var desc=(str(m.name)+" "+str(m.part_type)+" "+str(m.get_script().resource_path if m.get_script() else "")).to_lower()
		var kind=0 if "wheel" in desc or "kerek" in desc else (1 if "door" in desc or "opening" in desc or "ajto" in desc else 2)
		buckets[kind].append([i,m.global_position.distance_squared_to(at)])
	for items in buckets:
		items.sort_custom(func(a,b):return a[1]<b[1])
		for j in mini(items.size(),2 if strength>.81 else 1):
			var part=car.server_take_off(items[j][0],0,null)
			if part is RigidBody3D:
				var out=(part.global_position-at).normalized()+Vector3.UP*.76
				part.linear_velocity=car.linear_velocity+out*randf_range(4,10)*strength
				part.angular_velocity=Vector3(3.2,-4.4,1.9)
				part.sleeping=false
				print("[NightChase] Detached ",mounts[items[j][0]].name)

func blast(pos):
	game.signal_event("blast",[pos])
	var needs=game.world.get_node_or_null("Needs")
	var players=game.players()
	if needs and needs.has_method("hurt_peer"):
		for id in players:
			var d=game.absolute(players[id].global_position).distance_to(pos)
			if d<15.5:
				needs.hurt_peer(id,79.0*pow(1.0-d/15.5,1.42),"Взрыв дрона")
	for car in game.get_tree().get_nodes_in_group("vehicle"):
		if not car is RigidBody3D:continue
		var delta=game.absolute(car.global_position)-pos
		if delta.length()>=16.0:continue
		var force=1.0-delta.length()/16.0
		var push=(flat(delta).normalized()+Vector3.UP*.75).normalized()*force*18.0
		game.kick(car,push,Vector3(.48,.07,.63))
		if force>.35:detach(car,game.local(pos),force)

func hit(id,key,at,hits):
	if clock-last_hit.get(id,-1.0)<.034:return
	var p=game.players().get(id)
	if not p or not at.is_finite() or not is_finite(hits):return
	var origin=game.absolute(p.global_position)+Vector3.UP*1.48
	if origin.distance_to(at)>420 or game.ray(origin,at,1).size():return
	var damage=clampf(hits,.4,4)*25
	last_hit[id]=clock
	noise(id)
	if key.begins_with("air_"):
		var a=air.get(int(key.trim_prefix("air_")))
		if not a or a.down or a.p.distance_to(at)>8:return
		a.hp-=damage
		if a.hp<=0:
			a.down=true
			var side=a.v.cross(Vector3.UP).normalized()
			a.v=a.v*.36+Vector3.UP*2.0+side*19.0
		return
	if van.is_empty() or van.scene>0 or van.repair>0 or at.distance_to(van.p)>5:return
	if key.begins_with("wheel_"):
		var idx=int(key.trim_prefix("wheel_"))
		if idx<0 or idx>3:return
		van.tire=van.tire | (1<<idx)
		seen_until.tire=clock+16.0
	elif key.begins_with("crew_"):
		var idx=int(key.trim_prefix("crew_"))
		if idx<0 or idx>2:return
		van.crew[idx]=maxf(0,van.crew[idx]-damage)
	elif key!="body":return
	van.hp-=damage
	if van.hp<=0 or van.crew.min()<=0:
		cancel_hold()
		van.repair=22.0 if van.hp<=0 or van.crew[0]<=0 else 13.0

func tick(dt,players):
	clock+=dt
	night=game.day.is_night()
	if night and van.is_empty() and not players.is_empty():spawn(players)
	if not night and not van.is_empty() and van.scene==0:
		van={}
		contact=0
	if not van.is_empty():drive(dt,players)
	tick_air(dt,players)

func snapshot():
	var fleet=[]
	for a in air.values():fleet.append([a.id,a.p,a.v,a.down])
	return [clock,van,fleet,alert_id,stamp,warning]

