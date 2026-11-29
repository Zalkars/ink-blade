class_name Smudge
extends CharacterBody2D

## Помарка: летает рядом с игроком и стирает полку, на которую он собирается
## прыгнуть. Урона не наносит: её задача — сломать маршрут. Если игрок
## подходит слишком близко, Помарка отлетает. Полка возвращается через 4 с.

signal died(smudge: Smudge)
signal mark_blast(hits: int)

enum State { HOVER, CAST, FLEE }

const HOVER_AMPLITUDE := 12.0
const HOVER_DISTANCE := 190.0
const HOVER_HEIGHT := 118.0
const FLEE_RANGE := 150.0
const FLEE_TIME := 1.8
const CAST_TIME := 0.8
const ERASE_TIME := 4.0
const ERASE_COOLDOWN := 5.0
const TARGET_AHEAD := 110.0
const TARGET_UP := 90.0
const TARGET_RADIUS := 240.0
const KNOCKBACK := 240.0
const HURT_TIME := 0.14

const INK := Color("#17130f")
const RED := Color("#9c1f24")
const CREAM := Color("#f1e6d0")

var max_hp := 2
var speed := 110.0
var chase_range := 640.0
var cast_time := CAST_TIME
var touch_damage := 0
var marked_t := 0.0

var hp := 2
var target: Player
var dead := false
var anchor := Vector2.ZERO

var state := State.HOVER
var cast_t := 0.0
var flee_t := 0.0
var cooldown_t := 0.8
var hit_t := 0.0
var target_platform := -1
var target_pos := Vector2.ZERO

var _wob := 0.0
var _flee_dir := 1.0


## Заполняет параметры из карточки контента и применяет переопределения уровня.
func configure(def: EntityDef, overrides: Dictionary = {}) -> void:
	if def == null:
		return
	var st := def.stats
	if st != null:
		max_hp = maxi(1, st.max_hp)
		touch_damage = maxi(0, st.damage)
		speed = st.speed
		chase_range = st.aggression_radius
		cast_time = maxf(0.2, st.telegraph_time)
	for key in overrides:
		var field := String(key)
		if not def.allows_override(field):
			push_warning("smudge: поле %s не разрешено в карточке %s" % [field, def.id])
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
	hit_t = maxf(0.0, hit_t - delta)
	marked_t = maxf(0.0, marked_t - delta)
	cooldown_t = maxf(0.0, cooldown_t - delta)
	match state:
		State.HOVER:
			_hover(delta)
		State.CAST:
			_cast(delta)
		State.FLEE:
			_flee(delta)
	queue_redraw()


func _hover(delta: float) -> void:
	var desired := anchor + Vector2(0.0, sin(_wob * 2.2) * HOVER_AMPLITUDE)
	if _has_target():
		if global_position.distance_to(target.global_position) < FLEE_RANGE:
			_start_flee()
			return
		var side := signf(global_position.x - target.global_position.x)
		if is_zero_approx(side):
			side = 1.0
		desired.x = target.global_position.x + side * HOVER_DISTANCE
		desired.y = target.global_position.y - HOVER_HEIGHT + sin(_wob * 2.2) * HOVER_AMPLITUDE
		if cooldown_t <= 0.0:
			var index := _pick_platform()
			if index >= 0:
				target_platform = index
				_start_cast()
				return
	global_position = global_position.move_toward(desired, speed * delta)
	_clamp_to_level()


func _start_cast() -> void:
	var room := get_parent() as Level
	if room == null:
		return
	state = State.CAST
	cast_t = cast_time
	if target_platform < 0:
		target_platform = _pick_platform()
	if target_platform < 0:
		state = State.HOVER
		cooldown_t = 1.2
		return
	target_pos = room.platform_rect(target_platform).get_center()


func _cast(delta: float) -> void:
	cast_t -= delta
	if cast_t > 0.0:
		return
	var room := get_parent() as Level
	if room != null and room.erase_platform(target_platform, ERASE_TIME):
		CombatFx.burst(self, target_pos, Vector2.UP, RED, 18)
		InkFx.add_shake(3.0)
		state = State.FLEE
		flee_t = FLEE_TIME
		_flee_dir = signf(global_position.x - target.global_position.x) if _has_target() else 1.0
		if is_zero_approx(_flee_dir):
			_flee_dir = 1.0
		cooldown_t = ERASE_COOLDOWN
	else:
		state = State.HOVER
		cooldown_t = 1.5
	target_platform = -1
	target_pos = Vector2.ZERO


func _start_flee() -> void:
	state = State.FLEE
	flee_t = FLEE_TIME
	_flee_dir = signf(global_position.x - target.global_position.x)
	if is_zero_approx(_flee_dir):
		_flee_dir = 1.0


func _flee(delta: float) -> void:
	flee_t = maxf(0.0, flee_t - delta)
	global_position += Vector2(_flee_dir * speed * 1.7, -speed * 0.65) * delta
	_clamp_to_level()
	if flee_t <= 0.0:
		state = State.HOVER
		anchor = global_position


func _clamp_to_level() -> void:
	var room := get_parent() as Level
	if room == null:
		return
	var lo := room.bounds.position + Vector2(40.0, 40.0)
	var hi := room.bounds.end - Vector2(40.0, 40.0)
	global_position = Vector2(clampf(global_position.x, lo.x, hi.x), clampf(global_position.y, lo.y, hi.y))


func _has_target() -> bool:
	return target != null and is_instance_valid(target) and not target.dead


## Выбирает полку впереди и выше игрока: именно на неё он будет прыгать.
func _pick_platform() -> int:
	var room := get_parent() as Level
	if room == null or room.platform_count() < 2:
		return -1
	if not _has_target():
		return -1
	var point := target.global_position + Vector2(float(target.facing) * TARGET_AHEAD, -TARGET_UP)
	return room.nearest_platform(point, TARGET_RADIUS, target.global_position.y - 8.0)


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
	if state == State.CAST:
		state = State.HOVER
		cast_t = 0.0
		target_platform = -1
		cooldown_t = maxf(cooldown_t, 1.2)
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
	var flash := hit_t > 0.0 and int(hit_t * 50.0) % 2 == 0
	var fill := RED if flash else INK

	# Чернильный след за спиной.
	InkR.srand(int(anchor.x))
	for i in range(3):
		var ph := _wob * 2.6 + float(i) * 1.6
		var back := -14.0 - float(i) * 5.0
		InkR.line(back, 2.0 + sin(ph) * 4.0, back - 12.0, 7.0 + sin(ph + 0.9) * 6.0,
			2.2, InkR.rgba(23, 19, 15, 110), 0.7, 0.6)

	if state == State.CAST:
		_draw_cast()

	InkR.blob(0.0, 0.0, 15.0, fill, CREAM, 2.0, 1.0, 1.08, 12, 0.12)
	InkR.hatch(InkR.circle_pts(0.0, 0.0, 14.0, 12), 7.0, 0.09)

	var look := Vector2.ZERO
	if _has_target():
		look = to_local(target.global_position).normalized() * 2.6
	for side in [-1.0, 1.0]:
		InkR.blob(side * 5.5 + look.x, -2.0 + look.y, 4.2, CREAM, INK, 1.6, 1.0, 0.5, 9)
		InkR.blob(side * 5.5 + look.x * 1.4, -2.0 + look.y * 1.4, 1.7, INK, null, 1.0, 1.0, 0.4, 8, 0.1, false)

	if state == State.FLEE:
		for i in range(2):
			var y := -6.0 + float(i) * 12.0
			draw_line(Vector2(-_flee_dir * 20.0, y), Vector2(-_flee_dir * 34.0, y),
				Color(CREAM, 0.45), 1.5, true)

	if marked_t > 0.0:
		CombatMark.draw_slash(self, Vector2(-16.0, -14.0), Vector2(14.0, 10.0))
	_draw_pips()


func _draw_cast() -> void:
	var local := to_local(target_pos)
	var points := PackedVector2Array()
	for i in range(7):
		var k := float(i) / 6.0
		points.append(local * k + Vector2(0.0, sin(k * 17.0 + _wob * 18.0) * 5.0))
	draw_polyline(points, Color(RED, 0.55), 1.6, true)
	draw_arc(local, 22.0, 0.0, TAU, 24, Color(RED, 0.6), 1.6, true)
	draw_line(local + Vector2(-9.0, -9.0), local + Vector2(9.0, 9.0), Color(RED, 0.75), 2.0, true)
	draw_line(local + Vector2(9.0, -9.0), local + Vector2(-9.0, 9.0), Color(RED, 0.75), 2.0, true)


func _draw_pips() -> void:
	if hp >= max_hp or max_hp >= 90.0:
		return
	for i in range(int(max_hp)):
		var px := (float(i) - (max_hp - 1.0) / 2.0) * 9.0
		var py := -25.0
		if float(i) < hp:
			InkR.circle(px, py, 2.6, RED, null, 2.0, 0.7, 0.3, 6, false)
		else:
			InkR.circle(px, py, 2.2, null, INK, 1.0, 0.35, 0.3, 6)
