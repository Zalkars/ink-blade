class_name Blotter
extends CharacterBody2D

## Промокашка: щит держит спереди и блокирует лёгкие удары.
## Тяжёлый удар с фронта ломает щит на 3 с и наносит урон, удар со спины
## проходит всегда. Щит не спасает от сырого урона взрыва метки.
## Бьёт щитом после телеграфа, удар можно парировать.

signal died(blotter: Blotter)
signal mark_blast(hits: int)

const GRAVITY := 1900.0
const MAX_FALL := 950.0
const BASH_RANGE := Vector2(48.0, 40.0)
const BASH_COOLDOWN := 1.0
const KNOCKBACK := 380.0
const HURT_TIME := 0.14
const GUARD_BREAK_TIME := 3.0
const BLOCK_TIME := 0.14
const TURN_DELAY := 0.3

const INK := Color("#17130f")
const RED := Color("#9c1f24")
const CREAM := Color("#f1e6d0")
const RED_DARK := Color("#651419")
const SHIELD := Color("#9a9084")
const SHIELD_DARK := Color("#6d645a")

var max_hp := 4
var speed := 72.0
var chase_range := 600.0
var touch_damage := 1
var parryable_melee := true
var shield_arc := 120.0
var stun_t := 0.0
var marked_t := 0.0

var hp := 4
var target: Player
var dead := false

var hit_t := 0.0
var touch_cd := 0.0
var attack_t := 0.0
var attack_dir := 1.0
var facing := 1
var guard_up := true
var guard_t := 0.0
var block_t := 0.0

var _wob := 0.0
var _stride := 0.0
var _turn_t := 0.0


## Заполняет параметры из карточки контента и применяет переопределения уровня.
func configure(def: EntityDef, overrides: Dictionary = {}) -> void:
	if def == null:
		return
	var st := def.stats
	if st != null:
		max_hp = maxi(1, st.max_hp)
		touch_damage = maxi(0, st.damage)
		parryable_melee = st.parryable_melee
		shield_arc = st.shield_arc
		speed = st.speed
		chase_range = st.aggression_radius
	for key in overrides:
		var field := String(key)
		if not def.allows_override(field):
			push_warning("blotter: поле %s не разрешено в карточке %s" % [field, def.id])
			continue
		match field:
			"max_hp":
				max_hp = maxi(1, int(overrides[key]))
			"damage":
				touch_damage = maxi(0, int(overrides[key]))
			"speed":
				speed = float(overrides[key])
	hp = max_hp
	guard_up = true
	guard_t = 0.0
	queue_redraw()


func _physics_process(delta: float) -> void:
	var par := get_parent()
	if par is Level and par.is_frozen():
		return
	if dead:
		return
	_wob += delta
	_stride += absf(velocity.x)*delta*0.14
	hit_t = maxf(0.0, hit_t - delta)
	block_t = maxf(0.0, block_t - delta)
	marked_t = maxf(0.0, marked_t - delta)
	touch_cd = maxf(0.0, touch_cd - delta)
	if not guard_up:
		guard_t = maxf(0.0, guard_t - delta)
		if guard_t <= 0.0:
			guard_up = true
			queue_redraw()
	if stun_t > 0.0:
		stun_t = maxf(0.0, stun_t - delta)
		velocity = Vector2.ZERO
		queue_redraw()
		return

	if not is_on_floor():
		velocity.y = minf(velocity.y + GRAVITY * delta, MAX_FALL)

	if attack_t > 0.0:
		var previous := attack_t
		attack_t = maxf(0.0, attack_t - delta)
		if previous > 0.16 and attack_t <= 0.16:
			_strike()
	var dir := 0.0
	if target != null and not target.dead and target.global_position.distance_to(global_position) < chase_range:
		var dx := target.global_position.x - global_position.x
		if absf(dx) > 12.0:
			dir = signf(dx)
		if absf(dx) < BASH_RANGE.x and absf(target.global_position.y - global_position.y) < BASH_RANGE.y:
			_bash(dx)

	if dir != 0.0 and attack_t <= 0.0:
		if int(dir) == facing:
			_turn_t = 0.0
		else:
			_turn_t += delta
			if _turn_t >= TURN_DELAY:
				facing = int(dir)
				_turn_t = 0.0
	else:
		_turn_t = 0.0
	if hit_t <= 0.0:
		velocity.x = move_toward(velocity.x, dir * speed if attack_t <= 0.0 else 0.0, 900.0 * delta)
	Level.move_ground_enemy(self)
	queue_redraw()


func _bash(dx: float) -> void:
	if touch_cd > 0.0 or target == null or stun_t > 0.0:
		return
	touch_cd = BASH_COOLDOWN
	attack_dir = 1.0 if dx >= 0.0 else -1.0
	facing = int(attack_dir)
	_turn_t = 0.0
	attack_t = 0.42


func _strike() -> void:
	if dead or stun_t > 0.0:
		return
	var start := global_position + Vector2(0, -8)
	var ray := PhysicsRayQueryParameters2D.create(start, start + Vector2(attack_dir * 50, 0), 1)
	var wall := get_world_2d().direct_space_state.intersect_ray(ray)
	if not wall.is_empty():
		CombatFx.surface(self, wall.position, wall.normal, 0.7)
	elif is_instance_valid(target) and not target.dead:
		var offset := target.global_position - global_position
		if offset.x * attack_dir >= -8 and absf(offset.x) < 54 and absf(offset.y) < 40:
			if parryable_melee and touch_damage > 0 and target.try_parry(&"melee", self):
				return
			target.take_damage(touch_damage, attack_dir)


func on_parried(duration: float) -> void:
	stun_t = duration
	attack_t = 0.0
	velocity = Vector2.ZERO
	queue_redraw()


## Щит закрывает только фронт: сырой урон взрыва и заход со спины проходят.
func _shield_front(from_dir: int) -> bool:
	if not guard_up or shield_arc <= 0.0 or from_dir == 0:
		return false
	var to_source := Vector2(-signf(float(from_dir)), 0.0)
	var front := Vector2(float(facing), 0.0)
	return to_source.dot(front) >= cos(deg_to_rad(shield_arc * 0.5))


func _blocked(from_dir: int) -> void:
	block_t = BLOCK_TIME
	var point := global_position + Vector2(float(facing) * 22.0, -14.0)
	InkFx.sparks(point.x, point.y, 0.0, 6, InkR.CREAM)
	CombatFx.burst(self, point, Vector2(float(-from_dir), 0.0), InkR.CREAM, 9)
	InkFx.add_shake(1.5)
	SND.hit(false)
	velocity.x += float(from_dir) * 40.0
	queue_redraw()


func _break_guard() -> void:
	guard_up = false
	guard_t = GUARD_BREAK_TIME
	block_t = 0.18
	var point := global_position + Vector2(float(facing) * 22.0, -14.0)
	InkFx.sparks(point.x, point.y, 0.0, 10, InkR.RED)
	CombatFx.burst(self, point, Vector2(float(-facing), 0.0), CombatFx.RED, 14)
	# Grey plate chips make the broken shield read even with flashes disabled.
	InkFx.ink_burst(point.x, point.y, 9, 170, [SHIELD, SHIELD_DARK, CREAM], 3.0, false,
		null, 0.0, -40.0, 900.0, global_position.y + 22.0)
	SND.deflect()
	InkFx.add_shake(3.0)
	queue_redraw()


## Ставит зачёркивание: следующий удар по врагу сильнее, смерть даёт взрыв.
func mark(duration := CombatMark.TIME) -> void:
	if dead:
		return
	marked_t = maxf(marked_t, duration)
	queue_redraw()


func hit(damage: int, from_dir: int, knock: float = KNOCKBACK, raw := false, heavy := false) -> void:
	if dead:
		return
	if not raw and _shield_front(from_dir):
		if heavy:
			_break_guard()
		else:
			_blocked(from_dir)
			return
	var marked := marked_t > 0.0
	if marked and not raw:
		marked_t = 0.0
		damage = CombatMark.boosted(damage)
	hp -= damage
	InkFx.text_fx(global_position.x, global_position.y - 30, "-%d" % damage, 20, InkR.RED, false)
	InkFx.ink_burst(global_position.x, global_position.y, 9, 150, [InkR.INK, InkR.RED], 4, false, null, 0, 0, 1000, global_position.y + 25)
	hit_t = HURT_TIME
	attack_t = 0.0
	velocity.x = from_dir * knock
	velocity.y = -180.0
	if hp <= 0:
		InkFx.ink_burst(global_position.x, global_position.y, 22, 260, null, 6, true, null, 0, 0, 1000, global_position.y + 25)
		dead = true
		if marked or marked_t > 0.0:
			var hits := CombatMark.blast(self)
			if hits > 0:
				mark_blast.emit(hits)
		died.emit(self)
		queue_free()


## -0.35 during the wind-up (shield pulled back), then 1.0 at the strike,
## easing to 0 while the arm recovers.
func _bash_pose() -> float:
	if attack_t > 0.24:
		return -0.26*(1.0-smoothstep(0.24,0.42,attack_t))
	if attack_t > 0.16:
		return lerpf(1.0,-0.26,smoothstep(0.16,0.24,attack_t))
	return smoothstep(0.0,0.145,attack_t)


func _draw() -> void:
	# The chapter spans 14,080 px; distant actors need no ink draw commands.
	if not get_viewport_rect().grow(120.0).has_point(get_global_transform_with_canvas().origin):
		return
	InkR.init_static()
	InkR.set_canvas(self)
	InkR.begin_frame(_wob)
	var f := float(facing)
	var bash := _bash_pose()
	InkR.ellipse_shadow(0, 22, 27, 5, 0.2)
	InkR.ellipse_shadow(0,20,22,4,0.22)
	var squash := 1.0 - block_t * 0.4 - maxf(0.0,bash)*0.06
	var walk := clampf(absf(velocity.x)/maxf(speed,1),0,1)
	var sway := sin(_stride)*walk
	var tilt := f*(bash*0.17-hit_t+sway*0.08)
	squash += sin(_wob*2.7)*0.018
	draw_set_transform(Vector2(0,20-absf(sway)*2),tilt,Vector2(f,squash))
	draw_texture_rect(preload("res://assets/illustrations/pad.svg"),Rect2(-25,-46,42,48),false,
		Color.SALMON if hit_t > 0 else Color.WHITE)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	# The plate needs an arm; otherwise it floats in front of the body.
	var grip := Vector2(f * (15.0 + bash * 24.0), 1.0 if guard_up else 6.0)
	InkR.line(f * 7.0, -17.0, grip.x, grip.y, 3.4, INK, 1.0, 0.4)
	InkR.circle(grip.x, grip.y, 2.4, RED_DARK, INK, 1.0, 1.0, 0.25, 8)
	_draw_shield(f)
	if block_t > 0.0:
		for i in 3:
			var y := -18.0 + float(i) * 7.0
			draw_line(Vector2(f * 24.0, y), Vector2(f * 34.0, y - 4.0),
				Color(CREAM, block_t / BLOCK_TIME), 2.0, true)
	if marked_t > 0.0:
		CombatMark.draw_slash(self, Vector2(-16, -26), Vector2(16, 10))
	if stun_t > 0.0:
		CombatFx.parry_outline(self, Vector2(38, 40))
	if attack_t > 0.0:
		InkR.save()
		InkR.t_scale(f, 1.0)
		InkR.srand(641)
		if attack_t > 0.16:
			var k := clampf((0.42 - attack_t) / 0.26, 0.0, 1.0)
			CombatFx.warning_path(self, Vector2(f * 21, 17), Vector2(f * 54, 17), k)
			# Compact rim telegraph at the plate edge instead of a pink cone.
			var edge := 20.0 + bash*24
			InkR.arc(edge, -10.0, 8.5 + 2.5 * k, -0.95, 0.95, 2.0,
				Color(RED, 0.34 + 0.44 * k), 0.5)
			InkR.arc(edge, -10.0, 12.0 + 3.0 * k, -0.72, 0.72, 1.1,
				Color(RED, 0.18 + 0.28 * k), 0.4)
			InkR.line(14.0, 20.0, 32.0, 20.0, 1.4, RED, 0.16 + 0.28 * k, 0.8)
			if parryable_melee and attack_t <= 0.28:
				CombatFx.parry_glint(self, Vector2(f*(edge+6), -12.0))
		else:
			# Impact sits exactly on the plate's leading edge.
			var hit_k := clampf(attack_t / 0.16, 0.0, 1.0)
			var edge := 15.0 + _bash_pose() * 24.0 + 10.0
			InkR.fill_circle_color(edge, -9.0, 5.8, RED, 0.32 * hit_k)
			InkR.fill_circle_color(edge, -9.0, 2.4, CREAM, 0.38 * hit_k)
			InkR.arc(edge, -9.0, 8.0 + 6.0 * (1.0 - hit_k), -0.95, 0.95,
				1.7, RED, 0.68 * hit_k, 0.4)
			for i in 4:
				var a := -0.9 + float(i) * 0.6
				var reach := 13.0 + 4.0 * (1.0 - hit_k)
				InkR.line(edge + cos(a) * 5.0, -9.0 + sin(a) * 5.0,
					edge + cos(a) * reach, -9.0 + sin(a) * reach,
					1.3, INK if i % 2 == 0 else RED, 0.55 * hit_k, 0.6)
			InkR.line(edge - 4.0, 11.0, edge + 8.0, 11.0, 1.3, INK, 0.20 * hit_k, 0.8)
		InkR.restore()
	_draw_pips()


func _draw_shield(f: float) -> void:
	var pose := _bash_pose()
	var sx := f * (15.0 + pose * 24.0)
	var lift := -1.0 - 4.0*pose + sin(_stride)*1.3 if guard_up else 7.0
	var tilt := 0.0 if guard_up else f * 18.0
	if pose > 0.2:
		tilt += f * 4.0 * sin(clampf(pose, 0.0, 1.0) * PI)
	var pose_transform := Transform2D(deg_to_rad(tilt),Vector2(sx,lift))
	pose_transform.x *= f
	pose_transform.y *= 1.0 if guard_up else 0.54
	draw_set_transform_matrix(pose_transform)
	draw_texture_rect(preload("res://assets/illustrations/shield.svg"),Rect2(-13,-23,27,46),false)
	if not guard_up:
		draw_polyline(PackedVector2Array([Vector2(1,-17),Vector2(-3,0),Vector2(5,2),Vector2(-4,19)]),INK,3,true)
	draw_set_transform_matrix(Transform2D.IDENTITY)


func _draw_pips() -> void:
	if hp >= max_hp or max_hp >= 20:
		return
	var gap := 7.0
	var first := -(max_hp - 1.0) * 0.5 * gap
	if max_hp > 1:
		InkR.line(first, -32.0, first + (max_hp - 1.0) * gap, -32.0,
			0.8, INK, 0.35, 0.4)
	for i in range(max_hp):
		var px := first + float(i) * gap
		if float(i) < hp:
			InkR.circle(px, -32.0, 2.1, RED, INK, 0.7, 0.7, 0.25, 14)
		else:
			InkR.circle(px, -32.0, 1.8, null, INK, 0.8, 0.32, 0.25, 14)
