class_name Keeper
extends CharacterBody2D

## Хранитель Первого Взмаха — босс финальной арены.
## Большая фигура из перечёркнутых имён. Пока красная печать на груди закрыта,
## удары не снимают здоровье: печать открывается после взмаха и тяжёлого удара сверху.
## Тяжёлая кисть ломает печать быстрее клинка, потому что бьёт сильнее.
##
## Фаза 1: волна по полу, удар сверху, редкий призыв одной кляксы.
## Фаза 2: волна в обе стороны, дождь чернил, короче замах и длиннее окно.
## Перелом на четверти здоровья: три чернильные руки из пола, затем долгое
## оглушение с открытой печатью. Спека: docs/game-design/04-bosses.md §2.

signal died(keeper: Keeper)
signal mark_blast(hits: int)
signal summon(pos: Vector2, def_id: StringName, count: int)
signal phase_changed(phase: int)

enum State { DORMANT, STALK, WINDUP_SWEEP, WINDUP_SLAM, SUMMON, RECOVER, STAGGER, RUPTURE, DEAD }

const WAVE_SCENE := preload("res://scenes/actors/ink_wave.tscn")
const DROP_SCENE := preload("res://scenes/actors/ink_drop.tscn")

const GRAVITY := 1900.0
const MAX_FALL := 950.0
const SEAL_TIME := 2.4
const SWEEP_OPEN_TIME := 1.8
## Бесплатное окно игрока на переходе во вторую фазу.
const PHASE_OPEN_TIME := 1.5
## Перелом: телеграф рук, общая длительность и отдых с открытой печатью.
const RUPTURE_WINDUP := 0.7
const RUPTURE_TIME := 2.5
const RUPTURE_REST := 3.0
const RUPTURE_COLUMN_W := 88.0
const RUPTURE_GAP := 170.0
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
const CREAM_SOFT := Color("#e8dcc4")
const PAPER := Color("#f1e6d0")
const SHOULDER_L := [
	Vector2(-27.0, -52.0), Vector2(-36.0, -45.0), Vector2(-32.0, -31.0),
	Vector2(-20.0, -34.0), Vector2(-19.0, -49.0),
]
const SHOULDER_R := [
	Vector2(27.0, -52.0), Vector2(36.0, -45.0), Vector2(32.0, -31.0),
	Vector2(20.0, -34.0), Vector2(19.0, -49.0),
]
const SLEEVE_L := [
	Vector2(-16.0, -54.0), Vector2(-24.0, -52.0), Vector2(-41.0, -22.0),
	Vector2(-36.0, -16.0), Vector2(-27.0, -30.0), Vector2(-13.0, -42.0),
]
const SASH := [
	Vector2(-24.0, -20.0), Vector2(24.0, -23.0), Vector2(25.0, -13.0),
	Vector2(-24.0, -10.0),
]
const INNER_SHADOW := [
	Vector2(-11.0, -52.0), Vector2(11.0, -52.0), Vector2(13.0, 4.0),
	Vector2(8.0, 14.0), Vector2(-8.0, 14.0), Vector2(-13.0, 4.0),
]
const COLLAR := [
	Vector2(-27.0, -56.0), Vector2(27.0, -56.0), Vector2(21.0, -69.0),
	Vector2(0.0, -62.0), Vector2(-21.0, -69.0),
]
static var _knuckle_pts := PackedVector2Array([
	Vector2(-42.0, -23.0), Vector2(-36.0, -18.0),
	Vector2(-39.0, -27.0), Vector2(-33.0, -19.0),
	Vector2(-42.0, -19.0), Vector2(-37.0, -17.0),
	Vector2(-41.0, -16.0), Vector2(-36.0, -15.0),
])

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
var ruptured := false
var _rupture_columns: Array[float] = []
var _rupture_struck := false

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
				open_seal(PHASE_OPEN_TIME)
				phase_changed.emit(2)
		State.RUPTURE:
			_stop(delta)
			state_t -= delta
			if not _rupture_struck and RUPTURE_TIME - state_t >= RUPTURE_WINDUP:
				_rupture_struck = true
				_rupture_strike()
			if state_t <= 0.0:
				state = State.RECOVER
				state_t = RUPTURE_REST
				open_seal(RUPTURE_REST)
		_:
			_stop(delta)

	if state != State.RECOVER and state != State.STAGGER and state != State.RUPTURE and not seal_open \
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
	if summon_cd <= 0.0:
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
	# Preserve the scripted beats: a parry must not skip phase two or the rupture.
	if state != State.STAGGER and state != State.RUPTURE:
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
	# Phase two telegraphs are shorter, so the window after them is longer.
	open_seal(SWEEP_OPEN_TIME + (0.4 if phase == 2 else 0.0))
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
		if state != State.RUPTURE:
			state = State.RECOVER
			state_t = maxf(state_t, SEAL_TIME)


func _summon() -> void:
	summon.emit(global_position + Vector2(-96.0, 20.0), &"enemy.blot", 1)
	# One add per summon leaves room to learn the first boss instead of flooding the arena.


func _rain() -> void:
	# Залп из четырёх капель: между столбами остаются честные промежутки.
	var center := clampf(target.global_position.x, min_x + 240.0, max_x - 240.0)
	for off in [-210.0, -70.0, 70.0, 210.0]:
		var x := clampf(center + off + randf_range(-24.0, 24.0), min_x, max_x)
		var drop := DROP_SCENE.instantiate()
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
func hit(amount: int, from_dir: int, knock: float = KNOCKBACK, raw := false, heavy := false) -> void:
	if dead:
		return
	if not seal_open:
		clang_t = 0.2
		velocity.x = from_dir * 24.0
		if heavy:
			# Документ: тяжёлый удар по закрытой печати ломает один слой и
			# открывает окно 1,2 с, даже если обычный клинок только звенит.
			open_seal(1.2)
			clang_t = 0.34
			var point := global_position + Vector2(0.0, -40.0)
			InkFx.ring(point.x, point.y, 6.0, 34.0, RED, 0.28, 2.4)
			InkFx.sparks(point.x, point.y, 0.0, 10, PAPER)
			CombatFx.burst(self, point, Vector2.UP, CombatFx.RED, 10)
			InkFx.add_shake(2.5)
			SND.deflect()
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
	elif phase == 2 and not ruptured and hp <= maxi(1, max_hp / 4):
		ruptured = true
		_rupture_struck = false
		var cx := clampf(target.global_position.x if target != null else global_position.x,
			min_x + RUPTURE_GAP + 60.0, max_x - RUPTURE_GAP - 60.0)
		_rupture_columns = [cx - RUPTURE_GAP, cx, cx + RUPTURE_GAP]
		state = State.RUPTURE
		state_t = RUPTURE_TIME
		seal_open = false
		seal_t = 0.0


## Руки бьют один раз в конце телеграфа. Между колоннами остаются промежутки,
## поэтому честный ответ — сдвинуться, а не терпеть.
func _rupture_strike() -> void:
	InkFx.add_shake(4.0)
	SND.hit(true)
	if target == null or not is_instance_valid(target) or target.dead:
		return
	for cx in _rupture_columns:
		if absf(target.global_position.x - cx) <= RUPTURE_COLUMN_W * 0.5 \
			and absf(target.global_position.y - global_position.y) < 120.0:
			target.take_damage(damage, signf(target.global_position.x - cx))
			break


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
	var brush_axis_rest := (tip - hand).normalized()
	var brush_side_rest := brush_axis_rest.orthogonal()
	# Tapered handle with a wrapped grip and a metal ferrule.
	draw_line(hand, tip, INK, 8.0, true)
	draw_line(hand + brush_axis_rest * 8.0, tip - brush_axis_rest * 10.0,
		Color(INK_SOFT, 0.7), 3.4, true)
	var wrap_pts := PackedVector2Array()
	for i in 3:
		var wrap := hand + brush_axis_rest * (8.0 + float(i) * 5.0)
		wrap_pts.append(wrap - brush_side_rest * 5.0)
		wrap_pts.append(wrap + brush_side_rest * 5.0)
	draw_multiline(wrap_pts, Color(RED, 0.75), 1.6)
	var ferrule := tip - brush_axis_rest * 9.0
	draw_line(ferrule - brush_side_rest * 7.0, ferrule + brush_side_rest * 7.0, BONE, 4.0, true)
	draw_line(ferrule - brush_side_rest * 7.0, ferrule + brush_side_rest * 7.0, INK, 1.6, true)
	# Split, soaked bristles follow the same pose; combat geometry is unchanged.
	var brush_axis := (tip - hand).normalized()
	var brush_side := brush_axis.orthogonal()
	var bristles := PackedVector2Array([tip - brush_side * 8, tip + brush_side * 8,
		tip + brush_axis * 29 + brush_side * 5, tip + brush_axis * 20 + brush_side * 2,
		tip + brush_axis * 33, tip + brush_axis * 24 - brush_side * 4,
		tip + brush_axis * 30 - brush_side * 7])
	draw_colored_polygon(bristles, RED if seal_open else INK)
	draw_line(tip - brush_side * 8, tip + brush_side * 8, RED, 4, true)
	var strand_pts := PackedVector2Array()
	for strand in 3:
		var start := tip + brush_side * float(strand * 4 - 4)
		strand_pts.append(start)
		strand_pts.append(start + brush_axis * (19 + strand * 3))
	draw_multiline(strand_pts, Color(BONE, 0.36), 1.0)
	if not seal_open:
		# Slow drip hints that the brush is loaded, not decorative.
		var drip := fmod(_t * 18.0, 34.0)
		draw_line(tip + brush_axis * (27.0 + drip), tip + brush_axis * (30.0 + drip),
			Color(INK, 0.5 * (1.0 - drip / 34.0)), 2.0)
	if state == State.WINDUP_SWEEP or state == State.WINDUP_SLAM:
		for drop in 3:
			var fall := fmod(_t * 50 + float(drop) * 16, 48.0)
			var spot := tip + brush_axis * 27 + Vector2(float(drop - 1) * 7, fall)
			draw_line(spot - Vector2(0, 4), spot, Color(RED, 0.6 * (1.0 - fall / 48.0)), 2, true)

	# Тень и ряса из перечёркнутых строк.
	InkR.ellipse_shadow(0, 23, 40, 7, 0.22)
	InkR.ellipse_shadow(0, 25, 27, 4, 0.12)
	# A blocky, heavy silhouette: square shoulders, ragged hem, no snowman shape.
	var robe := PackedVector2Array([
		Vector2(-24.0, 20.0),
		Vector2(-28.0 + sway, 2.0),
		Vector2(-27.0 + sway, -26.0),
		Vector2(-25.0, -50.0),
		Vector2(-16.0, -58.0),
		Vector2(16.0, -58.0),
		Vector2(25.0, -50.0),
		Vector2(27.0 + sway, -26.0),
		Vector2(28.0 + sway, 2.0),
		Vector2(24.0, 20.0),
		Vector2(16.0, 24.0),
		Vector2(8.0, 19.0),
		Vector2(0.0, 26.0),
		Vector2(-8.0, 19.0),
		Vector2(-16.0, 24.0),
	])
	InkR.srand(840)
	InkR.fill_poly(Array(robe), InkR.RED if flash else InkR.CREAM, 1.0, 0.7)
	InkR.poly(Array(robe), 2.8, INK, 1.0, 0.8, true)
	InkR.hatch(Array(robe), 12, 0.16)
	# Inner shadow, belt and frayed hem carry the vertical read of a robe.
	InkR.fill_poly(INNER_SHADOW, INK, 0.10, 0.6)
	var belt_pts := PackedVector2Array()
	for i in 4:
		var y := 8.0 - i * 18.0
		belt_pts.append(Vector2(-26.0 + sway * 0.4, y))
		belt_pts.append(Vector2(26.0 + sway * 0.4, y - 2.0))
	draw_multiline(belt_pts, Color(INK, 0.32), 1.2)
	# Red sash: a second silhouette accent besides the seal.
	InkR.fill_poly(SASH, RED_DARK, 0.92, 0.35)
	InkR.line(-24.0, -16.0, 24.0, -19.0, 2.0, RED_BRIGHT, 0.7, 0.5)
	InkR.circle(-21.0, -16.0, 3.0, RED_BRIGHT, INK, 1.0, 0.9, 0.3, 7)
	# A single red smear; opaque grey circles read as holes in the robe.
	draw_circle(Vector2(5.0, -11.0), 5.0, Color(RED, 0.10))
	var fray_pts := PackedVector2Array()
	for i in 3:
		fray_pts.append(Vector2(-20.0 + float(i) * 2.0, 22.0))
		fray_pts.append(Vector2(-22.0 + float(i) * 6.0, 20.0 + 6.0 + float(i) * 1.5))
	draw_multiline(fray_pts, Color(INK, 0.5), 1.4)
	# Shoulder plates square off the top: a boss, not a plush toy.
	InkR.fill_poly(SHOULDER_L, CREAM_SOFT, 1.0, 0.8)
	InkR.poly(SHOULDER_L, 2.2, INK, 1.0, 0.6, true)
	InkR.fill_poly(SHOULDER_R, CREAM_SOFT, 1.0, 0.8)
	InkR.poly(SHOULDER_R, 2.2, INK, 1.0, 0.6, true)
	InkR.line(-34.0, -44.0, -21.0, -47.0, 1.4, RED, 0.45, 0.5)
	InkR.line(34.0, -44.0, 21.0, -47.0, 1.4, RED, 0.45, 0.5)

	# Плечи и руки. Правая рука держит кисть и двигается на замахе.
	var arm_dir := float(facing)
	# Wide sleeves keep the arms from reading as two thin sticks.
	InkR.fill_poly(SLEEVE_L, ink, 0.95, 0.4)
	draw_line(Vector2(-16.0, -52.0), Vector2(-40.0, -22.0), Color(ink, 0.95), 8.0)
	draw_circle(Vector2(-40.0, -21.0), 6.0, Color(ink, 0.98))
	draw_multiline(_knuckle_pts, Color(BONE, 0.68), 1.8)
	var elbow := Vector2(16.0 + arm_dir * 16.0, -36.0)
	InkR.fill_poly([
		Vector2(15.0, -54.0), Vector2(24.0, -50.0), Vector2(elbow.x + 4.0, elbow.y - 4.0),
		Vector2(elbow.x + 2.0, elbow.y + 7.0), Vector2(elbow.x - 7.0, elbow.y + 4.0),
		Vector2(12.0, -42.0),
	], ink, 0.95, 0.4)
	draw_line(Vector2(16.0, -52.0), elbow, Color(ink, 0.95), 8.0)
	draw_line(elbow, hand, Color(ink, 0.95), 6.5)
	draw_line(elbow + Vector2(-3.0, 2.0), hand + Vector2(1.0, -2.0), Color(BONE, 0.28), 1.4)
	# Cuff and fist sit over the brush handle, so the grip reads as contact.
	draw_line(elbow + Vector2(2.0, -5.0), elbow + Vector2(8.0, 3.0), Color(BONE, 0.85), 2.4)
	# Repaint the lower handle above the robe; otherwise the brush starts at the
	# shoulder and the fist looks empty.
	draw_line(hand, hand + brush_axis_rest * 20.0, Color(ink, 0.95), 6.0)
	draw_line(hand + brush_axis_rest * 6.0, hand + brush_axis_rest * 14.0,
		Color(RED, 0.7), 1.5)
	draw_circle(hand, 6.4, Color(ink, 1.0))
	draw_circle(hand + Vector2(-1.0, -1.0), 2.2, Color(BONE, 0.25))

	# Высокий воротник и голова-маска: зачёркнутое имя вместо лица.
	InkR.fill_poly(COLLAR, INK, 0.92, 0.5)
	InkR.poly(COLLAR, 2.0, BONE, 0.75, 0.4, true)
	var hx := sway * 0.5
	var head := PackedVector2Array([
		Vector2(hx - 15.0, -87.0), Vector2(hx + 15.0, -87.0), Vector2(hx + 18.0, -79.0),
		Vector2(hx + 15.0, -65.0), Vector2(hx + 8.0, -60.0), Vector2(hx - 8.0, -60.0),
		Vector2(hx - 15.0, -65.0), Vector2(hx - 18.0, -79.0),
	])
	InkR.fill_poly(Array(head), InkR.RED if flash else PAPER, 1.0, 0.9)
	InkR.poly(Array(head), 2.6, INK, 1.0, 0.6, true)
	InkR.hatch(Array(head), 7, 0.14)
	# Ink band and crossed-out name strokes.
	InkR.fill_poly([
		Vector2(hx - 16.0, -83.0), Vector2(hx + 16.0, -83.0),
		Vector2(hx + 15.0, -73.0), Vector2(hx - 15.0, -73.0),
	], INK, 0.9, 0.35)
	draw_line(Vector2(hx - 13.0, -84.0), Vector2(hx + 13.0, -72.0), RED, 2.6)
	draw_line(Vector2(hx - 12.0, -73.0), Vector2(hx + 11.0, -85.0), Color(RED, 0.55), 1.3)
	draw_line(Vector2(hx - 10.0, -80.0), Vector2(hx + 10.0, -79.5), Color(BONE, 0.3), 1.0)
	# Cream sclera lifts the eyes off the red cross; red dots alone vanished in it.
	for ex in [-5.0, 6.0]:
		draw_circle(Vector2(hx + ex, -78.5), 2.4, Color(PAPER, 0.95))
		draw_arc(Vector2(hx + ex, -78.5), 2.4, 0.0, TAU, 9, Color(INK, 0.75), 0.8)
		draw_circle(Vector2(hx + ex + float(facing) * 0.8, -78.5), 1.0,
			Color(RED_BRIGHT, 0.95))
	# A thick brush brim keeps the head from looking like a round mascot.
	draw_line(Vector2(hx - 19.0, -88.0), Vector2(hx + 19.0, -88.0), INK, 4.0)
	draw_line(Vector2(hx - 12.0, -92.0), Vector2(hx + 12.0, -91.0), INK, 2.0)
	draw_line(Vector2(hx - 19.0, -88.0), Vector2(hx - 22.0, -84.0), INK, 2.0)
	draw_line(Vector2(hx + 19.0, -88.0), Vector2(hx + 22.0, -84.0), INK, 2.0)

	# Печать на груди: восковая пластина со спиралью, не медицинский крест.
	var seal := Vector2(0.0, -40.0)
	draw_circle(seal, 18.5, Color(PAPER, 0.96))
	draw_arc(seal, 18.5, 0.0, TAU, 28, Color(INK, 0.85), 2.0, true)
	draw_circle(seal, 14.6, RED_BRIGHT if seal_open else RED_DARK)
	# Rim ticks and the spiral make closed/open readable without color.
	for i in 12:
		var a := float(i) * TAU / 12.0
		draw_line(seal + Vector2(cos(a), sin(a)) * 14.8,
			seal + Vector2(cos(a), sin(a)) * 17.6, Color(PAPER, 0.8), 1.4)
	var spiral := PackedVector2Array()
	for i in 15:
		var a := -2.5 + float(i) * 0.42
		var r := 7.6 - float(i) * 0.44
		spiral.append(seal + Vector2(cos(a), sin(a)) * r)
	draw_polyline(spiral, Color(PAPER, 0.95), 1.8, true)
	if seal_open:
		# Broken rim + four rays: shape changes, not just brightness.
		for i in 4:
			var a0 := float(i) * TAU / 4.0 + 0.2
			draw_arc(seal, 21.5, a0, a0 + TAU / 4.0 - 0.4, 8, Color(RED, 0.9), 2.2)
		var pulse := 0.5 + 0.5 * sin(_t * 9.0)
		for i in 4:
			var a := float(i) * TAU / 4.0 + PI / 4.0
			draw_line(seal + Vector2(cos(a), sin(a)) * (25.0 + pulse * 2.0),
				seal + Vector2(cos(a), sin(a)) * (30.0 + pulse * 3.0),
				Color(RED_BRIGHT, 0.35 + 0.3 * pulse), 1.5)
		# Four dots mark the remaining window without adding another ring.
		var left := clampf(seal_t / SEAL_TIME, 0.0, 1.0)
		for i in 4:
			var a := -PI / 2.0 + float(i) * TAU / 4.0
			var alive := left >= (float(i) + 1.0) / 4.0
			draw_circle(seal + Vector2(cos(a), sin(a)) * 18.0, 1.8 if alive else 1.2,
				Color(CREAM_SOFT, 0.9 if alive else 0.18))
	elif clang_t > 0.0:
		var k := clang_t / 0.2
		draw_arc(seal, 21.0 + (1.0 - k) * 6.0, 0.0, TAU, 24, Color(PAPER, k), 2.2)
		for i in 4:
			var a := float(i) * TAU / 4.0 + PI / 4.0
			draw_line(seal + Vector2(cos(a), sin(a)) * 17.0,
				seal + Vector2(cos(a), sin(a)) * 25.0, Color(BONE, k * 0.8), 1.6)

	# Фаза 2: по фигуре идут трещины, как по порванной странице.
	if phase == 2:
		draw_line(Vector2(-20.0, -54.0), Vector2(-8.0, -20.0), Color(RED, 0.55), 2.0)
		draw_line(Vector2(-8.0, -20.0), Vector2(-18.0, 12.0), Color(RED, 0.55), 2.0)
		draw_line(Vector2(22.0, -48.0), Vector2(10.0, -8.0), Color(RED, 0.4), 1.5)

	# Телеграфы: направление волны, столб сверху и круг призыва.
	if state == State.WINDUP_SWEEP:
		var a := 0.30 + 0.40 * (1.0 - clampf(state_t / maxf(_windup_time(), 0.01), 0.0, 1.0))
		draw_line(Vector2(-132.0, 20.0), Vector2(132.0, 20.0), Color(INK, a * 0.8), 2.2)
		var sweep_dir := 1.0
		if target != null and is_instance_valid(target) and target.global_position.x < global_position.x:
			sweep_dir = -1.0
		var dir_count := 2 if phase == 2 else 1
		for di in dir_count:
			var dir := sweep_dir if di == 0 else -sweep_dir
			for i in 4:
				var x := dir * (36.0 + float(i) * 28.0)
				draw_line(Vector2(x, 20.0), Vector2(x + dir * 9.0, 13.0), Color(RED, a), 2.4)
				draw_line(Vector2(x + dir * 9.0, 13.0), Vector2(x + dir * 18.0, 20.0), Color(RED, a), 2.4)
	elif state == State.WINDUP_SLAM:
		var lx := slam_x - global_position.x
		var k := 1.0 - clampf(state_t / maxf(_windup_time(), 0.01), 0.0, 1.0)
		draw_line(Vector2(lx, -560.0), Vector2(lx, 18.0), Color(RED, 0.30 + 0.2 * k), 2.4)
		for i in 5:
			var y := -520.0 + fmod(_t * 320.0 + float(i) * 120.0, 540.0)
			draw_line(Vector2(lx, y), Vector2(lx, y + 26.0), Color(RED, 0.5), 1.6)
		draw_line(Vector2(lx - 12.0, 18.0), Vector2(lx + 12.0, 18.0), Color(RED, 0.85), 3.0)
		# Floor reticle: diamond plus a broken ring, readable under the falling drop.
		draw_polyline(PackedVector2Array([
			Vector2(lx, 10.0), Vector2(lx + 9.0, 18.0), Vector2(lx, 26.0), Vector2(lx - 9.0, 18.0),
			Vector2(lx, 10.0),
		]), Color(RED, 0.7 + 0.2 * k), 2.0, true)
		for i in 4:
			var a0 := float(i) * TAU / 4.0 + 0.25
			draw_arc(Vector2(lx, 18.0), 16.0 + 8.0 * k, a0, a0 + TAU / 4.0 - 0.5,
				8, Color(RED, 0.42 + 0.3 * k), 1.8)
	elif state == State.RUPTURE:
		var rup_wind := clampf((RUPTURE_TIME - state_t) / RUPTURE_WINDUP, 0.0, 1.0)
		var rup_pulse := 0.55 + 0.45 * sin(_t * 14.0)
		for rcx in _rupture_columns:
			var lx := rcx - global_position.x
			var half_w := RUPTURE_COLUMN_W * 0.5
			if not _rupture_struck:
				# Telegraph: floor bracket and rising red edges on both sides.
				draw_line(Vector2(lx - half_w, 18.0), Vector2(lx + half_w, 18.0),
					Color(RED, 0.35 + 0.45 * rup_wind), 3.0)
				for side in [-1.0, 1.0]:
					var ex: float = lx + side * half_w
					draw_line(Vector2(ex, 18.0), Vector2(ex, 18.0 - 96.0 * rup_wind),
						Color(RED, (0.25 + 0.4 * rup_wind) * rup_pulse), 2.0)
			else:
				# Jagged fingers of ink hold, then sink as the state ends.
				var fade := clampf(state_t / (RUPTURE_TIME - RUPTURE_WINDUP), 0.0, 1.0)
				var height := 96.0 + 44.0 * fade
				var fingers := PackedVector2Array()
				for f in 5:
					var fx0 := lx - half_w + float(f) / 5.0 * RUPTURE_COLUMN_W
					var fx1 := lx - half_w + float(f + 1) / 5.0 * RUPTURE_COLUMN_W
					var tip_y := 18.0 - height * (0.75 + 0.25 * sin(float(f) * 2.1 + 1.0))
					fingers.append(Vector2(fx0, 18.0))
					fingers.append(Vector2((fx0 + fx1) * 0.5, tip_y))
					fingers.append(Vector2(fx1, 18.0))
				draw_colored_polygon(fingers, Color(INK, 0.45 + 0.5 * fade))
				draw_polyline(fingers, Color(RED, 0.5 * fade), 1.6, true)
	elif state == State.SUMMON:
		var k2 := 1.0 - clampf(state_t / 0.7, 0.0, 1.0)
		var spot := Vector2(-96.0, 20.0)
		draw_arc(spot, 10.0 + 18.0 * k2, PI + 0.2, TAU - 0.2, 14, Color(RED, 0.65), 2.2)
		draw_line(spot + Vector2(-20.0, 0.0), spot + Vector2(20.0, 0.0), Color(INK, 0.4), 1.4)
		for i in 3:
			draw_circle(spot + Vector2(float(i - 1) * 8.0, -8.0 - 6.0 * k2 - float(i) * 3.0),
				2.0, Color(INK, 0.5))
	if marked_t > 0.0:
		CombatMark.draw_slash(self, Vector2(-27, -52), Vector2(24, 16))
	if stun_t > 0.0:
		CombatFx.parry_outline(self, Vector2(62, 62))
	if parryable_melee and touch_windup > 0.0:
		CombatFx.parry_glint(self, tip)
