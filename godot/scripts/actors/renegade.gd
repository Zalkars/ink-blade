class_name Renegade
extends CharacterBody2D

## Писец-отступник: дуэлянт. Пока держит стойку, парирует лёгкие удары в лоб;
## тяжёлый удар ломает стойку на 1.5 с. Из стойки делает выпад или разворот.
## Его собственные удары можно парировать: тогда открывается окно на наказание.

signal died(renegade: Renegade)
signal mark_blast(hits: int)

enum State { APPROACH, STANCE, LUNGE, SPIN, RECOVER }
enum Attack { LUNGE, SPIN }

const GRAVITY := 1900.0
const MAX_FALL := 950.0
const STANCE_TIME := 0.30
const LUNGE_TIME := 0.50
const SPIN_TIME := 0.45
const STANCE_BREAK_TIME := 1.5
const RECOVER_TIME := 0.55
const ATTACK_RANGE := 60.0
const LUNGE_REACH := 76.0
const SPIN_REACH := 64.0
const ATTACK_HEIGHT := 44.0
const TURN_DELAY := 0.18
const KNOCKBACK := 320.0
const HURT_TIME := 0.14
const DEFLECT_TIME := 0.20
const GLINT_TIME := 0.12

const INK := Color("#17130f")
const RED := Color("#9c1f24")
const CREAM := Color("#f1e6d0")

var max_hp := 5
var speed := 110.0
var chase_range := 560.0
var touch_damage := 1
var parryable_melee := true
var lunge_time := LUNGE_TIME
var marked_t := 0.0

var hp := 5
var target: Player
var dead := false

var state := State.APPROACH
var state_t := 0.0
var attack_t := 0.0
var attack_dir := 1.0
var attack := Attack.LUNGE
var attack_index := 0
var facing := 1
var stun_t := 0.0
var guard_break_t := 0.0
var deflect_t := 0.0
var hit_t := 0.0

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
		speed = st.speed
		chase_range = st.aggression_radius
		parryable_melee = st.parryable_melee
		lunge_time = maxf(0.2, st.telegraph_time)
	for key in overrides:
		var field := String(key)
		if not def.allows_override(field):
			push_warning("renegade: поле %s не разрешено в карточке %s" % [field, def.id])
			continue
		match field:
			"max_hp":
				max_hp = maxi(1, int(overrides[key]))
			"damage":
				touch_damage = maxi(0, int(overrides[key]))
			"speed":
				speed = float(overrides[key])
	hp = max_hp
	queue_redraw()


func _ready() -> void:
	collision_layer = 4
	collision_mask = 9


func _physics_process(delta: float) -> void:
	var par := get_parent()
	if par is Level and par.is_frozen():
		return
	if dead:
		return
	_wob += delta
	hit_t = maxf(0.0, hit_t - delta)
	marked_t = maxf(0.0, marked_t - delta)
	deflect_t = maxf(0.0, deflect_t - delta)
	guard_break_t = maxf(0.0, guard_break_t - delta)
	if not is_on_floor():
		velocity.y = minf(velocity.y + GRAVITY * delta, MAX_FALL)
	if stun_t > 0.0:
		stun_t = maxf(0.0, stun_t - delta)
		velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
		Level.move_ground_enemy(self)
		queue_redraw()
		return
	match state:
		State.APPROACH:
			_approach(delta)
		State.STANCE:
			_stance(delta)
		State.LUNGE, State.SPIN:
			_tick_attack(delta)
		State.RECOVER:
			_tick_recover(delta)
	Level.move_ground_enemy(self)
	queue_redraw()


func _approach(delta: float) -> void:
	if not _has_target():
		velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
		return
	var dx := target.global_position.x - global_position.x
	var dy := target.global_position.y - global_position.y
	if absf(dx) > 8.0:
		_face(signf(dx), delta)
	if global_position.distance_to(target.global_position) < chase_range \
		and absf(dx) <= ATTACK_RANGE and absf(dy) <= ATTACK_HEIGHT:
		_enter_stance()
		return
	var dir := signf(dx) if absf(dx) > 8.0 else 0.0
	velocity.x = move_toward(velocity.x, dir * speed, 900.0 * delta)


func _face(dir: float, delta: float) -> void:
	if is_zero_approx(dir):
		_turn_t = 0.0
		return
	if int(dir) == facing:
		_turn_t = 0.0
		return
	_turn_t += delta
	if _turn_t >= TURN_DELAY:
		facing = int(dir)
		_turn_t = 0.0


func _enter_stance() -> void:
	state = State.STANCE
	state_t = STANCE_TIME
	velocity.x = 0.0
	if _has_target():
		var dx := target.global_position.x - global_position.x
		if absf(dx) > 2.0:
			facing = int(signf(dx))
	queue_redraw()


func _stance(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	state_t = maxf(0.0, state_t - delta)
	if state_t <= 0.0:
		_start_attack()


func _start_attack() -> void:
	attack = Attack.LUNGE if attack_index % 2 == 0 else Attack.SPIN
	attack_index += 1
	state = State.LUNGE if attack == Attack.LUNGE else State.SPIN
	attack_t = lunge_time if attack == Attack.LUNGE else SPIN_TIME
	if _has_target():
		var dx := target.global_position.x - global_position.x
		if absf(dx) > 2.0:
			attack_dir = signf(dx)
			facing = int(attack_dir)
	else:
		attack_dir = float(facing)
	velocity.x = 0.0
	queue_redraw()


func _tick_attack(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	attack_t = maxf(0.0, attack_t - delta)
	if attack_t <= 0.0:
		state = State.RECOVER
		state_t = RECOVER_TIME
		_strike(attack == Attack.LUNGE)
		queue_redraw()


func _tick_recover(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	state_t = maxf(0.0, state_t - delta)
	if state_t <= 0.0:
		state = State.APPROACH


func _strike(lunge: bool) -> void:
	if dead or stun_t > 0.0 or not _has_target():
		return
	var offset := target.global_position - global_position
	if lunge:
		if offset.x * attack_dir < -8.0 or absf(offset.x) >= LUNGE_REACH \
			or absf(offset.y) >= ATTACK_HEIGHT:
			return
	else:
		if absf(offset.x) >= SPIN_REACH or absf(offset.y) >= ATTACK_HEIGHT:
			return
	var hit_dir := int(attack_dir) if lunge else (1 if offset.x >= 0.0 else -1)
	if parryable_melee and touch_damage > 0 and target.try_parry(&"melee", self):
		return
	target.take_damage(touch_damage, hit_dir)


func on_parried(duration: float) -> void:
	stun_t = duration
	state = State.RECOVER
	state_t = 0.0
	attack_t = 0.0
	deflect_t = DEFLECT_TIME
	velocity = Vector2.ZERO
	queue_redraw()


## Пока стойка цела, лёгкий удар в лоб не проходит.
func _guarding() -> bool:
	return not dead and stun_t <= 0.0 and state == State.STANCE


func _guard_front(from_dir: int) -> bool:
	return from_dir != 0 and float(-from_dir) * float(facing) > 0.0


func _deflect() -> void:
	deflect_t = DEFLECT_TIME
	var point := global_position + Vector2(float(facing) * 22.0, -18.0)
	InkFx.sparks(point.x, point.y, 0.0, 7, CREAM)
	CombatFx.burst(self, point, Vector2(float(-facing), 0.0), CREAM, 10)
	SND.deflect()
	InkFx.add_shake(1.5)
	# Ответ на лёгкий удар: тот же выпад, но уже без стойки.
	attack = Attack.LUNGE
	state = State.LUNGE
	attack_t = lunge_time
	if _has_target():
		var dx := target.global_position.x - global_position.x
		if absf(dx) > 2.0:
			attack_dir = signf(dx)
			facing = int(attack_dir)
	velocity.x = 0.0
	queue_redraw()


func _break_stance() -> void:
	stun_t = STANCE_BREAK_TIME
	guard_break_t = STANCE_BREAK_TIME
	state = State.APPROACH
	state_t = 0.0
	attack_t = 0.0
	var point := global_position + Vector2(float(facing) * 22.0, -18.0)
	InkFx.sparks(point.x, point.y, 0.0, 11, RED)
	CombatFx.burst(self, point, Vector2(float(-facing), 0.0), CombatFx.RED, 14)
	SND.deflect()
	InkFx.add_shake(3.0)
	velocity = Vector2.ZERO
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
	if not raw and _guarding() and _guard_front(from_dir):
		if heavy:
			_break_stance()
		else:
			_deflect()
			return
	var marked := marked_t > 0.0
	if marked and not raw:
		marked_t = 0.0
		damage = CombatMark.boosted(damage)
	hp -= damage
	InkFx.text_fx(global_position.x, global_position.y - 30, "-%d" % damage, 20, InkR.RED, false)
	InkFx.ink_burst(global_position.x, global_position.y, 9, 150, [InkR.INK, InkR.RED], 4, false, null, 0, 0, 1000, global_position.y + 25)
	hit_t = HURT_TIME
	velocity.x = from_dir * knock
	velocity.y = -160.0
	if hp <= 0:
		InkFx.ink_burst(global_position.x, global_position.y, 22, 260, null, 6, true, null, 0, 0, 1000, global_position.y + 25)
		dead = true
		if marked or marked_t > 0.0:
			var hits := CombatMark.blast(self)
			if hits > 0:
				mark_blast.emit(hits)
		died.emit(self)
		queue_free()
	elif stun_t <= 0.0:
		if state == State.RECOVER:
			state_t = maxf(state_t, 0.25)
		else:
			state = State.RECOVER
			state_t = 0.25
		attack_t = 0.0


func _has_target() -> bool:
	return target != null and is_instance_valid(target) and not target.dead


func _draw() -> void:
	# The chapter spans 14,080 px; distant actors need no ink draw commands.
	if not get_viewport_rect().grow(120.0).has_point(get_global_transform_with_canvas().origin):
		return
	InkR.init_static()
	InkR.set_canvas(self)
	InkR.begin_frame(_wob)
	var f := float(facing)
	var flash := hit_t > 0.0 and int(hit_t * 50.0) % 2 == 0
	var fill := RED if flash else CREAM
	InkR.ellipse_shadow(0, 22, 26, 5, 0.2)

	InkR.save()
	InkR.t_translate(0, 22)
	InkR.t_rotate_deg(-hit_t * 45.0)
	InkR.t_scale(f, 1.0)

	var step := sin(_wob * 9.0) * 3.0 if absf(velocity.x) > 8.0 else 0.0
	InkR.line(-4, -12, -8 + step, 0, 3.2, INK, 1.0, 0.4)
	InkR.line(4, -12, 8 - step, 0, 3.2, INK, 1.0, 0.4)

	var flap := sin(_wob * 5.0) * 4.0
	InkR.fill_poly([
		Vector2(-5, -25), Vector2(-17, -31 + flap),
		Vector2(-31, -23 + flap), Vector2(-17, -19),
	], RED, 0.9, 0.8)

	var body := [
		Vector2(-10, -29), Vector2(8, -30), Vector2(14, -20),
		Vector2(11, -5), Vector2(2, -2), Vector2(-10, -4),
		Vector2(-14, -19),
	]
	InkR.fill_poly(body, fill, 1.0, 0.8)
	InkR.poly(body, 2.2, INK, 1.0, 0.6, true)
	InkR.line(-9, -10, 9, -14, 3.0, RED, 0.9, 0.5)

	InkR.circle(0, -37, 9, CREAM, INK, 2.0, 1.0, 0.4, 10)
	InkR.line(-4, -38, 3, -38, 1.6, INK)
	InkR.circle(4, -39, 1.8, RED, null, 2.0, 1.0, 0.3, 8, false)

	_draw_blade()
	InkR.restore()

	_draw_cues(f)
	if marked_t > 0.0:
		CombatMark.draw_slash(self, Vector2(-16, -40), Vector2(15, 12))
	_draw_pips()


func _draw_blade() -> void:
	var hand := Vector2(9, -26)
	var tip := Vector2(27, -45)
	if guard_break_t > 0.0:
		tip = Vector2(22, -10)
	elif state == State.APPROACH or state == State.STANCE:
		tip = Vector2(15, -57)
	elif state == State.LUNGE:
		var k := clampf(1.0 - attack_t / maxf(lunge_time, 0.01), 0.0, 1.0)
		tip = Vector2(14.0 + k * 48.0, -41.0 + k * 19.0)
	elif state == State.SPIN:
		tip = Vector2(43, -27)
	elif state == State.RECOVER and state_t > RECOVER_TIME - 0.14:
		if attack == Attack.LUNGE:
			tip = Vector2(62, -22)
		else:
			tip = Vector2(48, -27)
	InkR.line(hand.x, hand.y, tip.x, tip.y, 3.4, INK, 1.0, 0.35)
	InkR.line(hand.x, hand.y - 1.0, tip.x, tip.y - 1.0, 1.0, CREAM, 0.75, 0.2)
	InkR.circle(hand.x, hand.y, 3.0, RED, INK, 1.2, 1.0, 0.3, 9)
	if state == State.LUNGE:
		var charge := 1.0 - attack_t / maxf(lunge_time, 0.01)
		InkR.line(8, -22, LUNGE_REACH, -22, 1.2, RED, 0.2 + charge * 0.35, 0.4)
	if state == State.SPIN or (state == State.RECOVER and attack == Attack.SPIN and state_t > RECOVER_TIME - 0.14):
		InkR.arc(0, -27, SPIN_REACH, -0.55, 1.75, 2.4, INK, 0.75, 0.7)
		InkR.arc(0, -27, SPIN_REACH - 6.0, -0.55, 1.75, 1.4, RED, 0.4, 0.6)


func _draw_cues(f: float) -> void:
	if stun_t > 0.0:
		CombatFx.parry_outline(self, Vector2(34, 40))
	if state == State.STANCE and state_t <= GLINT_TIME:
		CombatFx.parry_glint(self, Vector2(f * 15.0, -35.0))
	if parryable_melee and state == State.LUNGE and attack_t <= GLINT_TIME:
		CombatFx.parry_glint(self, Vector2(f * 62.0, 0.0))
	if parryable_melee and state == State.SPIN and attack_t <= GLINT_TIME:
		CombatFx.parry_glint(self, Vector2(f * 48.0, -5.0))
	if deflect_t > 0.0:
		CombatFx.parry_glint(self, Vector2(f * 18.0, -18.0))


func _draw_pips() -> void:
	if hp >= max_hp or max_hp >= 20:
		return
	for i in range(int(max_hp)):
		var px := (float(i) - (max_hp - 1.0) / 2.0) * 9.0
		var py := -53.0
		if float(i) < hp:
			InkR.circle(px, py, 2.6, RED, null, 2.0, 0.7, 0.3, 6, false)
		else:
			InkR.circle(px, py, 2.2, null, INK, 1.0, 0.35, 0.3, 6)
