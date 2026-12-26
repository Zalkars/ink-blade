extends RefCounted

## Paper scout. All pose coordinates are measured from the planted feet.
var stride := 0.0
var airborne := 0.0
var dash_pose := 0.0
var landing := 0.0
var spring := 0.0
var charged := false
var spring_speed := 0.0
var previous_vy := 0.0
var neck_shift := Vector2.ZERO

const HEAL_TIME := 0.8
const SCARF_N := 12
const SCARF_GAP := 4.4

var x := 0.0
var y := 0.0
var w := 28.0
var h := 46.0
var vx := 0.0
var vy := 0.0
var facing := 1
var grounded := false
var dead := false
var iframes := 0.0
var hurt_t := 0.0
var healing := false
var heal_t := 0.0
var squash := 1.0
var dash_active := false
var t := 0.0
var run_phase := 0.0
var blink_t := 2.0
var attack = null
var ground_y := 720.0
var scarf: Array = []
var scarf_acc := 0.0
var weapon_id := "weapon.blade"
var trail_color := Color("#9c2129")


func _init(_unused = null, px := 0.0, py := 0.0) -> void:
	x = px
	y = py
	reset_scarf()


func cx() -> float:
	return x + w * 0.5


func cy() -> float:
	return y + h * 0.5


func neck() -> Vector2:
	return Vector2(cx() - float(facing) * 10.5, y + 16.0) + neck_shift


func reset_scarf() -> void:
	var n := neck()
	scarf.clear()
	for i in range(SCARF_N):
		var k := float(i) / float(SCARF_N - 1)
		var sx := n.x - float(facing) * k * 46.0
		var sy := n.y + k * k * 7.0 - sin(k * PI) * 1.8
		scarf.append({"x": sx, "y": sy, "px": sx, "py": sy})
	# Settle a few frames so the ribbon starts with a drape instead of a plank.
	for i in 6:
		scarf_step()


func scarf_step() -> void:
	if scarf.is_empty():
		reset_scarf()
	var pts := scarf
	var n := neck()
	pts[0].x = n.x
	pts[0].y = n.y
	pts[0].px = n.x
	pts[0].py = n.y

	var speed := absf(vx)
	# A calm drape at rest, a long stream while running or dashing.
	var wind := -float(facing) * (26.0 + minf(speed * 0.15, 20.0) + (10.0 if dash_active else 0.0))
	wind += sin(t * 2.4) * 8.0
	for i in range(1, pts.size()):
		var p: Dictionary = pts[i]
		var pvx: float = (p.x - p.px) * 0.9
		var pvy: float = (p.y - p.py) * 0.9
		p.px = p.x
		p.py = p.y
		var flutter := sin(t * 3.4 - float(i) * 0.58 + float(facing) * 0.5)
		flutter *= 0.16 + float(i) * 0.032 + minf(speed * 0.0035, 0.45)
		p.x = p.x + pvx + wind * 0.016
		p.y = p.y + pvy + 0.20 + flutter*0.78
		# A weak restoring force stops a reversing ribbon from winding up.
		p.x += (n.x-facing*i*SCARF_GAP-p.x)*0.024
	for k in range(2):
		for i in range(1, pts.size()):
			var a: Dictionary = pts[i - 1]
			var b: Dictionary = pts[i]
			var dx: float = b.x - a.x
			var dy: float = b.y - a.y
			var d := sqrt(dx * dx + dy * dy) + 0.001
			var diff := (d - SCARF_GAP) / d
			b.x -= dx * diff
			b.y -= dy * diff
			# Keep the ribbon behind the collar on a rapid reversal.
			var limit := n.x-float(facing)*float(i)*2.1
			if (b.x-limit)*facing>0:
				b.x = limit
				b.px = limit
			b.y = minf(b.y,ground_y-3.0)


func advance_motion(delta: float, floor_contact: bool, dashing: bool) -> void:
	var dt := minf(0.06, delta)
	if floor_contact and not grounded:
		landing = clampf(previous_vy / 570.0, 0.0, 1.0)
	landing = move_toward(landing, 0.0, dt * 5.8)
	stride = lerpf(stride, clampf(absf(vx)/185.0,0,1) if floor_contact else 0.0, 1-exp(-20*dt))
	airborne = lerpf(airborne, 0.0 if floor_contact else 1.0, 1-exp(-28*dt))
	dash_pose = move_toward(dash_pose, 1.0 if dashing else 0.0, dt*18)
	# Damped antenna tips trail acceleration, with a small overshoot on landing.
	var goal := clampf(-vx*facing*0.018 + vy*0.004 - landing*5,-10,4)
	while dt > 0:
		var step := minf(dt,1.0/120)
		spring_speed += ((goal-spring)*230 - spring_speed*20)*step
		spring += spring_speed*step
		dt -= step
	previous_vy = vy


func draw() -> void:
	var ink := InkR
	if dead:
		return
	ink.stroke_batch_begin()
	ink.save()
	if ground_y < 9999:
		var height := clampf((ground_y-y-h)/260,0,1)
		ink.ellipse_shadow(cx(),ground_y-1,16-7*height,3.8,0.22-0.13*height)
	var brush := weapon_id == "weapon.brush"
	var coil := 0.0
	var drive := 0.0
	var release := 0.0
	var swing := 0.0
	var weight := 0.0
	var direction := "fwd"
	var combo := 1
	if attack != null:
		direction = attack.dir
		combo = attack.step
		var elapsed: float = attack.t - attack.windup
		var active: float = maxf(0.001, attack.active)
		weight = 1.0-smoothstep(0.0, maxf(0.001,attack.get("recover",0.0)), elapsed-active)
		swing = clampf(elapsed / active,0,1)
		# Begin the forward motion during the last third of anticipation.
		# The strike crosses the target as the active frames begin.
		var lead: float = minf(0.07, attack.windup*0.38)
		release = smoothstep(-lead,lead*0.5,elapsed)
		drive = release*weight
		coil = smoothstep(0.0,maxf(0.001,attack.windup-lead),attack.t)*(weight-drive)
	var thrust := direction == "fwd" and combo == 1 and not brush
	var forward := drive if direction == "fwd" else 0.0
	var run := stride*(1-dash_pose)*(1-weight)
	var bob := sin(t*2.7)*0.65 + run*(1.3-2.7*absf(sin(run_phase))) + landing*5
	var crouch := bob + coil*3.2 + forward*4.5 + dash_pose*7 + (1-squash)*28
	var hips := Vector2(forward*5-coil*2,-13+crouch*0.55)
	var chest := Vector2(hips.x + run*3 + dash_pose*9 + forward*6 - coil*4 - hurt_t*21,-30+crouch)
	var head := chest + Vector2(1+run+forward*2,-9.6)
	neck_shift = Vector2(chest.x*facing,chest.y+30)
	_draw_scarf()
	var alpha := 0.6 if iframes>0 and not dash_active and int(t*22)%2==0 else 1.0
	var fill := ink.RED if hurt_t > 0 and int(hurt_t*34)%2==0 else ink.CREAM
	ink.save()
	ink.t_translate(cx(),y+h)
	ink.t_scale(float(facing),1)
	ink.alpha_push(alpha)
	if dash_active:
		for i in 3:
			ink.line(-15-i*7,-11-i*7,-37-i*9,-10-i*7,2-i*0.4,ink.INK,0.45,0.2)
	var hand := Vector2(15+run*2,-18+bob+run*sin(run_phase)*2)
	var angle := 0.29+sin(t*2.7)*0.035 - dash_pose*0.34 - airborne*0.36
	var length := 48.0 if brush else 35.0
	var start := -1.32
	var finish := 0.35
	if direction == "up":
		start = -0.3
		finish = -1.66
		hand = hand.lerp(Vector2(17,-37),drive)
	elif direction == "down":
		start = 0.1
		finish = 1.68
		hand = hand.lerp(Vector2(12,-10),drive)
	elif thrust:
		start = -0.28
		finish = -0.04
		hand = hand.lerp(Vector2(9,-21),coil).lerp(Vector2(29,-23),drive)
	elif brush:
		start = -2.04
		finish = 0.35
		hand += (Vector2(-12,-27)-hand)*coil + (Vector2(25,-16)-hand)*drive
		hand.y -= 9*sin(release*PI)
	elif combo == 2:
		start = 0.31
		finish = -1.15
		hand = hand.lerp(Vector2(23,-22),drive)
	else:
		hand = hand.lerp(Vector2(25,-17),drive)
		length += drive*9
	angle = angle*(1.0-coil-drive) + start*coil + finish*drive
	if grounded:
		angle = minf(angle,asin(clampf((-hand.y-(5.0 if brush else 2.0))/length,0,1)))
	var axis := Vector2.from_angle(angle)
	var impact := drive * smoothstep(0.0,0.12,swing) if brush and grounded and direction=="fwd" else 0.0
	_draw_trail(hand,axis,length,start,angle,swing,drive,thrust,brush,impact)
	_draw_leg(hips,-1,run,forward)
	_draw_leg(hips,1,run,forward)
	var behind := brush and hand.x<12.0 and angle < -0.65
	if behind:
		_draw_weapon(hand,angle,length,brush,impact)
	var back := chest + Vector2(-13+sin(run_phase)*run*6-forward*7,11-forward*7)
	if brush:
		back = hand-axis*11
	ink.line(chest.x-5,chest.y,back.x,back.y,3.4,ink.INK,1,0.1)
	ink.circle(back.x,back.y,3,ink.INK,null,1,1,0.1,12,false)
	var coat := [chest+Vector2(-6,0),chest+Vector2(6,0),hips+Vector2(10,1),
		hips+Vector2(1,4),hips+Vector2(-10-run*2,1)]
	ink.fill_poly(coat,fill,1,0.2,true,ink.INK,2.1)
	var belt := hips.lerp(chest,0.3)
	ink.line(belt.x-7,belt.y,belt.x+7,belt.y+0.6,2.8,ink.RED,1,0.15)
	ink.line(chest.x-9,chest.y,chest.x+6,chest.y+1,5,ink.INK,1,0.1)
	ink.line(chest.x-9,chest.y,chest.x+6,chest.y+1,3,ink.RED,1,0.1)
	_draw_head(head,forward,coil)
	var shoulder := chest+Vector2(5,2)
	var elbow := shoulder.lerp(hand,0.5)+Vector2(-1,3*(1-drive))
	ink.poly([shoulder,elbow,hand],3.7,ink.INK,1,0.15)
	if not behind:
		_draw_weapon(hand,angle,length,brush,impact)
	else:
		ink.circle(hand.x,hand.y,3.8,ink.INK,null,1,1,0.1,12,false)
	if charged:
		var glint := hand+axis*(length-3)
		var pulse := 3.2+sin(t*16)*1.2
		ink.line(glint.x-pulse,glint.y,glint.x+pulse,glint.y,1.8,ink.RED_BRIGHT,1,0.1)
		ink.line(glint.x,glint.y-pulse*1.5,glint.x,glint.y+pulse*1.5,1.8,ink.RED_BRIGHT,1,0.1)
	ink.alpha_pop()
	ink.restore()

	# Аура лечения.
	if healing:
		var k2 := clampf(heal_t / HEAL_TIME, 0.0, 1.0)
		var pulse2 := 0.6 + sin(t * 12.0) * 0.2
		ink.save()
		ink.alpha_push(0.75)
		ink.fill_circle_color(cx(), cy(), 28.0, ink.GOLD, 0.07)
		ink.circle(cx(), cy(), 33.0 + sin(t * 6.0) * 1.6, null, ink.GOLD, 1.0, 0.9, 0.7, 20)
		ink.circle(cx(), cy(), 25.0, null, ink.CREAM, 0.7, 0.34, 0.4, 18)
		# The red arc is the remaining channel time, not a second bubble.
		ink.arc(cx(), cy(), 29.0, -PI / 2.0, -PI / 2.0 + InkR.TAU * k2, 2.0, ink.RED, pulse2 * 0.9, 0.5)
		for i in range(4):
			var rise := fmod(t * 26.0 + float(i) * 9.0, 36.0)
			var mx := cx() + sin(t * 2.2 + float(i) * 1.9) * 10.0
			var my := cy() + 16.0 - rise
			# Gold motes rise through the ink instead of orbiting like a shield.
			ink.blob(mx, my, 1.7, ink.GOLD, null, 1.0, 0.95 - rise / 48.0, 0.3, 10, 0.10, false)
			ink.blob(mx - 0.4, my - 0.5, 0.65, ink.CREAM, null, 1.0, 0.75 - rise / 64.0, 0.1, 8, 0.08, false)
		ink.alpha_pop()
		ink.restore()

		if heal_t > HEAL_TIME - 0.1:
			ink.fill_circle_color(cx(), cy(), 45.0, ink.CREAM, 0.25)

	ink.restore()
	ink.stroke_batch_end()


func _draw_leg(hips: Vector2, side: float, run: float, forward: float) -> void:
	var phase := run_phase + (PI if side < 0 else 0.0)
	var foot := Vector2(side*(7+forward*7),-1)
	foot = foot.lerp(Vector2(sin(phase)*12,-1-maxf(0,cos(phase))*8),run)
	var jump := clampf(vy/450.0,-1,1)
	var tucked := Vector2(9,-5+jump*3) if side>0 else Vector2(-10,-8-jump*3)
	foot = foot.lerp(tucked,airborne)
	foot = foot.lerp(Vector2(10,-2) if side>0 else Vector2(-16,-5),dash_pose)
	var hip := hips+Vector2(side*3,0)
	var knee := hip.lerp(foot,0.5) + Vector2(clampf(13-hip.distance_to(foot),0,6)+2*run,0)
	InkR.poly([hip,knee,foot],3.8,InkR.INK,1,0.1)
	InkR.line(foot.x-1,foot.y,foot.x+4,foot.y,3.2,InkR.INK,1,0.1)


func _draw_head(center: Vector2, drive: float, coil: float) -> void:
	InkR.save()
	InkR.t_translate(center.x,center.y)
	InkR.t_rotate_deg(8*drive-6*coil+dash_pose*11+hurt_t*38)
	for side in [-1,1]:
		var drift := spring + sin(t*3+side)*1.5 - drive*7 + coil*3
		var tip := Vector2(side*9+drift,-20+absf(drift)*0.32)
		InkR.poly([Vector2(side*4,-8),Vector2(side*6+drift*0.32,-15),tip],1.9,InkR.INK,1,0.12)
		InkR.circle(tip.x,tip.y,1.85,InkR.RED,InkR.INK,0.85,1,0.1,10)
	InkR.fill_poly([Vector2(-12,3),Vector2(-10,-5),Vector2(-4,-10),Vector2(4,-11),
		Vector2(11,-5),Vector2(12,3),Vector2(8,8),Vector2(1,10),Vector2(-7,9)],InkR.CREAM,1,0.23,true,InkR.INK,2.2)
	InkR.poly([Vector2(-7,-3),Vector2(-9,2),Vector2(-6,5)],1,InkR.INK,0.21,0.1)
	var blink := 1.0-sin(PI*clampf(-blink_t/0.12,0,1))
	if healing or hurt_t>0.1:
		blink = 0
	for i in 2:
		var ex := 2.0+6.6*i
		InkR.save()
		InkR.t_translate(ex,0.4)
		InkR.t_scale(1, maxf(0.22,blink))
		InkR.circle(0,0,3.8-i*0.9,InkR.INK,null,1,1,0.08,14,false)
		if blink>0.45:
			InkR.circle(1,-0.6,1.45-i*0.4,InkR.PAPER_LIGHT,null,1,1,0.05,10,false)
		InkR.restore()
	InkR.restore()


func _draw_weapon(hand: Vector2, angle: float, length: float, brush: bool, impact: float) -> void:
	InkR.save()
	InkR.t_translate(hand.x,hand.y)
	InkR.t_rotate_deg(rad_to_deg(angle))
	if brush:
		InkR.line(-15,0,28,0,5.6,InkR.INK,1,0.12)
		InkR.line(-15,0,28,0,2.3,InkR.INK_SOFT,1,0.1)
		InkR.fill_poly([Vector2(20,-3),Vector2(27,-5),Vector2(27,5),Vector2(20,3)],InkR.RED,1,0.1,true,InkR.INK,1.5)
		var tip := length-3*impact
		var tuft := [Vector2(27,-5),Vector2(33,-8-impact),Vector2(41,-6),Vector2(tip,2),
			Vector2(39,5+impact),Vector2(32,7),Vector2(27,5)]
		InkR.fill_poly(tuft,InkR.CREAM,1,0.2,true,InkR.INK,2)
		InkR.fill_poly([Vector2(38,-7),Vector2(43,-5),Vector2(tip+3,2),Vector2(39,7),
			Vector2(36,4),Vector2(39,2),Vector2(35,-1),Vector2(39,-2)],InkR.INK,1,0.1)
	else:
		InkR.line(-4,0,11,0,5.5,InkR.INK,1,0.1)
		InkR.line(2,0,10,0,3.1,InkR.RED,1,0.1)
		InkR.fill_poly([Vector2(9,0),Vector2(13,-5),Vector2(length,0),Vector2(13,5)],
			InkR.PAPER_LIGHT,1,0.1,true,InkR.INK,2)
		InkR.line(14,0,length,0,1.2,InkR.INK,1,0.08)
		InkR.circle(14,0,1.7,InkR.INK,null,1,1,0.08,10,false)
	InkR.circle(0,0,3.7,InkR.INK,null,1,1,0.1,12,false)
	InkR.restore()


func _draw_trail(hand: Vector2, axis: Vector2, length: float, start: float, angle: float,
		swing: float, drive: float, thrust: bool, brush: bool, impact: float) -> void:
	if drive <= 0.01:
		return
	var tip := hand+axis*length
	var fade := drive*(1-smoothstep(0.58,1.0,swing))
	if thrust:
		InkR.line(tip.x,tip.y,tip.x+10*drive,tip.y,1.6,InkR.INK,fade,0.18)
		InkR.line(hand.x-15,hand.y-5,tip.x-5,tip.y-5,1.4,trail_color,fade,0.3)
	elif fade>0.02 and absf(angle-start)>0.03:
		var tail := lerpf(start,angle,smoothstep(0.28,1.0,swing))
		InkR.taper_arc(hand.x,hand.y,length,tail,angle,0.3,7 if brush else 4,InkR.INK,fade,0.3)
		InkR.taper_arc(hand.x,hand.y,length-5,tail,angle,0.2,2,trail_color,fade,0.2)
	if impact>0:
		InkR.ellipse_shadow(tip.x,0,impact*14,2.5,impact*0.9)
		for i in 4:
			var k := clampf((swing-0.04)*1.16,0,1)
			var dx := 4+i*4.0
			var dy := -sin(PI*k)*(6+i%2*8)
			InkR.circle(tip.x+dx*k,dy-1,1.6,InkR.INK,null,1,impact,0.1,8,false)


func _draw_scarf() -> void:
	var ink := InkR
	if scarf.size() < 3:
		return
	var widths := [4.0, 4.5, 5.0, 5.2, 5.2, 5.1, 5.0, 4.8, 4.4, 3.8, 2.7, 1.2]
	var anchor := neck()
	var correction := anchor - Vector2(scarf[0].x,scarf[0].y)
	var left: Array = []
	var right: Array = []
	var curve := PackedVector2Array()
	for i in scarf.size():
		var shift := correction*(1.0-smoothstep(0.0,6.0,float(i)))
		curve.append(Vector2(scarf[i].x,scarf[i].y)+shift)
	# Smooth the centreline before computing normals, preserving both endpoints.
	for pass_index in 2:
		var old := curve.duplicate()
		for i in range(1,curve.size()-1):
			curve[i] = old[i]*0.5+(old[i-1]+old[i+1])*0.25
	for i in curve.size():
		var tangent := curve[mini(curve.size()-1,i+1)]-curve[maxi(0,i-1)]
		var normal := tangent.normalized().orthogonal()*float(widths[i])
		left.append(curve[i]+normal)
		right.append(curve[i]-normal)
	ink.srand(777)
	var fill_col := ink.rgba(150, 30, 37, 240)
	var fill_points := PackedVector2Array()
	var fill_colors := PackedColorArray()
	var fill_indices := PackedInt32Array()
	var tint := ink.ca(fill_col, 1.0)
	for i in range(scarf.size() - 1):
		var base := fill_points.size()
		fill_points.append(left[i])
		fill_points.append(right[i])
		fill_points.append(right[i + 1])
		fill_points.append(left[i + 1])
		for k in 4:
			fill_colors.append(tint)
		fill_indices.append(base)
		fill_indices.append(base + 1)
		fill_indices.append(base + 2)
		fill_indices.append(base)
		fill_indices.append(base + 2)
		fill_indices.append(base + 3)
	if not fill_indices.is_empty():
		InkR.flush_strokes()
		RenderingServer.canvas_item_add_triangle_array(
			ink._cv.get_canvas_item(), fill_indices, fill_points, fill_colors)

	var outline: Array = []
	for p in left:
		outline.append(p)
	for i in range(right.size() - 1, -1, -1):
		outline.append(right[i])
	ink.poly(outline, 1.1, ink.rgba(23, 19, 15, 204), 1.0, 0.4, true)

	# Светлая полоса вдоль верхней кромки: лента получает объём и не
	# превращается в плоский красный треугольник.
	for i in range(scarf.size() - 1):
		var a: Vector2 = left[i].lerp(right[i], 0.28)
		var b: Vector2 = left[i + 1].lerp(right[i + 1], 0.28)
		var taper := 1.0 - float(i) / float(scarf.size())
		ink.line(a.x, a.y, b.x, b.y, 1.0 * taper + 0.25,
			ink.rgba(201, 53, 58, 230), 0.55, 0.15)
	# Тёмная нижняя кромка и разделённый кончик.
	for i in range(0, scarf.size() - 1, 2):
		var a: Vector2 = left[i].lerp(right[i], 0.82)
		var b: Vector2 = left[i + 1].lerp(right[i + 1], 0.82)
		ink.line(a.x, a.y, b.x, b.y, 0.7, ink.RED_DARK, 0.55, 0.2)
	var tip0: Dictionary = scarf[scarf.size() - 1]
	var tip1: Dictionary = scarf[maxi(0, scarf.size() - 2)]
	var tdx: float = tip0.x - tip1.x
	var tdy: float = tip0.y - tip1.y
	var td := sqrt(tdx * tdx + tdy * tdy) + 0.001
	tdx /= td
	tdy /= td
	ink.line(tip0.x, tip0.y, tip0.x + tdx * 4.0 - tdy * 2.4, tip0.y + tdy * 4.0 + tdx * 2.4,
		0.8, ink.RED_DARK, 0.7, 0.3)
	ink.line(tip0.x, tip0.y, tip0.x + tdx * 3.2 + tdy * 2.0, tip0.y + tdy * 3.2 - tdx * 2.0,
		0.7, ink.RED_DARK, 0.6, 0.3)

	var n := neck()
	ink.blob(n.x, n.y, 3.0, ink.RED_DARK, ink.INK, 1.1, 1.0, 0.4, 10, 0.1)
	ink.line(n.x - 1.2, n.y - 0.8, n.x + 1.4, n.y + 1.0, 0.8, ink.RED, 0.75, 0.2)
