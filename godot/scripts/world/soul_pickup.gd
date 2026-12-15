class_name SoulPickup
extends Area2D

## Подбираемый предмет уровня. Что он даёт, решает карточка (PropDef.kind):
## чернила, осколок сердца, сосуд, пометка, имя, оружие или способность.
## Имя класса осталось от первого пикапа: сцены и сейвы ссылаются на него.

signal collected(placement_id: String, display_name_key: String, kind: String)

const GOLD := Color("#b8923f")
const BIG_KINDS := ["ability", "weapon"]

var definition: PropDef
var placement_id: String
var _collected := false
var _t := 0.0


func _ready() -> void:
	body_entered.connect(_collect)
	_t = float(absi(hash(placement_id)) % 628) / 100.0
	var shape := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if shape != null and definition != null and definition.kind in BIG_KINDS:
		var circle := CircleShape2D.new()
		circle.radius = 28.0
		shape.shape = circle
		shape.position = Vector2(0, -22)


func _process(delta: float) -> void:
	_t += delta
	if get_viewport_rect().grow(160.0).has_point(get_global_transform_with_canvas().origin):
		queue_redraw()


func _collect(body: Node2D) -> void:
	if _collected or not body is Player or body.dead or definition == null:
		return
	_collected = true
	apply(definition, body)
	_burst()
	collected.emit(placement_id, definition.display_name_key, definition.kind)
	queue_free()


## Награда карточки. Статический вызов позволяет тестам выдать предмет без сцены.
static func apply(def: PropDef, player: Player) -> void:
	match def.kind:
		"heart_shard":
			for i in def.amount:
				PGS.add_shard()
			player.refresh_capacity(true)
		"ink_vessel":
			for i in def.amount:
				PGS.add_vessel()
			player.refresh_capacity(false)
			player.ink = player.max_ink
		"mark":
			PGS.add_mark(def.payload)
		"name":
			PGS.add_name(def.payload)
		"ability":
			PGS.grant_ability(def.payload)
		"weapon":
			player.unlock_weapon(String(def.payload), true)
		"key":
			PGS.add_name(def.payload)
		_:
			player.gain_ink(float(def.soul_amount))


func _burst() -> void:
	var at := global_position + Vector2(0, -14)
	var big := definition != null and definition.kind in BIG_KINDS
	InkFx.ring(at.x, at.y, 8.0, 74.0 if big else 46.0, GOLD, 0.45, 3.0)
	InkFx.sparks(at.x, at.y, -PI * 0.5, 14 if big else 8, InkR.GOLD)
	if big:
		InkFx.ring(at.x, at.y, 4.0, 120.0, InkR.RED, 0.7, 2.0)
		InkFx.flash_screen(0.22, InkR.CREAM)
		InkFx.add_shake(3.0)
		SND.reward()
	else:
		SND.pickup()


func _draw() -> void:
	InkR.init_static()
	InkR.set_canvas(self)
	InkR.begin_frame(_t)
	var kind := definition.kind if definition != null else "pickup"
	var bob := sin(_t * 2.4) * 3.0
	var pulse := 0.5 + 0.5 * sin(_t * 3.1)
	InkR.ellipse_shadow(0, 2, 13, 3, 0.16)
	InkR.save()
	InkR.t_translate(0.0, -16.0 + bob)
	match kind:
		"heart_shard":
			_draw_heart(pulse)
		"ink_vessel":
			_draw_vessel(pulse)
		"mark":
			_draw_mark(pulse)
		"name", "key":
			_draw_name(pulse)
		"ability":
			_draw_ability(pulse)
		"weapon":
			_draw_quill(pulse)
		_:
			_draw_shard(pulse)
	InkR.restore()


func _glow(color: Color, radius: float, strength: float) -> void:
	InkR.radial_glow(0.0, 0.0, radius, color, strength, -radius, -radius, radius * 2.0, radius * 2.0)


func _draw_shard(pulse: float) -> void:
	_glow(InkR.RED, 30.0, 0.10 + pulse * 0.08)
	var shape := PackedVector2Array([Vector2(0, -9), Vector2(11, 6), Vector2(0, 17), Vector2(-11, 6)])
	var edge := shape.duplicate()
	edge.append(shape[0])
	draw_colored_polygon(shape, Color("#9c1f24"))
	draw_polyline(edge, Color("#17130f"), 2.0, true)
	draw_line(Vector2(0, -5), Vector2(-6, 5), Color("#f1e6d0"), 2.0, true)


## Осколок сердца: надтреснутое красное сердце с чернильным контуром.
func _draw_heart(pulse: float) -> void:
	_glow(InkR.RED, 38.0, 0.16 + pulse * 0.14)
	var pts: Array = []
	for i in 22:
		var a := TAU * float(i) / 22.0
		var x := 16.0 * pow(sin(a), 3.0)
		var y := -(13.0 * cos(a) - 5.0 * cos(2.0 * a) - 2.0 * cos(3.0 * a) - cos(4.0 * a))
		pts.append(Vector2(x, y) * (0.72 + pulse * 0.04) + Vector2(0, -1))
	InkR.srand(41)
	InkR.fill_poly(pts, InkR.RED, 1.0, 0.7, true, InkR.INK, 2.2)
	InkR.line(-3.0, -8.0, 1.0, -2.0, 1.8, InkR.CREAM, 0.9, 0.4)
	InkR.line(1.0, -2.0, -2.0, 3.0, 1.8, InkR.CREAM, 0.9, 0.4)
	InkR.line(-2.0, 3.0, 2.0, 8.0, 1.8, InkR.CREAM, 0.9, 0.4)
	InkR.circle(-6.0, -6.0, 2.0, InkR.CREAM, null, 1.0, 0.55, 0.2, 7, false)


## Чернильный сосуд: тёмный флакон с красной пробкой и бликом.
func _draw_vessel(pulse: float) -> void:
	_glow(InkR.INK, 36.0, 0.12 + pulse * 0.08)
	InkR.srand(52)
	InkR.blob(0.0, 3.0, 12.0, InkR.INK, InkR.INK, 2.0, 1.0, 0.6, 12, 0.07)
	InkR.rect(-4.5, -13.0, 9.0, 8.0, InkR.INK, InkR.INK, 2.0, 1.0, 0.5)
	InkR.rect(-5.5, -17.0, 11.0, 5.0, InkR.RED, InkR.INK, 1.6, 1.0, 0.4)
	InkR.line(-6.0, -2.0, -3.0, 7.0, 2.2, InkR.CREAM, 0.55, 0.3)
	InkR.circle(5.0, 3.0, 1.6, InkR.RED_BRIGHT, null, 1.0, 0.8, 0.2, 6, false)
	InkR.arc(0.0, 4.0, 15.0 + pulse * 2.0, -2.4, -0.7, 1.4, InkR.GOLD, 0.45 * (1.0 - pulse * 0.4))


## Пометка на полях: золотая скобка с чертой.
func _draw_mark(pulse: float) -> void:
	_glow(InkR.GOLD, 34.0, 0.14 + pulse * 0.1)
	InkR.srand(63)
	InkR.poly([Vector2(5.0, -13.0), Vector2(-5.0, -13.0), Vector2(-5.0, 13.0), Vector2(5.0, 13.0)],
		3.4, InkR.INK, 1.0, 0.5)
	InkR.poly([Vector2(5.0, -13.0), Vector2(-5.0, -13.0), Vector2(-5.0, 13.0), Vector2(5.0, 13.0)],
		1.8, InkR.GOLD, 1.0, 0.5)
	InkR.line(-1.0, 0.0, 12.0, 0.0, 2.4, InkR.RED, 0.95, 0.5)


## Имя: клочок бумаги с зачёркнутой строкой, которую можно прочесть.
func _draw_name(pulse: float) -> void:
	_glow(InkR.GOLD, 32.0, 0.12 + pulse * 0.1)
	InkR.srand(74)
	var scrap: Array = [Vector2(-12, -13), Vector2(12, -15), Vector2(13, 12), Vector2(-11, 14)]
	InkR.fill_poly(scrap, InkR.PAPER_LIGHT, 1.0, 0.9, true, InkR.INK, 1.8)
	InkR.line(-8.0, -6.0, 8.0, -7.0, 1.5, InkR.INK, 0.8, 0.6)
	InkR.line(-8.0, 0.0, 6.0, -1.0, 1.5, InkR.INK, 0.8, 0.6)
	InkR.line(-8.0, 6.0, 3.0, 5.0, 1.5, InkR.INK, 0.6, 0.6)
	InkR.line(-11.0, -2.0, 11.0, -4.0, 2.0, InkR.GOLD, 0.9, 0.4)


## Способность: два вложенных штриха-шеврона в светящемся кольце.
func _draw_ability(pulse: float) -> void:
	_glow(InkR.RED, 62.0, 0.22 + pulse * 0.16)
	InkR.srand(85)
	InkR.circle(0.0, 0.0, 22.0 + pulse * 2.0, InkR.PAPER_LIGHT, InkR.INK, 2.4, 1.0, 0.8, 18)
	InkR.arc(0.0, 0.0, 29.0 + pulse * 3.0, 0.0, TAU, 1.6, InkR.GOLD, 0.55 * (1.0 - pulse * 0.5), 0.5, 36)
	for i in 2:
		var y := -6.0 + float(i) * 11.0
		InkR.poly([Vector2(-11, y + 5.0), Vector2(0, y - 5.0), Vector2(11, y + 5.0)], 4.2, InkR.INK, 1.0, 0.5)
		InkR.poly([Vector2(-11, y + 5.0), Vector2(0, y - 5.0), Vector2(11, y + 5.0)], 2.0,
			InkR.RED if i == 0 else InkR.RED_BRIGHT, 1.0, 0.5)


## Перо: подбирается как оружие.
func _draw_quill(pulse: float) -> void:
	_glow(InkR.GOLD, 46.0, 0.18 + pulse * 0.12)
	InkR.srand(96)
	var vane: Array = [Vector2(-13, 14), Vector2(-9, -2), Vector2(2, -17), Vector2(14, -22), Vector2(10, -6), Vector2(-1, 6)]
	InkR.fill_poly(vane, InkR.CREAM, 1.0, 0.7, true, InkR.INK, 2.0)
	InkR.line(-13.0, 14.0, 12.0, -20.0, 2.0, InkR.INK, 1.0, 0.4)
	InkR.line(-13.0, 14.0, -16.0, 20.0, 3.0, InkR.RED, 1.0, 0.4)
