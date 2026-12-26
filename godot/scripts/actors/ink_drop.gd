class_name InkDrop
extends EnemyProjectile

## Капля чернил с потолка. Сначала показывает тонкую красную линию,
## потом падает. Нужна и для удара сверху, и для дождя во второй фазе.

signal landed
signal resolved

const TELEGRAPH := 0.55
const GRAVITY := 1500.0
const MAX_FALL := 900.0
const RADIUS := 10.0

const INK := Color("#17130f")
const RED := Color("#9c1f24")
const BONE := Color("#d9cdb8")

var damage := 1
var warning_time := TELEGRAPH
var falling := false
var fall_speed := 0.0
var _t := 0.0
var _hit_player := false
## Уровень пола: на этой высоте капля считается приземлившейся.
var floor_y := 760.0
static var _shape: CircleShape2D


func _ready() -> void:
	collision_layer = ATTACK_LAYER
	collision_mask = 2
	monitoring = false
	var shape := CollisionShape2D.new()
	if _shape == null:
		_shape = CircleShape2D.new()
		_shape.radius = RADIUS
	shape.shape = _shape
	add_child(shape)
	body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	var par := get_parent()
	if par is Level and par.is_frozen():
		return
	if _done:
		return
	_t += delta
	if not falling:
		if _t >= warning_time:
			falling = true
			monitoring = true
	else:
		update_parry_glint(Vector2(0, minf(MAX_FALL, fall_speed + GRAVITY * PARRY_CUE * 0.5)), RADIUS)
		fall_speed = minf(fall_speed + GRAVITY * delta, MAX_FALL)
		var next := global_position + Vector2(0, fall_speed * delta)
		var ray := PhysicsRayQueryParameters2D.create(global_position, next + Vector2(0, RADIUS), 1)
		var ground := get_world_2d().direct_space_state.intersect_ray(ray)
		if not ground.is_empty():
			global_position = ground.position
			CombatFx.surface(self, ground.position, ground.normal, 1.7)
			_finish()
			return
		global_position = next
		if global_position.y >= floor_y + 24.0:
			CombatFx.floor_mark(self, global_position, 1.7)
			_finish()
			return
	queue_redraw()


func _on_body_entered(body: Node2D) -> void:
	if _done:
		return
	if body is Player and body.dash_t <= 0.0 and not _hit_player:
		if damage > 0 and falling and parry_by(body):
			return
		_hit_player = true
		set_deferred("monitoring", false)
		body.take_damage(damage, 1.0)
		CombatFx.burst(self, global_position, Vector2.UP, RED, 18)
		# Keep falling after one hit: the heavy slam must still reach the floor
		# and expose the seal, including when the player mistimes a dodge.


func _can_break() -> bool:
	return falling


func _on_broken() -> void:
	_finish(false)


func _finish(ground_contact := true) -> void:
	if _done:
		return
	_done = true
	if ground_contact:
		landed.emit()
	resolved.emit()
	queue_free()


func _draw() -> void:
	var canvas_xf := get_global_transform_with_canvas()
	var column := canvas_xf * Vector2(0.0, maxf(floor_y - global_position.y, 24.0))
	if not get_viewport_rect().intersects(Rect2(canvas_xf.origin, Vector2.ZERO).expand(column).grow(120.0)):
		return
	if not falling:
		var p := clampf(_t / warning_time, 0.0, 1.0)
		var a := 0.22 + 0.45 * p
		var floor_local := maxf(floor_y - global_position.y, 24.0)
		var pulse := 0.5 + 0.5 * sin(_t * 18.0)
		# Dashed fall column: the eye reads where the drop will land.
		var seg := 18.0
		var count := mini(28, int(floor_local / seg))
		draw_line(Vector2(0.0, 0.0), Vector2(0.0, floor_local), Color(INK, 0.16), 3.0)
		# One multiline call for the whole fall column: 28 separate antialiased
		# polylines were the most expensive part of a telegraph frame.
		var dash_pts := PackedVector2Array()
		var dash_cols := PackedColorArray()
		for i in count:
			var y0 := float(i) * seg
			dash_pts.append(Vector2(0.0, y0))
			dash_pts.append(Vector2(0.0, y0 + seg * 0.55))
			var dash_col := Color(RED, a * (0.25 + 0.55 * float(i) / float(maxi(1, count))))
			dash_cols.append(dash_col)
		draw_multiline_colors(dash_pts, dash_cols, 1.6)
		# Floor reticle: broken ring, diamond and four ticks.
		var fy := floor_local
		for i in 4:
			var a0 := float(i) * TAU / 4.0 + 0.18
			draw_arc(Vector2(0.0, fy), 11.0 + 5.0 * p, a0, a0 + TAU / 4.0 - 0.36,
				8, Color(RED, 0.45 + 0.35 * p), 2.0)
		draw_polyline(PackedVector2Array([
			Vector2(0.0, fy - 8.0), Vector2(7.0, fy), Vector2(0.0, fy + 8.0),
			Vector2(-7.0, fy),
		]), Color(RED, 0.55 + 0.3 * p), 1.8, true)
		for i in 4:
			var ang := float(i) * TAU / 4.0 + PI / 4.0
			draw_line(Vector2(0.0, fy) + Vector2(cos(ang), sin(ang)) * (18.0 + 4.0 * pulse * p),
				Vector2(0.0, fy) + Vector2(cos(ang), sin(ang)) * (25.0 + 6.0 * pulse * p),
				Color(RED, 0.4 * p), 1.6)
		draw_circle(Vector2(0.0, fy), 3.0 + 3.0 * pulse * p, Color(RED, 0.18 + 0.22 * p))
		# The warning ring closes as the fall approaches: motion, not only color.
		draw_arc(Vector2(0.0, fy), 34.0 - 17.0 * p, 0.0, TAU, 22,
			Color(RED, 0.2 + 0.3 * p), 1.3, true)
		# The bead itself swells just before it falls.
		draw_circle(Vector2(0.0, 2.0), 3.6 + 2.6 * p, Color(INK, 0.75))
		draw_circle(Vector2(-1.2, 0.6), 1.4 + 1.0 * p, Color(BONE, 0.35))
		return
	for i in 4:
		draw_circle(Vector2(sin(_t * 17 + i) * 2, -float(i + 1) * 10), 7.0 - i * 1.5, Color(INK, 0.4 - i * 0.08))
	draw_circle(Vector2(0.0, -6.0), 6.0, Color(INK, 0.25))
	# A heavy drop stretches into a point while falling; its hit radius is unchanged.
	draw_colored_polygon(PackedVector2Array([
		Vector2(0, -23), Vector2(6, -8), Vector2(10, 0), Vector2(7, 8),
		Vector2(0, 11), Vector2(-7, 8), Vector2(-10, 0), Vector2(-6, -8)]), INK)
	draw_line(Vector2(-3, -8), Vector2(-4, 1), Color(0.94, 0.89, 0.78, 0.65), 1.8, true)
	draw_circle(Vector2(-3.0, -3.0), 3.0, Color(RED, 0.85))
	if parry_glint:
		CombatFx.parry_glint(self, Vector2.ZERO)
