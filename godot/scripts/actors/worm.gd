class_name Worm
extends CharacterBody2D

## Строчный червь: засада. Ползёт под землёй, выбирает точку под игроком,
## поднимает пыль 0.6 с и выходит укусом. Под землёй неуязвим; на поверхности
## его можно ударить, в том числе сверху вниз. Укус не парируется — его надо
## переиграть движением.

signal died(worm: Worm)
signal mark_blast(hits: int)

enum State { BURIED, TELEGRAPH, EMERGE, SURFACE }

const BURROW_DELAY := 0.7
const EMERGE_TIME := 0.22
const SURFACE_TIME := 1.2
const BITE_AT := 0.45
const EMERGE_RADIUS := 34.0
const EMERGE_HEIGHT := 72.0
const BURROW_GAP := 72.0
const KNOCKBACK := 240.0
const HURT_TIME := 0.14

const INK := Color("#17130f")
const RED := Color("#9c1f24")
const RED_BRIGHT := Color("#c9353a")
const BONE := Color("#d9cdb8")
const CREAM := Color("#f1e6d0")
const INK_SOFT := Color("#4a3c2e")
const RED_DARK := Color("#651419")
const BODY := [
	Vector2(-11.0, 0.0), Vector2(-14.0, -13.0), Vector2(-10.0, -27.0),
	Vector2(0.0, -37.0), Vector2(10.0, -27.0), Vector2(14.0, -13.0),
	Vector2(11.0, 0.0), Vector2(0.0, 3.0),
]

var max_hp := 3
var speed := 165.0
var chase_range := 560.0
var emerge_time := 0.6
var touch_damage := 1
var parryable_melee := false
var marked_t := 0.0

var hp := 3
var target: Player
var dead := false

var state := State.BURIED
var state_t := BURROW_DELAY
var rise := 0.0
var emerge_pos := Vector2.ZERO
var hit_t := 0.0
var facing := 1

var _wob := 0.0
var _struck := false
var _burrow_t := 0.0
var _trail: Array[Vector2] = []
var _trail_t := 0.0
var _jaw := 0.0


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
		emerge_time = maxf(0.2, st.telegraph_time) if st.telegraph_time > 0.0 else 0.6
	for key in overrides:
		var field := String(key)
		if not def.allows_override(field):
			push_warning("worm: поле %s не разрешено в карточке %s" % [field, def.id])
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
	collision_layer = 0
	collision_mask = 9
	emerge_pos = global_position
	state_t = BURROW_DELAY


func _physics_process(delta: float) -> void:
	var par := get_parent()
	if par is Level and par.is_frozen():
		return
	if dead:
		return
	_wob += delta
	hit_t = maxf(0.0, hit_t - delta)
	marked_t = maxf(0.0, marked_t - delta)
	_burrow_t = maxf(0.0, _burrow_t - delta)
	_trail_t -= delta
	if _trail_t <= 0.0:
		_trail_t = 0.055
		if state == State.BURIED and _burrow_t <= 0.0:
			_trail.push_front(global_position)
			if _trail.size() > 7:
				_trail.pop_back()
	elif state != State.BURIED and state != State.TELEGRAPH:
		if not _trail.is_empty():
			_trail.pop_back()
	match state:
		State.BURIED:
			_buried(delta)
		State.TELEGRAPH:
			_telegraph(delta)
		State.EMERGE:
			_emerge(delta)
		State.SURFACE:
			_surface(delta)
	queue_redraw()


func _buried(delta: float) -> void:
	state_t = maxf(0.0, state_t - delta)
	if not _has_target():
		return
	var dx := target.global_position.x - global_position.x
	if absf(dx) > chase_range:
		return
	# Игрок на другом ярусе: червь остаётся под своим полом и ждёт.
	if absf(target.global_position.y - global_position.y) > BURROW_GAP:
		return
	var room := get_parent() as Level
	var nx := move_toward(global_position.x, target.global_position.x, speed * delta)
	if room != null:
		nx = clampf(nx, room.bounds.position.x + 18.0, room.bounds.end.x - 18.0)
	global_position.x = nx
	if state_t <= 0.0 and absf(target.global_position.x - global_position.x) <= EMERGE_RADIUS:
		_begin_telegraph()


func _begin_telegraph() -> void:
	if not _has_target():
		return
	state = State.TELEGRAPH
	state_t = emerge_time
	emerge_pos = Vector2(target.global_position.x, global_position.y)
	rise = 0.0
	_struck = false
	collision_layer = 0
	InkFx.dust(emerge_pos.x, emerge_pos.y + 20.0, 18, 0.0)
	CombatFx.floor_mark(self, emerge_pos + Vector2(0.0, 20.0), 1.0)
	InkFx.add_shake(1.0)
	queue_redraw()


func _telegraph(delta: float) -> void:
	state_t = maxf(0.0, state_t - delta)
	if state_t <= 0.0:
		_start_emerge()


func _start_emerge() -> void:
	state = State.EMERGE
	state_t = EMERGE_TIME
	rise = 0.0
	_jaw = 0.0
	global_position.x = emerge_pos.x
	collision_layer = 4
	InkFx.dust(global_position.x, global_position.y + 20.0, 24, 0.0)
	InkFx.ring(global_position.x, global_position.y + 20.0, 8.0, 46.0, RED, 0.28, 3.0)
	CombatFx.burst(self, emerge_pos + Vector2(0.0, -4.0), Vector2.UP, BONE, 16)
	SND.spawn()
	InkFx.add_shake(2.0)
	queue_redraw()


func _emerge(delta: float) -> void:
	state_t = maxf(0.0, state_t - delta)
	rise = 1.0 - state_t / EMERGE_TIME
	var p := clampf(1.0 - state_t / EMERGE_TIME, 0.0, 1.0)
	# The jaw opens on the way up and snaps shut right after the bite line.
	_jaw = clampf((p - 0.25) / 0.38, 0.0, 1.0) if p < 0.72 else clampf((1.0 - p) / 0.28, 0.0, 1.0)
	if not _struck and state_t <= EMERGE_TIME * BITE_AT:
		_bite()
	if state_t <= 0.0:
		state = State.SURFACE
		state_t = SURFACE_TIME
		rise = 1.0
		_jaw = 0.0
	queue_redraw()


func _bite() -> void:
	_struck = true
	if not _has_target():
		return
	var offset := target.global_position - global_position
	if absf(offset.x) > 0.5:
		facing = 1 if offset.x >= 0.0 else -1
	# The bite always splashes ink, hit or miss; the cue is the snap, not the number.
	CombatFx.burst(self, global_position + Vector2(float(facing) * 12.0, -8.0),
		Vector2(float(facing), -0.3), BONE, 10)
	InkFx.sparks(global_position.x + float(facing) * 12.0, global_position.y - 8.0,
		0.0 if facing > 0 else PI, 6, InkR.CREAM)
	if absf(offset.x) > EMERGE_RADIUS or absf(offset.y) > EMERGE_HEIGHT:
		return
	if touch_damage <= 0:
		return
	if parryable_melee and target.try_parry(&"melee", self):
		return
	var dir := signf(offset.x)
	if is_zero_approx(dir):
		dir = 1.0
	target.take_damage(touch_damage, dir)
	InkFx.add_shake(2.0)
	SND.hit(false)


func _surface(delta: float) -> void:
	state_t = maxf(0.0, state_t - delta)
	rise = 1.0
	if state_t <= 0.0:
		_burrow()


func _burrow() -> void:
	state = State.BURIED
	state_t = BURROW_DELAY
	rise = 0.0
	_burrow_t = 0.18
	_jaw = 0.0
	emerge_pos = global_position
	collision_layer = 0
	_trail.clear()
	InkFx.dust(global_position.x, global_position.y + 20.0, 16, 0.0)
	CombatFx.floor_mark(self, global_position + Vector2(0.0, 20.0), 0.8)
	queue_redraw()


## Пока червь под землёй или в пыли, его нельзя достать ударом.
func is_exposed() -> bool:
	return not dead and (state == State.SURFACE or (state == State.EMERGE and rise >= 0.5))


func on_parried(duration: float) -> void:
	if dead or state == State.BURIED or state == State.TELEGRAPH:
		return
	state = State.SURFACE
	state_t = maxf(duration, 0.3)
	rise = 1.0
	collision_layer = 4
	_struck = true
	queue_redraw()


## Ставит зачёркивание: следующий удар по врагу сильнее, смерть даёт взрыв.
func mark(duration := CombatMark.TIME) -> void:
	if dead:
		return
	marked_t = maxf(marked_t, duration)
	queue_redraw()


func hit(damage: int, from_dir: int, _knock: float = KNOCKBACK, raw := false, _heavy := false) -> void:
	if dead:
		return
	if not is_exposed():
		# A swing into the dust must read as a miss, not as a lost input.
		InkFx.dust(global_position.x, global_position.y + 20.0, 4, 0.0)
		InkFx.ring(global_position.x, global_position.y + 20.0, 3.0, 16.0,
			InkR.INK_SOFT, 0.18, 1.2)
		return
	var marked := marked_t > 0.0
	if marked and not raw:
		marked_t = 0.0
		damage = CombatMark.boosted(damage)
	hp -= damage
	InkFx.text_fx(global_position.x, global_position.y - 32, "-%d" % damage, 20, InkR.RED, false)
	InkFx.ink_burst(global_position.x, global_position.y, 9, 150,
		[InkR.INK, InkR.RED], 4, false, null, 0, 0, 1000, global_position.y + 25)
	hit_t = HURT_TIME
	if state == State.EMERGE:
		state = State.SURFACE
		state_t = SURFACE_TIME
		rise = 1.0
		_struck = true
	if hp <= 0:
		InkFx.ink_burst(global_position.x, global_position.y, 22, 260, null, 6, true,
			null, 0, 0, 1000, global_position.y + 25)
		dead = true
		if marked or marked_t > 0.0:
			var hits := CombatMark.blast(self)
			if hits > 0:
				mark_blast.emit(hits)
		died.emit(self)
		queue_free()


func _has_target() -> bool:
	return target != null and is_instance_valid(target) and not target.dead


func _draw() -> void:
	# The chapter spans 14,080 px; distant actors need no ink draw commands.
	if not get_viewport_rect().grow(120.0).has_point(get_global_transform_with_canvas().origin):
		return
	InkR.init_static()
	InkR.set_canvas(self)
	InkR.begin_frame(_wob)
	if state == State.SURFACE:
		_jaw = 0.0
	if state == State.BURIED:
		_draw_dust(0.0, 0.55)
		if _burrow_t > 0.0:
			rise = clampf(_burrow_t / 0.18, 0.0, 1.0)
			InkR.ellipse_shadow(0, 20, 24, 5, 0.18)
			_draw_body()
	elif state == State.TELEGRAPH:
		_draw_dust(emerge_pos.x - global_position.x, 1.0)
	else:
		InkR.ellipse_shadow(0, 20, 24, 5, 0.2)
		_draw_body()
		if marked_t > 0.0:
			CombatMark.draw_slash(self, Vector2(-14, -34), Vector2(14, 12))
		_draw_pips()


func _draw_dust(dx: float, strength: float) -> void:
	var pulse := 0.5 + 0.5 * sin(_wob * 10.0)
	# Fading footprints follow the burrower, so a moving ambush stays readable.
	if strength < 0.8:
		for i in range(_trail.size()):
			var rel := _trail[i] - global_position
			var k := 1.0 - float(i) / float(maxi(1, _trail.size()))
			InkR.ellipse_shadow(rel.x, 20.0, 8.0 + 5.0 * k, 2.6, 0.06 * k)
			InkR.circle(rel.x + sin(_wob * 5.0 + float(i)) * 3.0, 18.0 - float(i) * 1.5,
				1.8 * k, INK_SOFT, null, 1.0, 0.28 * k, 0.4, 6, false)
	# The mound itself: a bulge in the paper, not just a shadow.
	var bulge := 24.0 + 6.0 * pulse + 6.0 * strength
	InkR.ellipse_shadow(dx, 21.0, bulge, 5.5 + strength * 2.0, 0.16 + 0.08 * strength)
	InkR.arc(dx, 21.0, bulge * 0.75, PI + 0.18, TAU - 0.18, 2.0, INK, 0.32 + 0.2 * strength, 0.9)
	for i in 5:
		var a := _wob * 4.0 + float(i) * TAU / 5.0
		var r := 10.0 + 11.0 * pulse + 4.0 * strength
		var px := dx + cos(a) * r
		var py := 19.0 + sin(a) * 3.5 - (2.0 + 6.0 * strength) * pulse
		InkR.circle(px, py, 1.8 + 1.2 * strength, BONE, null, 1.0, 0.4 + 0.3 * strength, 0.4, 6, false)
	# Rising motes mark the warning phase; a flat line would read as decoration.
	if strength > 0.8:
		for i in 5:
			var t := fmod(_wob * 1.8 + float(i) * 0.21, 1.0)
			var px := dx + sin(float(i) * 2.4 + _wob) * (8.0 + t * 9.0)
			var py := 18.0 - t * (20.0 + float(i) * 3.0)
			InkR.line(px, py, px + 1.5, py - 4.0, 1.6 - t, INK_SOFT, (1.0 - t) * 0.55, 0.5)
	InkR.line(dx - bulge * 0.8, 21.0, dx + bulge * 0.8, 21.0, 1.6, INK, 0.35, 0.8)
	# The red ring belongs to the warning only; a buried worm stays a low mound.
	# Otherwise the player cannot tell "travelling" from "about to strike".
	if strength > 0.8:
		for i in 6:
			var a0 := _wob * 2.0 + float(i) * TAU / 6.0
			InkR.arc(dx, 21.0, 16.0 + 18.0 * pulse * strength, a0, a0 + 0.62,
				2.2, RED, 0.3 + 0.4 * strength, 0.5)
		InkR.fill_circle_color(dx, 21.0, 5.0 + 4.0 * strength * pulse, RED, 0.10 + 0.10 * strength)
	else:
		# A single ember hints at the buried body without promising an attack.
		InkR.arc(dx, 21.0, bulge * 0.55, PI + 0.55, TAU - 0.55, 1.2, RED, 0.10, 0.4)


func _draw_body() -> void:
	var lift := (1.0 - rise) * 42.0
	var flash := hit_t > 0.0 and int(hit_t * 50.0) % 2 == 0
	var fill := RED if flash else INK
	var f := float(facing)
	InkR.save()
	InkR.t_translate(0, 20.0 + lift)
	# Loose ink skirt where the body leaves the paper.
	InkR.ellipse_shadow(0, 2.0, 17.0, 5.0, 0.10)
	InkR.fill_poly(BODY, fill, 1.0, 0.95)
	InkR.poly(BODY, 2.0, BONE, 0.8, 0.7, true)
	# Curved segment bands read as a worm, where straight bars read as a fish skeleton.
	for i in 3:
		var y := -8.0 - float(i) * 8.0
		InkR.arc(0.0, y, 8.0 + float(i) * 0.8, PI + 0.38, TAU - 0.38,
			1.3, BONE, 0.42, 0.4)
	# Small dorsal bristles give the silhouette a direction without fish fins.
	for i in 3:
		var y := -13.0 - float(i) * 6.0
		InkR.line(f * 5.0, y, f * 8.0, y - 2.4, 1.2, BONE, 0.45, 0.3)
	InkR.save()
	InkR.t_translate(f * (1.5 + 2.2 * _jaw), -0.6 * _jaw)
	InkR.circle(0, -41, 9.0, fill, BONE, 1.8, 1.0, 0.3, 10)
	InkR.circle(-3.6, -43.0, 1.9, BONE, null, 1.0, 0.95, 0.3, 6, false)
	InkR.circle(3.6, -43.0, 1.9, BONE, null, 1.0, 0.95, 0.3, 6, false)
	InkR.circle(-3.6, -43.0, 0.7, INK, null, 1.0, 0.9, 0.2, 6, false)
	InkR.circle(3.6, -43.0, 0.7, INK, null, 1.0, 0.9, 0.2, 6, false)
	if _jaw > 0.05:
		# A compact side maw: red throat, two fangs, readable at gameplay distance.
		var open := _jaw
		var maw := [
			Vector2(f * 4.0, -39.0), Vector2(f * 13.0, -38.0 - open * 1.5),
			Vector2(f * 14.0, -36.0), Vector2(f * 11.0, -33.5 + open * 0.5),
			Vector2(f * 4.0, -34.0),
		]
		InkR.fill_poly(maw, RED_DARK, 0.96, 0.5)
		InkR.poly(maw, 1.4, INK, 0.9, 0.4, true)
		InkR.poly([Vector2(f * 8.5, -38.5), Vector2(f * 10.2, -36.2), Vector2(f * 8.6, -36.2)],
			0.8, CREAM, 0.95, 0.1)
		InkR.poly([Vector2(f * 7.8, -34.2), Vector2(f * 9.6, -36.0), Vector2(f * 7.8, -35.6)],
			0.8, CREAM, 0.9, 0.1)
		InkR.line(f * 5.0, -36.5, f * 9.0, -35.8, 1.2, RED_BRIGHT, 0.7, 0.3)
	else:
		InkR.line(f * 5.0, -35.6, f * 11.0, -35.2, 1.6, RED, 0.9, 0.3)
		InkR.line(f * 6.0, -36.4, f * 10.0, -36.0, 0.7, INK, 0.6, 0.2)
	InkR.restore()
	InkR.restore()


func _draw_pips() -> void:
	if hp >= max_hp or max_hp >= 20:
		return
	var lift := (1.0 - rise) * 42.0
	for i in range(max_hp):
		var px := (float(i) - (max_hp - 1.0) / 2.0) * 9.0
		var py := -52.0 + lift
		if float(i) < hp:
			InkR.circle(px, py, 2.6, RED, null, 2.0, 0.7, 0.3, 6, false)
		else:
			InkR.circle(px, py, 2.2, null, INK, 1.0, 0.35, 0.3, 6)
