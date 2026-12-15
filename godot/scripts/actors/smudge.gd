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
const RED_BRIGHT := Color("#c9353a")
const PAPER := Color("#efe4cc")
const PAPER_LIGHT := Color("#f7efdd")
const BLUE := Color("#3f6f8f")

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
var _vel := Vector2.ZERO
var _last_pos := Vector2.ZERO
var _erase_t := 0.0
var _erased_rect := Rect2()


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
	_last_pos = global_position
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
	_erase_t = maxf(0.0, _erase_t - delta)
	var before := global_position
	match state:
		State.HOVER:
			_hover(delta)
		State.CAST:
			_cast(delta)
		State.FLEE:
			_flee(delta)
	_vel = (global_position - before) / maxf(delta, 0.001)
	_last_pos = global_position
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
		var rect := room.platform_rect(target_platform)
		_erased_rect = rect
		_erase_t = 0.38
		for i in 6:
			var k := float(i) / 5.0
			var point := Vector2(lerpf(rect.position.x, rect.end.x, k), rect.get_center().y)
			CombatFx.burst(self, point, Vector2.UP, PAPER_LIGHT, 4)
			InkFx.ink_burst(point.x, point.y, 3, 90.0, [PAPER, PAPER_LIGHT, CREAM], 3.0,
				false, null, 0.0, -30.0, 420.0, rect.get_center().y + 40.0)
		InkFx.sparks(target_pos.x, target_pos.y, -PI * 0.5, 9, PAPER_LIGHT)
		InkFx.ring(target_pos.x, target_pos.y, 6.0, 54.0, RED, 0.32, 3.0)
		InkFx.add_shake(3.0)
		SND.deflect()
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

	var speed := clampf(_vel.length() / 240.0, 0.0, 1.0)

	# Чернильный след за спиной появляется только в реальном движении.
	InkR.srand(int(anchor.x) + int(_wob * 8.0))
	if _vel.length() > 8.0:
		var trail_dir := -_vel.normalized()
		for i in range(3):
			var ph := _wob * 2.6 + float(i) * 1.6
			var along := 14.0 + float(i) * 5.0
			var base := trail_dir * along + trail_dir.orthogonal() * sin(ph) * 4.0
			var tip := base + trail_dir * (9.0 + 5.0 * speed) + trail_dir.orthogonal() * sin(ph + 0.9) * 4.0
			InkR.line(base.x, base.y, tip.x, tip.y, 2.2 - float(i) * 0.35,
				InkR.rgba(23, 19, 15, 110), 0.7 - float(i) * 0.12, 0.6)

	if state == State.CAST:
		_draw_cast()
	if _erase_t > 0.0:
		_draw_erase_ghost()

	InkR.save()
	# Lean into the flight and squash along it, like a wet drop in motion.
	var tilt := clampf(_vel.x * 0.045, -12.0, 12.0)
	InkR.t_rotate_deg(tilt)
	InkR.t_scale(1.0 + 0.12 * speed, 1.0 - 0.07 * speed)
	InkR.blob(0.0, 0.0, 15.5, fill, CREAM, 2.0, 1.0, 0.95, 18, 0.07)
	# Влажный блик по верхнему краю и две капли снизу: клякса, а не камень.
	InkR.poly([Vector2(-10.0, -6.0), Vector2(-6.0, -11.0), Vector2(-1.0, -13.0)],
		1.5, CREAM, 0.32, 0.4)
	InkR.fill_poly([Vector2(-8.0, 13.0), Vector2(-6.6, 19.0), Vector2(-5.0, 13.0)],
		INK, 0.95, 0.4)
	InkR.fill_poly([Vector2(4.0, 14.0), Vector2(5.4, 18.0), Vector2(6.8, 14.0)],
		INK, 0.95, 0.4)

	# Ластик — отдельный синий инструмент в «руке», а не синяя манишка.
	InkR.line(8.0, 3.0, 14.0, 5.0, 2.4, INK, 0.95, 0.3)
	InkR.save()
	InkR.t_translate(14.0, 5.0)
	InkR.t_rotate_deg(20.0)
	InkR.line(-0.8, -9.0, 0.6, -4.8, 2.8, INK, 1.0, 0.3)
	InkR.rect(-6.0, -4.4, 12.0, 8.4, Color(BLUE, 0.90), INK, 1.3, 1.0, 0.35)
	InkR.fill_poly([
		Vector2(-6.0, 1.2), Vector2(6.0, 1.2), Vector2(6.0, 4.0), Vector2(-6.0, 4.0),
	], CREAM, 0.92, 0.2)
	InkR.line(-4.0, 2.5, 3.0, 2.5, 0.7, RED, 0.75, 0.2)
	InkR.line(-4.2, -1.8, 2.0, -1.8, 0.6, PAPER_LIGHT, 0.45, 0.2)
	InkR.restore()

	var look := Vector2.ZERO
	if _has_target():
		look = to_local(target.global_position).normalized() * 2.6
	if state == State.CAST:
		# Narrow, focused eyes while the eraser is aimed.
		for side in [-1.0, 1.0]:
			var ex: float = side * 5.5 + look.x
			var ey: float = -2.0 + look.y
			InkR.line(ex - 3.0, ey - 0.4, ex + 3.0, ey + 0.4, 2.2, CREAM, 0.95, 0.3)
			InkR.line(ex - 1.1, ey - 0.2, ex + 1.1, ey + 0.2, 1.2, RED_BRIGHT, 0.9, 0.2)
	else:
		for side in [-1.0, 1.0]:
			InkR.blob(side * 5.5 + look.x, -2.0 + look.y, 4.2, CREAM, INK, 1.4, 1.0, 0.25, 14)
			InkR.blob(side * 5.5 + look.x * 1.4, -2.0 + look.y * 1.4, 1.7, INK, null, 1.0, 1.0, 0.25, 10, 0.1, false)
			InkR.blob(side * 5.5 + look.x * 1.4 - 0.5, -2.0 + look.y * 1.4 - 0.7, 0.6, CREAM, null, 1.0, 0.85, 0.1, 8, 0.1, false)
		# Озорные брови: клякса, а не просто два глаза в темноте.
		InkR.line(-8.0, -7.6, -3.4, -6.6, 0.9, CREAM, 0.55, 0.2)
		InkR.line(8.0, -7.6, 3.4, -6.6, 0.9, CREAM, 0.55, 0.2)
		if state == State.FLEE:
			InkR.line(-9.0, -9.0, -5.5, -10.6, 1.1, CREAM, 0.6, 0.2)
			InkR.line(9.0, -9.0, 5.5, -10.6, 1.1, CREAM, 0.6, 0.2)
	InkR.restore()

	if state == State.FLEE:
		var flee_dir := -_flee_dir
		for i in range(3):
			var y := -8.0 + float(i) * 8.0
			var start := Vector2(flee_dir * 19.0, y)
			var tail := Vector2(flee_dir * (33.0 + float(i) * 5.0), y - 5.0 - float(i) * 1.5)
			InkR.line(start.x, start.y, tail.x, tail.y,
				2.4 - float(i) * 0.3, BLUE, 0.52 - float(i) * 0.08, 0.5)
			InkR.line(start.x, start.y - 0.5, tail.x, tail.y - 0.5,
				0.8, PAPER_LIGHT, 0.40 - float(i) * 0.06, 0.2)

	if marked_t > 0.0:
		CombatMark.draw_slash(self, Vector2(-16.0, -14.0), Vector2(14.0, 10.0))
	_draw_pips()


func _draw_erase_ghost() -> void:
	# A pale eraser swipe survives the disappearing shelf for a third of a second.
	var alpha := _erase_t / 0.38
	var local := Rect2(to_local(_erased_rect.position), _erased_rect.size)
	draw_rect(local, Color(PAPER_LIGHT, 0.22 * alpha), true)
	var prog := 1.0 - alpha
	var sweep_x := lerpf(local.position.x, local.end.x, prog)
	draw_line(Vector2(sweep_x, local.position.y), Vector2(sweep_x, local.end.y),
		Color(PAPER_LIGHT, 0.75 * alpha), 3.0, true)
	for i in 3:
		var x := lerpf(local.position.x, local.end.x, float(i + 1) / 4.0)
		draw_line(Vector2(x - 8.0, local.get_center().y - 5.0),
			Vector2(x + 8.0, local.get_center().y + 5.0), Color(RED, 0.4 * alpha), 1.4, true)


func _draw_cast() -> void:
	var local := to_local(target_pos)
	var points := PackedVector2Array()
	var hand := Vector2(14.0, 5.0)
	for i in range(9):
		var k := float(i) / 8.0
		var p := hand.lerp(local, k)
		p += Vector2(0.0, sin(k * 17.0 + _wob * 18.0) * 5.0)
		points.append(p)
	draw_polyline(points, Color(RED, 0.50), 2.0, true)
	draw_polyline(points, Color(PAPER_LIGHT, 0.45), 0.8, true)
	# The eraser band itself: an ivory wash over the doomed shelf and a moving wipe.
	var room := get_parent() as Level
	if room != null and target_platform >= 0:
		var rect := room.platform_rect(target_platform)
		var band := Rect2(to_local(rect.position), rect.size)
		draw_rect(band, Color(PAPER_LIGHT, 0.26), true)
		var prog := clampf(1.0 - cast_t / maxf(cast_time, 0.01), 0.0, 1.0)
		var wipe := lerpf(band.position.x, band.end.x, prog)
		draw_line(Vector2(wipe, band.position.y), Vector2(wipe, band.end.y),
			Color(PAPER_LIGHT, 0.9), 3.2, true)
		draw_line(Vector2(band.position.x, band.position.y + 2.0),
			Vector2(band.end.x, band.end.y - 2.0), Color(RED, 0.35 + prog * 0.2), 1.4, true)
	# Reticle: a compact segmented ring, crosshair and a pulsing red core.
	var pulse := 12.0 + sin(_wob * 9.0) * 1.8
	for i in 4:
		var a0 := _wob * 2.2 + float(i) * TAU / 4.0
		draw_arc(local, pulse, a0, a0 + 0.85, 8, Color(RED, 0.6), 1.5, true)
	draw_line(local + Vector2(-5.5, -5.5), local + Vector2(5.5, 5.5), Color(RED, 0.72), 1.5, true)
	draw_line(local + Vector2(5.5, -5.5), local + Vector2(-5.5, 5.5), Color(RED, 0.72), 1.5, true)
	draw_circle(local, 2.4, Color(RED_BRIGHT, 0.75))


func _draw_pips() -> void:
	if hp >= max_hp or max_hp >= 20:
		return
	var gap := 7.0
	var first := -(max_hp - 1.0) * 0.5 * gap
	var py := -24.0
	if max_hp > 1:
		InkR.line(first, py, first + (max_hp - 1.0) * gap, py,
			0.8, INK, 0.35, 0.4)
	for i in range(int(max_hp)):
		var px := first + float(i) * gap
		if float(i) < hp:
			InkR.circle(px, py, 2.1, RED, INK, 0.7, 0.7, 0.25, 14)
		else:
			InkR.circle(px, py, 1.8, null, INK, 0.8, 0.32, 0.25, 14)
