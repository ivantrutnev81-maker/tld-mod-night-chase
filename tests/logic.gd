extends SceneTree
# Controlled fixtures for LOS, steering, loss of contact and motor damage.
class Car:
	extends Node3D
	var lights_on=false
	var engine_on=false
	var linear_velocity=Vector3.ZERO
class Fixture:
	extends Node
	var config={"attack_min_seconds":100,"attack_max_seconds":100,"van_speed":36,"detain_seconds":4.5}
	var car
	var blocked=false
	var kicks=0
	var events=[]
	func absolute(p):return p
	func local(p):return p
	func vehicle(_p):return car
	func ray(a,b,_mask):
		if blocked:return {"position":a.lerp(b,.5)}
		return {}
	func kick(_car,_force,_offset):kicks+=1
	func signal_event(kind,_data):events.append(kind)

var fails=0
func check(ok,msg):
	if not ok:fails+=1
	print("PASS " if ok else "FAIL ",msg)
func _initialize():
	call_deferred("go")
func go():
	var game=Fixture.new()
	root.add_child(game)
	game.car=Car.new()
	game.add_child(game.car)
	var p=CharacterBody3D.new()
	game.add_child(p)
	var a=load("res://mods/night_chase_mod/simulation.gd").new()
	a.setup(game)
	var players={1:p}
	a.spawn(players,100)
	var v=a.van
	v.p=Vector3.ZERO
	v.yaw=0
	game.car.position=Vector3(0,0,-141)
	game.car.lights_on=true
	a.scan(players)
	check(a.contact==1,"visible headlights at 141 m")
	game.car.lights_on=false
	game.car.position=Vector3(50,0,-71)
	a.scan(players)
	check(a.contact==0 and a.last_known_pos==Vector3(0,0,-141),"last seen point retained")
	a.drive(.1,players)
	check(v.mode=="SEARCH","search")
	game.car.engine_on=true
	a.scan(players)
	check(a.contact==1,"engine sound")
	game.car.engine_on=false
	game.blocked=true
	game.car.position=Vector3(1,0,-6)
	a.scan(players)
	check(a.contact==0,"wall blocks sight")
	a.noise(1)
	a.scan(players)
	check(a.contact==1,"distant shot")
	game.blocked=false
	v.p=Vector3.ZERO
	v.yaw=0.0
	game.car.position=Vector3(9,0,-1)
	game.car.linear_velocity=Vector3(0,0,-15)
	a.scan(players)
	a.drive(.01,players)
	check(v.mode=="CUTOFF","parallel cutoff")
	game.car.position=Vector3(0,0,-3.6)
	a.scan(players)
	a.drive(.01,players)
	check(v.mode=="RAM" and game.kicks==1,"ram impulse")
	game.car.linear_velocity=Vector3.ZERO
	a.scan(players)
	a.drive(.3,players)
	check(v.hold>0,"detain advances")
	game.car.linear_velocity=Vector3(0,0,-10)
	a.drive(.1,players)
	check(v.hold==0 and v.mode=="RAM","accelerating resets detention")
	v.repair=1
	v.tire=1
	v.crew[0]=0
	a.drive(1.1,players)
	check(v.hp==360.0 and v.crew.min()>0 and v.tire==0,"recovery")
	game.free()
	quit(fails)

