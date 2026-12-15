class_name InkWave
extends EnemyProjectile

## Волна чернил от замаха Хранителя: идёт по полу, ранит игрока и исчезает.
## Живёт в сцене уровня, поэтому убирается вместе с ним.

const SPEED := 360.0
const LIFETIME := 2.6
const RADIUS := 14.0

const INK := Color("#17130f")
const RED := Color("#9c1f24")
const BONE := Color("#d9cdb8")

var velocity := Vector2.ZERO
var damage := 1
var life := LIFETIME
var _t := 0.0
static var _shape: RectangleShape2D


func _ready() -> void:
	collision_layer = ATTACK_LAYER
	collision_mask = 2
	monitoring = true
	var shape := CollisionShape2D.new()
	if _shape == null:
		_shape = RectangleShape2D.new()
		_shape.size = Vector2(44.0, 28.0)
	shape.shape = _shape
	add_child(shape)
	body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	var par := get_parent()
	if par is Level and par.is_frozen():
		return
	if _done:
		return
	update_parry_glint(velocity, 22.0)
	_t += delta
	var next := global_position + velocity * delta
	var ray := PhysicsRayQueryParameters2D.create(global_position, next + velocity.normalized() * 18.0, 1)
	var wall := get_world_2d().direct_space_state.intersect_ray(ray)
	if not wall.is_empty():
		CombatFx.surface(self, wall.position, wall.normal, 1.4)
		_done = true
		queue_free()
		return
	global_position = next
	life -= delta
	if life <= 0.0:
		CombatFx.floor_mark(self, global_position, 1.1)
		_done = true
		queue_free()
		return
	queue_redraw()


func _on_body_entered(body: Node2D) -> void:
	if _done:
		return
	if body is Player and body.dash_t <= 0.0:
		if damage > 0 and parry_by(body):
			return
		_done = true
		CombatFx.burst(self, global_position, -velocity, INK, 16)
		body.take_damage(damage, 1.0 if velocity.x >= 0.0 else -1.0)
		queue_free()


func _draw() -> void:
	var dir := 1.0 if velocity.x >= 0.0 else -1.0
	InkR.init_static()
	InkR.set_canvas(self)
	InkR.begin_frame(_t)
	var wob := sin(_t * 13.0) * 2.2
	# A solid ink crest, not a bundle of scribbles: the silhouette sells the wave.
	var crest := [
		Vector2(-32.0 * dir, 13.0), Vector2(-35.0 * dir, 4.0), Vector2(-30.0 * dir, -4.0),
		Vector2(-22.0 * dir, -6.0), Vector2(-18.0 * dir, -15.0 + wob * 0.4),
		Vector2(-9.0 * dir, -23.0 + wob), Vector2(1.0 * dir, -21.0 + wob * 0.6),
		Vector2(8.0 * dir, -14.0), Vector2(17.0 * dir, -10.0), Vector2(24.0 * dir, -3.0),
		Vector2(27.0 * dir, 5.0), Vector2(24.0 * dir, 13.0),
	]
	InkR.ellipse_shadow(0, 14, 30, 4, 0.16)
	InkR.fill_poly(crest, INK, 1.0, 0.95)
	InkR.poly(crest, 1.8, RED, 0.7, 0.5, true)
	# A curling crest at the leading edge turns the blob into a readable wave.
	var curl := [
		Vector2(14.0 * dir, -10.0), Vector2(21.0 * dir, -19.0), Vector2(27.0 * dir, -29.0 + wob * 0.5),
		Vector2(33.0 * dir, -25.0), Vector2(32.0 * dir, -17.0), Vector2(27.0 * dir, -12.0),
		Vector2(23.0 * dir, -11.0), Vector2(23.0 * dir, -17.0),
	]
	InkR.fill_poly(curl, INK, 1.0, 0.9)
	InkR.poly(curl, 1.6, RED, 0.75, 0.5, true)
	draw_arc(Vector2(25.0 * dir, -19.0), 6.5, -1.4, 1.2, 8, Color(BONE, 0.45), 1.4, true)
	# Pale wet edge along the leading lip.
	var lip := PackedVector2Array()
	for i in 4:
		lip.append(crest[i + 8] + Vector2(0, 1.5))
	draw_polyline(lip, Color(BONE, 0.55), 1.6, true)
	# Two interior lines follow the wave, reading as layered ink.
	for k in 2:
		var pts := PackedVector2Array()
		for i in 7:
			var x := (-24.0 + i * 7.5) * dir
			var y := -9.0 + k * 6.0 + sin(_t * 11.0 + i * 0.9 + k) * 2.2
			pts.append(Vector2(x, y))
		draw_polyline(pts, Color(RED, 0.5 - k * 0.2), 1.6, true)
		draw_polyline(pts, Color(BONE, 0.10), 3.2, true)
	# Foam beads peel off the front, then fall back into the body.
	for i in 5:
		var phase := fmod(_t * 2.6 + i * 0.23, 1.0)
		var bead := Vector2((-14.0 + phase * 36.0) * dir,
			-12.0 - sin(phase * PI) * (14.0 + i * 2.0))
		draw_circle(bead, 2.6 - i * 0.32, Color(INK, 0.8 - phase * 0.4))
		if i < 3:
			draw_circle(bead + Vector2(2.0 * dir, -2.0), 0.9, Color(BONE, 0.4 * (1.0 - phase)))
	# Red flecks sit on the crest, not on the body: two dots there read as eyes.
	for i in 3:
		draw_circle(Vector2((-4.0 + float(i) * 7.0) * dir, -18.0 + wob * 0.5 + float(i)),
			1.8 - float(i) * 0.3, Color(RED, 0.75))
	for i in 3:
		draw_circle(Vector2((-10.0 + float(i) * 11.0) * dir, -23.0 + wob * 0.4 - float(i) * 1.6),
			1.2 - float(i) * 0.2, Color(BONE, 0.5))
	# Drag marks on the floor anchor the wave to the arena.
	for i in 3:
		var x := (-30.0 - float(i) * 13.0) * dir
		draw_line(Vector2(x, 13.0), Vector2(x - 12.0 * dir, 13.0), Color(INK, 0.28), 2.0)
	if parry_glint:
		CombatFx.parry_glint(self, Vector2(dir * 20, -8))
