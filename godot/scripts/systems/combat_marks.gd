class_name CombatMark
extends RefCounted

## Зачёркивание: метка на враге, бонус следующего удара и взрыв при смерти.
## Числа зафиксированы в docs/game-design/03-combat.md §4.3.

const TIME := 6.0
const BLAST_RADIUS := 96.0
const BLAST_DAMAGE := 1
const BLAST_KNOCKBACK := 160.0
const INK_REWARD := 10.0
const ENEMY_LAYER := 4


## Следующий удар по помеченной цели сильнее в полтора раза, с округлением вверх.
static func boosted(damage: int) -> int:
	return ceili(float(damage) * 1.5)


## Взрыв помеченного врага: 1 урон всем врагам в радиусе 96 px.
## Сырой урон не расходует чужие метки и не усиливается ими.
## Возвращает число задетых целей: награду за взрыв получает только непустой взрыв.
static func blast(actor: Node2D) -> int:
	var shape := CircleShape2D.new()
	shape.radius = BLAST_RADIUS
	var params := PhysicsShapeQueryParameters2D.new()
	params.shape = shape
	params.transform = Transform2D(0.0, actor.global_position)
	params.collision_mask = ENEMY_LAYER
	params.collide_with_areas = false
	params.collide_with_bodies = true
	var hits := 0
	for found in actor.get_world_2d().direct_space_state.intersect_shape(params, 24):
		var body = found.get("collider")
		if body == null or body == actor or not (body is Node2D):
			continue
		var down = body.get("dead")
		if down != null and bool(down):
			continue
		if not body.has_method("hit"):
			continue
		var dir := 1.0 if body.global_position.x >= actor.global_position.x else -1.0
		body.hit(BLAST_DAMAGE, dir, BLAST_KNOCKBACK, true)
		EliteMod.on_damaged(body)
		hits += 1
	if hits > 0:
		CombatFx.burst(actor, actor.global_position, Vector2.UP, CombatFx.RED, 24)
		InkFx.ring(actor.global_position.x, actor.global_position.y, 10.0, BLAST_RADIUS,
			InkR.RED, 0.3, 3.0)
		InkFx.add_shake(4.0)
	return hits


## Красная линия поперёк силуэта. Точки задаются в локальных координатах врага.
static func draw_slash(canvas: CanvasItem, from: Vector2, to: Vector2) -> void:
	canvas.draw_line(from, to, InkR.RED, 4.0, true)
	var side := (to - from).orthogonal().normalized() * 3.0
	canvas.draw_line(from + side, to + side, Color(InkR.RED, 0.55), 1.5, true)
