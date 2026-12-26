class_name Player
extends CharacterBody2D

## Игрок новой основы. CharacterBody2D + один таймлайн в _physics_process.
## Цифры по docs/baseline/2026-10-28/feel.md:
##   фиксированная высота прыжка, замедленное падение, удлинённый рывок, небольшой кулдаун атаки,
##   плюс 0.2-возвраты: hitstop, i-frames рывка (0.19 с) и проваливание сквозь one-way.

signal hp_changed(hp: int, max_hp: int)
signal died
signal weapon_changed(name: String)
## Игрок удерживает лечение, но заряды на этом привале закончились.
signal heal_denied
signal heal_charges_changed(charges: int)

## Базовое здоровье. Фактический предел живёт в max_hp: его поднимают
## осколки сердец из постоянной прогрессии.
const MAX_HP := 5
const DOUBLE_JUMP := &"ability.double_jump"

const RUN_SPEED := 300.0
const ACC_GROUND := 3300.0
const DEC_GROUND := 3900.0
const ACC_AIR := 2200.0
const DEC_AIR := 1050.0

const GRAVITY := 1900.0
const MAX_FALL := 950.0
const JUMP_VELOCITY := 735.0
## Второй прыжок чуть слабее первого: из апекса даёт +125 px, итого ~265 px.
const AIR_JUMP_VELOCITY := 690.0
const COYOTE_TIME := 0.10
const JUMP_BUFFER := 0.13

const DASH_SPEED := 980.0
const DASH_TIME := 0.15
const DASH_COOLDOWN := 0.34
const INK_DASH := &"ability.ink_dash"
const DASH_IFRAMES := 0.19
# Буфер нажатий атаки и рывка (как в Dead Cells): нажатие чуть раньше
# окончания восстановления не теряется, особенно на сенсорном экране.
const INPUT_BUFFER := 0.12
const HEAVY_HOLD := 0.18
const PARRY_WINDOW := 0.14
const PARRY_STUN := 0.5
const INK_PARRY := 20.0

const ATTACK_TIME := 0.18
const ATTACK_COOLDOWN := 0.08
const ATTACK_DAMAGE := 1
const ATTACK_REACH := Vector2(52, 44)

const HURT_INVULN := 0.9
const HURT_KNOCKBACK := Vector2(320.0, -260.0)

## Вода: в ней тело медленнее, прыжок ниже, раз в 1,2 с теряется сердце (но не последнее).
const WATER_SPEED := 0.8
const WATER_JUMP := 0.85
const WATER_TICK := 1.2
const WATER_TINT := Color("#6f9fa3")

const INK := Color("#17130f")
const RED := Color("#9c1f24")
const BONE := Color("#d9cdb8")

# Слой столкновений врагов: по нему бьёт атака игрока.
const ENEMY_LAYER := 4
const SOLID_MASK := 1
const ONE_WAY_MASK := 8
const GROUND_MASK := SOLID_MASK | ONE_WAY_MASK

# (windup, active, recover, reach, dmg, knock)
const BLADE_ATTACKS := [
	null,
	[0.05, 0.10, 0.10, 66.0, 1.0, 280.0],
	[0.045, 0.10, 0.11, 70.0, 1.0, 320.0],
	[0.07, 0.12, 0.16, 78.0, 2.0, 420.0],
]

var hp := MAX_HP
var max_hp := MAX_HP
## Сколько раз можно лечиться до следующего привала (чекпоинт, новая комната).
var heal_charges := 1
var facing := 1
var dead := false

var dash_t := 0.0
var dash_cd := 0.0
var dash_dir := 1.0
var air_dash := true

var coyote := 0.0
var air_jump_ready := false
var jump_buf := 0.0
var attack_buf := 0.0
var dash_buf := 0.0
var _dash_hint := 0.0
var drop_t := 0.0
var iframes := 0.0
var hurt_t := 0.0
var parry_t := 0.0
var parry_window := PARRY_WINDOW
var attack_t := 0.0
var attack_cd := 0.0
var attack_windup := 0.0
var attack_total := ATTACK_TIME
var _struck := false
var _water_t := WATER_TICK
const HEAL_TIME := 0.8
const HEAL_COST := 50.0
const INK_HIT := 7.0
const INK_HIT_HEAVY := 12.0
const INK_KILL := 10.0
const INK_PROJECTILE := 5.0
const INK_DAMAGE := 20.0
var ink := 0.0
var max_ink := 100.0
var healing := false
var heal_t := 0.0
var heal_flash := 0.0
var attack_dir := "fwd"
var swing_active := 0.1
var swing_recover := 0.1
var swing_windup := 0.05
var swing_reach := Vector2(66, 58)
var swing_damage := 1
var swing_knock := 280.0
var swing_heavy := false
var heavy_hold := 0.0
var heavy_ready := false
var _attack_down := false
var _attack_resolved := false
var _queued_heavy := false
var _hit_targets := {}
var combo_time := 0.0
var _dust_time := 0.0
var attack_step := 0
var attack_facing := 1

var weapons: Array = []
var weapon_index := 0
var weapon: WeaponDef

var _visual = preload("res://scripts/visuals/player_visual.gd").new(null, -14.0, -23.0)
var _visual_pos := Vector2.INF
var _wob := 0.0
var _spawn := Vector2.ZERO
var _weapon_id_source: WeaponDef
var _weapon_id_text := ""
var _debug_flying := false


func _ready() -> void:
	add_to_group(&"player")
	_spawn = global_position
	collision_mask = GROUND_MASK
	var full := hp >= max_hp
	max_hp = PGS.max_hp()
	if full:
		hp = max_hp
	hp = clampi(hp, 0, max_hp)
	max_ink = float(PGS.max_ink())
	heal_charges = Difficulty.heal_charges
	parry_window = Difficulty.parry_window
	ink = clampf(ink, 0.0, max_ink)
	# На старте открыт только клинок: кисть выдаёт Переписчик.
	var all := WDB.all()
	if not all.is_empty():
		unlock_weapon(String(all[0].id), false)
	hp_changed.emit(hp, max_hp)
	spawn_effect()


## Подхватывает пределы из постоянной прогрессии после находки осколка или
## сосуда. Новое сердце сразу заполняется: награда должна ощущаться.
func refresh_capacity(refill := true) -> void:
	var old_hp := max_hp
	max_hp = PGS.max_hp()
	max_ink = float(PGS.max_ink())
	if refill and max_hp > old_hp:
		hp = max_hp
	hp = clampi(hp, 0 if dead else 1, max_hp)
	ink = clampf(ink, 0.0, max_ink)
	hp_changed.emit(hp, max_hp)


## Привал: чекпоинт или новая комната возвращают заряды лечения.
func rest() -> void:
	heal_charges = Difficulty.heal_charges
	heal_charges_changed.emit(heal_charges)


func can_start_heal() -> bool:
	return hp < max_hp and ink >= HEAL_COST and heal_charges > 0


func _flow() -> Node:
	var cur := get_parent()
	while cur != null:
		if cur.has_method("freeze"):
			return cur
		cur = cur.get_parent()
	return null


## Открывает оружие по карточке. Возвращает false, если карточки нет
## или оружие уже открыто — тогда HUD не показывает ложную награду.
func unlock_weapon(id: String, equip := true) -> bool:
	var def := WDB.get_weapon(StringName(id))
	if def == null:
		push_warning("player: нет карточки оружия " + id)
		return false
	for w in weapons:
		if String(w.id) == id:
			return false
	weapons.append(def)
	weapons.sort_custom(func(a: WeaponDef, b: WeaponDef) -> bool:
		return a.order < b.order
	)
	if equip or weapon == null:
		_equip(weapons.find(def))
	return true


func has_weapon(id: String) -> bool:
	for w in weapons:
		if String(w.id) == id:
			return true
	return false


func weapon_ids() -> Array[String]:
	var out: Array[String] = []
	for w in weapons:
		out.append(String(w.id))
	return out


func current_weapon_id() -> String:
	return String(weapon.id) if weapon != null else ""


## Восстанавливает открытый набор из сохранения и берёт прежнее оружие.
func restore_weapons(ids: Array, current: String = "") -> void:
	for id in ids:
		unlock_weapon(String(id), false)
	if not current.is_empty() and equip_weapon(current):
		return
	if not weapons.is_empty():
		_equip(0)


func equip_weapon(id: String) -> bool:
	for i in weapons.size():
		if String(weapons[i].id) == id:
			_equip(i)
			return true
	return false


## Берёт оружие по порядку карточек. Если каталог пуст, остаётся встроенный клинок.
func _equip(index: int) -> void:
	if weapons.is_empty():
		return
	weapon_index = wrapi(index, 0, weapons.size())
	weapon = weapons[weapon_index]
	parry_t = 0.0
	attack_t = 0.0
	attack_windup = 0.0
	# Switching cancels the swing, but retains its recovery time.
	_struck = false
	swing_heavy = false
	heavy_hold = 0.0
	heavy_ready = false
	_attack_down = false
	_attack_resolved = false
	_queued_heavy = false
	attack_buf = 0.0
	weapon_changed.emit(weapon_name())


func next_weapon() -> void:
	if weapons.size() < 2:
		return
	_equip(weapon_index + 1)


func weapon_name() -> String:
	if weapon == null:
		return ""
	return L10N.t(weapon.display_name_key)


func _on_one_way_only() -> bool:
	if not is_on_floor():
		return false
	var found_one_way := false
	for i in get_slide_collision_count():
		var col := get_slide_collision(i)
		if col.get_normal().y >= -0.5:
			continue
		var layer := PhysicsServer2D.body_get_collision_layer(col.get_collider_rid())
		if (layer & SOLID_MASK) != 0:
			return false
		if (layer & ONE_WAY_MASK) != 0:
			found_one_way = true
	return found_one_way


## Вниз + прыжок на односторонней платформе: игрок проваливается сквозь неё.
func try_drop_through() -> bool:
	if not _on_one_way_only():
		return false
	drop_t = 0.22
	collision_mask = SOLID_MASK
	global_position.y += 3.0
	coyote = 0.0
	jump_buf = 0.0
	InkFx.dust(global_position.x, global_position.y + 23.0, 4, 0.0)
	return true


func _physics_process(delta: float) -> void:
	var par := get_parent()
	if par is Level and par.is_frozen():
		return
	_wob += delta
	combo_time = maxf(0.0, combo_time - delta)
	_dust_time -= delta
	heal_flash = maxf(0.0, heal_flash - delta)
	dash_cd = maxf(0.0, dash_cd - delta)
	iframes = maxf(0.0, iframes - delta)
	hurt_t = maxf(0.0, hurt_t - delta)
	parry_t = maxf(0.0, parry_t - delta)
	attack_t = maxf(0.0, attack_t - delta)
	attack_windup = maxf(0.0, attack_windup - delta)
	attack_cd = maxf(0.0, attack_cd - delta)
	if drop_t > 0.0:
		drop_t = maxf(0.0, drop_t - delta)
		if drop_t <= 0.0:
			collision_mask = GROUND_MASK
	if attack_t > 0.0 and attack_windup <= 0.0:
		_strike()
		_struck = true

	if dead:
		_apply_gravity(delta)
		velocity.x = move_toward(velocity.x, 0.0, DEC_GROUND * delta)
		move_and_slide()
		queue_redraw()
		return

	var flow := _flow()
	if flow != null and flow.debug_rules.flight:
		_debug_flying = true
		dash_t = 0.0
		var flight_input := Vector2(CTL.axis_x(), CTL.axis_y()).limit_length()
		if absf(flight_input.x) > 0.2 and attack_t <= 0.0 and hurt_t <= 0.0:
			facing = 1 if flight_input.x > 0.0 else -1
		_handle_weapon_input(delta)
		velocity = flight_input * flow.debug_flight_speed
		move_and_slide()
		return
	if _debug_flying:
		_debug_flying = false
		velocity = Vector2.ZERO

	_tick_water(delta)
	coyote = maxf(0.0, coyote - delta)
	jump_buf = maxf(0.0, jump_buf - delta)
	dash_buf = maxf(0.0, dash_buf - delta)

	if is_on_floor():
		coyote = COYOTE_TIME
		air_dash = true
		air_jump_ready = true

	if CTL.pressed("jump"):
		if not (CTL.axis_y() > 0.4 and try_drop_through()):
			jump_buf = JUMP_BUFFER
	if CTL.pressed("dash"):
		dash_buf = INPUT_BUFFER
		_dash_hint = CTL.dash_hint
	if dash_buf > 0.0 and _try_dash():
		dash_buf = 0.0
	_handle_weapon_input(delta)

	var heal_ready := (CTL.down("heal") and is_on_floor() and hp < max_hp
		and ink >= HEAL_COST and attack_t <= 0.0 and dash_t <= 0.0
		and hurt_t <= 0.0 and jump_buf <= 0.0)
	if heal_ready and heal_charges <= 0 and CTL.pressed("heal"):
		heal_denied.emit()
	var can_heal := heal_ready and heal_charges > 0
	if can_heal and not healing:
		SND.heal_loop()
	healing = can_heal
	if healing:
		heal_t += delta
		if _dust_time <= 0:
			_dust_time = 0.13
			InkFx.sparks(global_position.x, global_position.y + 10, -PI / 2, 2, InkR.GOLD)
		velocity.x = move_toward(velocity.x, 0.0, DEC_GROUND * delta)
		if heal_t >= HEAL_TIME:
			ink -= HEAL_COST
			hp = mini(max_hp, hp + 1)
			heal_charges = maxi(0, heal_charges - 1)
			heal_t = 0.0
			healing = false
			heal_flash = 0.4
			hp_changed.emit(hp, max_hp)
			heal_charges_changed.emit(heal_charges)
			InkFx.text_fx(global_position.x, global_position.y - 35, "+1", 25, InkR.GOLD, false)
			InkFx.ring(global_position.x, global_position.y, 8, 64, InkR.GOLD, 0.4, 3)
			SND.heal()
			CombatFx.burst(self, global_position, Vector2.UP, InkR.GOLD, 22)
		move_and_slide()
		queue_redraw()
		return
	heal_t = 0.0

	var ax := CTL.axis_x()
	if absf(ax) < 0.2:
		ax = 0.0

	if dash_t > 0.0:
		dash_t -= delta
		velocity.x = dash_dir * DASH_SPEED
		velocity.y = 0.0
		InkFx.ghost_trail(global_position.x - 14, global_position.y - 23, 28, 46, facing)
		move_and_slide()
		queue_redraw()
		return

	if ax != 0.0 and attack_t <= 0.0 and hurt_t <= 0.0:
		facing = 1 if ax > 0.0 else -1

	_apply_gravity(delta)
	if hurt_t <= 0.0:
		_apply_run(ax * (0.35 if attack_t > 0.0 else 1.0), delta)

	if jump_buf > 0.0 and coyote > 0.0:
		velocity.y = -JUMP_VELOCITY * _jump_scale()
		jump_buf = 0.0
		coyote = 0.0
		air_dash = true
		InkFx.dust(global_position.x, global_position.y + 23, 7, -facing)
		SND.jump()
	elif jump_buf > 0.0 and air_jump_ready and hurt_t <= 0.0 and PGS.has_ability(DOUBLE_JUMP):
		_air_jump()

	var was_grounded := is_on_floor()
	var fall_speed := velocity.y
	move_and_slide()
	if not was_grounded and is_on_floor() and fall_speed > 120:
		InkFx.dust(global_position.x, global_position.y + 23, 10, -facing)
		InkFx.add_shake(minf(3.0, fall_speed / 250))
	if is_on_floor() and absf(velocity.x) > 80 and _dust_time <= 0:
		_dust_time = 0.1
		InkFx.dust(global_position.x, global_position.y + 23, 2, -facing)
	queue_redraw()


## Второй штрих: прыжок в воздухе, один на подъём. Земля или чекпоинт его возвращают.
func _air_jump() -> void:
	velocity.y = -AIR_JUMP_VELOCITY * _jump_scale()
	jump_buf = 0.0
	air_jump_ready = false
	air_dash = true
	InkFx.ring(global_position.x, global_position.y + 18.0, 6.0, 40.0, InkR.INK_SOFT, 0.28, 2.4)
	InkFx.ring(global_position.x, global_position.y + 22.0, 4.0, 26.0, InkR.RED, 0.22, 1.6)
	InkFx.dust(global_position.x, global_position.y + 22.0, 6, 0.0)
	SND.jump()


## Вода: тело, чей центр ниже поверхности, идёт медленнее и прыгает ниже.
## Раз в 1,2 с оно теряет сердце, но последнее сердце вода не забирает.
func in_water() -> bool:
	var water := _water()
	return water != null and water.depth_at(global_position) > 0.0


func _water() -> WaterZones:
	var par := get_parent()
	return (par as Level).water if par is Level else null


func _speed_scale() -> float:
	return WATER_SPEED if in_water() else 1.0


func _jump_scale() -> float:
	return WATER_JUMP if in_water() else 1.0


func _tick_water(delta: float) -> void:
	if not in_water():
		_water_t = WATER_TICK
		return
	_water_t -= delta
	if _water_t <= 0.0:
		_water_t += WATER_TICK
		_water_hurt()


func _water_hurt() -> void:
	var fl := _flow()
	if hp <= 1 or (fl != null and fl.debug_rules.god):
		return
	hp -= 1
	hp_changed.emit(hp, max_hp)
	InkFx.text_fx(global_position.x, global_position.y - 33, "-1", 20, WATER_TINT, false)
	InkFx.ring(global_position.x, global_position.y, 6, 30, WATER_TINT, 0.3, 2.0)


func _apply_gravity(delta: float) -> void:
	if not is_on_floor():
		velocity.y = minf(velocity.y + GRAVITY * delta, MAX_FALL)


func _apply_run(ax: float, delta: float) -> void:
	var grounded := is_on_floor()
	var accel := ACC_GROUND if grounded else ACC_AIR
	var brake := DEC_GROUND if grounded else DEC_AIR
	if ax == 0.0:
		velocity.x = move_toward(velocity.x, 0.0, brake * delta)
	else:
		velocity.x = move_toward(velocity.x, ax * RUN_SPEED * _speed_scale(), accel * delta)


func _try_dash() -> bool:
	if dash_cd > 0.0 or hurt_t > 0.0 or attack_t > 0.0 or dead:
		return false
	if not is_on_floor() and not air_dash:
		return false
	var ax := CTL.axis_x()
	if _dash_hint != 0.0:
		# Свайп задаёт направление сам, независимо от стика.
		dash_dir = signf(_dash_hint)
	else:
		dash_dir = 1.0 if ax > 0.05 else (-1.0 if ax < -0.05 else float(facing))
	_dash_hint = 0.0
	facing = int(dash_dir)
	SND.dash()
	InkFx.dust(global_position.x, global_position.y + 23, 8, -facing)
	InkFx.ring(global_position.x, global_position.y, 6, 34, InkR.INK_SOFT, 0.28, 2)
	CTL.rumble(0.15, 0.35, 90)
	dash_t = DASH_TIME
	parry_t = 0.0
	dash_cd = _dash_cooldown()
	if PGS.has_ability(INK_DASH):
		InkFx.ring(global_position.x, global_position.y, 12, 45, InkR.RED, 0.19, 2)
		iframes = maxf(iframes, DASH_IFRAMES + 0.06)
	else:
		iframes = maxf(iframes, DASH_IFRAMES)
	if not is_on_floor():
		air_dash = false
	return true


func _handle_weapon_input(delta: float) -> void:
	attack_buf = maxf(0.0, attack_buf - delta)
	if CTL.pressed("attack"):
		if not dead and hurt_t <= 0.0 and dash_t <= 0.0 and attack_cd <= 0.0:
			parry_t = parry_window
		_attack_down = true
		heavy_hold = 0.0
		heavy_ready = false
		_queue_attack(false)
	elif _attack_down and not CTL.down("attack"):
		_attack_down = false
		if heavy_ready:
			_queue_attack(true)
		heavy_hold = 0.0
		heavy_ready = false

	if _attack_down and CTL.down("attack"):
		heavy_hold += delta
		if not heavy_ready and heavy_hold >= HEAVY_HOLD and weapon != null and ink >= float(weapon.heavy_ink_cost):
			heavy_ready = true
			InkFx.ring(global_position.x, global_position.y, 18, 38, weapon.ink, 0.18, 2)

	if attack_buf > 0.0 and _try_attack(_queued_heavy):
		attack_buf = 0.0
		_queued_heavy = false
	if CTL.pressed("swap"):
		next_weapon()


func _queue_attack(heavy: bool) -> void:
	# On-press light recovery must not discard an on-release heavy (also for brush).
	attack_buf = maxf(INPUT_BUFFER, attack_cd + INPUT_BUFFER) if heavy else INPUT_BUFFER
	_queued_heavy = heavy
	_attack_resolved = true


func _try_attack(heavy := false) -> bool:
	if attack_cd > 0.0 or weapon == null or hurt_t > 0.0 or dash_t > 0.0 or dead:
		return false
	if heavy and ink < float(weapon.heavy_ink_cost):
		return false
	var par := get_parent()
	if par is Level:
		par.hitstop = 0.0
	var fl := _flow()
	if fl != null:
		fl.hitstop = 0.0
	healing = false
	heal_t = 0.0
	attack_dir = "up" if CTL.axis_y() < -0.45 else ("down" if CTL.axis_y() > 0.45 and not is_on_floor() else "fwd")
	_hit_targets.clear()
	attack_facing = facing
	_struck = false
	swing_heavy = heavy
	if heavy:
		# Тяжёлый удар не продолжает серию клинка: после него комбо
		# начинается заново, а звук и росчерк берут самый широкий шаг.
		attack_step = 3
		parry_t = 0.0
		heavy_hold = 0.0
		heavy_ready = false
		combo_time = 0.0
		ink = maxf(0.0, ink - float(weapon.heavy_ink_cost))
		swing_windup = weapon.heavy_windup
		swing_active = weapon.heavy_active
		swing_recover = weapon.heavy_cooldown
		swing_reach = weapon.heavy_reach
		swing_damage = weapon.heavy_damage
		swing_knock = weapon.knockback
	else:
		attack_step = attack_step % 3 + 1 if combo_time > 0 else 1
		combo_time = 0.55
		swing_windup = weapon.windup
		swing_active = weapon.active
		swing_recover = weapon.cooldown
		swing_reach = weapon.reach
		swing_damage = weapon.damage
		swing_knock = weapon.knockback
		if String(weapon.id) == "weapon.blade":
			var profile: Array = BLADE_ATTACKS[attack_step]
			swing_windup = profile[0]
			swing_active = profile[1]
			swing_recover = profile[2]
			swing_reach = Vector2(profile[3], 58)
			swing_damage = int(profile[4])
			swing_knock = profile[5]
	attack_windup = swing_windup
	attack_total = swing_windup + swing_active
	attack_t = attack_total
	attack_cd = attack_total + swing_recover
	if attack_windup <= 0.0:
		_strike()
		_struck = true
	return true


func active_attack_hitbox() -> Rect2:
	if attack_t <= 0.0 or attack_windup > 0.0 or weapon == null:
		return Rect2()
	return _attack_bounds()


func _attack_bounds() -> Rect2:
	var reach: Vector2 = swing_reach
	var center := global_position
	if attack_dir != "fwd":
		reach = Vector2(54, swing_reach.x)
		center += Vector2(0, -23 - reach.y * 0.5 + 10 if attack_dir == "up" else 23 + reach.y * 0.5 - 12)
	elif weapon.hit_both_sides:
		reach = Vector2(swing_reach.x * 2.0, swing_reach.y)
	else:
		center += Vector2(swing_reach.x * 0.5 * attack_facing, 0.0)
	return Rect2(center - reach * 0.5, reach)


func _strike() -> void:
	if weapon == null:
		return
	if not _struck:
		spawn_slash()
		SND.slash(attack_step)
		_struck = true
	var hitbox := _attack_bounds()
	var shape := RectangleShape2D.new()
	shape.size = hitbox.size
	var params := PhysicsShapeQueryParameters2D.new()
	params.shape = shape
	params.transform = Transform2D(0.0, hitbox.get_center())
	params.collision_mask = ENEMY_LAYER
	params.collide_with_areas = false
	params.collide_with_bodies = true
	var found := get_world_2d().direct_space_state.intersect_shape(params, 8)
	var fl := _flow()
	var lethal: bool = fl != null and fl.debug_rules.damage
	for hit in found:
		var body = hit.get("collider")
		if body != null and body.has_method("hit") and not _hit_targets.has(body.get_instance_id()):
			# The Warden's origin is on the floor, not in the centre of its collider.
			var aim: Vector2 = body.global_position
			if body is Warden:
				aim.y -= 56.0
			var sight := PhysicsRayQueryParameters2D.create(global_position, aim, SOLID_MASK)
			if not get_world_2d().direct_space_state.intersect_ray(sight).is_empty():
				continue
			_hit_targets[body.get_instance_id()] = true
			var hp_before := int(body.get("hp"))
			if lethal and body.has_method("open_seal"):
				body.open_seal(1.0)
			var hit_damage := maxi(hp_before, swing_damage) if lethal else EliteMod.modify_damage(body, swing_damage, false, swing_heavy)
			var hit_knock := swing_knock
			if not lethal:
				hit_knock *= EliteMod.knock_scale(body)
			body.hit(hit_damage, attack_facing, hit_knock, false, swing_heavy)
			var hp_after := int(body.get("hp"))
			if not lethal:
				EliteMod.on_damaged(body)
			if hp_after < hp_before:
				_add_ink(INK_HIT_HEAVY if swing_heavy else INK_HIT)
				if hp_after <= 0:
					_add_ink(INK_KILL)
				CombatFx.burst(self, body.global_position, Vector2(attack_facing, -0.35),
					CombatFx.RED, 22 if swing_heavy else 12)
				InkFx.add_shake(5.0 if swing_heavy else 3.0)
				InkFx.sparks(body.global_position.x, body.global_position.y, 0.0,
					11 if swing_heavy else 7, InkR.CREAM)
				if fl != null:
					fl.add_combo()
					fl.freeze(0.075 if (swing_heavy or swing_damage >= 2 or hp_after <= 0) else 0.055)
				if hp_after > 0 and _strike_marks() and body.has_method("mark"):
					body.mark()
				if attack_dir == "down":
					velocity.y = -660
					air_dash = true
					InkFx.ring(global_position.x, global_position.y + 23, 8, 44, InkR.RED)
				SND.hit(swing_heavy or swing_damage >= 3)
	params.collision_mask = EnemyProjectile.ATTACK_LAYER
	params.collide_with_areas = true
	params.collide_with_bodies = false
	for hit in get_world_2d().direct_space_state.intersect_shape(params, 32):
		var projectile := hit.collider as EnemyProjectile
		if not is_instance_valid(projectile):
			continue
		var sight := PhysicsRayQueryParameters2D.create(global_position, projectile.global_position, SOLID_MASK)
		if get_world_2d().direct_space_state.intersect_ray(sight).is_empty():
			if projectile.parry_by(self):
				continue
			elif projectile.break_by_attack():
				_add_ink(INK_PROJECTILE)
	var start := global_position + Vector2(0, -4)
	var ray := PhysicsRayQueryParameters2D.create(start, start + Vector2(swing_reach.x * attack_facing, 0), SOLID_MASK)
	var wall := get_world_2d().direct_space_state.intersect_ray(ray)
	if not wall.is_empty():
		CombatFx.burst(self, wall.position, wall.normal, BONE, 8)


func _add_ink(amount: float) -> void:
	ink = clampf(ink + amount * Difficulty.ink_scale, 0.0, max_ink)


## Публичное начисление для взрыва метки: уровень не трогает приватный метод.
func gain_ink(amount: float) -> void:
	_add_ink(amount)


## Метку ставят третий удар клинка и тяжёлые удары с heavy_marks.
func _strike_marks() -> bool:
	if weapon == null:
		return false
	if swing_heavy:
		return weapon.heavy_marks
	return String(weapon.id) == "weapon.blade" and attack_step == 3


## Only explicitly tagged attacks can parry. Old damage callers remain hazards.
func try_parry(kind: StringName, source: Node = null) -> bool:
	if parry_t <= 0.0 or dead or hurt_t > 0.0 or iframes > 0.0 or dash_t > 0.0:
		return false
	if kind != &"melee" and kind != &"projectile":
		return false
	parry_t = 0.0
	attack_t = 0.0
	attack_windup = 0.0
	attack_buf = 0.0
	_struck = false
	swing_heavy = false
	heavy_hold = 0.0
	heavy_ready = false
	_attack_down = false
	_queued_heavy = false
	healing = false
	heal_t = 0.0
	_add_ink(INK_PARRY)
	if is_instance_valid(source) and source.has_method("on_parried"):
		source.on_parried(PARRY_STUN)
	InkFx.ring(global_position.x, global_position.y, 16, 62, Color.WHITE, 0.24, 4)
	InkFx.sparks(global_position.x + facing * 18, global_position.y - 8, 0.0, 9, Color.WHITE)
	InkFx.flash_screen(0.16, Color.WHITE)
	InkFx.add_shake(3.0)
	SND.deflect()
	CTL.rumble(0.25, 0.4, 80)
	var flow := _flow()
	if flow != null:
		flow.freeze(0.06)
	queue_redraw()
	return true


func take_damage(amount: int, from_dir: float) -> void:
	if dead or iframes > 0.0 or amount <= 0:
		return
	var fl := _flow()
	if fl != null and fl.debug_rules.god:
		return
	hp = maxi(0, hp - amount)
	ink = maxf(0.0, ink - INK_DAMAGE)
	iframes = HURT_INVULN
	hurt_t = 0.28
	parry_t = 0.0
	attack_t = 0.0
	attack_windup = 0.0
	swing_heavy = false
	heavy_hold = 0.0
	heavy_ready = false
	_attack_down = false
	_attack_resolved = true
	_queued_heavy = false
	attack_buf = 0.0
	dash_t = 0.0
	healing = false
	heal_t = 0.0
	InkFx.text_fx(global_position.x, global_position.y - 33, "-%d" % amount, 24, RED, false)
	InkFx.damage_screen(1.0)
	InkFx.flash_screen(0.2, RED)
	InkFx.add_shake(9.0)
	InkFx.sparks(global_position.x, global_position.y, 0.0, 9, InkR.RED_BRIGHT)
	CTL.rumble(0.9, 0.5, 220)
	SND.hurt()
	CombatFx.burst(self, global_position, Vector2(from_dir, -0.6), RED, 20)
	if fl != null:
		fl.freeze(0.09 if hp == 0 else 0.075)
	var away := 1.0 if from_dir == 0.0 else from_dir
	velocity = Vector2(away * HURT_KNOCKBACK.x, HURT_KNOCKBACK.y)
	hp_changed.emit(hp, max_hp)
	if hp == 0:
		dead = true
		ink = 0.0
		InkFx.ink_burst(global_position.x, global_position.y, 34, 440, [INK, RED], 7, true, null, 0, 0, 1300, global_position.y + 23)
		InkFx.ring(global_position.x, global_position.y, 10, 140, RED, 0.7, 4)
		InkFx.add_shake(16.0, 0.02)
		InkFx.flash_screen(0.35, RED)
		CTL.rumble(1.0, 0.8, 500)
		SND.death()
		velocity = Vector2(-facing * 180.0, -220.0)
		died.emit()


func respawn() -> void:
	global_position = _spawn
	velocity = Vector2.ZERO
	max_hp = PGS.max_hp()
	hp = max_hp
	heal_charges = Difficulty.heal_charges
	dead = false
	parry_t = 0.0
	iframes = 0.0
	dash_t = 0.0
	dash_cd = 0.0
	air_dash = true
	drop_t = 0.0
	collision_mask = GROUND_MASK
	healing = false
	heal_t = 0.0
	heal_flash = 0.0
	attack_t = 0.0
	attack_cd = 0.0
	attack_windup = 0.0
	swing_heavy = false
	heavy_hold = 0.0
	heavy_ready = false
	_attack_down = false
	_attack_resolved = false
	_queued_heavy = false
	hurt_t = 0.0
	attack_buf = 0.0
	dash_buf = 0.0
	_dash_hint = 0.0
	jump_buf = 0.0
	coyote = 0.0
	air_jump_ready = false
	# Возрождение согласовано с загрузкой сейва: чернила обнуляются,
	# незавершённый замах и накопленное комбо не переезжают в новый забег.
	ink = 0.0
	combo_time = 0.0
	attack_step = 0
	attack_dir = "fwd"
	_struck = false
	_hit_targets.clear()
	hp_changed.emit(hp, max_hp)
	heal_charges_changed.emit(heal_charges)
	spawn_effect()


func _dash_cooldown() -> float:
	return 0.25 if PGS.has_ability(INK_DASH) else DASH_COOLDOWN


func dash_ready() -> float:
	if not is_on_floor() and not air_dash:
		return 0.0
	if DASH_COOLDOWN <= 0.0:
		return 1.0
	return clampf(1.0 - dash_cd / _dash_cooldown(), 0.0, 1.0)


func _process(delta: float) -> void:
	# World coordinates keep the scarf trailing while the actor moves.
	_visual.x = global_position.x - 14.0
	_visual.y = global_position.y - 23.0
	_visual.vx = velocity.x
	_visual.vy = velocity.y
	_visual.facing = facing
	_visual.charged = heavy_ready
	_visual.advance_motion(delta, is_on_floor(), dash_t > 0)
	_visual.grounded = is_on_floor()
	_visual.dead = dead
	_visual.iframes = iframes
	_visual.hurt_t = hurt_t
	_visual.healing = healing
	_visual.heal_t = heal_t
	_visual.squash = 0.91 if healing else (0.94 if hurt_t > 0.0 else 1.0)
	_visual.dash_active = dash_t > 0.0
	if weapon != null:
		if weapon != _weapon_id_source:
			_weapon_id_source = weapon
			_weapon_id_text = String(weapon.id)
		_visual.weapon_id = _weapon_id_text
		_visual.trail_color = weapon.ink
	_visual.t += delta
	_visual.run_phase += minf(absf(velocity.x), 340.0) * delta * 0.12
	_visual.blink_t -= delta
	if _visual.blink_t < -0.12:
		_visual.blink_t = randf_range(2.0, 5.0)
	_visual.attack = null
	if attack_t > 0.0 and weapon != null:
		_visual.attack = {"step": attack_step, "dir": attack_dir,
			"t": attack_total - attack_t, "windup": swing_windup,
			"active": swing_active}
	elif attack_cd > 0.0 and _struck and weapon != null and hurt_t <= 0.0:
		_visual.attack = {"step": attack_step, "dir": attack_dir,
			"t": attack_total + swing_recover - attack_cd,
			"windup": swing_windup, "active": swing_active, "recover": swing_recover}
	if _visual_pos == Vector2.INF or _visual_pos.distance_to(global_position) > 200.0:
		_visual.reset_scarf()
	_visual_pos = global_position
	_visual.scarf_acc += delta
	while _visual.scarf_acc >= 1.0 / 60.0:
		_visual.scarf_step()
		_visual.scarf_acc -= 1.0 / 60.0
	# На земле тень и так под ногами: луч вниз считается только в полёте.
	if is_on_floor():
		_visual.ground_y = global_position.y + 23.0
	else:
		var ray := PhysicsRayQueryParameters2D.create(
			global_position + Vector2(0, 22), global_position + Vector2(0, 720), GROUND_MASK)
		var ground := get_world_2d().direct_space_state.intersect_ray(ray)
		_visual.ground_y = ground.position.y if not ground.is_empty() else 10000.0
	queue_redraw()


func _draw() -> void:
	# The chapter spans 14,080 px; distant actors need no ink draw commands.
	if not get_viewport_rect().grow(120.0).has_point(get_global_transform_with_canvas().origin):
		return
	InkR.init_static()
	InkR.set_canvas(self)
	InkR.begin_frame(_visual.t)
	InkR.save()
	InkR.t_translate(-global_position.x, -global_position.y)
	_visual.draw()
	InkR.restore()

	if heal_flash > 0.0:
		draw_arc(Vector2.ZERO, 20.0 + (0.4 - heal_flash) * 75.0, 0, TAU, 40,
			Color(InkR.GOLD, heal_flash * 2.0), 2.5, true)


func spawn_effect() -> void:
	InkFx.dust(global_position.x, global_position.y + 23, 26, 0)
	InkFx.ring(global_position.x, global_position.y + 10, 6, 70, InkR.INK_SOFT, 0.5, 3)
	InkFx.ink_burst(global_position.x, global_position.y, 16, 120, [BONE, INK], 5, false, null, 0, -40, -50, 0, false)


func spawn_slash() -> void:
	var a0 := -1.2 if attack_facing > 0 else PI + 1.2
	var a1 := 1.05 if attack_facing > 0 else PI - 1.05
	# The smear lives in front of the hand, not around the player's waist:
	# the actor's own trail draws the close arc, this is the wet after-stroke.
	var origin := global_position + Vector2(attack_facing * 16, -6)
	if attack_dir == "up":
		a0 = PI + 0.35
		a1 = TAU - 0.35
		origin = global_position + Vector2(0, -20)
	elif attack_dir == "down":
		a0 = 0.35
		a1 = PI - 0.35
		origin = global_position + Vector2(0, 12)
	var radius := maxf(54 + attack_step * 3, weapon.swing_radius) + (12.0 if swing_heavy else 0.0)
	InkFx.slash(origin.x, origin.y, a0, a1, radius, 27.0 if swing_heavy else 20.0,
		10.0 if swing_heavy else 7.0, swing_active + 0.11, weapon.ink,
		1.0 if swing_heavy else 0.66)
	if swing_heavy:
		InkFx.ring(origin.x, origin.y, 8, 82, weapon.ink, 0.24, 4)
	InkFx.sparks(origin.x + cos(a1) * 34, origin.y + sin(a1) * 34, a1, 3, InkR.INK_SOFT)
