class_name Blot
extends CharacterBody2D

## Клякса: прыгает к игроку и при смерти делится на двух малых.
## Малые кляксы уже не делятся: поколение хранится в самой сцене.
## Настройки приходят из карточки EntityDef.

signal died(blot: Blot)
signal mark_blast(hits: int)
signal split(pos: Vector2, def_id: StringName)

const GRAVITY := 1900.0
const MAX_FALL := 950.0
const HOP_VELOCITY := 430.0
const HOP_INTERVAL := 0.8
const TOUCH_RANGE := Vector2(34.0, 36.0)
const TOUCH_COOLDOWN := 0.8
const KNOCKBACK := 380.0
const HURT_TIME := 0.14

const INK := Color("#17130f")
const RED := Color("#9c1f24")
const BONE := Color("#d9cdb8")

var max_hp := 3
var speed := 150.0
var chase_range := 520.0
var touch_damage := 1
var parryable_melee := true
var stun_t := 0.0
var marked_t := 0.0
var attack_t := 0.0
## 0 — делится при смерти, 1 — уже нет.
var generation := 0
## Призванная боссом клякса не делится, даже оставаясь первым поколением:
## иначе один призыв превращался бы в трёх врагов.
var splits := true

var hp := 3
var target: Player
var dead := false

var hit_t := 0.0
var touch_cd := 0.0
var hop_t := 0.0
var _bounce := 0.0
var _was_grounded := false
var _bite_return := 0.0
var facing := 1
var _wob := 0.0


func configure(def: EntityDef, overrides: Dictionary = {}) -> void:
	if def == null:
		return
	var st := def.stats
	if st != null:
		max_hp = maxi(1, st.max_hp)
		touch_damage = maxi(0, st.damage)
		parryable_melee = st.parryable_melee
		speed = st.speed
		chase_range = st.aggression_radius
	for key in overrides:
		var field := String(key)
		if not def.allows_override(field):
			push_warning("blot: поле %s не разрешено в карточке %s" % [field, def.id])
			continue
		match field:
			"max_hp":
				max_hp = maxi(1, int(overrides[key]))
			"damage":
				touch_damage = maxi(0, int(overrides[key]))
			"speed":
				speed = float(overrides[key])
			"generation":
				generation = int(overrides[key])
			"splits":
				splits = bool(overrides[key])
	hp = max_hp
	if generation > 0:
		scale = Vector2(0.72, 0.72)
	queue_redraw()


func _physics_process(delta: float) -> void:
	var par := get_parent()
	if par is Level and par.is_frozen():
		return
	if dead:
		return
	_wob += delta
	_bounce = move_toward(_bounce,0.0,delta*6)
	_bite_return = move_toward(_bite_return,0.0,delta*7)
	if is_on_floor() and not _was_grounded:
		_bounce = 1.0
	_was_grounded = is_on_floor()
	hit_t = maxf(0.0, hit_t - delta)
	touch_cd = maxf(0.0, touch_cd - delta)
	hop_t = maxf(0.0, hop_t - delta)
	marked_t = maxf(0.0, marked_t - delta)
	if stun_t > 0.0:
		stun_t = maxf(0.0, stun_t - delta)
		velocity = Vector2.ZERO
		queue_redraw()
		return
	if attack_t > 0.0:
		attack_t = maxf(0.0, attack_t - delta)
		if attack_t <= 0.0 and is_instance_valid(target) and not target.dead:
			_bite_return = 1.0
			var offset := target.global_position - global_position
			if absf(offset.x) < TOUCH_RANGE.x and absf(offset.y) < TOUCH_RANGE.y:
				if not (parryable_melee and touch_damage > 0 and target.try_parry(&"melee", self)):
					target.take_damage(touch_damage, signf(offset.x))
	if stun_t > 0.0:
		queue_redraw()
		return

	if not is_on_floor():
		velocity.y = minf(velocity.y + GRAVITY * delta, MAX_FALL)
	else:
		velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
		if hop_t <= 0.0 and target != null and not target.dead \
			and target.global_position.distance_to(global_position) < chase_range:
			hop_t = HOP_INTERVAL
			var dx := target.global_position.x - global_position.x
			facing = 1 if dx >= 0.0 else -1
			velocity.x = signf(dx) * speed
			velocity.y = -HOP_VELOCITY

	if target != null and not target.dead:
		var dx := target.global_position.x - global_position.x
		if absf(dx) < TOUCH_RANGE.x and absf(target.global_position.y - global_position.y) < TOUCH_RANGE.y:
			_touch_player(dx)

	var was_airborne := not is_on_floor()
	Level.move_ground_enemy(self)
	if was_airborne and is_on_floor():
		CombatFx.floor_mark(self, global_position, 0.65 if generation > 0 else 0.9)
		InkFx.dust(global_position.x, global_position.y + 18.0, 5, 0.0)
		InkFx.ring(global_position.x, global_position.y + 16.0, 4.0, 20.0, InkR.INK_SOFT, 0.2, 2.0)
	queue_redraw()


func _touch_player(dx: float) -> void:
	if touch_cd > 0.0 or target == null or stun_t > 0.0:
		return
	touch_cd = TOUCH_COOLDOWN
	if absf(dx) > 0.5:
		facing = 1 if dx >= 0.0 else -1
	attack_t = EnemyProjectile.PARRY_CUE
	InkFx.sparks(global_position.x + float(facing) * 12.0, global_position.y - 2.0,
		0.0 if facing > 0 else PI, 2, InkR.RED)

func on_parried(duration: float) -> void:
	stun_t = duration
	attack_t = 0.0
	velocity = Vector2.ZERO
	queue_redraw()


## Ставит зачёркивание: следующий удар по врагу сильнее, смерть даёт взрыв.
func mark(duration := CombatMark.TIME) -> void:
	if dead:
		return
	marked_t = maxf(marked_t, duration)
	queue_redraw()


func hit(damage: int, from_dir: int, knock: float = KNOCKBACK, raw := false, _heavy := false) -> void:
	if dead:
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
	velocity.y = -180.0
	if hp <= 0:
		InkFx.ink_burst(global_position.x, global_position.y, 22, 260, null, 6, true, null, 0, 0, 1000, global_position.y + 25)
		dead = true
		if marked or marked_t > 0.0:
			var hits := CombatMark.blast(self)
			if hits > 0:
				mark_blast.emit(hits)
		# Сначала просим уровень создать детей, потом сообщаем о смерти:
		# иначе «зал очищен» сработает раньше, чем появятся малые кляксы.
		if splits and generation == 0:
			split.emit(global_position, &"enemy.blot_small")
		died.emit(self)
		queue_free()


func _draw() -> void:
	# The chapter spans 14,080 px; distant actors need no ink draw commands.
	if not get_viewport_rect().grow(120.0).has_point(get_global_transform_with_canvas().origin):
		return
	InkR.init_static()
	InkR.set_canvas(self)
	InkR.begin_frame(_wob)
	var sy := 1.0
	if is_on_floor() and hop_t < 0.2 and is_instance_valid(target):
		sy = 0.75 + hop_t * 1.25
	elif not is_on_floor():
		sy = 1.0 + clampf(-velocity.y / 1200.0, -0.15, 0.3)
	if is_on_floor():
		InkR.ellipse_shadow(0, 21, 16.5, 4.5, 0.2)
	var bite := clampf(attack_t / EnemyProjectile.PARRY_CUE, 0.0, 1.0)
	var lunge := 1.0-smoothstep(0.0,0.58,bite) if bite>0 else smoothstep(0.0,1.0,_bite_return)
	sy += 0.035*sin(_wob*4) - 0.21*_bounce + 0.09*sin(_bounce*TAU) - 0.12*lunge
	draw_set_transform(Vector2(facing * 6 * lunge,20),0,Vector2(facing * (1.0 + (1-sy)*0.63),sy))
	var skin := preload("res://assets/illustrations/blot.svg")
	if EliteMod.elite_id(self) == EliteMod.VOLATILE:
		skin = preload("res://assets/illustrations/volatile.svg")
		draw_circle(Vector2(5,-36), 4+sin(_wob*12), Color(InkR.RED,0.4), true, -1, true)
	draw_texture_rect(skin, Rect2(-24,-44,48,48), false, Color.SALMON if hit_t > 0 else Color.WHITE)
	if bite > 0.0:
		draw_circle(Vector2(1,-8), 2+lunge*2, InkR.RED_BRIGHT,true,-1,true)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	if bite > 0.0:
		for side in [-1, 1]:
			var mid := 0.0 if side > 0 else PI
			draw_arc(Vector2.ZERO, TOUCH_RANGE.x, mid - 0.55, mid + 0.55, 10, Color(INK, 0.55), 3.6, true)
			draw_arc(Vector2.ZERO, TOUCH_RANGE.x, mid - 0.55, mid + 0.55, 10, InkR.RED_BRIGHT, 2.0, true)
	if parryable_melee and attack_t > 0.0:
		CombatFx.parry_glint(self, Vector2(float(facing) * 24.0, -6.0))
	if marked_t > 0.0:
		CombatMark.draw_slash(self, Vector2(-16, -11), Vector2(15, 12))
	if stun_t > 0.0:
		CombatFx.parry_outline(self, Vector2(25, 25))
	_draw_pips()


func _draw_pips() -> void:
	if hp >= max_hp or max_hp >= 20:
		return
	var gap := 7.0
	var first := -(max_hp - 1.0) * 0.5 * gap
	if max_hp > 1:
		InkR.line(first, -32.0, first + (max_hp - 1.0) * gap, -32.0,
			0.8, InkR.INK, 0.35, 0.4)
	for i in range(max_hp):
		var px := first + float(i) * gap
		if float(i) < hp:
			InkR.circle(px, -32.0, 2.1, InkR.RED, InkR.INK, 0.7, 0.72, 0.25, 14)
		else:
			InkR.circle(px, -32.0, 1.8, null, InkR.INK, 0.8, 0.32, 0.25, 14)
