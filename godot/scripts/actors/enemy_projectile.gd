class_name EnemyProjectile
extends Area2D

const ATTACK_LAYER := 16

var _done := false
var parryable := true
var source: Node2D
var parry_glint := false
var _cue_query: PhysicsShapeQueryParameters2D
const PARRY_CUE := 0.12
## Projectile half-diagonal 27 + player half-diagonal 27 + margin 32.
const CUE_REACH := 27.0 + 27.0 + 32.0

func parry_by(player: Player) -> bool:
	if _done or is_queued_for_deletion() or not parryable or not _can_break():
		return false
	if not player.try_parry(&"projectile", source):
		return false
	_on_broken()
	return true

## Predict contact along the actual flight path, with terrain occluding the cue.
func update_parry_glint(motion: Vector2, _radius: float) -> void:
	parry_glint = false
	if not parryable or motion.is_zero_approx() or not _can_break():
		return
	var players := get_tree().get_nodes_in_group(&"player")
	if not players.is_empty():
		var reach := motion.length() * PARRY_CUE + CUE_REACH
		var near := false
		for node in players:
			if (node as Node2D).global_position.distance_to(global_position) <= reach:
				near = true
				break
		if not near:
			return
	if _cue_query == null:
		_cue_query = PhysicsShapeQueryParameters2D.new()
		_cue_query.shape = (get_child(0) as CollisionShape2D).shape
		_cue_query.collision_mask = 3
	_cue_query.transform = global_transform
	_cue_query.motion = motion * PARRY_CUE
	var space := get_world_2d().direct_space_state
	var contact := space.cast_motion(_cue_query)
	if contact[1] >= 1.0:
		return
	# Use the whole collider, including grazing hits, not only its centre ray.
	_cue_query.transform.origin += _cue_query.motion * minf(1.0, contact[1] + 0.001)
	_cue_query.motion = Vector2.ZERO
	for hit in space.intersect_shape(_cue_query, 4):
		if hit.collider is Player:
			parry_glint = true
			return


func break_by_attack() -> bool:
	if _done or is_queued_for_deletion() or not _can_break():
		return false
	CombatFx.burst(self, global_position, Vector2.UP, InkR.RED, 12)
	InkFx.sparks(global_position.x, global_position.y, -PI * 0.5, 7, InkR.CREAM)
	_on_broken()
	return true


func _can_break() -> bool:
	return true


func _on_broken() -> void:
	_done = true
	queue_free()
