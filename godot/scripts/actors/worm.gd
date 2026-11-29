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
const BONE := Color("#d9cdb8")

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

var _wob := 0.0
var _struck := false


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
	global_position.x = emerge_pos.x
	collision_layer = 4
	InkFx.dust(global_position.x, global_position.y + 20.0, 24, 0.0)
	CombatFx.burst(self, emerge_pos + Vector2(0.0, -4.0), Vector2.UP, BONE, 16)
	SND.spawn()
	InkFx.add_shake(2.0)
	queue_redraw()


func _emerge(delta: float) -> void:
	state_t = maxf(0.0, state_t - delta)
	rise = 1.0 - state_t / EMERGE_TIME
	if not _struck and state_t <= EMERGE_TIME * BITE_AT:
		_bite()
	if state_t <= 0.0:
		state = State.SURFACE
		state_t = SURFACE_TIME
		rise = 1.0
	queue_redraw()


func _bite() -> void:
	_struck = true
	if not _has_target():
		return
	var offset := target.global_position - global_position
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
	emerge_pos = global_position
	collision_layer = 0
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
	if dead or not is_exposed():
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
	if state == State.BURIED:
		_draw_dust(0.0, 0.55)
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
	InkR.ellipse_shadow(dx, 20.0, 24.0 + 4.0 * pulse, 5.0, 0.16 + 0.08 * strength)
	for i in 5:
		var a := _wob * 4.0 + float(i) * TAU / 5.0
		var r := 10.0 + 10.0 * pulse
		var px := dx + cos(a) * r
		var py := 20.0 + sin(a) * 3.5 - 2.0 * pulse
		InkR.circle(px, py, 2.4, BONE, null, 1.0, 0.55, 0.4, 6, false)
	InkR.line(dx - 18.0, 20.0, dx + 18.0, 20.0, 1.8, INK, 0.4, 0.8)
	InkR.arc(dx, 20.0, 10.0 + 18.0 * pulse, PI + 0.25, TAU - 0.25,
		2.0, RED, 0.35 + 0.25 * strength, 0.6)


func _draw_body() -> void:
	var lift := (1.0 - rise) * 42.0
	var flash := hit_t > 0.0 and int(hit_t * 50.0) % 2 == 0
	var fill := RED if flash else INK
	InkR.save()
	InkR.t_translate(0, 20.0 + lift)
	var body := [
		Vector2(-12, 0), Vector2(-14, -12), Vector2(-9, -26),
		Vector2(0, -36), Vector2(9, -26), Vector2(14, -12),
		Vector2(12, 0),
	]
	InkR.fill_poly(body, fill, 1.0, 0.95)
	InkR.poly(body, 2.4, BONE, 0.9, 0.7, true)
	for i in 3:
		var y := -8.0 - float(i) * 9.0
		InkR.line(-8.0 + float(i) * 2.0, y, 8.0 - float(i) * 2.0, y - 1.0,
			1.4, BONE, 0.6, 0.5)
	InkR.circle(0, -38, 8.0, fill, BONE, 2.0, 1.0, 0.3, 10)
	InkR.circle(-4.0, -40, 1.8, BONE, null, 1.0, 0.9, 0.3, 6, false)
	InkR.circle(4.0, -40, 1.8, BONE, null, 1.0, 0.9, 0.3, 6, false)
	InkR.circle(0, -34, 2.2, RED, null, 1.0, 0.9, 0.3, 6, false)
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
