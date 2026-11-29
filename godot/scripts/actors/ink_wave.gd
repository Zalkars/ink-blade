class_name InkWave
extends EnemyProjectile

## Волна чернил от замаха Хранителя: идёт по полу, ранит игрока и исчезает.
## Живёт в сцене уровня, поэтому убирается вместе с ним.

const SPEED := 360.0
const LIFETIME := 2.6
const RADIUS := 14.0

const INK := Color("#17130f")
const RED := Color("#9c1f24")

var velocity := Vector2.ZERO
var damage := 1
var life := LIFETIME
var _t := 0.0


func _ready() -> void:
	collision_layer = ATTACK_LAYER
	collision_mask = 2
	monitoring = true
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(44.0, 28.0)
	shape.shape = rect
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
	# Гребень волны: три рваные линии, сдвинутые по фазе.
	for k in 3:
		var pts := PackedVector2Array()
		for i in 9:
			var x := -30.0 + i * 8.0
			var y := -12.0 + k * 7.0 + sin(_t * 12.0 + i * 0.8 + k) * 3.0
			pts.append(Vector2(x * dir, y))
		draw_polyline(pts, Color(INK, 0.85 - k * 0.22), 4.0 - k)
	# Detached beads on the crest convey moving liquid without altering the hazard.
	for i in 5:
		var phase := fmod(_t * 2.8 + i * 0.21, 1.0)
		var bead := Vector2((-22.0 + phase * 38.0) * dir, -10.0 - sin(phase * PI) * (13.0 + i * 2.0))
		draw_circle(bead, 2.6 - i * 0.3, Color(INK, 0.8 - phase * 0.4))
	draw_circle(Vector2(-dir * 22.0, 8.0), 3.0, Color(RED, 0.8))
	draw_circle(Vector2(-dir * 8.0, 12.0), 2.0, Color(RED, 0.55))
	if parry_glint:
		CombatFx.parry_glint(self, Vector2(dir * 16, -8))
