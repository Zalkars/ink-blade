extends RefCounted

## Визуал игрока в стиле 0.2 (тело, плащ, шарф, кисть-клинок, тень и аура лечения).
## Рисование читается сбоку: один глаз, профиль клинка и живой шарф.
## Все тайминги атаки, рывка и лечения приходят из actor-скрипта.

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
	return Vector2(cx() - float(facing) * 10.5, y + 16.0)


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
	var wind := -float(facing) * (18.0 + minf(speed * 0.15, 20.0) + (10.0 if dash_active else 0.0))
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
		p.y = p.y + pvy + 0.26 + flutter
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


func blade_angle() -> float:
	# The resting blade points forward-down, like a lowered guard. The brush
	# hangs a little flatter so the two weapons never read as the same stick.
	var rest := 0.22 if weapon_id == "weapon.brush" else 0.28
	var ang := rest + sin(t * 2.1) * 0.032
	if not grounded:
		ang = rest + 0.20
	if dash_active:
		ang = rest + 0.42
	if healing:
		ang = rest + 0.66
	if attack == null:
		return ang
	var a: Dictionary = attack
	var k: float
	if a.t < a.windup:
		k = -0.18 * (a.t / maxf(0.001, a.windup))
	elif a.t < a.windup + a.active:
		k = 1.0 - pow(1.0 - (a.t - a.windup) / maxf(0.001, a.active), 3.0)
	else:
		k = 1.0
	var out: float
	if a.dir == "fwd":
		out = lerpf(-1.32, 1.28, k)
	elif a.dir == "up":
		# A short overhead sweep that ends above the head, clear of the face.
		out = lerpf(-0.35, -1.78, k)
	else:
		out = lerpf(0.35, 2.72, k)
	# A grounded side or down slash stops at the floor: the tip and the painted
	# trail end together instead of the blade stabbing through the ground.
	if grounded and a.dir != "up":
		out = minf(out, _ground_cap())
	if a.has("recover"):
		var recovery := clampf((a.t - a.windup - a.active) / maxf(a.recover, 0.001), 0.0, 1.0)
		return lerp_angle(out, rest, recovery * recovery * (3.0 - 2.0 * recovery))
	return out


## Length from the hand to the blade tip for the current weapon.
func _weapon_reach() -> float:
	return 40.0 if weapon_id == "weapon.brush" else 37.0


## Largest downward blade angle that still keeps the tip above the floor.
func _ground_cap() -> float:
	return asin(clampf(19.0 / _weapon_reach(), 0.0, 0.99))


## Hand position in body space. Overhead slashes lift the hand so the blade
## clears the horns instead of slicing through the face.
func _hand_pos(bob: float) -> Vector2:
	var base := Vector2(15.0, -18.0 - bob)
	if attack == null:
		return base
	var a: Dictionary = attack
	var k := clampf((a.t - a.windup * 0.55) / maxf(a.active + a.windup * 0.45, 0.001), 0.0, 1.0)
	if a.dir == "up":
		base += Vector2(-2.0, -9.5) * k
	elif a.dir == "down":
		base += Vector2(1.0, 3.2) * k
	return base


func draw() -> void:
	var ink := InkR
	if dead:
		return
	ink.stroke_batch_begin()
	ink.save()
	var lean := -hurt_t * 30.0
	if grounded and absf(vx) > 20.0:
		# A runner leans into the direction of travel, never away from it.
		lean += minf(absf(vx) * 0.014, 4.2)
	if dash_active:
		lean += 7.0
	var attack_squash := 1.0
	if attack != null:
		if attack.t < attack.windup:
			# A short coil before the swing: the body sinks instead of waiting flat.
			var coil := clampf(attack.t / maxf(attack.windup, 0.001), 0.0, 1.0)
			lean -= 4.0 * coil
			attack_squash = 1.0 - 0.035 * coil
		else:
			var swing := clampf((attack.t - attack.windup) / maxf(attack.active, 0.001), 0.0, 1.0)
			lean += sin(swing * PI) * 8.0
			attack_squash = 1.0 + sin(swing * PI) * 0.04
	ink.t_translate(cx(), y + h)
	ink.t_rotate_deg(lean * facing)
	ink.t_translate(-cx(), -y - h)

	var gy := ground_y
	if gy < 715.0:
		var shadow_air := clampf((gy - (y + h)) / 260.0, 0.0, 1.0)
		ink.ellipse_shadow(cx(), gy - 2.0, 17.0 * (1.0 - shadow_air * 0.45), 4.6, 0.22 * (1.0 - shadow_air * 0.6))

	_draw_scarf()

	if dash_active:
		# Three dry speed strokes behind the dash; the ghost trail supplies the body.
		for i in 3:
			var sx0 := cx() - float(facing) * (18.0 + float(i) * 8.0)
			var sy0 := y + 17.0 + float(i) * 7.0
			ink.line(sx0, sy0, sx0 - float(facing) * 15.0, sy0 + 1.0,
				2.0 - float(i) * 0.35, ink.INK_SOFT, 0.35 - float(i) * 0.07, 0.9)

	var flash := hurt_t > 0.0 and int(hurt_t * 34.0) % 2 == 0
	var body_fill := ink.RED if flash else ink.CREAM
	var body_alpha := 0.55 if (iframes > 0.0 and hurt_t <= 0.0 and not dash_active and int(t * 22.0) % 2 == 0) else 1.0

	ink.save()
	ink.t_translate(cx(), y + h)

	var sy := clampf(squash, 0.8, 1.12) * attack_squash
	if dash_active:
		sy *= 0.93
	var sx := 2.0 - sy
	ink.t_scale(float(facing) * sx, sy)

	var moving := grounded and absf(vx) > 20.0
	var walk := sin(run_phase) if moving else 0.0
	var air := not grounded
	var bob := absf(sin(run_phase)) * 1.2 if moving else sin(t * 2.2) * 0.7
	var flap := sin(t * 3.1) * 1.1 + sin(t * 1.7 + 1.0) * 0.5
	var sway := clampf(-vx * 0.012, -3.2, 3.2)
	var hand_pos := _hand_pos(bob)
	# Side strokes pass behind the torso; overhead and down strokes are in
	# front of the head so the arc is never cut in half by the silhouette.
	if attack == null or attack.dir == "fwd":
		_draw_swing(hand_pos)

	_draw_leg(-4.6, run_phase + PI, air, body_alpha, false)
	_draw_cloak(body_fill, body_alpha, bob, flap, sway, air)
	_draw_leg(3.6, run_phase, air, body_alpha, true)
	_draw_belt(body_alpha, sway)

	# Задняя рука: короткий рукав и тёмная кисть вдоль левого края.
	var back_arm := [Vector2(-8.5, -30 - bob), Vector2(-10.2, -25), Vector2(-9.4, -19.5)]
	ink.poly(back_arm, 3.8, ink.INK, body_alpha, 0.7)
	ink.poly(back_arm, 2.1, body_fill, body_alpha, 0.7)
	ink.blob(-9.3, -19.0, 1.7, ink.INK, null, 1.0, body_alpha, 0.3, 10, 0.12, false)

	# The coat flashes red on a hit, but the paper face stays readable.
	_draw_head(ink.CREAM, body_alpha, bob, flash)
	if attack != null and attack.dir != "fwd":
		_draw_swing(hand_pos)

	# Передняя рука держит рукоять: сначала тёмный контур, затем светлый рукав.
	var shoulder := Vector2(3.6, -30.5 - bob)
	var elbow := shoulder.lerp(hand_pos, 0.52) + Vector2(-1.6, 2.0)
	# Тёмный рукав читается на светлом плаще; красная манжета отмечает кисть.
	ink.poly([shoulder, elbow, hand_pos], 3.8, ink.INK, body_alpha, 0.55)
	ink.line(hand_pos.x - 1.4, hand_pos.y - 1.2, hand_pos.x + 0.3, hand_pos.y + 0.4,
		1.3, ink.RED, 0.9 * body_alpha, 0.2)
	_draw_weapon(body_alpha, hand_pos)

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


## Одна нога: бедро, голень и ботинок. Задняя нога слегка темнее и уже.
func _draw_leg(hip_x: float, phase: float, air: bool, alpha: float, front: bool) -> void:
	var ink := InkR
	var swing := 0.0
	var lift := 0.0
	var knee := Vector2(hip_x, -7.5)
	var ankle := Vector2(hip_x, -1.2)
	if air:
		knee = Vector2(hip_x + (2.0 if front else -2.5), -7.0)
		ankle = Vector2(hip_x + (4.0 if front else -4.0), -3.0)
	else:
		swing = sin(phase) * (5.2 if front else 4.4)
		lift = maxf(0.0, sin(phase)) * 1.5
		knee = Vector2(hip_x + swing * 0.42, -7.4)
		ankle = Vector2(hip_x + swing, -1.2 - lift)
	var hip := Vector2(hip_x, -13.0)
	var sleeve := ink.INK
	if not front:
		sleeve = ink.rgba(23, 19, 15, 225)
	ink.poly([hip, knee, ankle], 3.0 if front else 2.7, sleeve, alpha, 0.5)
	# Boot: a small wedge with a pointed toe, never a bare line.
	var toe := 3.8 if front else 3.4
	var boot := [
		Vector2(ankle.x - 2.1, ankle.y - 1.4),
		Vector2(ankle.x + toe, ankle.y - 1.0),
		Vector2(ankle.x + toe + 0.6, ankle.y + 0.6),
		Vector2(ankle.x - 2.4, ankle.y + 0.7),
	]
	ink.fill_poly(boot, ink.INK, alpha, 0.35)
	if front:
		ink.line(ankle.x - 1.2, ankle.y - 0.4, ankle.x + toe - 0.6, ankle.y - 0.1,
			0.8, ink.CREAM, 0.28 * alpha, 0.2)


## Плащ: короткий спереди, длиннее сзади, с рваным низом и внутренней тенью.
func _draw_cloak(body_fill: Color, alpha: float, bob: float, flap: float, sway: float, air: bool) -> void:
	var ink := InkR
	var hem_lift := 2.2 if air else 0.0
	var cloak := [
		Vector2(-11.0, -32.0 - bob), Vector2(-12.6, -28.0 - bob),
		Vector2(-13.2, -20.0 + sway * 0.25), Vector2(-12.4 + sway * 0.35, -13.0),
		Vector2(-10.6, -9.6 + flap * 0.3 - hem_lift),
		Vector2(-5.7, -12.8 - hem_lift),
		Vector2(-1.2, -9.4 + flap * 0.4 - hem_lift),
		Vector2(4.2, -12.6 - hem_lift),
		Vector2(9.6, -10.0 + flap * 0.5 - hem_lift),
		Vector2(11.4 + sway * 0.2, -14.5),
		Vector2(12.4, -21.0), Vector2(11.8, -27.5),
		Vector2(8.0, -33.0 - bob), Vector2(0.0, -34.0 - bob),
	]
	ink.srand(900)
	ink.fill_poly(cloak, body_fill, alpha, 0.9)
	ink.poly(cloak, 2.1, ink.INK, alpha, 0.9, true)

	# Внутренняя тень вдоль спины и две складки вместо случайных пятен.
	ink.fill_poly([
		Vector2(-11.0, -31.0), Vector2(-12.4, -20.0), Vector2(-11.2, -11.0),
		Vector2(-8.0, -12.0), Vector2(-8.0, -28.0),
	], ink.rgba(23, 19, 15, 52), alpha, 0.7)
	ink.poly([Vector2(-4.6, -31.0), Vector2(-5.4, -21.0), Vector2(-4.6, -12.0)],
		0.9, ink.rgba(23, 19, 15, 72), alpha, 0.6)
	ink.poly([Vector2(3.4, -31.0), Vector2(4.6, -22.0), Vector2(3.8, -14.0)],
		0.8, ink.rgba(23, 19, 15, 58), alpha, 0.6)
	# Передний борт плаща и маленькая красная застёжка.
	ink.poly([Vector2(5.2, -30.0), Vector2(6.6, -22.0), Vector2(7.8, -14.0)],
		0.9, ink.rgba(23, 19, 15, 110), alpha, 0.5)
	ink.blob(6.4, -25.0, 1.1, ink.RED, null, 1.0, 0.9 * alpha, 0.2, 8, 0.1, false)


func _draw_belt(alpha: float, sway: float) -> void:
	var ink := InkR
	ink.poly([Vector2(-10.2, -20.4), Vector2(10.6, -21.2)], 3.3, ink.RED, alpha, 0.35)
	ink.poly([Vector2(-9.8, -19.0), Vector2(10.2, -19.8)], 0.9, ink.RED_DARK, alpha, 0.4)
	ink.blob(9.8, -20.6, 2.5, ink.RED, ink.INK, 1.0, alpha, 0.35)
	ink.blob(9.5, -20.9, 0.8, ink.CREAM, null, 1.0, 0.55 * alpha, 0.2, 8, 0.08, false)
	# Хвост пояса живёт отдельно и отстаёт при беге.
	var tail := [
		Vector2(10.2, -19.6), Vector2(12.0 + sway * 0.4, -14.0),
		Vector2(10.4 + sway, -8.4), Vector2(12.4 + sway, -9.8),
		Vector2(13.4 + sway * 0.8, -14.6), Vector2(11.6, -20.0),
	]
	ink.fill_poly(tail, ink.RED, alpha, 0.55)
	ink.poly(tail, 0.8, ink.RED_DARK, alpha, 0.4, true)
	ink.line(10.9, -18.8, 11.4 + sway, -12.0, 0.6, ink.CREAM, 0.3 * alpha, 0.2)


func _draw_head(body_fill: Color, alpha: float, bob: float, flash: bool) -> void:
	var ink := InkR
	var hb := bob
	# Рога рисуются до головы, чтобы их основания не торчали поверх контура.
	var ear_w := sin(t * 2.7) * 0.9
	ink.fill_poly([
		Vector2(-6.8, -45.6 - hb), Vector2(-9.2 + ear_w * 0.4, -53.0 - hb),
		Vector2(-11.4 + ear_w * 0.7, -62.2 - hb), Vector2(-9.2 + ear_w * 0.7, -63.0 - hb),
		Vector2(-5.4 + ear_w * 0.3, -54.0 - hb), Vector2(-1.2, -47.0 - hb),
	], ink.INK, alpha, 0.7)
	ink.line(-9.4 + ear_w * 0.6, -57.5 - hb, -10.8 + ear_w * 0.7, -61.6 - hb,
		1.0, ink.RED, 0.8 * alpha, 0.2)
	ink.fill_poly([
		Vector2(6.8, -47.0 - hb), Vector2(11.4, -45.6 - hb),
		Vector2(13.8 - ear_w * 0.3, -53.0 - hb), Vector2(16.0 - ear_w * 0.7, -61.4 - hb),
		Vector2(13.8 - ear_w * 0.7, -62.4 - hb), Vector2(10.4 - ear_w * 0.4, -54.0 - hb),
	], ink.INK, alpha, 0.7)
	ink.line(13.4 - ear_w * 0.5, -57.0 - hb, 15.2 - ear_w * 0.7, -60.8 - hb,
		1.0, ink.RED, 0.8 * alpha, 0.2)

	var head := [
		Vector2(-9.0, -35.0 - hb), Vector2(-8.4, -43.6 - hb), Vector2(-3.0, -49.2 - hb),
		Vector2(4.6, -49.6 - hb), Vector2(10.4, -45.2 - hb), Vector2(12.2, -38.6 - hb),
		Vector2(10.4, -33.4 - hb), Vector2(5.6, -31.2 - hb), Vector2(-2.4, -31.4 - hb),
		Vector2(-7.6, -32.6 - hb),
	]
	ink.srand(901)
	ink.fill_poly(head, body_fill, alpha, 0.65)
	ink.poly(head, 2.2, ink.INK, alpha, 0.65, true)
	# Мягкая тень у челюсти: голова не сливается с плащом.
	ink.fill_poly([
		Vector2(-3.0, -33.0 - hb), Vector2(7.6, -33.0 - hb),
		Vector2(8.6, -35.6 - hb), Vector2(-1.0, -35.4 - hb),
	], ink.rgba(23, 19, 15, 34), alpha, 0.4)

	# Один глаз в профиль: белок не нужен, красная радужка читается издалека.
	var eye_x := 6.2
	var eye_y := -39.4 - hb
	var iris := ink.GOLD if healing and not flash else ink.RED_BRIGHT
	var blink := blink_t < 0.0
	var squint := hurt_t > 0.06
	if squint:
		# A squeezed red eye keeps the face alive during the hit flash.
		ink.line(3.2, eye_y + 1.1, 9.4, eye_y - 0.4, 2.2, iris, 0.85 * alpha, 0.2)
		ink.line(2.4, eye_y - 1.5, 10.2, eye_y - 2.5, 1.5, ink.INK, alpha, 0.2)
		ink.line(9.4, eye_y - 0.4, 10.7, eye_y + 0.9, 1.0, ink.INK, 0.75 * alpha, 0.2)
	elif blink:
		ink.line(2.6, eye_y, 9.8, eye_y - 0.2, 1.5, ink.INK, alpha, 0.2)
		ink.line(9.8, eye_y - 0.2, 10.8, eye_y + 0.9, 1.0, ink.INK, 0.75 * alpha, 0.2)
	else:
		var almond := [
			Vector2(2.5, eye_y + 0.4), Vector2(4.2, eye_y - 2.0),
			Vector2(6.6, eye_y - 2.6), Vector2(9.2, eye_y - 1.4),
			Vector2(10.4, eye_y + 0.2), Vector2(8.6, eye_y + 1.7),
			Vector2(6.0, eye_y + 2.1), Vector2(3.9, eye_y + 1.5),
		]
		ink.fill_poly(almond, iris, alpha, 0.45)
		ink.poly(almond, 1.1, ink.INK, alpha, 0.4, true)
		# Тёмный зрачок и блик: взгляд направлен вперёд, а не в камеру.
		ink.circle(7.5, eye_y + 0.1, 1.15, ink.INK, null, 1.0, 0.9 * alpha, 0.3, 10, false)
		ink.blob(5.7, eye_y - 0.9, 0.8, ink.CREAM, null, 1.0, 0.9 * alpha, 0.1, 8, 0.08, false)
		# Бровь задаёт выражение и не даёт глазу «плавать» по лицу.
		ink.line(2.4, eye_y - 4.0, 9.2, eye_y - 4.7, 1.15, ink.INK, 0.72 * alpha, 0.2)
		# Красная боевая метка на щеке.
		ink.line(8.4, eye_y + 4.6, 10.6, eye_y + 3.9, 1.0, ink.RED, 0.75 * alpha, 0.2)

	# Узел шарфа у основания шеи.
	var n := Vector2(-9.6, -30.0 - hb)
	ink.blob(n.x, n.y, 2.5, ink.RED_DARK, ink.INK, 1.0, alpha, 0.35, 10, 0.1)
	ink.line(n.x - 1.0, n.y - 0.5, n.x + 1.1, n.y + 0.7, 0.7, ink.RED, 0.8 * alpha, 0.2)


func _draw_weapon(alpha: float, hand: Vector2) -> void:
	var ink := InkR
	var brush := weapon_id == "weapon.brush"
	var ang := blade_angle()
	var dx := cos(ang)
	var dy := sin(ang)
	var nx := -dy
	var ny := dx
	var hx := hand.x
	var hy := hand.y
	var handle := 13.0 if brush else 11.0
	var blade_len := 27.0 if brush else 26.0
	var bx := hx + dx * handle
	var by := hy + dy * handle
	var ex := hx + dx * (handle + blade_len)
	var ey := hy + dy * (handle + blade_len)

	# Рукоять и красная обмотка.
	ink.line(hx - dx * 2.5, hy - dy * 2.5, bx, by, 3.6, ink.INK, alpha, 0.35)
	for i in 3:
		var k := 1.6 + float(i) * 2.3
		var px := hx + dx * k
		var py := hy + dy * k
		ink.line(px + nx * 1.5, py + ny * 1.5, px - nx * 1.5, py - ny * 1.5,
			0.8, ink.RED, 0.9 * alpha, 0.1)
	# Гарда.
	ink.line(bx + nx * 3.2, by + ny * 3.2, bx - nx * 3.2, by - ny * 3.2,
		2.4, ink.RED, alpha, 0.3)

	if brush:
		# Кисть: пушистый тёмный наконечник и красная скрепка вместо гарды.
		var tuft := [
			Vector2(bx + nx * 3.4, by + ny * 3.4),
			Vector2(ex - dx * 2.0 + nx * 4.4, ey - dy * 2.0 + ny * 4.4),
			Vector2(ex + nx * 2.0, ey + ny * 2.0),
			Vector2(ex + dx * 2.2, ey + dy * 2.2),
			Vector2(ex - nx * 1.6, ey - ny * 1.6),
			Vector2(ex - dx * 2.0 - nx * 3.6, ey - dy * 2.0 - ny * 3.6),
			Vector2(bx - nx * 3.4, by - ny * 3.4),
		]
		ink.srand(944)
		ink.fill_poly(tuft, ink.INK, alpha, 0.8)
		ink.poly(tuft, 1.1, ink.INK, alpha, 0.55, true)
		# Влажный край кисти и три отдельных волоска.
		ink.line(ex - nx * 0.6, ey - ny * 0.6, ex + dx * 2.4, ey + dy * 2.4,
			1.2, ink.RED_DARK, 0.85 * alpha, 0.3)
		for strand in 3:
			var s := (float(strand) - 1.0) * 2.2
			var tip := Vector2(ex, ey) + Vector2(nx, ny) * s + Vector2(dx, dy) * (3.0 + absf(s))
			ink.line(ex + nx * s * 0.5, ey + ny * s * 0.5, tip.x, tip.y,
				1.0, ink.INK, 0.9 * alpha, 0.2)
		ink.line(bx + nx * 3.0, by + ny * 3.0, bx - nx * 3.0, by - ny * 3.0,
			2.0, ink.RED, 0.95 * alpha, 0.25)
	else:
		# Клинок: узкое тело, светлая режущая кромка и красная влажная спинка.
		var blade := [
			Vector2(bx + nx * 3.1, by + ny * 3.1),
			Vector2(ex - dx * 3.0 + nx * 2.3, ey - dy * 3.0 + ny * 2.3),
			Vector2(ex + dx * 4.0, ey + dy * 4.0),
			Vector2(ex - nx * 1.0, ey - ny * 1.0),
			Vector2(bx - nx * 2.0, by - ny * 2.0),
		]
		ink.fill_poly(blade, ink.INK, alpha, 0.5)
		ink.poly(blade, 1.0, ink.INK, alpha, 0.4, true)
		ink.line(bx - nx * 1.5, by - ny * 1.5, ex - dx * 1.4 - nx * 1.0,
			ey - dy * 1.4 - ny * 1.0, 0.9, ink.CREAM, 0.62 * alpha, 0.2)
		ink.line(bx + nx * 1.7, by + ny * 1.7, ex - dx * 4.0 + nx * 1.4,
			ey - dy * 4.0 + ny * 1.4, 0.8, ink.RED, 0.55 * alpha, 0.2)
		ink.blob(ex - dx * 7.0 + nx * 0.6, ey - dy * 7.0 + ny * 0.6,
			1.0, ink.CREAM, null, 1.0, 0.35 * alpha, 0.2, 8, 0.08, false)

	# Кисть руки поверх рукояти.
	ink.blob(hx, hy, 1.9, ink.INK, null, 1.0, alpha, 0.3, 10, 0.1, false)
	ink.line(hx + nx * 1.4, hy + ny * 1.4, hx - nx * 1.4, hy - ny * 1.4,
		0.7, ink.RED, 0.85 * alpha, 0.1)


func _draw_swing(hand: Vector2) -> void:
	# Paint only: the actor owns all attack timings, reach and hit detection.
	if attack == null or attack.t < attack.windup:
		return
	var progress := clampf((attack.t - attack.windup) / maxf(attack.active, 0.001), 0.0, 1.0)
	var fade := 1.0
	if progress >= 1.0:
		fade = 1.0 - clampf((attack.t - attack.windup - attack.active) / maxf(float(attack.get("recover", 0.15)), 0.001), 0.0, 1.0)
	if fade <= 0.0:
		return
	# The trail pivots exactly at the drawn hand, in the same scaled body space
	# as the weapon; the arc can never float beside the blade.
	var pivot := hand
	var start := -1.32
	var sweep := 2.6
	if attack.dir == "up":
		start = -0.35
		sweep = -1.43
	elif attack.dir == "down":
		# A grounded downswing ends at the floor instead of sweeping through it;
		# airborne pogo slashes still follow the blade all the way down.
		start = -0.55 if grounded else 0.35
		sweep = 1.10 if grounded else 2.37
	var eased := 1.0 - pow(1.0 - progress, 3.0)
	var finish := start + sweep * maxf(0.1, eased)
	var heavy: bool = attack.step >= 3
	# The painted stroke ends at exactly the same floor line as the blade.
	var floor_cap := 0.0
	if grounded:
		floor_cap = _ground_cap()
		if sweep > 0.0:
			finish = minf(finish, floor_cap)
	var radius := _weapon_reach() + float(attack.step) * 0.8 + (2.0 if heavy else 0.0)
	var width0 := 2.2 if heavy else 1.6
	var width1 := 10.5 if heavy else 7.4
	var wet := trail_color
	if weapon_id == "weapon.brush":
		wet = InkR.INK_SOFT
	InkR.save()
	InkR.t_translate(pivot.x, pivot.y)
	InkR.srand(918 + int(attack.step))
	# Layered brush strokes, not a solid scythe: a soft body, a narrow wet
	# edge, a short glint at the lead and a few paint droplets.
	InkR.taper_arc(0, 0, radius - 2.8, start, finish, width0, width1 * 0.72,
		InkR.INK, fade * 0.46, 1.2)
	InkR.taper_arc(0, 0, radius + 1.2, start + sweep * 0.04, finish,
		width0 * 0.8, width1 * 0.30, wet, fade * 0.78, 0.9)
	# The old arc carried a cream highlight across most of its length. Limiting
	# it to the last quarter read as a small tip glint, not a brush stroke.
	InkR.taper_arc(0, 0, radius + 2.0, lerpf(start, finish, 0.48), finish,
		0.45, 1.25, InkR.CREAM, fade * 0.52, 0.35)
	# A dry inner streak ties the arc to the hand without a second blade.
	InkR.taper_arc(0, 0, radius - 13.0, start + sweep * 0.20, finish,
		0.3, width1 * 0.14, InkR.INK, fade * 0.20, 0.8)
	if heavy:
		InkR.taper_arc(0, 0, radius + 4.4, start + sweep * 0.06, finish,
			0.8, 2.8, trail_color, fade * 0.44, 0.9)
		InkR.taper_arc(0, 0, radius + 7.2, lerpf(start, finish, 0.62), finish,
			0.4, 1.0, InkR.CREAM, fade * 0.34, 0.4)
	# Tapered flicks past the leading edge finish the stroke in a point.
	var flick := 0.13 * signf(sweep)
	InkR.taper_arc(0, 0, radius + 2.0, finish - flick * 0.35, finish,
		1.1, 0.15, wet, fade * 0.50, 0.5)
	# Only the leading edge glows; the whole arc does not pulse.
	if progress < 0.97:
		var lead := start + sweep * maxf(0.1, eased)
		if grounded and sweep > 0.0:
			lead = minf(lead, floor_cap)
		var lx := cos(lead) * (radius + 1.0)
		var ly := sin(lead) * (radius + 1.0)
		InkR.srand(931)
		InkR.blob(lx, ly, 2.5 if heavy else 1.8, InkR.CREAM, null, 1.0,
			fade * 0.8, 0.5, 8, 0.14, false)
		# Two droplets thrown off the leading edge, kept small so they read
		# as paint rather than debris.
		for i in 2:
			var da := lead - sweep * (0.035 + float(i) * 0.04)
			var dr := radius + 3.0 + float(i) * 2.5
			InkR.blob(cos(da) * dr, sin(da) * dr, 1.2 - float(i) * 0.3,
				InkR.RED, null, 1.0, fade * (0.55 - float(i) * 0.12), 0.3, 8, 0.1, false)
	InkR.restore()


func _draw_scarf() -> void:
	var ink := InkR
	if scarf.size() < 3:
		return
	var widths := [5.0, 4.9, 4.7, 4.4, 4.0, 3.5, 3.0, 2.5, 2.1, 1.7, 1.3, 0.9]
	var left: Array = []
	var right: Array = []
	for i in range(scarf.size()):
		var prev: Dictionary = scarf[maxi(0, i - 1)]
		var nextp: Dictionary = scarf[mini(scarf.size() - 1, i + 1)]
		var dx: float = nextp.x - prev.x
		var dy: float = nextp.y - prev.y
		var d := sqrt(dx * dx + dy * dy) + 0.001
		dx /= d
		dy /= d
		var wid: float = widths[i] if i < widths.size() else 0.8
		left.append(Vector2(scarf[i].x - dy * wid, scarf[i].y + dx * wid))
		right.append(Vector2(scarf[i].x + dy * wid, scarf[i].y - dx * wid))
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
