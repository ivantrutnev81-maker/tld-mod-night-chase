extends "res://mods/night_chase_mod/patrol.gd"

var air={}
var queue=[]
var history=[]
var next_attack=0.0
var warning=-1.0
var alert_id=0
var stamp=""

func setup(controller):
	game=controller
	next_attack=interval()

func interval():
	var low=clampf(float(game.config.attack_min_seconds),8,86400)
	return randf_range(low,clampf(float(game.config.attack_max_seconds),low,86400))

func alarm():
	if warning>=0 or air.size() or queue.size():return
	warning=0.0
	stamp=game.hud.clock_string
	alert_id+=1
	next_attack=interval()
	history.append([alert_id,stamp])
	if history.size()>16:history.pop_front()
	game.signal_event("sms",[alert_id,stamp])

func launch(players):
	var id=choose(players)
	if id==0:return
	var center=point(players[id])
	var count=randi_range(2,5)
	var near=randi_range(0,count-1) if randf()<.18 else -1
	var when=clock
	var bearing=randf_range(-PI,PI)
	for i in count:
		var dir=Vector3.FORWARD.rotated(Vector3.UP,bearing+i*2.39996+randf_range(-.32,.32))
		var radius=randf_range(12.0,34.9) if i==near else randf_range(35.0,140.0)
		var goal=center+dir*radius
		goal.y=floor_at(goal,24,64)+.25
		var flyby=i!=near and randf()<.34
		var inbound=dir.rotated(Vector3.UP,randf_range(-1.3,1.3))
		var start=goal-inbound*randf_range(185.0,260.0)+Vector3.UP*randf_range(46,78)
		if flyby:goal.y=start.y+randf_range(-9,8)
		serial+=1
		queue.append({"id":serial,"p":start,"goal":goal,"v":(goal-start).normalized()*randf_range(32,40),
			"flyby":flyby,"when":when,"age":0.0,"hp":42.0,"down":false})
		when+=randf_range(3,6)

func tick_air(dt,players):
	if warning>=0:
		var old=warning
		warning+=dt
		if old<1.6 and warning>=1.6:game.signal_event("siren",[])
		if warning>=3.55:
			warning=-1.0
			launch(players)
	elif queue.is_empty() and air.is_empty():
		next_attack-=dt
		if next_attack<=0 and not players.is_empty():alarm()
	while queue.size() and clock>=queue[0].when:
		var next=queue.pop_front()
		air[next.id]=next
	for id in air.keys():
		var a=air[id]
		a.age+=dt
		if a.down:a.v.y-=18.0*dt
		elif not a.flyby:
			# Ballistic scenery in the game. Goal is written once, at the alert.
			var dist=flat(a.goal-a.p).length()
			var level=a.goal+Vector3.UP*minf(43.0,maxf(0,(dist-39.0)*.59))
			a.v=a.v.lerp((level-a.p).normalized()*39.0,1.0-exp(-dt*(6 if dist>22 else 17)))
		var to=a.p+a.v*dt
		var hit=game.ray(a.p,to,19)
		if hit.size() or (not a.down and not a.flyby and to.distance_to(a.goal)<1.17):
			blast(hit.position if hit.size() else to)
			air.erase(id)
		elif a.age>19 or (a.flyby and not a.down and a.age>14):air.erase(id)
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
				needs.hurt_peer(id,129.0*pow(1.0-d/15.5,1.68),"Взрыв дрона")
	for car in game.get_tree().get_nodes_in_group("vehicle"):
		if not car is RigidBody3D:continue
		var delta=game.absolute(car.global_position)-pos
		if delta.length()>=16.0:continue
		var force=1.0-delta.length()/16.0
		var push=(flat(delta).normalized()+Vector3.UP*.75).normalized()*force*18.0
		game.kick(car,push,Vector3(.48,.07,.63))
		if force>.35 and not car.has_meta("svo_patrol"):detach(car,game.local(pos),force)
	if van.size() and not van.free:
		van.hp=maxf(0,van.hp-310*clampf(1.0-van.p.distance_to(pos)/13.0,0,1))
		for i in 3:
			var n=van.crew[i]
			var d=(n.p if n.state=="ON_FOOT" else van.p).distance_to(pos)
			if d<11:damage(i,138*(1.0-d/11))

func hit(id,key,at,hits):
	if clock-last_hit.get(id,-1.0)<.034:return
	var p=game.players().get(id)
	if not p or not at.is_finite() or not is_finite(hits):return
	var origin=game.absolute(p.global_position)+Vector3.UP*(.08 if game.vehicle(p) else 1.48)
	if origin.distance_to(at)>420 or game.ray(origin,at,1).size():return
	var power=clampf(hits,.4,4)*25
	last_hit[id]=clock
	noise(id)
	if key.begins_with("air_"):
		var a=air.get(int(key.trim_prefix("air_")))
		if not a or a.down or a.p.distance_to(at)>8:return
		a.hp-=power
		if a.hp<=0:
			a.down=true
			var side=a.v.cross(Vector3.UP).normalized()
			a.v=a.v*.36+Vector3.UP*2.0+side*19.0
		return
	if van.is_empty() or van.free:return
	if key.begins_with("crew_"):
		var fields=key.split("_")
		if fields.size()!=3 or not fields[1].is_valid_int() or not fields[2] in ["head","torso"]:return
		var idx=int(fields[1])
		if idx<0 or idx>2:return
		var collider=game.fx.hitbox(van.id,idx,key)
		if not is_instance_valid(collider) or game.absolute(collider.global_position).distance_to(at)>(1.95 if game.online() else .72):return
		damage(idx,power*(3.25 if fields[2]=="head" else 1))
		return
	if at.distance_to(van.p)>4:return
	if key.begins_with("wheel_"):
		var idx=int(key.trim_prefix("wheel_"))
		if idx<0 or idx>3:return
		if game.absolute(unit.wheels[idx].global_position).distance_to(at)>1.95:return
		van.tire=van.tire | (1<<idx)
		unit.wheels[idx].tyre_wear=1.0
		unit.grip=maxf(.53,unit.grip-.12)
	elif key!="body":return
	van.hp=maxf(0,van.hp-power)

func tick(dt,players):
	clock+=dt
	tick_patrol(dt,players)
	tick_air(dt,players)

func snapshot():
	var fleet=[]
	for a in air.values():fleet.append([a.id,a.p,a.v,a.down,a.goal,a.flyby,a.age,a.hp])
	var migration=[serial,queue,next_attack,route,waypoint,last_known_pos,last_motion,alert_until,search_start,switcher,driver_lost,flank,deployed]
	return [clock,van,fleet,alert_id,stamp,warning,parked,history,migration]

func promote(frame,old_id):
	if frame.size()!=9:return
	clock=frame[0]
	van=frame[1]
	air.clear()
	for a in frame[2]:
		air[a[0]]={"id":a[0],"p":a[1],"v":a[2],"down":a[3],"goal":a[4],"flyby":a[5],"age":a[6],"hp":a[7]}
	alert_id=frame[3]
	stamp=frame[4]
	warning=frame[5]
	parked=frame[6]
	history=frame[7]
	var m=frame[8]
	serial=m[0]
	queue=m[1]
	next_attack=m[2]
	route=m[3]
	waypoint=m[4]
	last_known_pos=m[5]
	last_motion=m[6]
	alert_until=m[7]
	search_start=m[8]
	switcher=m[9]
	driver_lost=m[10]
	flank=m[11]
	deployed=m[12]
	last_seen=clock
	for v in parked+[van]:
		if not v.size():continue
		var b=game.fx.ensure_unit(v)
		b.replica=false
		b.set_remote(false)
		b.freeze=false
		b.linear_velocity=v.vel
		b.physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_INHERIT
		b.sleeping=false
		if b.seat_of(game.player)<0:
			for i in 4:
				if v.seats[i]==old_id and b.occupants[i]==null:
					b.server_set_seat(game.player,i)
	if van.size():
		unit=game.fx.units[van.id]
		if van.target==old_id:
			van.target=1
			if van.mode=="UNSEAT":wait_exit=clock+4
		elif van.mode in ["DETAIN","UNSEAT","ON_FOOT_CHASE","BLOCK_AND_DEPLOY"]:recall()
		elif van.mode in ["TACTICAL_PURSUIT","CUTOFF"]:investigate(0,last_known_pos)
	print("[SVO] Authority inherited #",serial," crew ",van.get("driver",-1))

