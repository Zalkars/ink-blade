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
var blink := false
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

	ink.ellipse_shadow(cx(), y + h + 4.0, 17.0, 4.2, 0.16)
	for i in range(4):
		var ox := -15.0 + float(i) * 10.0
		var ph := t * 2.2 + float(i) * 1.4
		var sway2 := sin(ph) * 4.0
		var knee := Vector2(cx() + ox * 1.15 + sway2, cy() + 27.0)
		var foot := Vector2(cx() + ox * 1.35 + sway2 * 1.3, cy() + 40.0)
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
		var ax := atan2(look_pos.y - cy(), look_pos.x - cx())
		ink.line(cx() + cos(ax) * 22.0, cy() + sin(ax) * 22.0, look_pos.x, look_pos.y,
			1.3, ink.RED, 0.16 + k * 0.3, 0.0, [4.0, 9.0])
		# The red aiming point from the art brief: a dot, four ticks and a pulse.
		var reticle := look_pos
		var pulse := 4.5 + sin(t * 9.0) * 1.2 + k * 1.5
		ink.circle(reticle.x, reticle.y, pulse, Color(ink.RED, 0.18), ink.RED, 1.1, 0.7, 0.3, 10)
		ink.blob(reticle.x, reticle.y, 1.8, ink.RED_BRIGHT, null, 1.0, 0.9, 0.2, 8, 0.1, false)
		for i in 4:
			var an := float(i) * TAU / 4.0 + PI / 4.0
			ink.line(reticle.x + cos(an) * (pulse + 2.0), reticle.y + sin(an) * (pulse + 2.0),
				reticle.x + cos(an) * (pulse + 6.0), reticle.y + sin(an) * (pulse + 6.0),
				1.0, ink.RED, 0.55, 0.3)

	ink.srand(int(anchor_x))
	ink.blob(cx(), cy(), 21, fill, ink.INK, 2.2, 1.0, 0.85, 16, 0.08)
	ink.hatch(ink.circle_pts(cx(), cy(), 20, 14), 9.0, 0.06)

	var ex := cx() + clampf((look_pos.x - cx()) * 0.06, -5.0, 5.0)
	var ey := cy() + clampf((look_pos.y - cy()) * 0.06, -4.0, 4.0)
	ink.blob(ex, ey, 10.5, ink.CREAM, ink.INK, 1.8, 1.0, 0.5, 11)
	if blink:
		ink.line(ex - 8.0, ey + 0.4, ex + 8.0, ey - 0.4, 3.4, ink.INK, 0.95, 0.3)
		ink.line(ex - 5.0, ey - 2.2, ex + 5.0, ey - 2.6, 0.9, ink.CREAM, 0.65, 0.2)
	else:
		ink.circle(ex, ey, 7.4, null, ink.rgba(23, 19, 15, 90), 0.9, 0.8, 0.4, 12)
		ink.blob(ex, ey, 5.4 + charge * 4.0, ink.RED_BRIGHT if charging else ink.RED,
			null, 2.0, 1.0, 0.3, 11, 0.11, false)
		ink.blob(ex, ey, 2.2 + charge * 0.8, ink.INK, null, 2.0, 1.0, 0.2, 10, 0.13, false)
		ink.blob(ex - 0.9, ey - 1.3, 0.9, ink.CREAM, null, 1.0, 0.9, 0.1, 6, 0.1, false)

	var tilt := -3.0 if charging else 0.0
	ink.poly([
		Vector2(ex - 8, ey - 11 + tilt), Vector2(ex, ey - 13),
		Vector2(ex + 7, ey - 11 - tilt),
	], 2.0, ink.INK, 1.0, 0.4)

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
