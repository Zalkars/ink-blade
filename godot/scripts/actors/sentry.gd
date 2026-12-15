class_name Sentry
extends CharacterBody2D

## Часовой: висит в воздухе, подлетает к игроку по горизонтали и стреляет
## чернильными болтами. Не падает и не толкается о геометрию.
## Настройки приходят из карточки EntityDef.

signal died(sentry: Sentry)
signal mark_blast(hits: int)

const BOLT_SCENE := preload("res://scenes/actors/ink_bolt.tscn")

const HOVER_AMPLITUDE := 14.0
const SHOOT_INTERVAL := 1.7
const BURST_SHOTS := 3
const BURST_GAP := 0.09
const BURST_FAN := [0.0, 0.085, -0.085]
const HURT_TIME := 0.14
const KNOCKBACK := 220.0

const INK := Color("#17130f")
const RED := Color("#9c1f24")

var max_hp := 3
var speed := 120.0
var chase_range := 700.0
var bolt_damage := 1
var parryable_projectile := true
var stun_t := 0.0
var marked_t := 0.0

var hp := 3
var target: Player
var dead := false
var anchor := Vector2.ZERO

var hit_t := 0.0
var shoot_t := 0.6
var burst_left := 0
var burst_t := 0.0
var muzzle_t := 0.0
var blink_t := 2.4
var _visual = preload("res://scripts/visuals/sentry_visual.gd").new(null, -20.0, -20.0)
var _wob := 0.0
var recoil_t := 0.0
var shot_dir := Vector2.RIGHT


func configure(def: EntityDef, overrides: Dictionary = {}) -> void:
	if def == null:
		return
	var st := def.stats
	if st != null:
		max_hp = maxi(1, st.max_hp)
		bolt_damage = maxi(0, st.damage)
		parryable_projectile = st.parryable_projectile
		speed = st.speed
		chase_range = st.aggression_radius
	for key in overrides:
		var field := String(key)
		if not def.allows_override(field):
			push_warning("sentry: поле %s не разрешено в карточке %s" % [field, def.id])
			continue
		match field:
			"max_hp":
				max_hp = maxi(1, int(overrides[key]))
			"damage":
				bolt_damage = maxi(0, int(overrides[key]))
			"speed":
				speed = float(overrides[key])
	hp = max_hp
	queue_redraw()


func _ready() -> void:
	anchor = global_position
	collision_layer = 4
	collision_mask = 0


func _physics_process(delta: float) -> void:
	var par := get_parent()
	if par is Level and par.is_frozen():
		return
	if dead:
		return
	_wob += delta
	recoil_t = maxf(0.0, recoil_t - delta)
	muzzle_t = maxf(0.0, muzzle_t - delta)
	hit_t = maxf(0.0, hit_t - delta)
	marked_t = maxf(0.0, marked_t - delta)
	blink_t -= delta
	if blink_t < -0.12:
		blink_t = randf_range(2.2, 5.0)
	if stun_t > 0.0:
		stun_t = maxf(0.0, stun_t - delta)
		burst_left = 0
		queue_redraw()
		return

	var desired := anchor + Vector2(0.0, sin(_wob * 1.8) * HOVER_AMPLITUDE)
	var in_range := target != null and not target.dead \
		and target.global_position.distance_to(global_position) < chase_range
	if in_range:
		desired.x = target.global_position.x
		if burst_left > 0:
			# Fired as a short three-bolt volley, per the combat design, instead
			# of one lonely bolt every 1.7 s.
			burst_t -= delta
			if burst_t <= 0.0:
				_shoot()
				burst_left -= 1
				burst_t = BURST_GAP
		else:
			shoot_t -= delta
			if shoot_t <= 0.0:
				shoot_t = SHOOT_INTERVAL
				burst_left = BURST_SHOTS
				burst_t = 0.0

	global_position = global_position.move_toward(desired, speed * delta)
	queue_redraw()


func _shoot() -> void:
	if target == null or not is_instance_valid(target):
		return
	var index := clampi(BURST_SHOTS - burst_left, 0, BURST_FAN.size() - 1)
	var bolt := BOLT_SCENE.instantiate()
	var dir := (target.global_position - global_position).normalized()
	dir = dir.rotated(float(BURST_FAN[index]))
	shot_dir = dir
	bolt.global_position = global_position + dir * 3.0 + dir.orthogonal() * (float(index) - 1.0) * 3.0
	recoil_t = 0.22
	muzzle_t = 0.12
	CombatFx.burst(self, global_position + dir * 22, dir, RED, 12)
	InkFx.sparks(global_position.x + dir.x * 22.0, global_position.y + dir.y * 22.0,
		dir.angle(), 4, InkR.RED_BRIGHT)
	InkFx.ring(global_position.x + dir.x * 20.0, global_position.y + dir.y * 20.0,
		3.0, 18.0, InkR.RED, 0.18, 2.6)
	bolt.velocity = dir * InkBolt.SPEED
	bolt.damage = bolt_damage
	bolt.source = self
	bolt.parryable = parryable_projectile
	get_parent().add_child(bolt)

func on_parried(duration: float) -> void:
	stun_t = duration
	burst_left = 0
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
	global_position.x += from_dir * knock * 0.02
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
	var can_aim := is_instance_valid(target) and not target.dead
	if can_aim:
		_visual.look_pos = to_local(target.global_position)
	_visual.t = _wob
	_visual.hurt_t = hit_t
	_visual.hp = hp
	_visual.max_hp = max_hp
	_visual.pip_t = 0.7
	_visual.charging = can_aim and burst_left == 0 and shoot_t < 0.55
	_visual.charge = clampf(0.55 - shoot_t, 0.0, 0.55)
	_visual.blink = blink_t < 0.0
	_visual.muzzle = muzzle_t / 0.12
	_visual.shot_dir = shot_dir
	InkR.save()
	InkR.t_translate(-shot_dir.x * recoil_t * 30, -shot_dir.y * recoil_t * 30)
	InkR.t_scale(1.0 + recoil_t * 0.4, 1.0 - recoil_t * 0.3)
	_visual.draw()
	InkR.restore()
	if marked_t > 0.0:
		CombatMark.draw_slash(self, Vector2(-20, -16), Vector2(18, 12))
	if stun_t > 0.0:
		CombatFx.parry_outline(self, Vector2(30, 30))
	if recoil_t > 0:
		draw_arc(shot_dir * 22, 5 + (0.22 - recoil_t) * 65, 0, TAU, 24, Color(RED, recoil_t * 3), 2, true)
