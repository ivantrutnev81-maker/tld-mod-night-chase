extends Node
const MODE="TESTMODE"
func _ready():
	process_mode=PROCESS_MODE_ALWAYS
	run.call_deferred()
func wait_for(t):
	await get_tree().create_timer(t).timeout
func run():
	var net=get_node("/root/Net")
	for i in 1500:
		if get_tree().current_scene and is_instance_valid(get_tree().current_scene.get("player")):break
		await get_tree().process_frame
	get_node("/root/Settings").set_value("net/port",29947)
	await wait_for(1.3)
	if MODE=="basehost":
		print("[NC TEST] BASE HOST ",await net.host("lan"))
		for i in 450:
			if net.players.size()>1:break
			await wait_for(.1)
		await wait_for(15.0)
	else:
		await wait_for(2.5)
		print("[NC TEST] BASE CLIENT ",await net.join("127.0.0.1:29947","lan"))
		for i in 450:
			if net.is_connected_session() and not net.is_joining():break
			await wait_for(.1)
		await wait_for(7.5)
	print("[NC TEST] NC_DONE vanilla peers ",net.players.size()," mod ",has_node("/root/NightChase"))
	net.leave()
	await wait_for(.5)
	get_tree().quit()

