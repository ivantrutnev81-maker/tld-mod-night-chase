extends Node
const MODE="TESTMODE"
const ID="night_chase_mod"
const VERSION="0.2.0"
func _ready():
	process_mode=PROCESS_MODE_ALWAYS
	run.call_deferred()

func fail(why):
	print("[FAIL] ",why)
	get_tree().quit(4)

func run():
	var lib=get_node("/root/TldLibrary")
	var menu=get_node("/root/Menu")
	if MODE=="store_verify":
		for i in 970:
			var g=get_node_or_null("/root/NightChase")
			if g and g.sim and g.player and g.phone_key==KEY_Y:
				print("[SV] [OK] boot from library ",lib.state.installed.get(ID,{}).get("version")," at ",g.player.global_position)
				print("[SV] DONE")
				get_tree().quit(0 if lib.state.installed[ID].version==VERSION else 3)
				return
			await get_tree().process_frame
		fail("library startup failed")
		return
	for i in 1250:
		if menu.is_main_menu() and is_instance_valid(menu.layout):break
		await get_tree().process_frame
	menu.layout.get_node("%Nav").get_node("tld_library").pressed.emit()
	await get_tree().process_frame
	while lib.refreshing:await get_tree().process_frame
	var card=lib.grid.find_child("Card_"+ID,true,false)
	if not card:
		fail("No card "+lib.message)
		return
	card.pressed.emit()
	var m=lib.registry[ID]
	print("[SV] [OK] card ",m.name," ",m.version," screenshots ",m.screenshots.size()," ",lib.message)
	if m.version!=VERSION or m.name!="The SVO Drive":
		fail("cached catalog")
		return
	var idx=-1
	var old=-1
	for i in lib.releases.get(ID,[]).size():
		if lib.releases[ID][i].version==VERSION:idx=i
		if lib.releases[ID][i].version=="0.1.0":old=i
	if idx<0:
		fail("release missing "+lib.message)
		return
	var splash=get_tree().current_scene.get("_loading")
	if is_instance_valid(splash):splash.hide()
	for i in 920:
		if get_tree().current_scene.get("_up")==true:break
		await get_tree().process_frame
	await get_tree().create_timer(1.2).timeout
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg("user://card.jpg",.945)
	if old>=0 and not lib.state.installed.has(ID):
		await lib.install_mod(ID,old)
		print("[SV] legacy ",lib.state.installed.get(ID,{}).get("version")," ",lib.message)
	await lib.install_mod(ID,idx)
	var installed=lib.state.installed.get(ID,{})
	print("[SV] install ",lib.message," restart ",lib.banner.visible)
	if installed.get("version")!=VERSION or not installed.get("enabled",false):
		fail("package not installed")
		return
	print("[SV] [OK] installed ",installed.version)
	print("[SV] DONE")
	get_tree().quit()
