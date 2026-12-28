extends Node
func _ready():
	process_mode=PROCESS_MODE_ALWAYS
	run.call_deferred()

func run():
	var good=false
	for i in 720:
		await get_tree().physics_frame
		var g=get_node_or_null("/root/NightChase")
		if g and g.sim and g.fx and is_instance_valid(g.player):
			if i==60 or i%120==0:
				print("[SV] setup ",[g.rig,g.human,g.needs,g.player.global_position,g.origin,g.home,g.day.hour(),g.config])
				g.day.minutes=21.4
				g.sim.alarm()
			if i>220 and g.sim.van.size():
				print("[SV] patrol ",g.sim.van.p," ",g.sim.van.speed," ",g.sim.van.mode," ",g.fx.van.freeze)
				print("[SV] head ",g.fx.groups[g.sim.van.id].crew[0].skull.position)
				good=true
				break
	print("[SV] DONE ",good)
	get_tree().quit(0 if good else 1)
