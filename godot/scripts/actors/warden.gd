class_name Warden
extends CharacterBody2D

## Смотритель Шлюза — мини-босс главы II (ch02_cistern).
## Арена 1600×960: по полу медленно поднимаются чернила. Три клапана на стенах:
## удар по клапану опускает воду на четверть глубины, оглушает босса и открывает
## ядро на время окна. После закрытия ядра насосы перезаряжаются.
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
const VALVE_POS := [Vector2(4460.0, 640.0), Vector2(4460.0, 768.0), Vector2(5560.0, 650.0)]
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

const BODY := preload("res://assets/illustrations/warden.svg")
const GEYSER := preload("res://assets/illustrations/geyser.svg")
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
var core_duration := 0.0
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
var valve_reset_t := 0.0
const VALVE_RESET := 4.0
var wave_again := 0.0
var wave_dir := 1.0
var _attack_index := 0
var _t := 0.0
var _stride := 0.0
var _release := 0.0
var _last_hand := Vector2.ZERO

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
	z_index = -1 # Keep the player visible inside the spray.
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
	if water != null and not core_open:
		water.set_target(zone_id, RISE_TARGET, RISE_TIME)


func _has_target() -> bool:
	return target != null and is_instance_valid(target) and not target.dead


func _tick_timers(delta: float) -> void:
	_t += delta
	_stride += absf(velocity.x)*delta*0.091
	_release = move_toward(_release,0.0,delta*3.5)
	hit_t = maxf(0.0, hit_t - delta)
	clang_t = maxf(0.0, clang_t - delta)
	marked_t = maxf(0.0, marked_t - delta)
	stun_t = maxf(0.0, stun_t - delta)
	if core_open:
		core_t = maxf(0.0, core_t - delta)
		if core_t <= 0.0:
			core_open = false
			_resume_tide()
			queue_redraw()
	if valve_reset_t > 0.0 and not core_open:
		valve_reset_t = maxf(0.0, valve_reset_t - delta)
		if valve_reset_t <= 0.0:
			_reset_valves()
			SND.gate(true)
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
			state_t = GEYSER_TELEGRAPH * Difficulty.telegraph_scale
			# Круг телеграфа фиксируется сразу: игрок видит, где ударит столб.
			geyser_xs = _geyser_xs_now()
		_:
			state = State.WINDUP_CHAIN
			state_t = CHAIN_TELEGRAPH * Difficulty.telegraph_scale


func _strike() -> void:
	_last_hand = _hand_position()
	_release = 1.0
	match state:
		State.WINDUP_WAVE:
			_wave_strike()
		State.WINDUP_GEYSER:
			_geyser_strike()
		State.WINDUP_CHAIN:
			chain_t = CHAIN_TIME
	state = State.RECOVER
	state_t = RECOVER_TIME


func _wave_direction() -> float:
	return -1.0 if _has_target() and target.global_position.x < global_position.x else 1.0


func _wave_strike() -> void:
	var dir := _wave_direction()
	_spawn_wave(dir)
	if phase == 2:
		wave_dir = dir
		wave_again = WAVE_GAP


func _spawn_wave(dir: float) -> void:
	CombatFx.floor_mark(self, global_position + Vector2(dir * 40.0, 0.0), 1.3)
	var wave := WAVE_SCENE.instantiate() as InkWave
	wave.global_position = global_position + Vector2(dir * 40.0, -InkWave.RADIUS)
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
## ядро открыто на окно. Остальные клапаны остаются доступны.
func valve_struck(valve: Valve, from_dir: int) -> void:
	if dead:
		return
	var lower_px := maxf(0.0, 0.25 * (FLOOR_Y - _surface()))
	if water != null:
		water.lower(zone_id, lower_px)
	var window := VALVE_WINDOW if phase == 1 else VALVE_WINDOW_PHASE_TWO
	# While the wheel spins the sluice continues draining, giving a dry approach.
	if water != null:
		water.set_target(zone_id, FLOOR_Y, 0.45)
	# Each bank refills after a recovery cycle, even if a distant valve is unused.
	valve_reset_t = VALVE_RESET
	wave_again = 0.0
	stun_t = window
	chain_t = 0.0
	state = State.STALK
	attack_cd = 0.8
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
	core_duration = duration
	queue_redraw()


func _resume_tide() -> void:
	if water != null and valve_reset_t > 0.0:
		water.set_target(zone_id, RISE_TARGET, RESUME_TIME)


func _reset_valves() -> void:
	valve_reset_t = 0.0
	for valve in valves:
		valve.hp = 1
		valve.queue_redraw()


func _enter_phase_two() -> void:
	phase = 2
	_resume_tide()
	core_open = false
	core_t = 0.0
	chain_t = 0.0
	# Release two waves before the pumps become available again.
	stun_t = 0.0
	wave_again = 0.0
	_attack_index = 0
	_begin_attack()
	valve_reset_t = windup + WAVE_GAP + 1.0
	for valve in valves:
		valve.hp = 0
		valve.queue_redraw()
	puddle_x = _puddle_anchor()
	puddle_tele = PUDDLE_TELEGRAPH * Difficulty.telegraph_scale
	puddle_live = 0.0
	phase_changed.emit(2)


## Точное парирование даёт короткое окно рядом с боссом даже вдали от клапана.
func on_parried(duration: float) -> void:
	if dead:
		return
	stun_t = maxf(stun_t, duration)
	if core_t < 1.15:
		open_core(1.15)
	wave_again = 0.0
	state = State.RECOVER
	state_t = maxf(RECOVER_TIME, core_t - stun_t)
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
	state = State.STALK
	geyser_t = 0.0
	puddle_live = 0.0
	puddle_tele = 0.0
	wave_again = 0.0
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
	# A geyser, tether or pool may still be on screen beside the player.
	_draw_telegraphs()
	if not get_viewport_rect().grow(180.0).has_point(get_global_transform_with_canvas().origin):
		return
	var flash := hit_t > 0.0 or clang_t > 0.0
	_draw_ellipse(Vector2.ZERO, 44, 6, Color(INK, 0.24))
	var f := float(facing)
	var gait := clampf(absf(velocity.x)/maxf(speed,1),0,1)
	var step := sin(_stride)*gait
	var sway := sin(_t*2)*0.013 + absf(step)*0.032 - 0.045*sin(_release*PI) - hit_t*0.25
	var pose := Transform2D(Vector2(f,0),Vector2(step*0.04,1+sway),Vector2.ZERO)
	draw_set_transform_matrix(pose)
	var tint := Color.SALMON if flash else Color.WHITE
	for side in [-1,1]:
		var left_edge := -56 if side<0 else -2
		var foot := Vector2(left_edge+side*cos(_stride)*7*gait,-15+minf(0,step*side*6))
		draw_texture_rect_region(BODY,Rect2(foot,Vector2(54,18)),Rect2((left_edge+56)*5,520,270,90),tint)
	draw_texture_rect_region(BODY,Rect2(-56,-119,108,104),Rect2(0,0,540,520),tint)
	var hub := Vector2(1,-39)
	draw_circle(hub, 19, INK, true, -1, true)
	draw_circle(hub, 16, RED, true, -1, true)
	draw_circle(hub, 13, RED_BRIGHT if core_open else RED_DARK, true, -1, true)
	for i in 4:
		var axis := Vector2.UP.rotated(i * TAU / 4 + (_t*3 if core_open else 0.0))
		draw_line(hub, hub + axis*14, PAPER if core_open else RED_BRIGHT, 3, true)
	draw_circle(hub, 5, PAPER if core_open else INK, true, -1, true)
	if core_open:
		draw_arc(hub, 17, 0, TAU, 40, PAPER, 2.5, true)
		draw_arc(hub, 21+sin(_t*7), 0, TAU, 40, RED_BRIGHT, 2, true)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	var hand := _hand_position()
	var shoulder := pose*Vector2(32,-54)
	draw_line(shoulder, hand, INK, 23, true)
	draw_line(shoulder, hand, PAPER, 16, true)
	var seam := (hand-shoulder).normalized().orthogonal()*9
	var joint := shoulder.lerp(hand,0.42)
	draw_line(joint-seam,joint+seam,INK,2.4,true)
	if chain_t <= 0 and state != State.WINDUP_CHAIN:
		for i in 2:
			var link := hand + Vector2(sin(_t*3)*i*2,11+i*9)
			draw_arc(link,5,0,TAU,14,INK,3,true)
	draw_texture_rect(preload("res://assets/illustrations/fist.svg"),Rect2(hand-Vector2(13,15),Vector2(26,28)),false)
	if phase == 2:
		draw_arc(pose*hub,19,0,TAU,32,RED_BRIGHT,1.8,true)

	if marked_t > 0.0:
		CombatMark.draw_slash(self, Vector2(-30.0, -90.0), Vector2(26.0, -30.0))
	if stun_t > 0.0:
		CombatFx.parry_outline(self, Vector2(80.0, 150.0))


func _hand_position() -> Vector2:
	var lift := 0.0
	if state == State.WINDUP_WAVE:
		lift = 1.0 - state_t / maxf(windup, 0.01)
	elif state == State.WINDUP_CHAIN:
		lift = 1.0 - state_t / (CHAIN_TELEGRAPH * Difficulty.telegraph_scale)
	elif chain_t > 0.0:
		lift = 1.0
	elif state == State.WINDUP_GEYSER:
		lift = 1.5 * (1.0 - state_t / (GEYSER_TELEGRAPH * Difficulty.telegraph_scale))
	var step := sin(_stride)*clampf(absf(velocity.x)/maxf(speed,1),0,1)
	var rest := Vector2(facing*(45+step*5),-30+sin(_t*2)*2)
	if state==State.WINDUP_CHAIN or chain_t>0:
		var pull := smoothstep(0,0.18,chain_t) if chain_t>0 else smoothstep(0,1,lift)
		return rest.lerp(Vector2(facing*71,-50),pull)
	if _release>0:
		return rest.lerp(_last_hand,smoothstep(0,1,_release))
	var reach := smoothstep(0,0.8,lift)
	var slam := smoothstep(0.78,1.0,lift) if state==State.WINDUP_WAVE else 0.0
	return rest.lerp(Vector2(facing*60,-72),reach).lerp(Vector2(facing*66,-13),slam)


func _draw_telegraphs() -> void:
	if state == State.WINDUP_WAVE or wave_again > 0.0:
		var dir := wave_dir if wave_again > 0.0 else _wave_direction()
		var k := 1.0 - (wave_again / WAVE_GAP if wave_again > 0.0 else state_t / maxf(windup, 0.01))
		CombatFx.warning_path(self, Vector2(dir * 36, -8), Vector2(dir * 156, -8), k, 4)
	if state == State.WINDUP_GEYSER or geyser_t > 0.0:
		for gx in geyser_xs:
			_draw_geyser(to_local(Vector2(gx, FLOOR_Y)))
	if (state == State.WINDUP_CHAIN or chain_t > 0.0) and _has_target():
		var hand := _hand_position()
		var end := to_local(target.global_position)
		if chain_t > 0.0:
			draw_line(hand, end, INK, 5.0, true)
			draw_dashed_line(hand, end, RED_BRIGHT, 3.0, 6.0, true)
			draw_circle(end, 8.0, RED_BRIGHT, false, 3.0, true)
		else:
			draw_dashed_line(hand, end, RED, 2.0, 8.0, true)
			CombatFx.warning_path(self, end + Vector2.UP * 54, end + Vector2.UP * 20, 1.0 - state_t / (CHAIN_TELEGRAPH * Difficulty.telegraph_scale))
	if puddle_tele > 0.0 or puddle_live > 0.0:
		var center := to_local(Vector2(puddle_x, FLOOR_Y - 6))
		if puddle_tele > 0.0:
			_draw_ellipse(center, PUDDLE_HALF_W, 7, Color(RED, 0.38))
			for side in [-1, 1]:
				CombatFx.warning_path(self, center + Vector2(side * PUDDLE_HALF_W, 0), center, 1.0 - puddle_tele / (PUDDLE_TELEGRAPH * Difficulty.telegraph_scale), 2)
		else:
			_draw_ellipse(center, PUDDLE_HALF_W, 10, RED_BRIGHT)
			_draw_ellipse(center, PUDDLE_HALF_W - 2, 8, INK)
			for i in 7:
				var k := fmod(_t * 1.6 + i * 0.37, 1.0)
				draw_circle(center + Vector2((i - 3) * 24, -k * 22), 4.0 - k * 3, Color(RED_BRIGHT, 1.0 - k))


func _draw_geyser(base: Vector2) -> void:
	var w := GEYSER_HALF_W
	if geyser_t <= 0.0:
		var k := 1.0 - state_t / (GEYSER_TELEGRAPH * Difficulty.telegraph_scale)
		draw_rect(Rect2(base - Vector2(w, GEYSER_HEIGHT), Vector2(2 * w, GEYSER_HEIGHT)), Color(RED, 0.06 + k * 0.1))
		for side in [-1, 1]:
			var edge := base + Vector2(side * w, 0)
			draw_dashed_line(edge, edge + Vector2.UP * GEYSER_HEIGHT, Color(RED, 0.75), 1.8, 10.0, true)
		_draw_ellipse(base, w, 7, RED)
		CombatFx.warning_path(self, base, base + Vector2.UP * (36.0 + 74.0 * k), k, 3)
		return
	var fade := clampf(geyser_t / GEYSER_TIME, 0, 1)
	var height := GEYSER_HEIGHT * sqrt(fade)
	_draw_ellipse(base, w, 7, Color(INK, fade))
	draw_texture_rect(GEYSER, Rect2(base.x-w,base.y-height,w*2,height), false, Color(1,1,1,fade))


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
		draw_circle(Vector2.ZERO, 19.0, Color("#f1e6d0") if hp > 0 else Color("#867768"))
		draw_arc(Vector2.ZERO, 20.0, 0.0, TAU, 28, INK, 2.0, true)
		if hp <= 0:
			draw_line(Vector2(-12, -12), Vector2(12, 12), INK, 4.0, true)
			draw_line(Vector2(12, -12), Vector2(-12, 12), INK, 4.0, true)
			return
		draw_arc(Vector2.ZERO, 16.0, 0.0, TAU, 24, col, 4.0, true)
		for i in 4:
			var a := float(i) * TAU / 4.0
			draw_line(Vector2.ZERO, Vector2(cos(a), sin(a)) * 15.0, col, 2.5, true)
		draw_circle(Vector2.ZERO, 4.0, INK)
