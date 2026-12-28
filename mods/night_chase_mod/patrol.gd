extends RefCounted
## Only the authority advances the patrol. Never store local map coordinates in frames.
var game
var van={}
var unit
var parked=[]
var clock=0.0
var serial=0
var night=false
var deployed=false
var route=[]
var waypoint=0
var last_known_pos=Vector3.ZERO
var last_motion=Vector3.ZERO
var last_seen=-100.0
var alert_until=0.0
var next_scan=0.0
var next_spawn=0.0
var direct=false
var cool={}
var last_hit={}
var last_noise={}
var prior_velocity={}
var reverse_t=0.0
var reverse_dir=1.0
var stuck=0.0
var flank=1.0
var deploy_t=0.0
var wait_exit=0.0
var grabber=-1
var next_fan=0.0
var clearance=100.0
var dodge=0.0
var last_steer=0.0
var driver_lost=0.0
var switcher=-1
var search_start=0.0
var clear_until=0.0
var dropping=false
const ROLES=["Driver","Officer_1","Officer_2"]
const FOOT_SPEED=6.05
const FAN=[-1.09,-.59,-.20,0.0,.20,.59,1.09]

func flat(p:Vector3)->Vector3:
	return Vector3(p.x,0,p.z)

func heading(v:Vector3)->float:
	return atan2(-v.x,-v.z)

func forward()->Vector3:
	return flat(-unit.global_basis.z).normalized()

func point(p):
	var car=game.vehicle(p)
	return game.absolute(car.global_position if car else p.global_position)

func velocity(p):
	var car=game.vehicle(p)
	return car.linear_velocity if car else p.velocity

func floor_at(pos:Vector3,above=2.7,below=9.0):
	var hit=game.ray(pos+Vector3.UP*above,pos-Vector3.UP*below,1)
	if hit.size():return hit.position.y
	var terrain=game.world.get("terrain")
	if is_instance_valid(terrain) and terrain.has_method("height_at"):
		var h=terrain.height_at(game.local(pos))
		if is_finite(h):return h+game.origin.y
	return pos.y

func choose(players):
	var pool=players.keys().filter(func(k):return cool.get(k,0.0)<=clock)
	return pool.pick_random() if pool.size() else 0

func room(pos,rot):
	var q=PhysicsShapeQueryParameters3D.new()
	q.shape=BoxShape3D.new()
	q.shape.size=Vector3(2.31,1.98,4.96)
	q.collision_mask=19
	q.transform=Transform3D(rot,game.local(pos)+Vector3.UP*1.25)
	return game.world.get_world_3d().direct_space_state.intersect_shape(q,1).is_empty()

func spawn(players,distance=0.0):
	if not game.server() or (van.size() and (van.scene>0 or van.mode=="UNSEAT")):return false
	var id=choose(players)
	if id==0:return false
	var p=players[id]
	var base=point(p)
	var dir=flat(-p.global_basis.z).normalized()
	if dir.is_zero_approx():dir=Vector3.FORWARD
	var course=dir
	var pos=base
	var valid=false
	for i in 18:
		var angle=0.0 if i==0 else .65*ceilf(i*.5)*(-1 if i%2 else 1)
		course=dir.rotated(Vector3.UP,angle)
		pos=base+course*(distance if distance>0 else randf_range(155,236))
		pos.y=floor_at(pos,18.0,45.0)+.16
		var lateral=course.cross(Vector3.UP)
		if absf(floor_at(pos+lateral*1.24)-floor_at(pos-lateral*1.24))>.76:continue
		if absf(floor_at(pos+course*2)-floor_at(pos-course*2))>1.3:continue
		if room(pos,Basis(Vector3.UP,heading(-course))):
			valid=true
			break
	if not valid:
		next_spawn=clock+2.5
		return false
	if van.size():retire()
	serial+=1
	deployed=true
	flank=[-1.0,1.0].pick_random()
	var right=course.cross(Vector3.UP)*flank
	# This route is frozen at spawn. From now on only sensor samples change pursuit goals.
	route=[base-course*82.0+right*8,base-course*125+right*75,base+course*123+right*121,pos]
	waypoint=0
	direct=false
	reverse_t=0
	stuck=0
	deploy_t=0
	wait_exit=0
	switcher=-1
	grabber=-1
	next_fan=0
	next_scan=0
	van={"id":serial,"p":pos,"q":Quaternion(Vector3.UP,heading(-course)),"vel":Vector3.ZERO,
		"speed":0.0,"steer":0.0,"wheels":[],"doors":[0.0,0.0,0.0],"seats":[0,0,0,0],
		"hp":475.0,"tire":0,"crew":[],"driver":0,"mode":"PATROL","target":0,"lamps":true,
		"hold":0.0,"scene":0.0,"grab":Vector3.ZERO,"sweep":0.0,"free":false,"engine":true}
	for i in 3:
		van.crew.append({"role":ROLES[i],"hp":100.0,"state":"ALIVE","seat":0 if i==0 else i+1,
			"blend":0.0,"p":pos,"yaw":0.0,"normal":Vector3.UP,"pace":0.0,"touch":false,
			"step":0.0,"gate":0,"side":1 if i==1 else -1,"fallen":false,"death":0.0,"avoid":0,"bias":1 if i==1 else -1})
	unit=game.fx.ensure_unit(van)
	game.send_t=0.0
	print("[SVO] Patrol #",serial," at ",pos," range ",snappedf(pos.distance_to(base),.01))
	return true

func retire():
	if van.free:
		parked.append(van)
		if unit.has_meta("keep_physics"):unit.remove_meta("keep_physics")
		if unit.is_in_group("terrain_anchor"):unit.remove_from_group("terrain_anchor")
	else:game.fx.discard(van.id)
	van={}
	unit=null

func capture_body(v,b):
	v.p=game.absolute(b.global_position)
	v.q=b.global_basis.orthonormalized().get_rotation_quaternion()
	v.vel=b.linear_velocity
	v.speed=b.forward_speed()
	v.steer=b.steer
	v.wheels.clear()
	for w in b.wheels:v.wheels.append(Vector2(w.spin,w.distance))
	for i in 3:v.doors[i]=b.openings[i].amount
	for i in 4:v.seats[i]=game.peer_for(b.occupants[i])
	v.lamps=b.lights_on
	v.engine=is_instance_valid(b.driver()) if v.free else (v.driver>=0 and v.hp>0)

func investigate(id,pos):
	if van.is_empty() or van.free:return
	if van.mode not in ["PATROL","INVESTIGATE","TACTICAL_PURSUIT","CUTOFF"]:return
	if van.mode!="INVESTIGATE":search_start=clock
	van.mode="INVESTIGATE"
	van.target=id
	last_known_pos=pos
	direct=false
	alert_until=clock+25.0

func noise(id,radius=150.0):
	if van.is_empty() or van.free or cool.get(id,0.0)>clock:return
	var p=game.players().get(id)
	if not p or clock-last_noise.get(id,-5.0)<.24:return
	var x=point(p)
	if van.p.distance_to(x)>radius or (direct and clock-last_seen<.21):return
	last_noise[id]=clock
	investigate(id,x)

func sees(p):
	var car=game.vehicle(p)
	var to=point(p)+Vector3.UP*(1.12 if car else 1.28)
	var eye=van.p+unit.global_basis*Vector3(0,1.57,-1.85)
	var delta=to-eye
	var reach=(145.0 if car.lights_on else 21.0) if car else 64.0
	if delta.length()>reach:return false
	var gaze=forward().rotated(Vector3.UP,van.sweep)
	if flat(delta).normalized().dot(gaze)<.8660254:return false
	var hit=game.ray(eye,to,19,[unit.get_rid()])
	return hit.is_empty() or (car!=null and hit.collider==car)

func scan(players):
	if clock<next_scan:return
	next_scan=clock+.12
	var found=0
	var best=INF
	for id in players:
		if cool.get(id,0.0)>clock:continue
		var p=players[id]
		var car=game.vehicle(p)
		var dist=point(p).distance_to(van.p)
		if car:
			var dv=car.linear_velocity.distance_to(prior_velocity.get(id,car.linear_velocity))
			prior_velocity[id]=car.linear_velocity
			var rpm=car.get("rpm")
			var motor=car.get_node_or_null("Engine")
			if rpm==null and motor:rpm=motor.get("rpm")
			var loud=absf(car.throttle_input)>.6 or absf(car.gas_pedal)>.63 or (rpm!=null and absf(rpm)>2300)
			if dv>5.6:noise(id,78.0)
			elif loud and car.get("engine_on")!=false:noise(id,45.0)
		if dist<best and sees(p):
			best=dist
			found=id
	if found:
		direct=true
		last_known_pos=point(players[found])
		last_motion=flat(velocity(players[found]))
		last_seen=clock
		van.target=found
		van.mode="TACTICAL_PURSUIT"
	elif direct:
		investigate(van.target,last_known_pos)

func fan(speed):
	if next_fan>clock:return
	next_fan=clock+.066
	var f=forward()
	var side=f.cross(Vector3.UP)
	var sight=clampf(6.6+speed*speed*.061+speed*.28,7.0,56.0)
	var open_l=0.0
	var open_r=0.0
	clearance=INF
	for a in FAN:
		var dir=f.rotated(Vector3.UP,a)
		var start=van.p+Vector3.UP*.78+f*1.78-side*signf(a)*.84
		var length=sight*lerpf(1.0,.37,absf(a))
		var hit=game.ray(start,start+dir*length,19,[unit.get_rid()])
		var d=length if hit.is_empty() else start.distance_to(hit.position)
		if a>0:open_l+=d/length
		if a<0:open_r+=d/length
		if absf(a)<.3 and hit.size():clearance=minf(clearance,d)
	dodge=0.0
	if clearance<sight:
		var turn=signf(open_l-open_r) if absf(open_l-open_r)>.12 else flank
		dodge=turn*clampf(1.25-clearance/sight,.31,1.0)
	elif absf(open_l-open_r)>1.05:dodge=.37*signf(open_l-open_r)

func drive_to(goal,wanted,dt):
	var f=forward()
	var speed=absf(van.speed)
	var diff=flat(goal-van.p).normalized()
	var curve=f.signed_angle_to(diff,Vector3.UP)
	fan(speed)
	if speed<.53 and wanted>2.0 and reverse_t<=0 and not unit.freeze:stuck+=dt
	else:stuck=0
	if (unit.impact or stuck>2.5) and reverse_t<=0 and clear_until<=clock:
		reverse_t=1.69
		reverse_dir=-signf(dodge) if dodge!=0 else -flank
		stuck=0
	unit.impact=false
	if reverse_t>0:
		var start=van.p+Vector3.UP*.83-f*1.83
		var blocked=game.ray(start,start-f*3.35,19,[unit.get_rid()]).size()>0
		if van.speed>.58:
			unit.auto_drive(0,1,reverse_dir)
			return
		reverse_t-=dt
		unit.auto_drive(-.65 if not blocked and speed<5.4 else 0,1 if blocked or reverse_t<.28 else 0,reverse_dir)
		if reverse_t<=0:clear_until=clock+1.5
		return
	var steer=clampf(curve*1.49,-1,1)
	if dodge!=0:steer=lerpf(steer,signf(dodge),absf(dodge))
	if clear_until>clock:steer=-reverse_dir
	last_steer=move_toward(last_steer,steer,dt*3.65)
	wanted=minf(wanted,lerpf(30.0,5.3,clampf(absf(curve)/1.2,0,1)))
	if clearance<INF:wanted=minf(wanted,sqrt(maxf(0,clearance-1.6)*11.0))
	var capacity=clampf(van.hp/475,.33,1.0)
	wanted=minf(wanted,float(game.config.van_speed)*capacity)
	var gas=clampf((wanted-van.speed)*.26,0,1)
	var brake=clampf((van.speed-wanted)*.27,0,1)
	if wanted<.25:
		gas=0
		brake=1
	unit.auto_drive(gas,brake,last_steer)

func navigate(dt,players):
	scan(players)
	van.sweep=0.0
	if van.mode=="INVESTIGATE":
		if clock<alert_until:
			var elapsed=clock-search_start
			var goal=last_known_pos
			if flat(goal-van.p).length()<20 or elapsed>10:
				goal+=Vector3(cos(elapsed*.49)*13,0,sin(elapsed*.93)*9)
				van.sweep=.61*sin(elapsed*1.56)
			drive_to(goal,7.9,dt)
			return
		van.target=0
		van.mode="PATROL"
	if van.mode=="PATROL":
		if flat(route[waypoint]-van.p).length()<10:waypoint=(waypoint+1)%route.size()
		drive_to(route[waypoint],12.8,dt)
		return
	var speed=last_motion.length()
	var dist=flat(last_known_pos-van.p).length()
	var axis=last_motion.normalized() if speed>1.0 else forward()
	var side=axis.cross(Vector3.UP)*flank
	var ahead=flat(van.p-last_known_pos).dot(axis)
	if speed<4 and dist<12 and van.crew.any(func(n):return n.state=="ALIVE" and n.seat!=0):
		van.mode="BLOCK_AND_DEPLOY"
		deploy_t=0
		unit.auto_drive(0,1,flank*.87)
		return
	var lead=clampf(dist/maxf(12,speed+10),.41,2.1)
	var intercept_point=last_known_pos+last_motion*lead+side*4.4
	var desired=minf(30.0,speed+clampf(dist*.39,4.0,15.0))
	if speed<4:
		desired=minf(desired,sqrt(maxf(0,dist-6.6)*11.0))
		intercept_point=last_known_pos+side*3.35
	elif dist<23.0 and ahead> -9.0:
		van.mode="CUTOFF"
		intercept_point=last_known_pos+axis*(10.0+speed*.84)+side*(.66 if ahead>5.0 else 3.75)
		if ahead>5.2:desired=maxf(3.2,speed*.73)
	if dist<5.9:desired=0
	drive_to(intercept_point,desired,dt)

func damage(i,amount):
	var n=van.crew[i]
	if n.state=="DEAD":return
	n.hp=maxf(0,n.hp-amount)
	if n.hp>0:return
	n.fallen=n.state=="ON_FOOT"
	n.state="DEAD"
	n.death=clock
	n.touch=false
	if i==switcher:switcher=-1
	if i==grabber:
		van.hold=0.0
		grabber=-1
	if i==van.driver:
		van.driver=-1
		driver_lost=clock
		unit.auto_drive(0,.15,.086*flank)
	if van.crew.all(func(c):return c.state=="DEAD"):
		if van.scene>0 or van.mode=="UNSEAT":game.signal_event("release",[van.target])
		van.free=true
		van.target=0
		van.scene=0
		van.hold=0
		van.mode="ABANDONED"
		unit.auto_drive(0,1,0)
		unit.reclaimed=true
		unit.set_lights(false)
	game.send_t=0

func replace_driver(dt):
	if van.driver>=0:return false
	if absf(van.speed)>.065 or flat(van.vel).length()>.11:
		unit.auto_drive(0,clampf(.17+(clock-driver_lost)*.19,.17,1),flank*.086)
		return true
	unit.auto_drive(0,1,0)
	if switcher<0:
		for i in [1,2]:
			var n=van.crew[i]
			if n.state!="ALIVE":continue
			n.state="SWITCHING_SEAT"
			n.blend=0.0
			switcher=i
			break
	if switcher>=0:
		var n=van.crew[switcher]
		n.blend=minf(1.0,n.blend+dt/5.0)
		if n.blend>=1.0:
			n.state="ALIVE"
			n.seat=0
			van.driver=switcher
			switcher=-1
			reverse_t=0.0
			unit.impact=false
			direct=false
			investigate(van.target,last_known_pos)
	return true

func exit_at(i):
	var out=van.p+unit.global_basis*Vector3(.442 if i==1 else -.442,0,3.97)
	out.y=floor_at(out)
	return out

func walk(n,goal,dt,limit=FOOT_SPEED):
	var delta=flat(goal-n.p)
	var dist=delta.length()
	n.pace=0.0
	if dist<.15:return
	var dir=delta.normalized()
	var best=-INF
	var travel=Vector3.ZERO
	var center=n.p+Vector3.UP*.86
	var step=minf(dist,dt*limit)
	for turn in [0,.49,-.49,1.05,-1.05,1.52,-1.52,2.13,-2.13,PI]:
		var aim=dir.rotated(Vector3.UP,turn*n.bias)
		var across=aim.cross(Vector3.UP)*.226
		var free=2.15
		for off in [Vector3.ZERO,across,-across]:
			var r=game.ray(center+off,center+off+aim*free,19)
			if r.size():free=minf(free,r.position.distance_to(center+off))
		if free<step+.34:continue
		var score=cos(turn)+free*.42
		if n.avoid>clock and turn<0:score-=.76
		if score>best:
			best=score
			travel=aim
		if turn==0 and free>=minf(2.15,dist+.31):break
	if travel.is_zero_approx():return
	if travel.dot(dir)<.86 and clock>=n.avoid:
		n.bias=1 if dir.signed_angle_to(travel,Vector3.UP)>0 else -1
		n.avoid=clock+.86
	var to=n.p+travel*step
	var ground=game.ray(to+Vector3.UP*.46,to-Vector3.UP*1.34,1)
	if not ground.size() or ground.normal.y<.59:return
	n.p=ground.position
	n.normal=n.normal.lerp(ground.normal,1-exp(-dt*12.0)).normalized()
	n.yaw=lerp_angle(n.yaw,heading(travel),1-exp(-dt*14))
	n.pace=step/dt

# Rear leaves project ~0.82 m beyond the bumper. Clear their swept area
# before crossing the body. The two officers take opposite sides.
func via_gate(n,goal,dt,back):
	var side=n.side
	var rear=van.p+unit.global_basis*Vector3(2.37*side,0,3.94)
	var nose=van.p+unit.global_basis*Vector3(2.37*side,0,-2.62)
	if n.gate<=0:return false
	var corner=rear if ((n.gate==2)!=back) else nose
	if flat(n.p-corner).length()<.47:
		n.gate-=1
		return true
	var chest=n.p+Vector3.UP*.87
	if not back and n.gate==1 and game.ray(chest,goal+Vector3.UP*.89,19).is_empty():
		n.gate=0
		return false
	walk(n,corner,dt)
	return true

func deploy(dt,players):
	unit.auto_drive(0,1,.68*flank)
	if flat(van.vel).length()>.5:return
	if not players.has(van.target) or van.p.distance_to(last_known_pos)>15.0:
		recall()
		return
	unit.set_hatches(true)
	deploy_t+=dt
	if minf(van.doors[0],van.doors[1])<.88:return
	var anyone=false
	for i in [1,2]:
		var n=van.crew[i]
		if n.state!="ALIVE" or i==van.driver:continue
		var goal=exit_at(i)
		var rear=van.p+unit.global_basis*Vector3(0,1,2.29)
		if game.ray(rear,goal+Vector3.UP*.94,19,[unit.get_rid()]).size():continue
		n.p=goal
		n.gate=2 if unit.to_local(game.local(last_known_pos)).z<3.36 else 0
		n.step=0.0
		n.state="ON_FOOT"
		n.yaw=heading(-forward())
		anyone=true
	if anyone:
		van.mode="ON_FOOT_CHASE"
		direct=false
		last_seen=clock
	elif deploy_t>3:
		recall()
		reverse_t=1.6

func recall():
	for n in van.crew:
		if n.state!="ON_FOOT":continue
		var rel=unit.to_local(game.local(n.p))
		n.side=1 if rel.x>=0 else -1
		n.gate=2 if rel.z< -2.34 else (1 if rel.z<3.46 else 0)
	van.mode="RETURN"
	van.hold=0.0
	van.scene=0.0
	grabber=-1
	direct=false

func board(dt):
	unit.auto_drive(0,1,0)
	var outside=false
	for i in [1,2]:
		var n=van.crew[i]
		if n.state!="ON_FOOT":continue
		outside=true
		n.touch=false
		var goal=exit_at(i)
		if via_gate(n,goal,dt,true):continue
		if n.p.distance_to(goal)>.41:walk(n,goal,dt)
		else:
			n.pace=0.0
			n.step=maxf(0,n.step-dt*1.17)
			if n.step<=0:n.state="ALIVE"
	if outside:return
	unit.set_hatches(false)
	if van.doors.max()>.05:return
	van.mode="INVESTIGATE"
	search_start=clock
	alert_until=clock+25
	next_scan=0.0

func chase_foot(dt,players):
	unit.auto_drive(0,1,0)
	var p=players.get(van.target)
	if not p or not van.crew.any(func(n):return n.state=="ON_FOOT"):
		recall()
		return
	var car=game.vehicle(p)
	var to=game.absolute(p.global_position)
	var person=to if not car else point(p)
	var sight=person+Vector3.UP*1.18
	var exists=false
	for n in van.crew:
		if n.state!="ON_FOOT":continue
		var obstacle=game.ray(n.p+Vector3.UP*1.587,sight,19)
		if obstacle.size() and (car==null or obstacle.collider!=car):continue
		exists=true
		last_known_pos=person
		last_seen=clock
		break
	if flat(van.p-last_known_pos).length()>28.0 or clock-last_seen>5.0:
		recall()
		return
	var nearest=-1
	var distance=2.2
	for i in [1,2]:
		var n=van.crew[i]
		if n.state!="ON_FOOT":continue
		n.touch=false
		if n.step<1.0:
			n.step=minf(1.0,n.step+dt*1.19)
			continue
		var side=1 if i==1 else -1
		var goal=last_known_pos+forward().cross(Vector3.UP)*side*.69
		if car and exists:
			var seat_offset=car.to_local(p.global_position)
			var sign_x=-1.0 if seat_offset.x<=0 else 1.0
			goal=game.absolute(car.to_global(Vector3(sign_x*1.52,0,seat_offset.z+side*.57)))
		if via_gate(n,goal,dt,false):continue
		walk(n,goal,dt)
		var d=flat(n.p-to).length()
		if not exists or d>=2.2 or absf(to.y-n.p.y)>2.35 or flat(velocity(p)).length()>=4.0:continue
		var hit=game.ray(n.p+Vector3.UP*1.32,to+Vector3.UP*(.03 if car else 1.1),19)
		if hit.size() and (not car or hit.collider!=car):continue
		n.touch=true
		n.yaw=heading(flat(to-n.p))
		if i==grabber or (nearest!=grabber and d<distance) or nearest<0:
			distance=d
			nearest=i
	if nearest!=grabber or nearest<0:van.hold=0
	grabber=nearest
	if nearest<0:return
	van.hold+=dt
	if van.hold<game.config.detain_seconds:return
	van.hold=0
	van.mode="UNSEAT"
	wait_exit=clock+4.0
	van.grab=game.safe_exit(p,van.p)
	if not van.grab.is_finite():
		recall()
		return
	if car:car.server_set_seat(p,-1)
	game.signal_event("capture",[van.target,van.grab,van.id])

func confirm_exit(id,where,serial_id):
	if van.is_empty() or van.mode!="UNSEAT" or van.target!=id or van.id!=serial_id:return
	var p=game.players().get(id)
	if not p or game.vehicle(p) or not where.is_finite() or where.distance_to(van.grab)>4.1:return
	van.grab=where
	van.mode="DETAIN"
	van.scene=.001
	game.send_t=0

func detain(dt,players):
	unit.auto_drive(0,1,0)
	if van.mode=="UNSEAT":
		if clock>wait_exit or not players.has(van.target):
			game.signal_event("release",[van.target])
			recall()
		return
	if not players.has(van.target):
		recall()
		return
	van.scene+=dt
	var along=flat(van.p-van.grab).normalized()
	var side=along.cross(Vector3.UP)
	for i in [1,2]:
		var n=van.crew[i]
		if n.state!="ON_FOOT":continue
		var aim=van.grab+side*(.66 if i==1 else -.66)
		walk(n,aim,dt,3.8)
		n.yaw=heading(flat(van.grab-n.p))
		n.touch=n.p.distance_to(van.grab)<1.36
	if van.scene>=3.0:
		var id=van.target
		cool[id]=clock+36.0
		game.signal_event("loss",[id,"arrest"])
		recall()

func tick_patrol(dt,players):
	night=game.day.is_night()
	for v in parked:
		var b=game.fx.units.get(v.id)
		if is_instance_valid(b):capture_body(v,b)
	if not night:
		deployed=false
		if van.size() and van.mode not in ["UNSEAT","DETAIN"]:
			retire()
			return
	if night and not deployed and van.is_empty() and clock>=next_spawn and not players.is_empty():spawn(players)
	if van.is_empty():return
	capture_body(van,unit)
	if van.free:return
	if van.mode in ["DETAIN","UNSEAT"]:
		detain(dt,players)
		return
	if van.mode=="RETURN":
		board(dt)
		return
	if van.mode=="ON_FOOT_CHASE":
		chase_foot(dt,players)
		return
	if replace_driver(dt):return
	if van.mode=="BLOCK_AND_DEPLOY":
		deploy(dt,players)
		return
	if van.hp<=0:
		unit.auto_drive(0,1,0)
		scan(players)
		if direct and van.p.distance_to(last_known_pos)<12:van.mode="BLOCK_AND_DEPLOY"
		return
	navigate(dt,players)
