class_name EliteMark
extends Node2D

## Визуальная печать элиты. Это только рисунок: параметры и урон живут в EliteMod.
## Печать рисуется поверх силуэта врага, не меняя его размер и коллайдер.

const ARMOR := Color("#8f877b")
const ARMOR_DARK := Color("#625b52")
const BLUE := Color("#3f6f8f")

var target: Node2D
var kind: StringName
var t := 0.0


static func attach(actor: Node2D, elite: StringName) -> EliteMark:
	if actor == null or not is_instance_valid(actor):
		return null
	var mark := EliteMark.new()
	mark.name = "EliteMark"
	mark.target = actor
	mark.kind = elite
	mark.z_index = 2
	# Dedicated skins follow the actor's pose. Other combinations use the fallback marks.
	if (actor is Grunt and elite in [EliteMod.ARMORED, EliteMod.FRENZIED, EliteMod.TWIN]) \
			or (actor is Blot and elite == EliteMod.VOLATILE):
		mark.visible = false
		actor.queue_redraw()
	actor.add_child(mark)
	return mark


func _ready() -> void:
	set_process(visible)


func _process(delta: float) -> void:
	t += delta
	queue_redraw()


func _draw() -> void:
	if target == null or not is_instance_valid(target):
		return
	if not get_viewport_rect().grow(140.0).has_point(target.get_global_transform_with_canvas().origin):
		return
	InkR.init_static()
	InkR.set_canvas(self)
	InkR.begin_frame(t)
	match kind:
		EliteMod.ARMORED:
			_draw_armored()
		EliteMod.FRENZIED:
			_draw_frenzied()
		EliteMod.VOLATILE:
			_draw_volatile()
		EliteMod.WARDED:
			_draw_warded()
		EliteMod.TWIN:
			_draw_twin()


func _draw_armored() -> void:
	# Толстый серый контур и печать на плече: силуэт остаётся прежним.
	InkR.circle(0, -3, 31, null, ARMOR, 4.0, 0.9, 0.6, 17)
	InkR.line(-7, -27, 7, -27, 2.0, ARMOR_DARK, 0.9)
	InkR.rect(-9, -33, 18, 10, ARMOR, InkR.INK, 2.0, 0.85)


func _draw_frenzied() -> void:
	var shake := sin(t * 34.0) * 1.4
	InkR.save()
	InkR.t_translate(shake, 0.0)
	InkR.arc(0, -4, 32, -2.8, -1.8, 3.0, InkR.RED, 0.9, 0.8, 0, 1.0)
	InkR.arc(0, -4, 32, -0.9, 0.1, 3.0, InkR.RED, 0.9, 0.8, 0, 1.0)
	InkR.arc(0, -4, 32, 0.9, 1.9, 3.0, InkR.RED, 0.75, 0.8, 0, 1.0)
	InkR.restore()
	InkR.line(-17, -30, -11, -21, 2.0, InkR.RED, 0.8)
	InkR.line(17, -30, 11, -21, 2.0, InkR.RED, 0.8)


func _draw_volatile() -> void:
	var pulse := 0.45 + 0.35 * sin(t * 7.0)
	InkR.circle(0, -2, 30 + sin(t * 5.0) * 2.0, Color(InkR.RED, 0.10), InkR.RED, 3.0,
		pulse, 0.9, 15)
	InkR.circle(0, -3, 7, Color(InkR.RED, 0.35), null, 0.0, pulse, 0.6, 9)
	InkR.line(-22, -19, -28, -25, 2.0, InkR.RED, pulse)
	InkR.line(22, -19, 28, -25, 2.0, InkR.RED, pulse)


func _draw_warded() -> void:
	var r := 34.0 + sin(t * 3.0)
	draw_arc(Vector2.ZERO, r, PI - 0.65, TAU + 0.65, 42, InkR.RED, 2.8, true)


func _draw_twin() -> void:
	# Двойная тень: копия читается даже в спокойной стойке.
	InkR.ellipse_shadow(-12.0, 17.0, 33.0, 13.0, 0.34)
	InkR.ellipse_shadow(12.0, 17.0, 33.0, 13.0, 0.34)
	InkR.arc(-11, -4, 34, 2.0, 4.7, 2.0, Color(InkR.INK, 0.55), 0.8)
	InkR.arc(11, -4, 34, -1.1, 1.6, 2.0, Color(InkR.INK, 0.55), 0.8)
