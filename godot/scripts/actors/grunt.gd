class_name Grunt
extends CharacterBody2D

## Простейший враг основы: идёт к игроку, бьёт касанием, умирает от двух ударов.
## Здесь же проверяется главное требование каркаса: враг — сцена, а не RefCounted
## внутри game.gd, и добавляется он данными уровня.

signal died(grunt: Grunt)
signal mark_blast(hits: int)

var max_hp := 2
var speed := 95.0
var chase_range := 560.0
var touch_damage := 1
var parryable_melee := true
var stun_t := 0.0
var marked_t := 0.0

const GRAVITY := 1900.0
const MAX_FALL := 950.0
const TOUCH_RANGE := Vector2(30.0, 34.0)
const TOUCH_COOLDOWN := 0.8
const KNOCKBACK := 460.0
const HURT_TIME := 0.14

const INK := Color("#17130f")
const RED := Color("#9c1f24")
const CREAM := Color("#f1e6d0")
const RED_DARK := Color("#651419")

var hp := 2
var target: Player
var dead := false

var hit_t := 0.0
var touch_cd := 0.0
var _visual = preload("res://scripts/visuals/grunt_visual.gd").new(null, -28.0, -16.0)
var _wob := 0.0
var attack_t := 0.0
var attack_dir := 1.0
var facing := 1


## Заполняет параметры из карточки контента и применяет переопределения уровня.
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
			push_warning("grunt: поле %s не разрешено в карточке %s" % [field, def.id])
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


func _physics_process(delta: float) -> void:
	var par := get_parent()
	if par is Level and par.is_frozen():
		return
	if dead:
		return
	_wob += delta
	hit_t = maxf(0.0, hit_t - delta)
	marked_t = maxf(0.0, marked_t - delta)
	touch_cd = maxf(0.0, touch_cd - delta)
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
		if absf(dx) < TOUCH_RANGE.x and absf(target.global_position.y - global_position.y) < TOUCH_RANGE.y:
			_touch_player(dx)

	if dir != 0 and attack_t <= 0.0:
		facing = int(dir)
	if hit_t <= 0.0:
		velocity.x = move_toward(velocity.x, dir * speed if attack_t <= 0.0 else 0.0, 900.0 * delta)
	Level.move_ground_enemy(self)
	queue_redraw()


func _touch_player(dx: float) -> void:
	if touch_cd > 0.0 or target == null or stun_t > 0.0:
		return
	touch_cd = TOUCH_COOLDOWN
	attack_dir = 1.0 if dx >= 0.0 else -1.0
	facing = int(attack_dir)
	attack_t = 0.38

func _strike() -> void:
	if dead or stun_t > 0.0:
		return
	var start := global_position + Vector2(0, -8)
	var ray := PhysicsRayQueryParameters2D.create(start, start + Vector2(attack_dir * 44, 0), 1)
	var wall := get_world_2d().direct_space_state.intersect_ray(ray)
	if not wall.is_empty():
		CombatFx.surface(self, wall.position, wall.normal, 0.7)
	elif is_instance_valid(target) and not target.dead:
		var offset := target.global_position - global_position
		if offset.x * attack_dir >= -8 and absf(offset.x) < 48 and absf(offset.y) < 38:
			if parryable_melee and touch_damage > 0 and target.try_parry(&"melee", self):
				return
			target.take_damage(touch_damage, attack_dir)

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
	_visual.t = _wob
	_visual.leg_phase = _wob * absf(velocity.x) * 0.085
	var lean := 0.0
	if attack_t > 0.16:
		lean = -12.0 * clampf((attack_t - 0.16) / 0.22, 0.0, 1.0)
	elif attack_t > 0.0:
		lean = sin((1.0 - attack_t / 0.16) * PI) * 18.0
	InkR.save()
	InkR.t_translate(0, 20)
	InkR.t_rotate_deg(float(facing) * lean)
	InkR.t_translate(0, -20)
	_visual.facing = facing
	_visual.hurt_t = hit_t
	_visual.hp = hp
	_visual.max_hp = max_hp
	_visual.pip_t = 0.7
	_visual.glow = _claw_charge()
	_visual.state = "windup" if attack_t > 0.16 else "patrol"
	_visual.draw()
	# The paw belongs to the same rotating body, otherwise it floats beside it.
	if attack_t > 0.0:
		_draw_claw()
	InkR.restore()
	if marked_t > 0.0:
		CombatMark.draw_slash(self, Vector2(-16, -34), Vector2(15, 12))
	if stun_t > 0.0:
		CombatFx.parry_outline(self, Vector2(32, 32))


## 0..1 while the paw is cocked, so the eye and body load up before the swipe.
func _claw_charge() -> float:
	if attack_t <= 0.16:
		return 0.0
	return clampf((0.38 - attack_t) / 0.22, 0.0, 1.0)


func _draw_claw() -> void:
	var active := attack_t <= 0.16
	var charge := _claw_charge()
	var swipe := clampf(1.0 - attack_t / 0.16, 0.0, 1.0) if active else 0.0
	InkR.save()
	InkR.t_scale(float(facing), 1.0)
	InkR.srand(713 + int(attack_t * 100.0))
	if active:
		# The paw is the base of three distinct talons. Wide talon roots overlap
		# the paw, so the claw is one silhouette instead of floating sticks.
		var paw := Vector2(24.0 + 4.0 * swipe, -12.0 - 1.5 * swipe)
		InkR.poly([Vector2(29.0, -9.5), Vector2(30.0, -11.0), paw], 3.0, INK, 0.95, 0.35)
		InkR.blob(29.0, -9.5, 2.2, INK, null, 1.0, 0.95, 0.3, 10, 0.1)
		for i in 3:
			var a0 := -0.92 + float(i) * 0.30
			var a1 := a0 + 0.84
			var radius := 7.0 + float(i) * 1.0
			InkR.taper_arc(paw.x, paw.y, radius, a0, a1, 5.8, 0.7,
				INK, 0.95, 0.5)
			InkR.taper_arc(paw.x, paw.y, radius + 2.2, a0 + 0.18, a1,
				0.7, 0.2, RED, 0.55, 0.3)
		InkR.blob(paw.x, paw.y, 4.2, INK, null, 1.0, 0.98, 0.3, 10, 0.1)
		InkR.blob(paw.x + 0.8, paw.y - 0.3, 1.6, RED_DARK, null, 1.0, 0.9, 0.2, 8, 0.1, false)
		InkR.line(paw.x - 1.2, paw.y - 2.0, paw.x + 1.6, paw.y - 2.6,
			0.7, CREAM, 0.6, 0.1)
		for i in 2:
			var da := -0.75 + float(i) * 0.55
			var dr := 16.0 + float(i) * 4.0
			InkR.blob(paw.x + cos(da) * dr, paw.y + sin(da) * dr, 1.0 - float(i) * 0.2,
				RED, null, 1.0, 0.5 * (1.0 - swipe * 0.4), 0.2, 8, 0.1, false)
	else:
		# Cocked paw above the snout; a visible arm carries the silhouette.
		var lift := 7.0 * charge
		var paw := Vector2(27.0, -15.0 - lift)
		InkR.poly([Vector2(29.5, -9.5), Vector2(31.0, -14.0), paw + Vector2(0.4, 1.2)],
			3.0, INK, 0.95, 0.35)
		InkR.blob(29.5, -9.5, 2.3, INK, null, 1.0, 0.95, 0.3, 10, 0.1)
		for i in 3:
			var a0 := -1.22 + float(i) * 0.24
			var a1 := a0 + 0.76
			var radius := 6.5 + float(i) * 1.0
			InkR.taper_arc(paw.x, paw.y, radius, a0, a1, 4.8, 0.6,
				INK, 0.95, 0.5)
			InkR.taper_arc(paw.x, paw.y, radius + 1.8, a0 + 0.16, a1,
				0.6, 0.2, RED, 0.55, 0.3)
		InkR.blob(paw.x, paw.y, 3.5, INK, null, 1.0, 0.98, 0.3, 10, 0.1)
		InkR.circle(paw.x, paw.y, 4.0 + charge * 2.0, null, RED, 0.9,
			0.12 + charge * 0.26, 0.4, 14)
		# A low dust tick shows the footprint of the incoming swipe.
		InkR.line(20.0, 19.0, 41.0, 19.0, 1.3, RED, 0.14 + charge * 0.34, 0.8)
		if parryable_melee and attack_t <= 0.28:
			CombatFx.parry_glint(self, Vector2(29.0, -15.0 - lift))
	InkR.restore()
