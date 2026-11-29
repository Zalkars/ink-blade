class_name Keeper
extends CharacterBody2D

## Хранитель Первого Взмаха — босс финальной арены.
## Большая фигура из перечёркнутых имён. Пока красная печать на груди закрыта,
## удары не снимают здоровье: печать открывается после взмаха и тяжёлого удара сверху.
## Тяжёлая кисть ломает печать быстрее клинка, потому что бьёт сильнее.
##
## Фаза 1: волна по полу, удар сверху, редкий призыв одной кляксы.
## Фаза 2: волна в обе стороны, дождь чернил, короче замах и длиннее окно.

signal died(keeper: Keeper)
signal mark_blast(hits: int)
signal summon(pos: Vector2, def_id: StringName, count: int)
signal phase_changed(phase: int)

enum State { DORMANT, STALK, WINDUP_SWEEP, WINDUP_SLAM, SUMMON, RECOVER, STAGGER, DEAD }

const WAVE_SCENE := preload("res://scenes/actors/ink_wave.tscn")
const DROP_SCENE := preload("res://scenes/actors/ink_drop.tscn")

const GRAVITY := 1900.0
const MAX_FALL := 950.0
const SEAL_TIME := 2.4
const SWEEP_OPEN_TIME := 1.8
const TOUCH_RANGE := Vector2(58.0, 76.0)
const TOUCH_COOLDOWN := 0.9
const KNOCKBACK := 60.0
const HURT_TIME := 0.12

const INK := Color("#17130f")
const INK_SOFT := Color("#4a3c2e")
const RED := Color("#9c1f24")
const RED_BRIGHT := Color("#c9353a")
const RED_DARK := Color("#651419")
const BONE := Color("#d9cdb8")
const PAPER := Color("#f1e6d0")

var max_hp := 40
var damage := 1
var speed := 70.0
var engage_range := 620.0
var windup := 0.55
var parryable_melee := true
var parryable_projectile := true
var stun_t := 0.0
var touch_windup := 0.0
var marked_t := 0.0

var hp := 40
var phase := 1
var state := State.DORMANT
var engaged := false
var dead := false
var target: Player

var facing := -1
var state_t := 0.0
var attack_cd := 0.0
var summon_cd := 20.0
var rain_t := 2.0
var seal_open := false
var seal_t := 0.0
var hit_t := 0.0
var clang_t := 0.0
var touch_cd := 0.0
var slam_x := 0.0
var _t := 0.0
var _next_sweep := true

var min_x := 0.0
var max_x := 100000.0


## Заполняет параметры из карточки контента и применяет переопределения уровня.
func configure(def: EntityDef, overrides: Dictionary = {}) -> void:
	if def == null:
		return
	var st := def.stats
	if st != null:
		max_hp = maxi(1, st.max_hp)
		damage = maxi(0, st.damage)
		speed = st.speed
		engage_range = st.aggression_radius
		windup = st.telegraph_time
		parryable_melee = st.parryable_melee
		parryable_projectile = st.parryable_projectile
	for key in overrides:
		var field := String(key)
		if not def.allows_override(field):
			push_warning("keeper: поле %s не разрешено в карточке %s" % [field, def.id])
			continue
		match field:
			"max_hp":
				max_hp = maxi(1, int(overrides[key]))
			"damage":
				damage = maxi(0, int(overrides[key]))
			"speed":
				speed = float(overrides[key])
	hp = max_hp
	queue_redraw()


func _ready() -> void:
	collision_layer = 4
	collision_mask = 1
	# Арену берём из данных уровня: босс не уходит в соседние зоны.
	# Без явной арены остаются общие границы уровня.
	var lvl := get_parent()
	if lvl is Level:
		var arena: Dictionary = lvl.data.get("arena", {})
		if arena.has("x") and arena.has("w"):
			min_x = float(arena.get("x", 0.0)) + 300.0
			max_x = float(arena.get("x", 0.0)) + float(arena.get("w", 0.0)) - 240.0
		else:
			min_x = lvl.bounds.position.x + 300.0
			max_x = lvl.bounds.end.x - 240.0


func _physics_process(delta: float) -> void:
	var par := get_parent()
	if par is Level and par.is_frozen():
		return
	if dead:
		return
	_t += delta
	hit_t = maxf(0.0, hit_t - delta)
	clang_t = maxf(0.0, clang_t - delta)
	marked_t = maxf(0.0, marked_t - delta)
	touch_cd = maxf(0.0, touch_cd - delta)
	if stun_t > 0.0:
		stun_t = maxf(0.0, stun_t - delta)
		velocity = Vector2.ZERO
		queue_redraw()
		return
	summon_cd = maxf(0.0, summon_cd - delta)
	if seal_open:
		seal_t = maxf(0.0, seal_t - delta)
		if seal_t <= 0.0:
			seal_open = false

	if target == null or not is_instance_valid(target) or target.dead:
		_apply_gravity(delta)
		Level.move_ground_enemy(self)
		queue_redraw()
		return

	if not engaged:
		if global_position.distance_to(target.global_position) <= engage_range:
			engaged = true
			state = State.STALK
			attack_cd = 0.9
			summon_cd = 20.0
		_apply_gravity(delta)
		Level.move_ground_enemy(self)
		queue_redraw()
		return

	if touch_windup > 0.0:
		touch_windup = maxf(0.0, touch_windup - delta)
		if touch_windup <= 0.0 and not seal_open and state != State.RECOVER and state != State.STAGGER:
			var offset := target.global_position - global_position
			if absf(offset.x) < TOUCH_RANGE.x and absf(offset.y) < TOUCH_RANGE.y:
				if not (parryable_melee and damage > 0 and target.try_parry(&"melee", self)):
					target.take_damage(damage, signf(offset.x))
	if stun_t > 0.0:
		queue_redraw()
		return

	if phase == 2 and state == State.STALK and not seal_open:
		rain_t -= delta
		if rain_t <= 0.0:
			rain_t = 4.5
			_rain()

	match state:
		State.STALK:
			_tick_stalk(delta)
		State.WINDUP_SWEEP:
			_stop(delta)
			state_t -= delta
			if state_t <= 0.0:
				_sweep()
				state = State.RECOVER
				state_t = SWEEP_OPEN_TIME
		State.WINDUP_SLAM:
			_stop(delta)
			state_t -= delta
			if state_t <= 0.0:
				_slam()
				state = State.RECOVER
				state_t = 2.1
		State.SUMMON:
			_stop(delta)
			state_t -= delta
			if state_t <= 0.0:
				_summon()
				state = State.RECOVER
				state_t = 0.8
		State.RECOVER:
			_stop(delta)
			state_t -= delta
			if state_t <= 0.0 and not seal_open:
				state = State.STALK
				attack_cd = 0.9 if phase == 2 else 1.1
		State.STAGGER:
			_stop(delta)
			state_t -= delta
			if state_t <= 0.0:
				phase = 2
				state = State.STALK
				attack_cd = 0.35
				rain_t = 0.8
				phase_changed.emit(2)
		_:
			_stop(delta)

	if state != State.RECOVER and state != State.STAGGER and not seal_open \
		and absf(target.global_position.x - global_position.x) < TOUCH_RANGE.x \
		and absf(target.global_position.y - global_position.y) < TOUCH_RANGE.y:
		_touch_player(target.global_position.x - global_position.x)

	_apply_gravity(delta)
	move_and_slide()
	global_position.x = clampf(global_position.x, min_x, max_x)
	queue_redraw()


func _tick_stalk(delta: float) -> void:
	var dx := target.global_position.x - global_position.x
	if absf(dx) > 12.0:
		facing = 1 if dx > 0.0 else -1
	var want := 0.0
	if absf(dx) > 108.0:
		want = signf(dx) * speed
	velocity.x = move_toward(velocity.x, want, 600.0 * delta)

	attack_cd -= delta
	if attack_cd > 0.0:
		return
	if phase == 1 and summon_cd <= 0.0:
		summon_cd = 20.0
		state = State.SUMMON
		state_t = 0.7
		return
	if _next_sweep:
		_next_sweep = false
		state = State.WINDUP_SWEEP
		state_t = _windup_time()
	else:
		_next_sweep = true
		slam_x = clampf(target.global_position.x, min_x, max_x)
		state = State.WINDUP_SLAM
		state_t = _windup_time()


func _windup_time() -> float:
	return maxf(windup, 0.72) if phase == 1 else maxf(windup * 0.9, 0.62)


func _stop(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 1200.0 * delta)


func _apply_gravity(delta: float) -> void:
	if not is_on_floor():
		velocity.y = minf(velocity.y + GRAVITY * delta, MAX_FALL)


func _touch_player(dx: float) -> void:
	if touch_cd > 0.0 or stun_t > 0.0:
		return
	touch_cd = TOUCH_COOLDOWN
	touch_windup = EnemyProjectile.PARRY_CUE

func on_parried(duration: float) -> void:
	if dead:
		return
	stun_t = duration
	touch_windup = 0.0
	velocity = Vector2.ZERO
	open_seal()
	# Preserve the scripted phase transition; a parry must not skip phase two.
	if state != State.STAGGER:
		state = State.RECOVER
		state_t = SEAL_TIME
	queue_redraw()


## Открывает печать на время. Вызывается тяжёлым ударом, но доступно и тестам.
func open_seal(duration := SEAL_TIME) -> void:
	seal_open = true
	seal_t = duration
	queue_redraw()


func _sweep() -> void:
	# The exhausted brush exposes the seal after either readable attack.
	open_seal(SWEEP_OPEN_TIME)
	var dir := 1.0 if target.global_position.x >= global_position.x else -1.0
	_spawn_wave(dir)
	if phase == 2:
		_spawn_wave(-dir)


func _spawn_wave(dir: float) -> void:
	CombatFx.floor_mark(self, global_position + Vector2(dir * 40, 10), 1.3)
	var wave := WAVE_SCENE.instantiate()
	wave.global_position = global_position + Vector2(dir * 40.0, 10.0)
	wave.velocity = Vector2(dir * InkWave.SPEED, 0.0)
	wave.damage = damage
	wave.source = self
	wave.parryable = parryable_projectile
	get_parent().add_child(wave)


func _slam() -> void:
	var drop := DROP_SCENE.instantiate()
	drop.global_position = Vector2(slam_x, -20.0)
	drop.damage = damage
	drop.source = self
	drop.parryable = parryable_projectile
	drop.floor_y = _floor_below(slam_x)
	# Печать открывается, когда тяжёлый удар действительно дошёл до пола,
	# а не в момент замаха: у игрока есть время подойти.
	drop.resolved.connect(_on_drop_landed)
	get_parent().add_child(drop)


## Капля от удара сверху дошла до пола: открываем печать.
func _on_drop_landed() -> void:
	if not dead:
		open_seal()
		state = State.RECOVER
		state_t = maxf(state_t, SEAL_TIME)


func _summon() -> void:
	summon.emit(global_position + Vector2(-96.0, 20.0), &"enemy.blot", 1)
	# One add per summon leaves room to learn the first boss instead of flooding the arena.


func _rain() -> void:
	var drop := DROP_SCENE.instantiate()
	var x := clampf(target.global_position.x + randf_range(-140.0, 140.0), min_x, max_x)
	drop.global_position = Vector2(x, -20.0)
	drop.damage = damage
	drop.source = self
	drop.parryable = parryable_projectile
	drop.floor_y = _floor_below(x)
	get_parent().add_child(drop)


## Высота пола под точкой. Капля должна достичь пола, а не центра босса:
## иначе телеграф обрывается в воздухе, а печать открывается раньше времени.
func _floor_below(x: float) -> float:
	var ray := PhysicsRayQueryParameters2D.create(
		Vector2(x, global_position.y), Vector2(x, global_position.y + 760.0), 1)
	var hit := get_world_2d().direct_space_state.intersect_ray(ray)
	if not hit.is_empty():
		return float(hit.position.y)
	return global_position.y + 60.0


## Ставит зачёркивание: следующий удар по врагу сильнее, смерть даёт взрыв.
func mark(duration := CombatMark.TIME) -> void:
	if dead:
		return
	marked_t = maxf(marked_t, duration)
	queue_redraw()


## Печать принимает урон только открытой. Тяжёлый удар (кисть) ломает её быстрее.
func hit(amount: int, from_dir: int, knock: float = KNOCKBACK, raw := false, _heavy := false) -> void:
	if dead:
		return
	if not seal_open:
		clang_t = 0.2
		velocity.x = from_dir * 24.0
		return
	var marked := marked_t > 0.0
	if marked and not raw:
		marked_t = 0.0
		amount = CombatMark.boosted(amount)
	var dealt := amount + (1 if amount >= 3 else 0)
	hp -= dealt
	InkFx.text_fx(global_position.x, global_position.y - 30, "-%d" % dealt, 20, InkR.RED, false)
	InkFx.ink_burst(global_position.x, global_position.y, 9, 150, [InkR.INK, InkR.RED], 4, false, null, 0, 0, 1000, global_position.y + 25)
	hit_t = HURT_TIME
	velocity.x = from_dir * knock
	if hp <= 0:
		if marked or marked_t > 0.0:
			var hits := CombatMark.blast(self)
			if hits > 0:
				mark_blast.emit(hits)
		_die()
		return
	if phase == 1 and hp <= max_hp / 2:
		state = State.STAGGER
		state_t = 1.1
		seal_open = false
		seal_t = 0.0


func _die() -> void:
	dead = true
	state = State.DEAD
	seal_open = false
	set_deferred("collision_layer", 0)
	set_deferred("collision_mask", 0)
	InkFx.ink_burst(global_position.x, global_position.y - 18.0, 30, 300.0, [INK, RED], 6.0,
		true, null, 0.0, 0.0, 1000.0, global_position.y + 25.0)
	InkFx.add_shake(10.0)
	queue_redraw()
	died.emit(self)
	var fade := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	fade.tween_property(self, "modulate:a", 0.0, 0.65).set_delay(0.12)
	fade.tween_callback(queue_free)


func _draw() -> void:
	# The chapter spans 14,080 px; distant actors need no ink draw commands.
	if not get_viewport_rect().grow(120.0).has_point(get_global_transform_with_canvas().origin):
		return
	InkR.init_static()
	InkR.set_canvas(self)
	InkR.begin_frame(_t)
	var flash := hit_t > 0.0
	var ink := BONE if flash else INK
	var sway := sin(_t * 1.4) * 2.0

	# The heavy brush follows anticipation and a short follow-through.
	var pose := 0.0
	if state == State.WINDUP_SWEEP or state == State.WINDUP_SLAM:
		pose = 1.0 - clampf(state_t / maxf(_windup_time(), 0.01), 0, 1)
	var angle := -0.3 - pose * 1.7
	if state == State.RECOVER:
		angle = 0.9
	var hand := Vector2(facing * 25, -30)
	var tip := hand + Vector2(cos(angle) * facing, sin(angle)) * 68
	draw_line(hand, tip, INK, 9, true)
	# Split, soaked bristles follow the same pose; combat geometry is unchanged.
	var brush_axis := (tip - hand).normalized()
	var brush_side := brush_axis.orthogonal()
	var bristles := PackedVector2Array([tip - brush_side * 8, tip + brush_side * 8,
		tip + brush_axis * 29 + brush_side * 5, tip + brush_axis * 20 + brush_side * 2,
		tip + brush_axis * 33, tip + brush_axis * 24 - brush_side * 4,
		tip + brush_axis * 30 - brush_side * 7])
	draw_colored_polygon(bristles, RED if seal_open else INK)
	draw_line(tip - brush_side * 8, tip + brush_side * 8, RED, 4, true)
	for strand in 3:
		var start := tip + brush_side * float(strand * 4 - 4)
		draw_line(start, start + brush_axis * (19 + strand * 3), Color(BONE, 0.36), 1, true)
	if state == State.WINDUP_SWEEP or state == State.WINDUP_SLAM:
		for drop in 3:
			var fall := fmod(_t * 50 + float(drop) * 16, 48.0)
			var spot := tip + brush_axis * 27 + Vector2(float(drop - 1) * 7, fall)
			draw_line(spot - Vector2(0, 4), spot, Color(RED, 0.6 * (1.0 - fall / 48.0)), 2, true)

	# Тень и ряса из перечёркнутых строк.
	draw_circle(Vector2(0.0, 20.0), 36.0, Color(INK, 0.14))
	var robe := PackedVector2Array([
		Vector2(-34.0, 20.0),
		Vector2(-24.0 + sway, -22.0),
		Vector2(-18.0, -58.0),
		Vector2(18.0, -58.0),
		Vector2(24.0 + sway, -22.0),
		Vector2(34.0, 20.0),
	])
	InkR.srand(840)
	InkR.fill_poly(Array(robe), InkR.RED if flash else InkR.CREAM, 1.0, 0.7)
	InkR.poly(Array(robe), 2.4, INK, 1.0, 0.8, true)
	InkR.hatch(Array(robe), 12, 0.16)
	for i in 4:
		var y := 8.0 - i * 18.0
		draw_line(Vector2(-26.0 + sway * 0.4, y), Vector2(26.0 + sway * 0.4, y - 2.0),
			Color(INK, 0.35), 1.2)

	# Плечи и руки. Правая рука держит кисть и двигается на замахе.
	var arm_dir := float(facing)
	draw_line(Vector2(-16.0, -52.0), Vector2(-40.0, -22.0), Color(ink, 0.92), 9.0)
	var elbow := Vector2(16.0 + arm_dir * 16.0, -36.0)
	draw_line(Vector2(16.0, -52.0), elbow, Color(ink, 0.92), 9.0)
	draw_line(elbow, hand, Color(ink, 0.92), 7.0)

	# Голова и зачёркнутое имя вместо лица.
	InkR.blob(sway * 0.5, -74.0, 17.0, InkR.RED if flash else InkR.CREAM,
		INK, 2.4, 1.0, 0.8)
	draw_line(Vector2(-13.0, -76.0), Vector2(13.0, -72.0), RED, 3.0)
	draw_circle(Vector2(-5.0, -80.0), 2.0, Color(RED_BRIGHT, 0.8))
	draw_circle(Vector2(6.0, -79.0), 2.0, Color(RED_BRIGHT, 0.8))

	# Печать на груди: закрытая — тёмная, открытая — яркая и с кольцом.
	var seal := Vector2(0.0, -40.0)
	draw_circle(seal, 17.0, Color(PAPER, 0.92))
	draw_circle(seal, 14.0, RED_BRIGHT if seal_open else RED_DARK)
	draw_line(seal + Vector2(-8.0, 0.0), seal + Vector2(8.0, 0.0), Color(PAPER, 0.9), 2.0)
	draw_line(seal + Vector2(0.0, -8.0), seal + Vector2(0.0, 8.0), Color(PAPER, 0.9), 2.0)
	if seal_open:
		var pulse := 20.0 + sin(_t * 9.0) * 3.0
		draw_arc(seal, pulse, 0.0, TAU, 28, Color(RED, 0.75), 2.0)
		draw_arc(seal, pulse + 6.0, 0.0, TAU, 28, Color(RED, 0.3), 1.0)
	elif clang_t > 0.0:
		draw_arc(seal, 20.0, 0.0, TAU, 20, Color(BONE, clang_t / 0.2), 2.0)

	# Фаза 2: по фигуре идут трещины, как по порванной странице.
	if phase == 2:
		draw_line(Vector2(-20.0, -54.0), Vector2(-8.0, -20.0), Color(RED, 0.55), 2.0)
		draw_line(Vector2(-8.0, -20.0), Vector2(-18.0, 12.0), Color(RED, 0.55), 2.0)
		draw_line(Vector2(22.0, -48.0), Vector2(10.0, -8.0), Color(RED, 0.4), 1.5)

	# Телеграфы: линия по полу перед волной и столб перед ударом сверху.
	if state == State.WINDUP_SWEEP:
		var a := 0.35 + 0.35 * (1.0 - clampf(state_t / maxf(_windup_time(), 0.01), 0.0, 1.0))
		draw_line(Vector2(-120.0, 20.0), Vector2(120.0, 20.0), Color(RED, a), 4.0)
	elif state == State.WINDUP_SLAM:
		var lx := slam_x - global_position.x
		draw_line(Vector2(lx, -540.0), Vector2(lx, 20.0), Color(RED, 0.45), 2.0)
		draw_line(Vector2(lx - 10.0, 20.0), Vector2(lx + 10.0, 20.0), Color(RED, 0.7), 3.0)
	if marked_t > 0.0:
		CombatMark.draw_slash(self, Vector2(-27, -52), Vector2(24, 16))
	if stun_t > 0.0:
		CombatFx.parry_outline(self, Vector2(62, 62))
	if parryable_melee and touch_windup > 0.0:
		CombatFx.parry_glint(self, tip)
