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


func _draw() -> void:
	# The chapter spans 14,080 px; distant actors need no ink draw commands.
	if not get_viewport_rect().grow(120.0).has_point(get_global_transform_with_canvas().origin):
		return
	InkR.init_static()
	InkR.set_canvas(self)
	InkR.begin_frame(_wob)
	var f := float(facing)
	InkR.ellipse_shadow(0, 22, 27, 5, 0.2)
	InkR.save()
	InkR.t_translate(0, 20)
	InkR.t_rotate_deg(-hit_t * 40.0)
	var squash := 1.0 + block_t * 0.4
	InkR.t_scale(1.0 + hit_t * 0.5, (2.0 - squash) * (1.0 - hit_t * 0.6))
	InkR.t_translate(0, -20)

	for i in 3:
		var lx := -10.0 + float(i) * 10.0
		var swing := sin(_wob * 6.0 + float(i) * 2.1) * 2.0 * signf(absf(velocity.x))
		InkR.poly([Vector2(lx, 14), Vector2(lx + swing, 20), Vector2(lx + 1.0 + swing, 23)],
			2.6, INK, 1.0, 0.4)

	var body := [
		Vector2(-22, -6), Vector2(-20, -18), Vector2(-8, -24),
		Vector2(8, -24), Vector2(20, -17), Vector2(22, -6),
		Vector2(16, 4), Vector2(0, 6), Vector2(-16, 4),
	]
	InkR.srand(910)
	InkR.fill_poly(body, CREAM, 1.0, 1.0)
	InkR.poly(body, 2.4, INK, 1.0, 1.0, true)
	InkR.hatch(InkR.circle_pts(0, 0, 18, 12), 7, 0.10)

	# Глаз выглядывает из-за щита и гаснет, пока щит сломан.
	InkR.circle(f * 9.0, -14, 4.4, CREAM, INK, 1.4, 1.0, 0.3, 9)
	InkR.blob(f * 10.0, -14, 1.8, RED if guard_up else INK, null, 2.0, 1.0, 0.3, 10, 0.12, false)
	InkR.restore()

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
		var k := clampf((0.42 - attack_t) / 0.26, 0.0, 1.0)
		if attack_t <= 0.16:
			draw_arc(Vector2(f * 26.0, -12.0), 34, -1.1 if f > 0.0 else PI - 0.8,
				0.8 if f > 0.0 else PI + 1.1, 16, Color(RED, 1.0 - k), 4.0, true)
		if parryable_melee and attack_t > 0.16 and attack_t <= 0.28:
			CombatFx.parry_glint(self, Vector2(f * 28.0, -12.0))
	_draw_pips()


func _draw_shield(f: float) -> void:
	var sx := f * 15.0
	var lift := 0.0
	var tilt := 0.0
	if not guard_up:
		lift = 10.0
		tilt = f * 18.0
	if attack_t > 0.0:
		var k := clampf((0.42 - attack_t) / 0.26, 0.0, 1.0)
		sx += f * (-7.0 + k * 18.0)
	InkR.save()
	InkR.t_translate(sx, lift)
	InkR.t_rotate_deg(tilt)
	var pts := [
		Vector2(-7, -26), Vector2(6, -26), Vector2(10, -18), Vector2(10, 6),
		Vector2(2, 13), Vector2(-7, 10), Vector2(-10, -10),
	]
	InkR.fill_poly(pts, SHIELD if guard_up else SHIELD_DARK, 1.0, 0.8)
	InkR.poly(pts, 2.2, INK, 1.0, 0.7, true)
	InkR.line(-6, -22, 7, -22, 1.4, INK, 0.8, 0.3)
	InkR.line(-6, -22, -6, 6, 1.2, INK, 0.5, 0.3)
	for i in 3:
		InkR.circle(-3.0 + float(i) * 4.0, -14.0, 1.2, INK, null, 1.0, 0.7, 0.2, 6, false)
	if not guard_up:
		InkR.poly([Vector2(-2, -24), Vector2(2, -8), Vector2(-1, 10)], 1.6, RED, 0.9, 0.4)
	InkR.restore()


func _draw_pips() -> void:
	if hp >= max_hp or max_hp >= 20:
		return
	for i in range(max_hp):
		var px := (float(i) - (max_hp - 1.0) / 2.0) * 9.0
		if float(i) < hp:
			InkR.circle(px, -36.0, 2.6, RED, null, 2.0, 0.7, 0.3, 6, false)
		else:
			InkR.circle(px, -36.0, 2.2, null, INK, 1.0, 0.35, 0.3, 6)
