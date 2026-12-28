extends Control
# A native 512 x 1024 display texture. No lettering is baked into the wallpaper.
var wallpaper
var state = ""
var messages = []
var index=0
var phone_name="Y"
var clock_text = "22:47"
var seconds = 0
var font
const WHITE = Color("f5f8f6")
const MUTED = Color("a7c3ca")
const AQUA = Color("85e1c3")

func _ready():
	font = ThemeDB.fallback_font
	var img = Image.load_from_file("res://mods/night_chase_mod/assets/textures/wallpaper.png")
	if img and not img.is_empty():
		wallpaper = ImageTexture.create_from_image(img)
	size=Vector2(512,1024)

func label(t,x,y,px,color=WHITE,width=480,align=HORIZONTAL_ALIGNMENT_LEFT):
	draw_string(font,Vector2(x,y),t,align,width,px,color)

func middle(t,y,px,color=WHITE):
	label(t,0,y,px,color,512,HORIZONTAL_ALIGNMENT_CENTER)

func pill(rect,bg,r=22):
	var panel=StyleBoxFlat.new()
	panel.bg_color=bg
	panel.set_corner_radius_all(r)
	draw_style_box(panel,rect)

func receiver(p,rad,col,angle):
	draw_set_transform(p,angle,Vector2.ONE*rad/50.0)
	var pts=PackedVector2Array()
	for i in 23:
		var a=lerpf(.43,PI-.43,i/22.0)
		pts.append(Vector2(49*cos(a),49*sin(a)-31))
	draw_polyline(pts,col,13,true)
	for k in [-1,1]:
		draw_line(Vector2(43*k,-16),Vector2(26*k,-9),col,23,true)
	draw_set_transform(Vector2.ZERO,0,Vector2.ONE)

func _draw():
	if wallpaper:draw_texture_rect(wallpaper,Rect2(0,0,512,1024),false)
	else:draw_rect(Rect2(0,0,512,1024),Color("142b34"))
	label(clock_text,32,55,26)
	for i in 4:draw_rect(Rect2(363+10*i,51-i*5-6,6,6+i*5),WHITE)
	draw_rect(Rect2(423,31,43,21),WHITE,false,2.5)
	draw_rect(Rect2(427,35,29,13),WHITE)
	draw_rect(Rect2(467,36,4,10),WHITE)
	if state in ["ring","call"]:
		middle("ВХОДЯЩИЙ ВЫЗОВ" if state=="ring" else "РАЗГОВОР",173,25,AQUA)
		middle("Макс",263,67)
		middle("Мобильный" if state=="ring" else "%02d:%02d" %[seconds/60,seconds%60],311,29,MUTED)
		draw_circle(Vector2(256,502),117,Color(1,1,1,.04))
		receiver(Vector2(246,523),100,Color("98bbb8"),.82)
		for j in 3:
			draw_arc(Vector2(248,493),34+j*22,-1.44,-.13,30,MUTED,7,true)
		if state=="ring":
			draw_circle(Vector2(115,812),58,Color("3ab775"))
			receiver(Vector2(115,812),32,WHITE,.79)
			label("Принять",22,922,27,WHITE,186,HORIZONTAL_ALIGNMENT_CENTER)
		var xx = 397 if state=="ring" else 256
		draw_circle(Vector2(xx,812),58,Color("df5147"))
		receiver(Vector2(xx,812),32,WHITE,PI)
		label("Сбросить" if state=="ring" else "Завершить",xx-103,922,27,WHITE,206,HORIZONTAL_ALIGNMENT_CENTER)
	else:
		label("Сообщения",33,154,54)
		label("ЭКСТРЕННЫЕ СЛУЖБЫ",36,213,24,AQUA)
		if messages.is_empty():
			middle("Сообщений пока нет",507,31,MUTED)
		for i in mini(3,messages.size()-index):
			var y=252+217*i
			pill(Rect2(30,y,452,199),Color("23414a") if i==0 else Color("20333f"))
			label("ОПОВЕЩЕНИЕ",53,y+44,24,Color("ffb580"))
			label(messages[index+i],375,y+44,23,MUTED)
			label("Опасность с воздуха!",53,y+96,34)
			label("Замечены дроны.",53,y+140,30)
			label("Найдите укрытие.",53,y+177,30)
		if messages.size()>3:middle("↑ ↓    %d – %d   /   %d"%[index+1,index+3,messages.size()],927,23,AQUA)
		middle(phone_name+"   /   Убрать телефон",965,25,MUTED)
	pill(Rect2(174,994,164,6),Color("adbec2"),3)

