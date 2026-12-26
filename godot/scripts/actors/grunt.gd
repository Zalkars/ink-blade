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
var _visual = preload("res://scripts/visuals/grunt_visual.gd").new()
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
	_visual.leg_phase += delta * absf(velocity.x) * 0.15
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
	InkR.ellipse_shadow(0,20,26,4,0.2)
	# The hound attacks with a clear head snap. Its forelegs stay planted.
	var cock := _claw_charge()
	var snap := _swipe_pose()
	var lean := -9.0*cock + 12.0*snap
	_visual.fold = 0.018*sin(_wob*3.1) - 0.12*cock + 0.06*snap - hit_t*0.8
	_visual.reach = snap
	_visual.walk = clampf(absf(velocity.x)/maxf(speed,1),0,1)
	InkR.save()
	InkR.t_translate(0, 20)
	InkR.t_rotate_deg(float(facing) * lean)
	InkR.t_translate(0, -20)
	_visual.facing = facing
	_visual.hurt_t = hit_t
	_visual.hp = hp
	_visual.max_hp = max_hp
	_visual.pip_t = 0.7
	_visual.draw(self, lean)
	# The bite is drawn from the head and never stretches a free arm.
	if attack_t > 0.0:
		_draw_bite()
	InkR.restore()
	if attack_t > 0.16:
		CombatFx.warning_path(self, Vector2(facing * 19, 16), Vector2(facing * 48, 16), clampf((0.38-attack_t)/0.22,0,1))
	if marked_t > 0.0:
		CombatMark.draw_slash(self, Vector2(-16, -34), Vector2(15, 12))
	if stun_t > 0.0:
		CombatFx.parry_outline(self, Vector2(32, 32))


func _swipe_pose() -> float:
	return smoothstep(0.0,0.14,attack_t) * (1.0-smoothstep(0.16,0.23,attack_t))


func _claw_charge() -> float:
	return smoothstep(0.16,0.23,attack_t)*(1.0-smoothstep(0.23,0.38,attack_t))


func _draw_bite() -> void:
	var charge := _claw_charge()
	var snap := _swipe_pose()
	var open := clampf(charge * 0.9 + (1.0 - snap) * 0.18, 0.0, 1.0)
	var recoil := snap * 5.0
	InkR.save()
	InkR.t_scale(float(facing), 1.0)
	var muzzle := Vector2(27.0 - recoil, -24.0)
	var upper := muzzle + Vector2(10.0, -3.0)
	var lower := muzzle + Vector2(9.0, 3.0 + open * 8.0)
	InkR.line(18.0, -25.0, upper.x, upper.y, 5.0, INK, 0.95, 0.2)
	InkR.line(muzzle.x, muzzle.y, lower.x, lower.y, 4.5, INK, 0.95, 0.2)
	InkR.line(upper.x, upper.y, lower.x, lower.y, 3.0, INK, 0.95, 0.2)
	InkR.line(upper.x - 1.0, upper.y + 2.0, upper.x + 5.0, upper.y + 4.0, 2.0, CREAM, 0.9, 0.2)
	InkR.line(lower.x + 1.0, lower.y - 1.0, lower.x + 5.0, lower.y - 3.0, 2.0, CREAM, 0.9, 0.2)
	if open > 0.15:
		InkR.line(muzzle.x + 5.0, muzzle.y, muzzle.x + 11.0, muzzle.y, 2.0, RED, 0.85, 0.2)
	InkR.restore()
	if parryable_melee and snap > 0.2 and attack_t <= 0.28:
		CombatFx.parry_glint(self, Vector2(facing * 38.0, -24.0))

