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
var prev_physics=true
var prev_input=true
var prev_unhandled=true
var heading
var reason
var menu_button
var fade
var box
var mark
var end_type=""
var index=0
var last_minute=""
var track
var ratio=0.0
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
	var center=CenterContainer.new()
	center.name="DetentionCenter"
	panel.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter=Control.MOUSE_FILTER_IGNORE
	bar=PanelContainer.new()
	bar.name="Detention"
	bar.add_theme_stylebox_override("panel",style("0b161df2","37454b",1,10,16))
	bar.mouse_filter=Control.MOUSE_FILTER_IGNORE
	center.add_child(bar)
	var stack=VBoxContainer.new()
	stack.mouse_filter=Control.MOUSE_FILTER_IGNORE
	stack.add_theme_constant_override("separation",10)
	bar.add_child(stack)
	status=text_node(stack,18)
	track=ColorRect.new()
	track.color=Color("314149")
	track.custom_minimum_size=Vector2(350,4)
	track.mouse_filter=Control.MOUSE_FILTER_IGNORE
	stack.add_child(track)
	gauge=ColorRect.new()
	gauge.color=Color("f1ac73")
	gauge.mouse_filter=Control.MOUSE_FILTER_IGNORE
	track.add_child(gauge)
	track.resized.connect(sync_bar)
	bar.hide()
	fade=ColorRect.new()
	fade.color=Color.BLACK
	fade.mouse_filter=Control.MOUSE_FILTER_IGNORE
	panel.add_child(fade)
	fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fade.hide()
	loss=ColorRect.new()
	loss.name="GameOverScreen"
	loss.color=Color("091217f4")
	panel.add_child(loss)
	loss.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	loss.hide()
	var align=CenterContainer.new()
	loss.add_child(align)
	align.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box=VBoxContainer.new()
	align.add_child(box)
	box.add_theme_constant_override("separation",16)
	mark=text_node(box,16,"T H E    S V O    D R I V E")
	mark.modulate=Color("ffc692")
	heading=text_node(box,48)
	reason=text_node(box,19)
	reason.modulate=Color("b8cbd0")
	var gap=Control.new()
	gap.custom_minimum_size.y=13
	box.add_child(gap)
	button=action_button("Возродиться",true)
	menu_button=action_button("Выйти в меню",false)
	button.pressed.connect(game.restart)
	menu_button.pressed.connect(game.leave_world)
	get_viewport().size_changed.connect(resize)
	resize()

func style(bg,line,width,corner,margin):
	var a=StyleBoxFlat.new()
	a.bg_color=Color(bg)
	a.border_color=Color(line)
	a.set_border_width_all(width)
	a.set_corner_radius_all(corner)
	a.set_content_margin_all(margin)
	return a

func action_button(title,primary):
	var b=Button.new()
	b.text=title
	b.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
	b.add_theme_stylebox_override("normal",style("ecb07e" if primary else "15252d","efb989" if primary else "41535b",1,7,10))
	b.add_theme_stylebox_override("hover",style("ffd2a8" if primary else "233942","ffcf9f" if primary else "79919d",1,7,10))
	b.add_theme_stylebox_override("pressed",style("dca170" if primary else "304754","dba171",1,7,10))
	b.add_theme_stylebox_override("focus",style("00000000","ffe4c5",2,7,0))
	for k in ["font_color","font_hover_color","font_pressed_color","font_focus_color"]:
		b.add_theme_color_override(k,Color("141c20" if primary else "e5ebed"))
	box.add_child(b)
	return b

func resize():
	var dim=get_viewport().get_visible_rect().size
	var k=clampf(minf(dim.x/592.0,dim.y/448.0),.46,1.22)
	heading.add_theme_font_size_override("font_size",roundi(47*k))
	reason.add_theme_font_size_override("font_size",roundi(17*k))
	mark.add_theme_font_size_override("font_size",roundi(14*k))
	status.add_theme_font_size_override("font_size",roundi(17*k))
	track.custom_minimum_size=Vector2(roundf(341*k),4)
	box.add_theme_constant_override("separation",roundi(14*k))
	for b in [button,menu_button]:
		b.add_theme_font_size_override("font_size",roundi(19*k))
		b.custom_minimum_size=Vector2(roundf(386*k),roundf(51*k))

func sync_bar():
	gauge.size=Vector2(roundf(track.size.x*ratio),track.size.y)

func notice(t,sec=2.5):
	toast.text=t
	toast_t=sec
	toast.show()

func refresh():
	screen.state=state
	screen.index=index
	screen.phone_name=game.phone_name
	last_minute=clock_string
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
	index=0
	state="" if state in ["inbox","sms"] else "inbox"
	sms_remaining=0
	refresh()

func receive_sms(stamp,notify=true):
	index=0
	history.push_front(stamp)
	history=history.slice(0,16)
	if not notify or ended:return
	game.audio.play("phone_sms")
	if state in ["ring","call"]:
		notice("СМС   •   Опасность с воздуха! Найдите укрытие.",4.0)
		sms_remaining=4.5
	elif state!="inbox":
		state="sms"
		sms_remaining=5.0
	refresh()

func scroll(delta):
	if state not in ["inbox","sms"]:return
	state="inbox"
	index=clampi(index+delta,0,maxi(history.size()-3,0))
	refresh()

func detention(seconds,phase):
	ratio=1.0 if phase>0 else clampf(seconds/game.config.detain_seconds,0,1)
	bar.visible=(seconds>0 or phase>0) and phase<.88 and not ended
	bar.modulate.a=1.0-smoothstep(.35,.88,phase)
	fade.visible=phase>2.4 and not ended
	fade.modulate.a=smoothstep(2.4,3.0,phase)
	if not bar.visible:return
	status.text="ЗАДЕРЖАНИЕ   •   %d %%"%int(ratio*100) if phase<=0 else "ВЫ ЗАДЕРЖАНЫ"
	sync_bar()

func freeze_player(p):
	if not is_instance_valid(p) or p==blocked_player:return
	thaw()
	blocked_player=p
	prev_physics=p.is_physics_processing()
	prev_input=p.is_processing_input()
	prev_unhandled=p.is_processing_unhandled_input()
	p.set_physics_process(false)
	p.set_process_input(false)
	p.set_process_unhandled_input(false)
	for c in p.get_children():
		if c.name in ["Interactor","PlayerInput","LocalInput","Input"]:
			child_modes[c]=c.process_mode
			c.process_mode=Node.PROCESS_MODE_DISABLED

func thaw():
	if is_instance_valid(blocked_player):
		blocked_player.set_physics_process(prev_physics)
		blocked_player.set_process_input(prev_input)
		blocked_player.set_process_unhandled_input(prev_unhandled)
	for c in child_modes:
		if is_instance_valid(c):c.process_mode=child_modes[c]
	child_modes.clear()
	blocked_player=null

func game_over(kind="arrest"):
	if ended:return
	end_type=kind
	ended=true
	release_call()
	heading.text="ВЫ ЗАДЕРЖАНЫ" if kind=="arrest" else "ВЫ ПОГИБЛИ"
	reason.text="Ночной патруль остановил вас." if kind=="arrest" else "Вы попали в зону взрыва дрона."
	button.disabled=false
	menu_button.disabled=false
	loss.show()
	fade.hide()
	panel.get_node("Phone").hide()
	vm.render_target_update_mode=SubViewport.UPDATE_DISABLED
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
	fade.hide()
	end_type=""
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
	if state!="" and clock_string!=last_minute:refresh()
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

