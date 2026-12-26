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
const BODY := preload("res://assets/illustrations/keeper.svg")
const BRUSH := preload("res://assets/illustrations/brush.svg")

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

var boss_name_key := "entity.keeper.name"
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
var seal_duration := 0.0
var hit_t := 0.0
var clang_t := 0.0
var touch_cd := 0.0
var slam_x := 0.0
var _slam_floor_offset := 18.0
var _t := 0.0
var _stride := 0.0
var _follow := 0.0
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
	boss_name_key = String(def.display_name_key)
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
	_stride += absf(velocity.x)*delta*0.078
	_follow = move_toward(_follow,0.0,delta*3.4)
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

	if phase >= 2 and state == State.STALK and not seal_open:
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
				_follow = 1.0
				_sweep()
				state = State.RECOVER
				state_t = SWEEP_OPEN_TIME
		State.WINDUP_SLAM:
			_stop(delta)
			state_t -= delta
			if state_t <= 0.0:
				_follow = 1.0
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
				rain_t = 2.2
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
	if seal_open:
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
		_slam_floor_offset = _floor_below(slam_x) - global_position.y
		state = State.WINDUP_SLAM
		state_t = _windup_time()


func _windup_time() -> float:
	var base := maxf(windup, 0.72 * Difficulty.telegraph_scale)
	return base if phase == 1 else base * 0.9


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
	if dead or state in [State.STAGGER, State.RUPTURE]:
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
	seal_duration = duration
	queue_redraw()


func _sweep() -> void:
	# The exhausted brush exposes the seal after either readable attack.
	# Phase two telegraphs are shorter, so the window after them is longer.
	open_seal(SWEEP_OPEN_TIME + (0.4 if phase == 2 else 0.0))
	var dir := 1.0 if target.global_position.x >= global_position.x else -1.0
	_spawn_wave(dir)
	if phase >= 2:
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
	if not dead and state not in [State.RUPTURE, State.STAGGER]:
		open_seal()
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
		if heavy and state not in [State.STAGGER, State.RUPTURE]:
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
	elif phase == 2 and not ruptured and hp <= _rupture_threshold():
		ruptured = true
		_rupture_struck = false
		var cx := clampf(target.global_position.x if target != null else global_position.x,
			min_x + RUPTURE_GAP + 60.0, max_x - RUPTURE_GAP - 60.0)
		_rupture_columns = [cx - RUPTURE_GAP, cx, cx + RUPTURE_GAP]
		state = State.RUPTURE
		state_t = RUPTURE_TIME
		seal_open = false
		seal_t = 0.0


func _rupture_threshold() -> int:
	return maxi(1, max_hp / 4)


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
	if state not in [State.WINDUP_SLAM, State.RUPTURE] and not get_viewport_rect().grow(160.0).has_point(get_global_transform_with_canvas().origin):
		return
	InkR.init_static()
	InkR.set_canvas(self)
	InkR.begin_frame(_t)
	var f := float(facing)
	var breath := sin(_t * 2.2)
	var charge := 0.0
	if state in [State.WINDUP_SWEEP, State.WINDUP_SLAM]:
		charge = 1.0 - clampf(state_t / maxf(_windup_time(), 0.01), 0, 1)
	var gait := clampf(absf(velocity.x)/maxf(1,speed),0,1)
	var step := sin(_stride)*gait
	var release := smoothstep(0.78,1.0,charge)
	var raised := smoothstep(0.0,0.72,charge)*(1-release)
	var swing := clampf(release + smoothstep(0,1,_follow),0,1)
	var tired := smoothstep(0,0.45,state_t) if state==State.RECOVER else 0.0
	var rest := -1.08 + breath*0.04 + step*0.08
	var angle := lerpf(rest,0.18,tired)
	angle = lerpf(angle,-1.62,raised)
	angle = lerpf(angle,0.31,swing)
	if state==State.SUMMON:
		angle -= 0.6*sin(PI*clampf(state_t/0.7,0,1))
	if stun_t>0:
		angle = 0.28
	InkR.ellipse_shadow(0,20,42,6,0.23)
	var stretch := 1.0 + breath*0.012 - hit_t*0.5 + raised*0.05 - swing*0.07 + absf(step)*0.024
	var pose := Transform2D(Vector2(f,0),Vector2(f*(raised*0.07-swing*0.12+step*0.03),stretch),Vector2.ZERO)
	pose.origin = Vector2(0,20)-pose.y*20
	draw_set_transform_matrix(pose)
	var flutter := sin(_t * 5.0) * 5.0
	var end := Vector2(-74 if phase >= 2 else -58, -37 + flutter)
	draw_colored_polygon(PackedVector2Array([Vector2(-4,-50),Vector2(-30,-50),
		end+Vector2(-4,-4),end+Vector2(12,-5),end+Vector2(0,7),
		Vector2(-27,-40),Vector2(-5,-41)]),RED_BRIGHT if phase >= 2 else RED)
	var tint := Color.SALMON if hit_t>0 else Color.WHITE
	for side in [-1,1]:
		var stride_x: float = side*cos(_stride)*9*gait
		var stride_y := minf(0,step*side*6)
		var left_edge := -55 if side<0 else -3
		draw_texture_rect_region(BODY,Rect2(left_edge+stride_x,14+stride_y,52,10),
			Rect2((left_edge+55)*5,550,260,50),tint)
	draw_texture_rect_region(BODY,Rect2(-55,-96,104,110),Rect2(0,0,520,550),tint)
	var seal := Vector2(3,-32)
	draw_circle(seal, 15, INK, true, -1, true)
	draw_circle(seal, 12, PAPER if seal_open else RED, true, -1, true)
	if seal_open:
		draw_circle(seal, 6, RED, true, -1, true)
		var left := clampf(seal_t / maxf(seal_duration, 0.01), 0, 1)
		draw_arc(seal, 17, -PI/2, TAU*left-PI/2, 36, RED_BRIGHT, 3, true)
	else:
		draw_arc(seal, 7, -2.8, 2.0, 20, PAPER, 2, true)
		draw_arc(seal+Vector2(-1,2), 4, 1.95, 5.8, 14, PAPER, 2, true)
	var grip := Vector2(35+raised*7+swing*13, -22-raised*16+step*3)
	draw_line(Vector2(20,-39), grip, INK, 16, true)
	draw_line(Vector2(20,-41), grip, INK_SOFT, 7, true)
	var hand := pose*grip
	if swing>0.04:
		var from := -1.58 if f>0 else PI+1.58
		var to := angle if f>0 else PI-angle
		draw_arc(hand,94,lerpf(to,from,swing),to,30,Color(INK,0.5*swing),4,true)
	var axis := Vector2(f*cos(angle),sin(angle))
	draw_set_transform_matrix(Transform2D(axis,axis.orthogonal()*f,hand))
	draw_texture_rect(BRUSH, Rect2(-21,-13,122,26), false)
	draw_circle(Vector2.ZERO, 7, INK, true, -1, true)
	draw_line(Vector2(-3,-4),Vector2(0,3),BONE,2,true)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	var tip := hand + axis*98
	_draw_attack_cues()
	if parryable_melee and touch_windup > 0.0:
		CombatFx.parry_glint(self, tip)


func _draw_attack_cues() -> void:
	# Телеграфы: направление волны, столб сверху и круг призыва.
	if state == State.WINDUP_SWEEP:
		var charge := 1.0 - state_t / maxf(_windup_time(), 0.01)
		var sweep_dir := 1.0
		if target != null and is_instance_valid(target) and target.global_position.x < global_position.x:
			sweep_dir = -1.0
		var dir_count := 2 if phase >= 2 else 1
		for di in dir_count:
			var dir := sweep_dir if di == 0 else -sweep_dir
			CombatFx.warning_path(self, Vector2(dir * 34, 15), Vector2(dir * 150, 15), charge, 4)
	elif state == State.WINDUP_SLAM:
		var lx := slam_x - global_position.x
		var floor_y := _slam_floor_offset
		var k := 1.0 - clampf(state_t / maxf(_windup_time(), 0.01), 0.0, 1.0)
		draw_line(Vector2(lx, -560.0), Vector2(lx, floor_y), Color(RED, 0.30 + 0.2 * k), 2.4)
		for i in 5:
			var y := -520.0 + fmod(_t * 320.0 + float(i) * 120.0, 540.0)
			draw_line(Vector2(lx, y), Vector2(lx, y + 26.0), Color(RED, 0.5), 1.6)
		draw_line(Vector2(lx - 12.0, floor_y), Vector2(lx + 12.0, floor_y), Color(RED, 0.85), 3.0)
		# Floor reticle: diamond plus a broken ring, readable under the falling drop.
		draw_polyline(PackedVector2Array([
			Vector2(lx, floor_y - 8.0), Vector2(lx + 9.0, floor_y), Vector2(lx, floor_y + 8.0), Vector2(lx - 9.0, floor_y),
			Vector2(lx, floor_y - 8.0),
		]), Color(RED, 0.7 + 0.2 * k), 2.0, true)
		for i in 4:
			var a0 := float(i) * TAU / 4.0 + 0.25
			draw_arc(Vector2(lx, floor_y), 32.0 - 16.0 * k, a0, a0 + TAU / 4.0 - 0.5,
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
					if f == 0:
						fingers.append(Vector2(fx0, 18.0))
					fingers.append(Vector2((fx0 + fx1) * 0.5, tip_y))
					fingers.append(Vector2(fx1, 18.0))
					draw_colored_polygon(PackedVector2Array([Vector2(fx0, 18), Vector2((fx0 + fx1) * 0.5, tip_y), Vector2(fx1, 18)]), Color(INK, 0.45 + 0.5 * fade))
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
