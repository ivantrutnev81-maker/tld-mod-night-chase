extends CanvasLayer
const BASE = "res://mods/night_chase_mod/"
var game
var panel
var surface
var vm
var handset
var screen
var toast
var toast_t=0.0
var bar
var gauge
var status
var loss
var button
var state=""
var elapsed=0.0
var duration=0.0
var sms_remaining=0.0
var ringing
var talk
var locked_it
var prev_mode=0
var slide=0.0
var history=[]
var clock_string="--:--"
var ended=false
var blocked_player
var prev_player_mode=0
var child_modes={}
var view_scale=1.0

func text_node(parent,size_px,t=""):
	var l=Label.new()
	l.text=t
	l.add_theme_font_size_override("font_size",size_px)
	l.add_theme_constant_override("outline_size",5)
	l.add_theme_color_override("font_outline_color",Color(0,0,0,.76))
	l.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter=Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l

func _ready():
	layer=82
	panel=Control.new()
	add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.mouse_filter=Control.MOUSE_FILTER_IGNORE
	surface=SubViewport.new()
	surface.size=Vector2i(512,1024)
	surface.disable_3d=true
	surface.render_target_update_mode=SubViewport.UPDATE_DISABLED
	add_child(surface)
	screen=load(BASE+"display.gd").new()
	surface.add_child(screen)
	vm=SubViewport.new()
	vm.size=Vector2i(576,1024)
	vm.own_world_3d=true
	vm.transparent_bg=true
	vm.render_target_update_mode=SubViewport.UPDATE_DISABLED
	add_child(vm)
	var cam=Camera3D.new()
	cam.near=.005
	cam.fov=27
	vm.add_child(cam)
	cam.position=Vector3(0,0,.378)
	var key=DirectionalLight3D.new()
	vm.add_child(key)
	key.rotation_degrees=Vector3(-27,-41,0)
	key.light_energy=2.1
	var env=Environment.new()
	env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color=Color("dfebff")
	env.ambient_light_energy=.81
	cam.environment=env
	handset=load(BASE+"assets/models/smartphone.scn").instantiate()
	vm.add_child(handset)
	var sm=StandardMaterial3D.new()
	sm.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.albedo_texture=surface.get_texture()
	sm.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR
	handset.get_node("Screen").material_override=sm
	var grip=Marker3D.new()
	grip.name="Grip"
	handset.add_child(grip)
	grip.position=Vector3(.026,-.036,-.006)
	var rect=TextureRect.new()
	rect.texture=vm.get_texture()
	rect.mouse_filter=Control.MOUSE_FILTER_IGNORE
	rect.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	panel.add_child(rect)
	rect.name="Phone"
	rect.hide()
	toast=text_node(panel,22)
	toast.hide()
	bar=ColorRect.new()
	bar.color=Color("131a20de")
	bar.mouse_filter=Control.MOUSE_FILTER_IGNORE
	panel.add_child(bar)
	bar.hide()
	gauge=ColorRect.new()
	gauge.color=Color("f19760")
	gauge.mouse_filter=Control.MOUSE_FILTER_IGNORE
	bar.add_child(gauge)
	status=text_node(bar,20)
	loss=ColorRect.new()
	loss.color=Color("0a1016ed")
	panel.add_child(loss)
	loss.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	loss.hide()
	var center=CenterContainer.new()
	loss.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var box=VBoxContainer.new()
	center.add_child(box)
	box.add_theme_constant_override("separation",24)
	var subtitle=text_node(box,18,"ЭКИПАЖ   /   452      •      ВЫ ЗАДЕРЖАНЫ")
	subtitle.modulate=Color("fbb988")
	text_node(box,48,"ИГРА ОКОНЧЕНА")
	button=Button.new()
	button.text="Начать заново"
	button.custom_minimum_size=Vector2(290,61)
	button.add_theme_font_size_override("font_size",25)
	box.add_child(button)
	button.pressed.connect(game.restart)

func notice(t,sec=2.5):
	toast.text=t
	toast_t=sec
	toast.show()

func refresh():
	screen.state=state
	screen.messages=history
	screen.clock_text=clock_string
	screen.seconds=int(elapsed)
	screen.queue_redraw()
	surface.render_target_update_mode=SubViewport.UPDATE_ONCE

func start_call(it):
	if ended or state in ["ring","call"] or not is_instance_valid(it):return
	if is_instance_valid(it.get("held")):it.drop()
	locked_it=it
	prev_mode=it.process_mode
	it.process_mode=Node.PROCESS_MODE_DISABLED
	state="ring"
	elapsed=0.0
	duration=clampf(float(game.config.ring_seconds),.5,30.0)
	ringing=game.audio.play("phone_ring")
	refresh()

func release_call():
	if is_instance_valid(locked_it):
		locked_it.process_mode=prev_mode
	locked_it=null
	for p in [ringing,talk]:
		if is_instance_valid(p):
			p.stop()
			p.queue_free()
	ringing=null
	talk=null
	state=""

func toggle():
	if ended or state in ["ring","call"]:return
	state="" if state in ["inbox","sms"] else "inbox"
	sms_remaining=0
	refresh()

func receive_sms(stamp,notify=true):
	history.push_front(stamp)
	history=history.slice(0,12)
	if not notify or ended:return
	game.audio.play("phone_sms")
	if state in ["ring","call"]:
		notice("СМС   •   Опасность с воздуха! Найдите укрытие.",4.0)
		sms_remaining=4.5
	elif state!="inbox":
		state="sms"
		sms_remaining=5.0
	refresh()

func detention(r,phase):
	bar.visible=(r>0 or phase>0) and not ended
	if not bar.visible:return
	status.text="ЗАДЕРЖАНИЕ   •   %d %%"%int(r*100) if phase<=0 else "ВЫ ЗАДЕРЖАНЫ"
	gauge.size=Vector2(382*clampf(r,0,1),5)

func freeze_player(p):
	if not is_instance_valid(p) or p==blocked_player:return
	thaw()
	blocked_player=p
	prev_player_mode=p.process_mode
	# HumanModel uses top_level. It and NetEntity must follow the actual player
	# even when normal movement and interaction are suspended for the cutscene.
	for c in p.get_children():
		var script=c.get_script()
		if c.name=="NetEntity" or (script and script.resource_path.ends_with("/human_model.gd")):
			child_modes[c]=c.process_mode
			c.process_mode=Node.PROCESS_MODE_PAUSABLE
	p.process_mode=Node.PROCESS_MODE_DISABLED

func thaw():
	if is_instance_valid(blocked_player):
		blocked_player.process_mode=prev_player_mode
	for c in child_modes:
		if is_instance_valid(c):c.process_mode=child_modes[c]
	child_modes.clear()
	blocked_player=null

func game_over():
	if ended:return
	ended=true
	release_call()
	loss.show()
	bar.hide()
	toast.hide()
	var core=get_node_or_null("/root/Core")
	if core:core.request_free_mouse(self)
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	button.grab_focus()

func clear():
	thaw()
	release_call()
	if ended:
		var core=get_node_or_null("/root/Core")
		if core:core.release_free_mouse(self)
	ended=false
	loss.hide()
	bar.hide()
	toast.hide()
	sms_remaining=0
	toast_t=0
	slide=0
	panel.get_node("Phone").hide()
	vm.render_target_update_mode=SubViewport.UPDATE_DISABLED

func tick(dt):
	var dim=get_viewport().get_visible_rect().size
	if ended:return
	toast_t-=dt
	toast.visible=toast_t>0
	if toast.visible:
		toast.size=Vector2(dim.x,48)
		toast.position=Vector2(0,dim.y*.17)
	if bar.visible:
		bar.size=Vector2(410,64)
		bar.position=Vector2(dim.x*.5-205,dim.y*.71)
		status.size=Vector2(410,33)
		status.position.y=8
		gauge.position=Vector2(14,48)
	var prior=int(elapsed)
	elapsed+=dt
	if state=="ring" and elapsed>=duration:
		if is_instance_valid(ringing):
			ringing.stop()
			ringing.queue_free()
		state="call"
		elapsed=0.0
		talk=game.audio.play("phone_call_max")
		duration=talk.stream.get_length() if is_instance_valid(talk) else clampf(float(game.config.silent_call_seconds),1,180)
		refresh()
	elif state=="call":
		if (not is_instance_valid(talk) and (game.audio.streams.has("phone_call_max") or elapsed>=duration)) or elapsed>duration+1:
			release_call()
			if sms_remaining>0:
				state="sms"
				refresh()
		elif prior!=int(elapsed):refresh()
	elif state=="sms":
		sms_remaining-=dt
		if sms_remaining<=0:state=""
	if state=="" and slide==0:return
	slide=move_toward(slide,0.0 if state=="" else 1.0,dt*3.1)
	var rect=panel.get_node("Phone")
	rect.visible=slide>0
	vm.render_target_update_mode=SubViewport.UPDATE_ALWAYS if rect.visible else SubViewport.UPDATE_DISABLED
	view_scale=lerpf(view_scale,.70 if state=="sms" else 1.0,1-exp(-dt*12.0))
	var h=minf(dim.y*.69,dim.x*.86)*view_scale
	rect.size=Vector2(h*.5625,h)
	var a=smoothstep(0,1,slide)
	rect.position=Vector2(dim.x-rect.size.x-dim.x*.053,dim.y-h*a+dim.y*(.03-.058*a))
	handset.rotation=Vector3(-.052-(1-a)*.41,-.09,.049+.008*sin(elapsed*2.7)+(1-a)*.19)

