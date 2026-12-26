extends RefCounted

## Визуал Часового в стиле 0.2 (независимый от legacy-скриптов).

var x := -20.0
var y := -20.0
var w := 40.0
var h := 40.0
var t := 0.0
var hurt_t := 0.0
var hp := 3.0
var max_hp := 3.0
var pip_t := 0.7
var charge := 0.0
var charging := false
var anchor_x := 0.0
var look_pos := Vector2(100.0, 0.0)
var lid := 0.0
var muzzle := 0.0
var shot_dir := Vector2.RIGHT


func _init(_unused = null, px := -20.0, py := -20.0) -> void:
	x = px
	y = py
	anchor_x = px


func cx() -> float:
	return x + w * 0.5


func cy() -> float:
	return y + h * 0.5


func draw() -> void:
	var ink := InkR
	ink.save()
	ink.t_translate(cx(), cy())
	ink.t_rotate_deg(sin(t * 28.0) * hurt_t * 65.0)
	ink.t_scale(1.0 + hurt_t * 0.7, 1.0 - hurt_t * 0.6)
	ink.t_translate(-cx(), -cy())
	var flash := hurt_t > 0.0 and int(hurt_t * 50.0) % 2 == 0
	var fill := ink.RED if flash else ink.CREAM

	ink.ellipse_shadow(cx(), cy() + 35.0, 17.0, 4.2, 0.16)
	for i in range(4):
		var ox := -15.0 + float(i) * 10.0
		var ph := t * 2.2 + float(i) * 1.4
		var sway2 := sin(ph) * 3.0 - shot_dir.x*muzzle*5
		var knee := Vector2(cx() + ox * 1.6 + sway2, cy() + 22.0 + cos(ph)*2 - charge*6)
		var foot := Vector2(cx() + ox * 1.85 + sway2, cy() + 34.0 - maxf(0,sin(ph))*3 + muzzle*4)
		ink.poly([Vector2(cx() + ox, cy() + 10.0), knee, foot],
			2.6, ink.INK, 0.92, 0.5)
		ink.line(foot.x - 2.4, foot.y, foot.x + 3.0, foot.y, 2.0, ink.INK, 0.92, 0.2)
		ink.blob(knee.x, knee.y, 1.1, ink.RED_DARK, null, 1.0, 0.7, 0.2, 8, 0.1, false)

	if charging:
		var k := charge / 0.55
		# Segmented charge ring stays close to the rim instead of a wide halo.
		ink.save()
		for i in 3:
			var a0 := t * 2.4 + float(i) * TAU / 3.0
			ink.arc(cx(), cy(), 23.0 + (1.0 - k) * 8.0, a0, a0 + 1.25,
				1.6, ink.RED, 0.26 + k * 0.5, 0.5)
		ink.restore()

	ink.srand(int(anchor_x))
	ink.blob(cx(), cy(), 21, fill, ink.INK, 2.2, 1.0, 0.85, 16, 0.08)
	ink.line(cx()-15, cy()-2, cx()-9, cy()+6, 1.5, ink.INK, 0.21, 0.2)
	var gaze := (look_pos - Vector2(cx(),cy())).limit_length(1)
	var ex := cx() + gaze.x * 6
	var ey := cy() + gaze.y * 6
	ink.save()
	ink.t_translate(ex,ey)
	ink.t_scale(1,maxf(0.1,1-lid))
	ink.t_translate(-ex,-ey)
	if lid>0.88:
		ink.line(ex - 10, ey, ex + 10, ey, 3, ink.INK, 1, 0.2)
	else:
		ink.circle(ex, ey, 12, ink.PAPER_LIGHT, ink.INK, 2.3, 1, 0.3, 20)
		ex += gaze.x * 3
		ey += gaze.y * 3
		ink.circle(ex, ey, 6.7 + charge * 3, ink.RED_BRIGHT if charging else ink.RED, null, 1, 1, 0.2, 16, false)
		ink.circle(ex, ey, 4, ink.INK, null, 1, 1, 0.1, 14, false)
		ink.circle(ex+1.6, ey-2, 1.45, ink.PAPER_LIGHT, null, 1, 1, 0.1, 9, false)

	ink.restore()
	if muzzle > 0.0:
		# A short, bright muzzle star on the body rim, in the actual shot direction.
		var mx := cx() + shot_dir.x * 23.0
		var my := cy() + shot_dir.y * 23.0
		var a := atan2(shot_dir.y, shot_dir.x)
		for i in 3:
			var an := a + (float(i) - 1.0) * 0.55
			var length := 8.0 + 7.0 * muzzle + float(i % 2) * 3.0
			ink.line(mx, my, mx + cos(an) * length, my + sin(an) * length,
				2.2 - float(i) * 0.4, ink.RED_BRIGHT, muzzle * 0.85, 0.4)
		ink.blob(mx, my, 4.0 * muzzle, ink.PAPER_LIGHT, null, 1.0, muzzle * 0.9, 0.5, 8, 0.15, false)
		ink.arc(mx, my, 7.0 + (1.0 - muzzle) * 12.0, 0.0, TAU, 1.4,
			Color(ink.RED, muzzle * 0.5), 0.3)

	ink.restore()
	_draw_pips()


func _draw_pips() -> void:
	if hp >= max_hp or max_hp >= 90.0:
		return
	var alpha := minf(0.7, pip_t)
	var gap := 7.0
	var first := cx() - (max_hp - 1.0) * 0.5 * gap
	var py := y - 14.0
	if max_hp > 1:
		InkR.line(first, py, first + (max_hp - 1.0) * gap, py,
			0.8, InkR.INK, 0.32, 0.4)
	for i in range(int(max_hp)):
		var px := first + float(i) * gap
		if float(i) < hp:
			InkR.circle(px, py, 2.1, InkR.RED, InkR.INK, 0.7, alpha, 0.25, 14)
		else:
			InkR.circle(px, py, 1.8, null, InkR.INK, 0.8, alpha * 0.5, 0.25, 14)
