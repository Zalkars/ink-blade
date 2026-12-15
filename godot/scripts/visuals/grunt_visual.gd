extends RefCounted

## Визуал Ползуна в стиле 0.2 (независимый от legacy-скриптов).
## Низкий колючий слизень: хвост, четыре лапы, большой глаз и рот-пасть.
## Координаты локальные для узла; тело стоит на gy = y + h.

var x := -28.0
var y := -16.0
var w := 56.0
var h := 36.0
var spawn_x := 0.0
var spawn_y := 0.0
var facing := -1
var t := 0.0
var hurt_t := 0.0
var hp := 2.0
var max_hp := 2.0
var pip_t := 0.7
var leg_phase := 0.0
var glow := 0.0
var state := "patrol"


func _init(_unused = null, px := -28.0, py := -16.0) -> void:
	x = px
	y = py
	spawn_x = px
	spawn_y = py


func cx() -> float:
	return x + w * 0.5


func cy() -> float:
	return y + h * 0.5


func draw() -> void:
	var ink := InkR
	var gy := y + h
	ink.ellipse_shadow(cx(), gy - 2.0, 26.0, 5.0, 0.2)

	ink.save()
	ink.t_translate(cx(), gy)
	ink.t_rotate_deg(-hurt_t * 48.0)
	var breathe := sin(t * 3.0) * 0.9
	var squash := (1.0 + glow * 0.08) if state == "windup" else 1.0
	ink.t_translate(0, -breathe)
	ink.t_scale(float(facing) * (1.0 + hurt_t * 0.5), (2.0 - squash) * (1.0 - hurt_t * 0.6))

	var flash := hurt_t > 0.0 and int(hurt_t * 50.0) % 2 == 0
	var fill := ink.RED if flash else ink.CREAM
	var back := ink.RED if flash else ink.rgba(23, 19, 15, 30)

	# Хвост: сужается и загибается вверх, а не тонкая антенна.
	var tail := sin(t * 3.4 + 0.7) * 3.0
	ink.fill_poly([
		Vector2(-23.5, -16.0), Vector2(-29.0, -18.5),
		Vector2(-34.0, -23.0 + tail * 0.4), Vector2(-37.0, -30.0 + tail),
		Vector2(-34.4, -31.0 + tail), Vector2(-31.0, -25.0 + tail * 0.5),
		Vector2(-25.5, -21.5), Vector2(-20.5, -18.5),
	], ink.INK, 1.0, 0.6)

	# Четыре короткие лапы с маленькими ступнями.
	for i in 4:
		var lx := -17.0 + float(i) * 10.0
		var swing := sin(leg_phase + float(i) * 1.7) * 2.4
		var foot_x := lx + swing
		ink.poly([
			Vector2(lx, -11.0), Vector2(foot_x * 0.5 + lx * 0.5, -6.0),
			Vector2(foot_x, -1.2),
		], 2.6, ink.INK, 1.0, 0.5)
		ink.line(foot_x - 1.8, -1.0, foot_x + 2.6, -1.0, 2.0, ink.INK, 1.0, 0.3)

	# Колючки рисуются раньше тела: их основания прячутся под контуром.
	for i in 4:
		var sx := -16.0 + float(i) * 9.0
		var sway2 := sin(t * 4.0 + float(i)) * 0.8
		ink.fill_poly([
			Vector2(sx - 4.0, -24.0), Vector2(sx + sway2, -34.0 - float(i % 2) * 2.0),
			Vector2(sx + 4.0, -24.0),
		], ink.INK, 1.0, 0.5)

	var body := [
		Vector2(-26.0, -10.0), Vector2(-25.0, -18.0), Vector2(-19.0, -24.0),
		Vector2(-9.0, -27.0), Vector2(4.0, -28.0), Vector2(16.0, -26.0),
		Vector2(25.0, -21.0), Vector2(30.0, -14.0), Vector2(31.0, -9.0),
		Vector2(27.0, -5.0), Vector2(18.0, -3.0), Vector2(4.0, -2.0),
		Vector2(-10.0, -3.0), Vector2(-20.0, -5.0), Vector2(-26.0, -8.0),
	]
	ink.srand(int(spawn_x + spawn_y) + 11)
	ink.fill_poly(body, fill, 1.0, 0.9)
	ink.poly(body, 2.2, ink.INK, 1.0, 0.8, true)

	# Светлая спина и несколько коротких рёберных штрихов.
	ink.fill_poly([
		Vector2(-20.0, -21.0), Vector2(-8.0, -26.0), Vector2(4.0, -26.5),
		Vector2(15.0, -24.0), Vector2(20.0, -20.0), Vector2(2.0, -18.5),
		Vector2(-12.0, -19.0),
	], back, 0.9, 0.7)
	for i in 3:
		var gx := -12.0 + float(i) * 10.0
		ink.line(gx, -20.0, gx + 3.0, -13.0, 0.8, ink.rgba(23, 19, 15, 60), 0.8, 0.5)

	# Пасть на конце морды: короткая тёмная щель с тремя зубами.
	ink.fill_poly([
		Vector2(24.4, -9.6), Vector2(30.6, -8.8), Vector2(29.8, -5.4),
		Vector2(23.8, -6.2),
	], ink.INK, 1.0, 0.4)
	for i in 3:
		ink.line(25.2 + float(i) * 1.7, -8.9, 25.8 + float(i) * 1.7, -6.8,
			0.7, ink.CREAM, 0.85, 0.1)
	ink.blob(29.4, -11.0, 0.8, ink.INK, null, 1.0, 1.0, 0.2, 8, 0.1, false)

	# Глаз: один, большой, с тяжёлым веком и красным зрачком.
	var eye_glow := glow
	var eye_x := 19.0
	var eye_y := -16.6
	ink.circle(eye_x, eye_y, 5.2 + eye_glow * 0.9, ink.CREAM, ink.INK, 1.6, 1.0, 0.35, 16)
	ink.circle(eye_x + 1.6, eye_y + 0.2, 2.5 + eye_glow * 0.5,
		ink.RED_BRIGHT if eye_glow > 0.35 else ink.RED, null, 1.0, 1.0, 0.25, 14, false)
	ink.blob(eye_x + 0.9, eye_y - 1.0, 0.75, ink.CREAM, null, 1.0, 0.9, 0.1, 8, 0.08, false)
	ink.line(13.8, -20.4, 23.6, -21.2, 1.3, ink.INK, 0.85, 0.2)
	ink.line(22.8, -21.2, 24.8, -19.4, 0.9, ink.INK, 0.7, 0.2)

	# Маленькая красная метка на носу и блик на спине.
	ink.line(16.0, -11.0, 21.0, -10.0, 0.9, ink.RED, 0.6, 0.2)
	ink.line(-14.0, -22.0, -25.0, -18.0, 0.8, ink.CREAM, 0.4, 0.2)

	ink.restore()
	_draw_pips()


func _draw_pips() -> void:
	if hp >= max_hp or max_hp >= 90.0:
		return
	var alpha := minf(0.7, pip_t)
	var py := y - 10.0
	var gap := 7.0
	var first := cx() - (max_hp - 1.0) * 0.5 * gap
	# Тонкая нить превращает точки в связку капель, а не в мусор над головой.
	if max_hp > 1:
		InkR.line(first, py, first + (max_hp - 1.0) * gap, py,
			0.6, InkR.INK, alpha * 0.25, 0.4)
	for i in range(int(max_hp)):
		var px := first + float(i) * gap
		if float(i) < hp:
			InkR.circle(px, py, 2.1, InkR.RED, InkR.INK, 0.7, alpha, 0.25, 14)
		else:
			InkR.circle(px, py, 1.8, null, InkR.INK, 0.8, alpha * 0.45, 0.25, 14)
