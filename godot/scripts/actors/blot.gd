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
	if is_on_floor() and hop_t < 0.2:
		sy = 0.75 + hop_t * 1.25
	elif not is_on_floor():
		sy = 1.0 + clampf(-velocity.y / 1200.0, -0.15, 0.3)
	if is_on_floor():
		InkR.ellipse_shadow(0, 21, 16.5, 4.5, 0.2)
	var bite := clampf(attack_t / EnemyProjectile.PARRY_CUE, 0.0, 1.0)
	InkR.save()
	InkR.t_translate(0, 20)
	if bite > 0.0:
		# A short forward lunge: the contact damage finally has a visible reason.
		InkR.t_translate(float(facing) * 4.0 * sin(bite * PI), -1.0)
	InkR.t_scale(2.0 - sy, sy)
	InkR.t_translate(0, -20)
	var fill := InkR.RED if hit_t > 0.0 else InkR.CREAM
	InkR.srand(650)
	# A clean ink drop: smoother rim and no stray limbs inside the silhouette.
	InkR.blob(0, 1, 19.0, fill, InkR.INK, 2.0, 1.0, 0.55, 28, 0.045)
	InkR.fill_circle_color(0.0, 10.0, 12.0, InkR.INK, 0.04)
	InkR.poly([Vector2(-11, -5), Vector2(-8, -10), Vector2(-2, -12)],
		2.2, InkR.PAPER_LIGHT, 0.8, 0.3)
	InkR.blob(-12, 1, 1.8, InkR.PAPER_LIGHT, null, 1.0, 0.7, 0.2, 8, 0.08, false)
	# One clean sclera per eye, a red iris and a centred pupil. No heavy lid:
	# a second black ring merged with the socket and read as a hole.
	var look := float(facing) * 0.9
	var sclera := Color("#fbf4e4")
	for i in 2:
		var x := -5.8 + float(i) * 11.6
		InkR.circle(x, -5.0, 4.3, sclera, InkR.INK, 0.95, 1.0, 0.10, 20)
		InkR.circle(x + look, -4.9, 2.0, InkR.RED, null, 1.0, 1.0, 0.12, 18, false)
		InkR.circle(x + look + 0.15, -4.8, 0.85, InkR.INK, null, 1.0, 1.0, 0.08, 14, false)
		InkR.blob(x + look - 0.72, -5.9, 0.38, InkR.CREAM, null, 1.0, 0.9, 0.08, 8, 0.06, false)
	if bite > 0.0:
		# Open maw: a black rim, a dark-red throat and three paper-white teeth.
		InkR.save()
		InkR.t_scale(float(facing), 1.0)
		var open := 1.5 + sin(bite * PI) * 3.0
		# The maw sits below the eyes, so it never bites its own face.
		var jaw := [
			Vector2(9, 1.5), Vector2(20, -0.5 - open), Vector2(24.5, 4.5),
			Vector2(19, 8.5 + open * 0.5), Vector2(9, 7.0),
		]
		InkR.fill_poly(jaw, InkR.INK, 0.95, 0.5)
		InkR.fill_poly([
			Vector2(11, 2.0), Vector2(20, 0.2 - open * 0.7), Vector2(22.5, 4.5),
			Vector2(18.5, 7.5 + open * 0.5), Vector2(11, 6.4),
		], InkR.RED_DARK, 0.95, 0.4)
		InkR.poly(jaw, 1.6, InkR.INK, 1.0, 0.2, true)
		for tooth in 3:
			var tx := 13.5 + float(tooth) * 2.8
			var ty := 1.8 - float(tooth % 2) * 0.7
			InkR.fill_poly([Vector2(tx, ty), Vector2(tx + 1.4, ty - 2.9),
				Vector2(tx + 2.7, ty)], InkR.CREAM, 1.0, 0.12)
		# One lower fang catches the light when the maw is widest.
		if open > 3.6:
			InkR.fill_poly([Vector2(17.5, 7.8 + open * 0.5), Vector2(19.0, 4.4 + open * 0.5),
				Vector2(20.2, 7.8 + open * 0.5)], InkR.CREAM, 0.95, 0.12)
		InkR.restore()
	else:
		InkR.poly([Vector2(-5, 6), Vector2(0, 8), Vector2(6, 5)],
			1.6, InkR.INK, 1.0, 0.4)
		InkR.blob(4.2, 5.9, 1.1, InkR.RED_DARK, null, 1.0, 0.75, 0.2, 7, 0.1, false)

	InkR.restore()
	if marked_t > 0.0:
		CombatMark.draw_slash(self, Vector2(-16, -11), Vector2(15, 12))
	if stun_t > 0.0:
		CombatFx.parry_outline(self, Vector2(25, 25))
	if parryable_melee and attack_t > 0.0:
		CombatFx.parry_glint(self, Vector2(float(facing) * 24.0, -6.0))
	_draw_pips()


func _draw_pips() -> void:
	if hp >= max_hp or max_hp >= 20:
		return
	var gap := 7.0
	var first := -(max_hp - 1.0) * 0.5 * gap
	if max_hp > 1:
		InkR.line(first, -23.0, first + (max_hp - 1.0) * gap, -23.0,
			0.8, InkR.INK, 0.35, 0.4)
	for i in range(max_hp):
		var px := first + float(i) * gap
		if float(i) < hp:
			InkR.circle(px, -23.0, 2.1, InkR.RED, InkR.INK, 0.7, 0.72, 0.25, 14)
		else:
			InkR.circle(px, -23.0, 1.8, null, InkR.INK, 0.8, 0.32, 0.25, 14)
