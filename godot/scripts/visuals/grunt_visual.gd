extends RefCounted

const BODY := preload("res://assets/illustrations/crawler.svg")

var facing := -1
var hurt_t := 0.0
var hp := 2.0
var max_hp := 2.0
var pip_t := 0.7
var leg_phase := 0.0
var walk := 0.0
var fold := 0.0
var reach := 0.0


func draw(canvas: Node2D, lean: float) -> void:
	var kind := EliteMod.elite_id(canvas)
	var skin := BODY
	if kind == EliteMod.ARMORED and not EliteMod.is_armor_broken(canvas):
		skin = preload("res://assets/illustrations/hound_armor.svg")
	elif kind == EliteMod.FRENZIED:
		skin = preload("res://assets/illustrations/hound_rage.svg")
	elif kind == EliteMod.TWIN:
		skin = preload("res://assets/illustrations/hound_twin.svg")
	var pair := kind == EliteMod.TWIN
	for layer in (2 if pair else 1):
		var origin := Vector2(facing*reach*2.0,20-absf(sin(leg_phase))*1.0*walk)
		if pair:
			origin += Vector2(facing * (9 - 18*layer), -3 + layer*3)
		var pose := Transform2D(deg_to_rad(lean*facing),origin)
		pose.x *= facing*(0.78 if pair else 1.0)
		pose.y *= 1.0 + clampf(fold, -0.08, 0.06)
		canvas.draw_set_transform_matrix(pose)
		for i in 4:
			var step := leg_phase + PI * (i+layer)
			var foot := Vector2(-19+i*12+cos(step)*4*walk, -3-maxf(0,sin(step)*4)*walk)
			canvas.draw_line(foot,Vector2(-19+i*12,-8),InkR.INK,4,true)
			canvas.draw_circle(foot, 3.4, InkR.INK, true, -1, true)
		canvas.draw_texture_rect(skin, Rect2(-39,-42,70,44), false, Color.SALMON if hurt_t > 0 else Color.WHITE)
	canvas.draw_set_transform_matrix(Transform2D.IDENTITY)
	_draw_pips()


func _draw_pips() -> void:
	if hp >= max_hp or max_hp >= 90.0:
		return
	var alpha := minf(0.7, pip_t)
	var py := -26.0
	var gap := 7.0
	var first := 0.0 - (max_hp - 1.0) * 0.5 * gap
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
