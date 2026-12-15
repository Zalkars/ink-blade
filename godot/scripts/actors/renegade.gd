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
const INK_SOFT := Color("#4a3c2e")
const RED_DARK := Color("#651419")
const COAT := [
	Vector2(-9.0, -31.0), Vector2(8.0, -31.0), Vector2(11.0, -24.0),
	Vector2(7.0, -16.0), Vector2(9.0, -11.0), Vector2(2.0, -12.0),
	Vector2(-2.0, -12.0), Vector2(-8.0, -10.0), Vector2(-7.0, -16.0),
	Vector2(-11.0, -24.0),
]
const COLLAR := [
	Vector2(-8.0, -31.0), Vector2(0.0, -35.5), Vector2(8.0, -31.0),
	Vector2(5.0, -33.0), Vector2(-5.0, -33.0),
]
const BRIM := [
	Vector2(-16.0, -8.0), Vector2(-8.0, -10.4), Vector2(1.0, -11.0),
	Vector2(10.0, -9.4), Vector2(17.0, -5.6), Vector2(9.0, -6.4),
	Vector2(1.0, -7.2), Vector2(-8.0, -6.8),
]
const CROWN := [
	Vector2(-7.0, -7.5), Vector2(-6.2, -15.0), Vector2(0.0, -16.0),
	Vector2(6.0, -13.6), Vector2(7.4, -6.8),
]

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
	InkR.ellipse_shadow(0, 22, 24, 5, 0.2)

	var lunge_k := clampf(1.0 - attack_t / maxf(lunge_time, 0.01), 0.0, 1.0) if state == State.LUNGE else 0.0
	var spin_k := clampf(1.0 - attack_t / maxf(SPIN_TIME, 0.01), 0.0, 1.0) if state == State.SPIN else 0.0
	var stance := state == State.STANCE
	var slumped := guard_break_t > 0.0

	InkR.save()
	InkR.t_translate(0, 22)
	if state == State.LUNGE:
		InkR.t_translate(f * (3.0 + 7.0 * lunge_k), 0.0)
	elif state == State.RECOVER and attack == Attack.LUNGE and state_t > RECOVER_TIME - 0.14:
		InkR.t_translate(f * 7.0, 0.0)
	InkR.t_rotate_deg(-hit_t * 45.0)
	if slumped:
		InkR.t_rotate_deg(-6.0 * f)
	if state == State.SPIN:
		InkR.t_rotate_deg(f * sin(spin_k * PI) * 13.0)
		InkR.t_scale(1.0 - 0.07 * sin(spin_k * PI), 1.0)
	InkR.t_scale(f, 1.0)
	if stance or slumped:
		InkR.t_translate(0.0, 1.8)

	var step := sin(_wob * 9.0) * 2.2 if absf(velocity.x) > 8.0 else 0.0
	var front_foot := Vector2(9.0 + step, 0.0)
	var front_knee := Vector2(7.0 + step * 0.6, -6.0)
	var back_foot := Vector2(-8.0 - step, 0.0)
	var back_knee := Vector2(-6.0 - step * 0.6, -6.0)
	if stance:
		front_foot = Vector2(11.0, 0.0)
		front_knee = Vector2(9.0, -5.5)
		back_foot = Vector2(-10.0, 0.0)
		back_knee = Vector2(-7.0, -5.5)
	elif state == State.LUNGE:
		front_foot = Vector2(8.0 + 13.0 * lunge_k, 0.0)
		front_knee = Vector2(6.5 + 7.0 * lunge_k, -5.6)
		back_foot = Vector2(-7.0 - 7.0 * lunge_k, 0.0)
		back_knee = Vector2(-6.0 - 3.0 * lunge_k, -6.5)
	elif state == State.SPIN:
		front_foot = Vector2(4.0, 0.0)
		front_knee = Vector2(9.0, -5.5)
		back_foot = Vector2(-12.0, 0.0)
		back_knee = Vector2(-9.0, -5.0)
	elif slumped:
		front_foot = Vector2(13.0, 0.0)
		front_knee = Vector2(10.0, -5.0)
		back_foot = Vector2(-13.0, 0.0)
		back_knee = Vector2(-10.0, -5.0)

	var flap := sin(_wob * 4.6) * 2.8
	var stream := 0.0
	if state == State.LUNGE:
		stream = 6.0 + 8.0 * lunge_k
	elif state == State.SPIN:
		stream = 7.0

	_draw_cape(flap, stream)
	_draw_leg(Vector2(-4.0, -13.0), back_knee, back_foot, false)
	_draw_coat(fill)
	_draw_leg(Vector2(4.0, -13.0), front_knee, front_foot, true)
	_draw_head()
	var hand := _hand_pos(lunge_k)
	var tip := _blade_tip(hand, lunge_k)
	if state == State.LUNGE and lunge_k < 0.75:
		_draw_lunge_charge(lunge_k)
	if state == State.SPIN:
		_draw_spin(spin_k)
	_draw_rapier(hand, tip)
	if stance:
		_draw_guard(hand)
	InkR.restore()

	_draw_cues(f)
	if marked_t > 0.0:
		CombatMark.draw_slash(self, Vector2(-16, -40), Vector2(15, 12))
	_draw_pips()


## Кисть руки с рапирой: выпад выносит её вперёд, стойка поднимает в защиту.
func _hand_pos(lunge_k: float) -> Vector2:
	if guard_break_t > 0.0:
		return Vector2(8.0, -17.0)
	if state == State.STANCE:
		return Vector2(15.0, -28.0)
	if state == State.LUNGE:
		return Vector2(11.0 + 8.0 * lunge_k, -29.0 + 2.0 * lunge_k)
	if state == State.SPIN:
		return Vector2(15.0, -23.0)
	if state == State.RECOVER and state_t > RECOVER_TIME - 0.14:
		return Vector2(13.0, -25.0)
	return Vector2(13.0, -24.0)


func _blade_tip(hand: Vector2, lunge_k: float) -> Vector2:
	if guard_break_t > 0.0:
		return Vector2(18.0, -4.0)
	if state == State.STANCE:
		return Vector2(23.0, -55.0)
	if state == State.LUNGE:
		return Vector2(30.0 + 40.0 * lunge_k, -28.0 + 1.0 * lunge_k)
	if state == State.SPIN:
		return Vector2(46.0, -25.0)
	if state == State.RECOVER and state_t > RECOVER_TIME - 0.14:
		return Vector2(56.0, -24.0) if attack == Attack.LUNGE else Vector2(44.0, -27.0)
	return Vector2(28.0, -47.0)


## Плащ — отдельные полотнища с подкладом, сгибами и рваным низом; он крепится
## к плечу застёжкой, а не висит красным треугольником за спиной.
func _draw_cape(flap: float, stream: float) -> void:
	InkR.fill_poly([
		Vector2(-7.0, -31.0), Vector2(-17.0, -30.0 + flap * 0.7),
		Vector2(-27.0 - stream, -18.0 + flap * 0.4),
		Vector2(-31.0 - stream, -7.0 + flap * 0.2),
		Vector2(-22.0 - stream, -10.0), Vector2(-14.0, -12.0 + flap * 0.3),
		Vector2(-9.0, -20.0),
	], RED_DARK, 0.95, 0.8)
	var cape := [
		Vector2(-8.0, -32.0), Vector2(-15.0, -34.0 + flap * 0.6),
		Vector2(-24.0 - stream, -26.0 + flap * 0.5),
		Vector2(-30.0 - stream, -14.0 + flap * 0.2),
		Vector2(-26.0 - stream, -8.0), Vector2(-21.0 - stream, -10.5),
		Vector2(-16.0, -8.0), Vector2(-12.0, -14.0), Vector2(-9.0, -22.0),
	]
	InkR.fill_poly(cape, RED, 0.97, 0.7)
	InkR.poly(cape, 1.8, INK, 0.9, 0.5, true)
	InkR.line(-9.0, -31.0, -22.0, -24.0 + flap * 0.5, 1.0, RED_DARK, 0.6, 0.4)
	InkR.line(-10.0, -27.0, -21.0, -13.0 + flap * 0.3, 0.9, RED_DARK, 0.45, 0.4)
	InkR.line(-8.5, -31.8, -14.5, -33.2 + flap * 0.6, 0.8, CREAM, 0.35, 0.3)
	InkR.circle(-6.5, -31.0, 2.4, CREAM, INK, 1.2, 1.0, 0.3, 8)
	InkR.fill_circle_color(-6.5, -31.0, 0.9, RED, 0.9)


func _draw_leg(hip: Vector2, knee: Vector2, foot: Vector2, front: bool) -> void:
	var shade := 1.0 if front else 0.82
	InkR.line(hip.x, hip.y, knee.x, knee.y, 3.4, INK, shade, 0.35)
	InkR.line(knee.x, knee.y, foot.x, foot.y - 1.2, 3.0, INK, shade, 0.35)
	var toe := 5.0 if front else 4.2
	InkR.fill_poly([
		Vector2(foot.x - 2.6, -1.8), Vector2(foot.x + toe, -1.4),
		Vector2(foot.x + toe, 0.6), Vector2(foot.x - 2.6, 0.6),
	], INK, shade, 0.5)
	InkR.line(foot.x + 0.6, -0.3, foot.x + toe - 0.6, -0.2, 0.7, CREAM, 0.22, 0.2)


## Кремовый мундир с красным кушаком, фалдой и воротом.
func _draw_coat(fill: Color) -> void:
	InkR.fill_poly(COAT, fill, 1.0, 0.7)
	InkR.poly(COAT, 2.2, INK, 1.0, 0.6, true)
	var tail := sin(_wob * 8.0) * 1.4
	var skirt := [
		Vector2(-7.0, -13.0), Vector2(-4.0, -13.0),
		Vector2(-5.0, -4.0 + tail), Vector2(-10.0, -6.0 + tail),
	]
	InkR.fill_poly(skirt, fill, 0.96, 0.7)
	InkR.poly(skirt, 1.4, INK, 0.8, 0.5, true)
	InkR.line(0.0, -30.0, 1.5, -13.0, 0.9, INK, 0.35, 0.4)
	InkR.fill_circle_color(3.2, -25.0, 0.9, INK, 0.75)
	InkR.fill_circle_color(2.6, -20.0, 0.9, INK, 0.75)
	InkR.line(-8.0, -20.0, 8.0, -17.0, 3.4, RED, 0.95, 0.4)
	InkR.line(-8.0, -20.0, 8.0, -17.0, 0.9, RED_DARK, 0.55, 0.3)
	InkR.circle(-7.0, -19.6, 2.2, RED, INK, 1.0, 0.95, 0.3, 8)
	InkR.line(-8.0, -18.6, -11.0, -11.0, 2.4, RED, 0.9, 0.4)
	InkR.fill_poly(COLLAR, RED_DARK, 1.0, 0.5)
	InkR.poly(COLLAR, 1.2, INK, 1.0, 0.4, true)


func _draw_head() -> void:
	InkR.line(0.0, -31.0, 0.0, -34.0, 3.4, INK, 0.9, 0.3)
	InkR.circle(0.0, -39.0, 8.4, CREAM, INK, 2.0, 1.0, 0.4, 12)
	InkR.line(-4.0, -34.2, 4.0, -33.6, 0.8, INK, 0.25, 0.3)
	InkR.line(-4.0, -42.6, 4.6, -43.0, 1.2, INK, 0.75, 0.35)
	InkR.fill_poly([
		Vector2(1.0, -41.4), Vector2(3.3, -42.1), Vector2(6.2, -41.5),
		Vector2(3.6, -40.2),
	], INK, 1.0, 0.2)
	InkR.fill_circle_color(4.2, -41.2, 1.15, RED, 1.0)
	InkR.fill_circle_color(4.0, -41.5, 0.42, CREAM, 0.9)
	InkR.line(4.0, -35.4, 7.0, -34.9, 0.9, INK, 0.55, 0.3)
	InkR.line(6.2, -37.8, 7.4, -37.3, 0.8, RED, 0.55, 0.2)
	_draw_hat()


## Широкополая шляпа дуэлянта: силуэт и чёрное пятно над бледным лицом.
func _draw_hat() -> void:
	InkR.save()
	InkR.t_translate(0.0, -38.0)
	InkR.t_rotate_deg(-7.0)
	InkR.fill_poly(BRIM, INK, 1.0, 0.5)
	InkR.poly(BRIM, 1.1, INK, 1.0, 0.35, true)
	InkR.fill_poly(CROWN, INK, 1.0, 0.5)
	InkR.poly(CROWN, 1.1, INK, 1.0, 0.35, true)
	InkR.line(-6.6, -8.4, 7.0, -7.5, 2.2, RED, 0.95, 0.3)
	InkR.line(-5.8, -14.2, 4.6, -13.6, 0.7, CREAM, 0.35, 0.2)
	InkR.restore()


func _draw_lunge_charge(lunge_k: float) -> void:
	var a := 0.16 + 0.32 * (1.0 - lunge_k)
	for i in 3:
		var y := -30.0 + float(i) * 6.0
		InkR.line(-2.0, y, -12.0 - float(i) * 2.0, y, 1.1, RED, a, 0.4)


## Один внятный серп взмаха вместо трёх спутанных колец.
func _draw_spin(spin_k: float) -> void:
	var lead := 0.25 + spin_k * 0.45
	var trail := lead - 3.4
	InkR.taper_arc(0.0, -24.0, 36.0, trail, lead, 1.2, 7.0, INK, 0.5, 0.5)
	InkR.arc(0.0, -24.0, 40.0, trail + 0.5, lead, 0.9, CREAM, 0.42, 0.4)
	InkR.arc(0.0, -24.0, 32.5, trail + 0.9, lead - 0.3, 0.9, RED, 0.22, 0.4)
	var ex := cos(lead) * 38.0
	var ey := -24.0 + sin(lead) * 38.0
	InkR.fill_circle_color(ex, ey, 2.0, INK, 0.7)
	InkR.fill_circle_color(ex + 3.0, ey - 2.0, 1.2, INK, 0.5)


## Рапира: чашка, крестовина, яблоко и сужающийся клинок с бликом.
func _draw_rapier(hand: Vector2, tip: Vector2) -> void:
	var d := (tip - hand).normalized()
	var n := Vector2(-d.y, d.x)
	var ang := d.angle()
	var shoulder := Vector2(8.0, -28.0)
	var elbow := shoulder.lerp(hand, 0.55) + Vector2(-1.2, 1.4)
	InkR.line(shoulder.x, shoulder.y, elbow.x, elbow.y, 4.6, INK, 1.0, 0.3)
	InkR.line(elbow.x, elbow.y, hand.x, hand.y, 4.2, INK, 1.0, 0.3)
	InkR.line(shoulder.x, shoulder.y, elbow.x, elbow.y, 2.9, CREAM, 1.0, 0.25)
	InkR.line(elbow.x, elbow.y, hand.x, hand.y, 2.6, CREAM, 1.0, 0.25)
	InkR.line(hand.x - d.x * 3.4, hand.y - d.y * 3.4, hand.x, hand.y, 3.6, RED, 0.95, 0.3)
	var pommel := hand - d * 6.2
	InkR.line(pommel.x, pommel.y, hand.x, hand.y, 2.6, INK, 1.0, 0.2)
	InkR.circle(pommel.x, pommel.y, 1.8, RED, INK, 0.9, 1.0, 0.3, 8)
	InkR.line(hand.x + n.x * 5.4, hand.y + n.y * 5.4,
		hand.x - n.x * 5.4, hand.y - n.y * 5.4, 1.8, INK, 1.0, 0.2)
	InkR.arc(hand.x, hand.y, 4.8, ang - 1.15, ang + 1.15, 1.5, INK, 0.95, 0.4)
	InkR.fill_poly([
		hand + n * 1.5, tip + n * 0.5, tip - n * 0.5, hand - n * 1.5,
	], INK, 1.0, 0.15)
	InkR.line((hand + n * 0.8).x, (hand + n * 0.8).y,
		(tip + n * 0.2).x, (tip + n * 0.2).y, 0.7, CREAM, 0.55, 0.1)
	InkR.circle(hand.x, hand.y, 2.7, INK, INK, 1.0, 1.0, 0.25, 9)


## Стойка: короткий щит-блик у гарды вместо трёх дуг на полэкрана.
func _draw_guard(hand: Vector2) -> void:
	var pulse := 0.5 + 0.5 * sin(_wob * 12.0)
	InkR.arc(hand.x, hand.y - 2.0, 7.0, -1.15, 1.15, 1.6, CREAM, 0.30 + 0.22 * pulse, 0.5)
	InkR.arc(hand.x, hand.y - 2.0, 8.5, -1.0, 1.0, 1.0, RED, 0.18 + 0.14 * pulse, 0.5)


func _draw_cues(f: float) -> void:
	if stun_t > 0.0:
		CombatFx.parry_outline(self, Vector2(32.0, 56.0))
	if state == State.STANCE and state_t <= GLINT_TIME:
		CombatFx.parry_glint(self, Vector2(f * 20.0, -46.0))
	if parryable_melee and state == State.LUNGE and attack_t <= GLINT_TIME:
		CombatFx.parry_glint(self, Vector2(f * 70.0, -27.0))
	if parryable_melee and state == State.SPIN and attack_t <= GLINT_TIME:
		CombatFx.parry_glint(self, Vector2(f * 44.0, -25.0))
	if deflect_t > 0.0:
		CombatFx.parry_glint(self, Vector2(f * 18.0, -30.0))


func _draw_pips() -> void:
	if hp >= max_hp or max_hp >= 20:
		return
	var gap := 7.5
	var half := (float(max_hp) - 1.0) * 0.5 * gap
	InkR.line(-half, -60.0, half, -60.0, 0.7, INK, 0.22, 0.2)
	for i in range(int(max_hp)):
		var px := (float(i) - (max_hp - 1.0) / 2.0) * gap
		var py := -60.0
		if float(i) < hp:
			InkR.circle(px, py, 2.2, RED, null, 2.0, 0.8, 0.3, 6, false)
		else:
			InkR.circle(px, py, 1.9, null, INK, 1.0, 0.4, 0.3, 6)
