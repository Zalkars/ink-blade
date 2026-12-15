class_name Warden
extends CharacterBody2D

## Смотритель Шлюза — мини-босс главы II (ch02_cistern).
## Арена 1600×960: по полу медленно поднимаются чернила. Три клапана на стенах:
## удар по клапану опускает воду на четверть глубины, оглушает босса и открывает
## ядро на время окна. Клапан открывается один раз за фазу.
##
## Атаки: волна из шлюза (прыжок или парирование), гейзер (круг под игроком,
## затем столб), цепь (тянет игрока к воде; рывок и парирование не помогают).
## Фаза 2 (12 HP и ниже): волны идут парами, гейзеры парами, одна лужа-ловушка,
## клапаны открываются на 2 с вместо 3. Спека: docs/game-design/04-bosses.md §3.

signal died(warden: Warden)
signal phase_changed(phase: int)

enum State { STALK, WINDUP_WAVE, WINDUP_GEYSER, WINDUP_CHAIN, RECOVER, STAGGER }

const WAVE_SCENE := preload("res://scenes/actors/ink_wave.tscn")

const GRAVITY := 1900.0
const MAX_FALL := 950.0
const KNOCKBACK := 60.0
const HURT_TIME := 0.12

## Арена и вода. Ось y вниз: больше значит ниже.
const ARENA_X := 4400.0
const ARENA_W := 1600.0
const FLOOR_Y := 832.0
const SURFACE_START := 780.0
const RISE_TARGET := 700.0
const RISE_TIME := 90.0
const RESUME_TIME := 45.0
const VALVE_POS := [Vector2(4460.0, 640.0), Vector2(4460.0, 768.0), Vector2(5940.0, 640.0)]
const VALVE_WINDOW := 3.0
const VALVE_WINDOW_PHASE_TWO := 2.0

const RECOVER_TIME := 0.9
const WAVE_GAP := 1.2
const GEYSER_TELEGRAPH := 0.75
const GEYSER_TIME := 0.35
const GEYSER_HALF_W := 34.0
const GEYSER_HEIGHT := 220.0
const CHAIN_TELEGRAPH := 0.55
const CHAIN_TIME := 0.8
const CHAIN_MAX_SPEED := 420.0
const PUDDLE_TELEGRAPH := 0.6
const PUDDLE_TIME := 2.5
const PUDDLE_HALF_W := 90.0
const PUDDLE_TICK := 1.2

const INK := Color("#17130f")
const RED := Color("#9c1f24")
const RED_BRIGHT := Color("#c9353a")
const RED_DARK := Color("#651419")
const BONE := Color("#d9cdb8")
const PAPER := Color("#f1e6d0")

static var _robe := PackedVector2Array([
	Vector2(-30.0, 22.0), Vector2(-34.0, 0.0), Vector2(-33.0, -28.0), Vector2(-28.0, -58.0),
	Vector2(-20.0, -70.0), Vector2(20.0, -70.0), Vector2(28.0, -58.0), Vector2(33.0, -28.0),
	Vector2(34.0, 0.0), Vector2(30.0, 22.0), Vector2(18.0, 28.0), Vector2(9.0, 20.0),
	Vector2(0.0, 30.0), Vector2(-9.0, 20.0), Vector2(-18.0, 28.0),
])
static var _robe_outline := _closed_outline(_robe)
static var _pauldron_l := PackedVector2Array([
	Vector2(-34.0, -70.0), Vector2(-46.0, -60.0), Vector2(-42.0, -40.0),
	Vector2(-28.0, -44.0), Vector2(-26.0, -66.0),
])
static var _pauldron_r := PackedVector2Array([
	Vector2(34.0, -70.0), Vector2(46.0, -60.0), Vector2(42.0, -40.0),
	Vector2(28.0, -44.0), Vector2(26.0, -66.0),
])
static var _hood := PackedVector2Array([
	Vector2(-16.0, -70.0), Vector2(16.0, -70.0), Vector2(19.0, -84.0),
	Vector2(12.0, -100.0), Vector2(-12.0, -100.0), Vector2(-19.0, -84.0),
])
static var _ellipse_cos := PackedFloat64Array()
static var _ellipse_sin := PackedFloat64Array()

var max_hp := 24
var damage := 1
var speed := 70.0
var engage_range := 620.0
var windup := 0.65
var parryable_projectile := true

var hp := 24
var phase := 1
var state := State.STALK
var engaged := false
var dead := false
var core_open := false
var core_t := 0.0
var stun_t := 0.0
var target: Player
## Вода уровня: WaterZones (API: surface, lower, set_target, contains). Выставляет уровень.
var water = null
var zone_id := "arena"
var valves: Array[Valve] = []

var facing := -1
var state_t := 0.0
var attack_cd := 1.4
var marked_t := 0.0
var hit_t := 0.0
var clang_t := 0.0
var chain_t := 0.0
var geyser_xs: Array[float] = []
var geyser_t := 0.0
var puddle_x := 0.0
var puddle_tele := 0.0
var puddle_live := 0.0
var puddle_tick := 0.0
var wave_again := 0.0
var wave_dir := 1.0
var _attack_index := 0
var _t := 0.0

var min_x := ARENA_X + 300.0
var max_x := ARENA_X + ARENA_W - 240.0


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
		parryable_projectile = st.parryable_projectile
	for key in overrides:
		var field := String(key)
		if not def.allows_override(field):
			push_warning("warden: поле %s не разрешено в карточке %s" % [field, def.id])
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
	var lvl := get_parent()
	if lvl is Level:
		var arena: Dictionary = lvl.data.get("arena", {})
		if arena.has("x") and arena.has("w"):
			min_x = float(arena.get("x", 0.0)) + 300.0
			max_x = float(arena.get("x", 0.0)) + float(arena.get("w", 0.0)) - 240.0
	_build_valves()


func _build_valves() -> void:
	for pos in VALVE_POS:
		var valve := Valve.new()
		valve.warden = self
		add_child(valve)
		valve.top_level = true
		valve.global_position = pos
		valves.append(valve)


func _physics_process(delta: float) -> void:
	var par := get_parent()
	if par is Level and par.is_frozen():
		return
	if dead:
		return
	_tick_timers(delta)
	_tick_chain(delta)
	_tick_puddle(delta)
	var has_target := _has_target()
	if has_target and not engaged and global_position.distance_to(target.global_position) <= engage_range:
		_engage()
	if not has_target or not engaged:
		_apply_gravity(delta)
		Level.move_ground_enemy(self)
		queue_redraw()
		return
	if stun_t > 0.0:
		_stop(delta)
	else:
		_think(delta)
	_apply_gravity(delta)
	move_and_slide()
	global_position.x = clampf(global_position.x, min_x, max_x)
	queue_redraw()


func _engage() -> void:
	engaged = true
	state = State.STALK
	attack_cd = 1.4
	if water != null:
		water.set_target(zone_id, RISE_TARGET, RISE_TIME)


func _has_target() -> bool:
	return target != null and is_instance_valid(target) and not target.dead


func _tick_timers(delta: float) -> void:
	hit_t = maxf(0.0, hit_t - delta)
	clang_t = maxf(0.0, clang_t - delta)
	marked_t = maxf(0.0, marked_t - delta)
	stun_t = maxf(0.0, stun_t - delta)
	if core_open:
		core_t = maxf(0.0, core_t - delta)
		if core_t <= 0.0:
			core_open = false
			queue_redraw()
	geyser_t = maxf(0.0, geyser_t - delta)
	if wave_again > 0.0:
		wave_again -= delta
		if wave_again <= 0.0:
			wave_again = 0.0
			_spawn_wave(wave_dir)


func _think(delta: float) -> void:
	match state:
		State.STALK:
			_tick_stalk(delta)
		State.WINDUP_WAVE, State.WINDUP_GEYSER, State.WINDUP_CHAIN:
			_stop(delta)
			state_t -= delta
			if state_t <= 0.0:
				_strike()
		State.RECOVER, State.STAGGER:
			_stop(delta)
			state_t -= delta
			if state_t <= 0.0:
				state = State.STALK
				attack_cd = 0.9 if phase == 2 else 1.2


func _tick_stalk(delta: float) -> void:
	var dx := target.global_position.x - global_position.x
	if absf(dx) > 12.0:
		facing = 1 if dx > 0.0 else -1
	var want := 0.0
	if absf(dx) > 150.0:
		want = signf(dx) * speed
	velocity.x = move_toward(velocity.x, want, 600.0 * delta)
	attack_cd -= delta
	if attack_cd > 0.0:
		return
	_begin_attack()


func _begin_attack() -> void:
	var kind := _attack_index % 3
	_attack_index += 1
	match kind:
		0:
			state = State.WINDUP_WAVE
			state_t = windup
		1:
			state = State.WINDUP_GEYSER
			state_t = GEYSER_TELEGRAPH
			# Круг телеграфа фиксируется сразу: игрок видит, где ударит столб.
			geyser_xs = _geyser_xs_now()
		_:
			state = State.WINDUP_CHAIN
			state_t = CHAIN_TELEGRAPH


func _strike() -> void:
	match state:
		State.WINDUP_WAVE:
			_wave_strike()
		State.WINDUP_GEYSER:
			_geyser_strike()
		State.WINDUP_CHAIN:
			chain_t = CHAIN_TIME
	state = State.RECOVER
	state_t = RECOVER_TIME


func _wave_strike() -> void:
	var dir := 1.0
	if _has_target() and target.global_position.x < global_position.x:
		dir = -1.0
	_spawn_wave(dir)
	if phase == 2:
		wave_dir = dir
		wave_again = WAVE_GAP


func _spawn_wave(dir: float) -> void:
	CombatFx.floor_mark(self, global_position + Vector2(dir * 40.0, 10.0), 1.3)
	var wave := WAVE_SCENE.instantiate() as InkWave
	wave.global_position = global_position + Vector2(dir * 40.0, 10.0)
	wave.velocity = Vector2(dir * InkWave.SPEED, 0.0)
	wave.damage = damage
	wave.source = self
	wave.parryable = parryable_projectile
	get_parent().add_child(wave)


func _geyser_xs_now() -> Array[float]:
	var xs: Array[float] = []
	if not _has_target():
		return xs
	var tx := target.global_position.x
	xs.append(clampf(tx, min_x, max_x))
	if phase == 2:
		var side := 1.0 if tx < ARENA_X + ARENA_W * 0.5 else -1.0
		xs.append(clampf(tx + side * 150.0, min_x, max_x))
	return xs


## Столб бьёт один раз в момент удара: кто стоит под ним в этот миг, получает урон.
func _geyser_strike() -> void:
	geyser_t = GEYSER_TIME
	InkFx.add_shake(3.0)
	SND.hit(false)
	if not _has_target():
		return
	for gx in geyser_xs:
		var p := target.global_position
		if absf(p.x - gx) <= GEYSER_HALF_W and p.y > FLOOR_Y - GEYSER_HEIGHT:
			target.take_damage(damage, signf(p.x - gx))


## Цепь тянет игрока вниз, пока он выше чернил. Внутри воды не тянет.
func _tick_chain(delta: float) -> void:
	if chain_t <= 0.0:
		return
	chain_t = maxf(0.0, chain_t - delta)
	if not _has_target():
		return
	var dy := _surface() - target.global_position.y
	if dy > 6.0:
		target.velocity.y = maxf(target.velocity.y, minf(CHAIN_MAX_SPEED, dy * 3.0))


func _tick_puddle(delta: float) -> void:
	if puddle_tele > 0.0:
		puddle_tele = maxf(0.0, puddle_tele - delta)
		if puddle_tele <= 0.0:
			puddle_live = PUDDLE_TIME
			puddle_tick = 0.0
		return
	if puddle_live <= 0.0:
		return
	puddle_live = maxf(0.0, puddle_live - delta)
	puddle_tick = maxf(0.0, puddle_tick - delta)
	if puddle_tick <= 0.0 and _has_target() and _in_puddle(target):
		puddle_tick = PUDDLE_TICK
		# Knock away from the puddle centre; a zero direction used to throw the
		# player toward world origin regardless of where the pool sat.
		target.take_damage(damage, 1.0 if target.global_position.x >= puddle_x else -1.0)


func _in_puddle(p: Node2D) -> bool:
	return absf(p.global_position.x - puddle_x) <= PUDDLE_HALF_W and p.global_position.y >= FLOOR_Y - 48.0


func _puddle_anchor() -> float:
	var px := target.global_position.x if _has_target() else global_position.x
	var side := 1.0 if px < ARENA_X + ARENA_W * 0.5 else -1.0
	return clampf(px + side * 200.0, ARENA_X + 120.0, ARENA_X + ARENA_W - 120.0)


func _stop(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 1200.0 * delta)


func _apply_gravity(delta: float) -> void:
	if not is_on_floor():
		velocity.y = minf(velocity.y + GRAVITY * delta, MAX_FALL)


func _surface() -> float:
	if water == null:
		return SURFACE_START
	return float(water.surface(zone_id))


## Клапан вызывает этот метод. Вода опускается на четверть глубины, босс оглушён,
## ядро открыто на окно. Клапан открывается один раз за фазу (hp клапана).
func valve_struck(valve: Valve, from_dir: int) -> void:
	if dead:
		return
	var lower_px := 0.25 * (FLOOR_Y - _surface())
	if water != null:
		water.lower(zone_id, lower_px)
		water.set_target(zone_id, RISE_TARGET, RESUME_TIME)
	var window := VALVE_WINDOW if phase == 1 else VALVE_WINDOW_PHASE_TWO
	stun_t = window
	chain_t = 0.0
	state = State.STALK
	attack_cd = window + 0.8
	velocity.x = from_dir * KNOCKBACK
	open_core(window)
	var at := valve.global_position
	InkFx.ring(at.x, at.y, 8.0, 46.0, RED, 0.3, 3.0)
	InkFx.sparks(at.x, at.y, 0.0, 10, PAPER)
	InkFx.add_shake(4.0)
	SND.hit(true)


## Открывает ядро на время. Вызывается клапаном и тестами.
func open_core(duration := VALVE_WINDOW) -> void:
	core_open = true
	core_t = duration
	queue_redraw()


func _reset_valves() -> void:
	for valve in valves:
		valve.hp = 1
		valve.queue_redraw()


func _enter_phase_two() -> void:
	phase = 2
	core_open = false
	core_t = 0.0
	chain_t = 0.0
	state = State.STAGGER
	state_t = 1.0
	_reset_valves()
	puddle_x = _puddle_anchor()
	puddle_tele = PUDDLE_TELEGRAPH
	puddle_live = 0.0
	phase_changed.emit(2)


## Парирование волны сбивает замах и даёт короткую паузу. Ядро не открывается.
func on_parried(duration: float) -> void:
	if dead:
		return
	stun_t = duration
	state = State.RECOVER
	state_t = RECOVER_TIME
	velocity = Vector2.ZERO
	queue_redraw()


## Ставит зачёркивание: следующий удар по ядру сильнее.
func mark(duration := CombatMark.TIME) -> void:
	if dead:
		return
	marked_t = maxf(marked_t, duration)
	queue_redraw()


## Ядро принимает урон только в окне клапана. Вне окна — звон, без урона.
func hit(amount: int, from_dir: int, knock: float = KNOCKBACK, raw := false, heavy := false) -> void:
	if dead:
		return
	if not core_open:
		clang_t = 0.34 if heavy else 0.2
		velocity.x = from_dir * 24.0
		var clang_at := global_position + Vector2(0.0, -56.0)
		InkFx.sparks(clang_at.x, clang_at.y, 0.0, 6, PAPER)
		SND.deflect()
		queue_redraw()
		return
	var marked := marked_t > 0.0
	if marked and not raw:
		marked_t = 0.0
		amount = CombatMark.boosted(amount)
	hp = maxi(0, hp - amount)
	var at := global_position
	InkFx.text_fx(at.x, at.y - 96.0, "-%d" % amount, 20, RED_BRIGHT, false)
	InkFx.ink_burst(at.x, at.y - 40.0, 9, 150, [INK, RED], 4, false, null, 0, 0, 1000, at.y + 25.0)
	hit_t = HURT_TIME
	velocity.x = from_dir * knock
	if hp <= 0:
		if marked:
			CombatMark.blast(self)
		_die()
		return
	if phase == 1 and hp <= int(max_hp * 0.5):
		_enter_phase_two()
	queue_redraw()


func _die() -> void:
	dead = true
	engaged = false
	core_open = false
	chain_t = 0.0
	stun_t = 0.0
	for valve in valves:
		valve.hp = 0
		valve.set_deferred("collision_layer", 0)
		valve.queue_redraw()
	set_deferred("collision_layer", 0)
	set_deferred("collision_mask", 0)
	var at := global_position
	InkFx.ink_burst(at.x, at.y - 18.0, 30, 300.0, [INK, RED], 6.0, true, null, 0.0, 0.0, 1000.0, at.y + 25.0)
	InkFx.add_shake(10.0)
	queue_redraw()
	died.emit(self)
	var fade := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	fade.tween_property(self, "modulate:a", 0.0, 0.65).set_delay(0.12)
	fade.tween_callback(queue_free)


func _draw() -> void:
	if not get_viewport_rect().grow(120.0).has_point(get_global_transform_with_canvas().origin):
		return
	var flash := hit_t > 0.0 or clang_t > 0.0
	var sway := sin(_t * 1.2) * 1.5
	_draw_ellipse(Vector2(0.0, 2.0), 46.0, 8.0, Color(INK, 0.22))

	# Ряса-цилиндр: шлюзовой механизм в платье, широкий низ.
	draw_colored_polygon(_robe, RED_DARK if flash else INK)
	draw_polyline(_robe_outline, Color(RED, 0.55), 2.0, true)
	# Плечевые пластины с клапанными заклёпками.
	draw_colored_polygon(_pauldron_l, BONE)
	draw_colored_polygon(_pauldron_r, BONE)
	# Капюшон и прорезь: вместо лица щель, из которой идёт свет, когда ядро открыто.
	draw_colored_polygon(_hood, INK)
	var eye := RED_BRIGHT if core_open else RED_DARK
	draw_line(Vector2(-9.0 + sway * 0.3, -86.0), Vector2(9.0 + sway * 0.3, -86.0), eye, 2.5, true)

	# Ядро на груди: круглый маховик с четырьмя спицами.
	var core_center := Vector2(0.0, -48.0)
	draw_circle(core_center, 13.0, PAPER)
	draw_circle(core_center, 10.0, RED_BRIGHT if core_open else RED_DARK)
	for i in 4:
		var a := float(i) * TAU / 4.0
		draw_line(core_center, core_center + Vector2(cos(a), sin(a)) * 10.0, PAPER, 1.6, true)
	if core_open:
		draw_arc(core_center, 17.0, 0.0, TAU, 24, Color(RED_BRIGHT, 0.5 + 0.5 * sin(_t * 9.0)), 2.0, true)

	# Рука с клапанным ключом. В замахе тянется к игроку.
	var shoulder := Vector2(float(facing) * 26.0, -62.0)
	var hand := Vector2(float(facing) * 42.0, -20.0)
	if state == State.WINDUP_WAVE or state == State.WINDUP_CHAIN:
		hand = Vector2(float(facing) * 64.0, -40.0)
	draw_line(shoulder, hand, INK, 10.0, true)
	draw_circle(hand, 7.0, INK)
	draw_line(hand, hand + Vector2(float(facing) * 14.0, -8.0), BONE, 2.0, true)

	if phase == 2:
		draw_line(Vector2(-20.0, -60.0), Vector2(-8.0, -24.0), Color(RED, 0.55), 2.0, true)
		draw_line(Vector2(-8.0, -24.0), Vector2(-18.0, 12.0), Color(RED, 0.55), 2.0, true)

	_draw_telegraphs()
	if marked_t > 0.0:
		CombatMark.draw_slash(self, Vector2(-30.0, -90.0), Vector2(26.0, -30.0))
	if stun_t > 0.0:
		CombatFx.parry_outline(self, Vector2(80.0, 150.0))


func _draw_telegraphs() -> void:
	if state == State.WINDUP_WAVE:
		var a := 0.3 + 0.5 * (1.0 - clampf(state_t / maxf(windup, 0.01), 0.0, 1.0))
		var dir := float(facing)
		draw_line(Vector2(-150.0, 10.0), Vector2(150.0, 10.0), Color(INK, a * 0.8), 2.2, true)
		for i in 4:
			var x := dir * (40.0 + float(i) * 30.0)
			draw_line(Vector2(x, 10.0), Vector2(x + dir * 9.0, 3.0), Color(RED, a), 2.4, true)
	elif state == State.WINDUP_GEYSER:
		var g := 1.0 - clampf(state_t / GEYSER_TELEGRAPH, 0.0, 1.0)
		for gx in geyser_xs:
			var c := to_local(Vector2(gx, FLOOR_Y))
			draw_arc(c, 30.0 + 14.0 * (1.0 - g), 0.0, TAU, 28, Color(RED, 0.35 + 0.5 * g), 2.4, true)
	elif state == State.WINDUP_CHAIN and _has_target():
		var hand := Vector2(float(facing) * 64.0, -40.0)
		var tp := to_local(target.global_position + Vector2(0.0, -30.0))
		for i in 8:
			var t0 := float(i) / 8.0
			var t1 := (float(i) + 0.5) / 8.0
			draw_line(hand.lerp(tp, t0), hand.lerp(tp, t1), Color(RED_BRIGHT, 0.6), 2.0, true)
	if geyser_t > 0.0:
		for gx in geyser_xs:
			var base := to_local(Vector2(gx, FLOOR_Y))
			var col := Rect2(base.x - GEYSER_HALF_W, base.y - GEYSER_HEIGHT, GEYSER_HALF_W * 2.0, GEYSER_HEIGHT)
			draw_rect(col, Color(INK, 0.6 * geyser_t / GEYSER_TIME))
			draw_rect(col, Color(RED, 0.7 * geyser_t / GEYSER_TIME), false, 2.0)
	if chain_t > 0.0 and _has_target():
		var start := to_local(Vector2(global_position.x + float(facing) * 64.0, global_position.y - 40.0))
		draw_line(start, to_local(target.global_position + Vector2(0.0, -30.0)), RED_BRIGHT, 3.0, true)
	if puddle_tele > 0.0 or puddle_live > 0.0:
		var pl := to_local(Vector2(puddle_x, FLOOR_Y))
		var pr := Rect2(pl.x - PUDDLE_HALF_W, pl.y - 20.0, PUDDLE_HALF_W * 2.0, 20.0)
		if puddle_tele > 0.0:
			draw_rect(pr, Color(RED, 0.3 + 0.3 * sin(_t * 12.0)), false, 2.0)
		else:
			draw_rect(pr, Color(INK, 0.85))
			draw_rect(pr, Color(RED, 0.5), false, 2.0)


static func _closed_outline(points: PackedVector2Array) -> PackedVector2Array:
	var outline := points.duplicate()
	outline.append(points[0])
	return outline


func _draw_ellipse(center: Vector2, rx: float, ry: float, col: Color) -> void:
	if _ellipse_cos.is_empty():
		for i in 24:
			var a := float(i) * TAU / 24.0
			_ellipse_cos.append(cos(a))
			_ellipse_sin.append(sin(a))
	var pts := PackedVector2Array()
	for i in 24:
		pts.append(center + Vector2(_ellipse_cos[i] * rx, _ellipse_sin[i] * ry))
	draw_colored_polygon(pts, col)


## Клапан на стене арены. Лежит на слое атаки игрока и передаёт удар боссу.
class Valve extends StaticBody2D:
	const RED := Color("#9c1f24")
	const INK := Color("#17130f")
	const INK_SOFT := Color("#4a3c2e")

	var warden: Warden
	var hp := 1

	func _init() -> void:
		collision_layer = 4
		collision_mask = 0
		var shape := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = Vector2(36.0, 56.0)
		shape.shape = rect
		add_child(shape)

	func hit(_amount: int, from_dir: int, _knock := 0.0, _raw := false, _heavy := false) -> void:
		if warden == null or not is_instance_valid(warden):
			return
		if hp <= 0:
			SND.deflect()
			return
		hp = 0
		queue_redraw()
		warden.valve_struck(self, from_dir)

	func _draw() -> void:
		var col := RED if hp > 0 else INK_SOFT
		draw_rect(Rect2(-5.0, -28.0, 10.0, 56.0), INK)
		draw_arc(Vector2.ZERO, 16.0, 0.0, TAU, 24, col, 4.0, true)
		for i in 4:
			var a := float(i) * TAU / 4.0
			draw_line(Vector2.ZERO, Vector2(cos(a), sin(a)) * 15.0, col, 2.5, true)
		draw_circle(Vector2.ZERO, 4.0, INK)
