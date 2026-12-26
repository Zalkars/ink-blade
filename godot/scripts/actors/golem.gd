class_name Golem
extends CharacterBody2D

## Чернильный голем: танк. Медленно идёт к игроку, поднимает руку и бьёт
## по земле. Волна идёт по полу и парируется. Серая броня гасит лёгкий урон;
## тяжёлый удар ломает её на 3 с. Зачёркивание усиливает любой следующий удар.

signal died(golem: Golem)
signal mark_blast(hits: int)

const WAVE_SCENE := preload("res://scenes/actors/ink_wave.tscn")

const GRAVITY := 1900.0
const MAX_FALL := 950.0
const SLAM_RANGE := 118.0
const SLAM_VERTICAL := 64.0
const SLAM_TIME := 0.18
const RECOVER_TIME := 0.85
const SLAM_COOLDOWN := 1.7
const ARMOR_BREAK_TIME := 3.0
const KNOCKBACK := 150.0
const HURT_TIME := 0.14

const INK := Color("#17130f")
const RED := Color("#9c1f24")
const BONE := Color("#d9cdb8")
const ARMOR := Color("#8f877b")
const ARMOR_DARK := Color("#625b52")

enum State { APPROACH, RAISE, SLAM, RECOVER, STUN }

var max_hp := 10
var speed := 55.0
var chase_range := 620.0
var slam_time := 0.7
var touch_damage := 2
var armor := 1
var parryable_melee := false
var parryable_projectile := true
var contact_damage := false
var marked_t := 0.0
var stun_t := 0.0

var hp := 10
var target: Player
var dead := false

var state := State.APPROACH
var state_t := 0.0
var armor_t := 0.0
var slam_cd := 0.0
var facing := 1
var hit_t := 0.0

var _wob := 0.0
var _stride := 0.0


## Заполняет параметры из карточки контента и применяет переопределения уровня.
func configure(def: EntityDef, overrides: Dictionary = {}) -> void:
	if def == null:
		return
	var st := def.stats
	if st != null:
		max_hp = maxi(1, st.max_hp)
		touch_damage = maxi(0, st.damage)
		parryable_melee = st.parryable_melee
		parryable_projectile = st.parryable_projectile
		contact_damage = st.contact_damage
		armor = maxi(0, st.armor)
		speed = st.speed
		chase_range = st.aggression_radius
		slam_time = maxf(0.2, st.telegraph_time) if st.telegraph_time > 0.0 else 0.7
	for key in overrides:
		var field := String(key)
		if not def.allows_override(field):
			push_warning("golem: поле %s не разрешено в карточке %s" % [field, def.id])
			continue
		match field:
			"max_hp":
				max_hp = maxi(1, int(overrides[key]))
			"damage":
				touch_damage = maxi(0, int(overrides[key]))
			"speed":
				speed = float(overrides[key])
			"armor":
				armor = maxi(0, int(overrides[key]))
	hp = max_hp
	queue_redraw()


func _ready() -> void:
	collision_layer = 4
	collision_mask = 9


func _physics_process(delta: float) -> void:
	var par := get_parent()
	if par is Level and par.is_frozen():
		return
	if dead:
		return
	_wob += delta
	_stride += absf(velocity.x)*delta*0.105
	hit_t = maxf(0.0, hit_t - delta)
	marked_t = maxf(0.0, marked_t - delta)
	slam_cd = maxf(0.0, slam_cd - delta)
	armor_t = maxf(0.0, armor_t - delta)

	if stun_t > 0.0:
		stun_t = maxf(0.0, stun_t - delta)
		state = State.STUN
		velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
		_fall(delta)
		Level.move_ground_enemy(self)
		if stun_t <= 0.0:
			state = State.APPROACH
			state_t = 0.0
		queue_redraw()
		return

	_fall(delta)
	match state:
		State.APPROACH:
			_approach(delta)
		State.RAISE:
			_raise(delta)
		State.SLAM:
			_slam_tick(delta)
		State.RECOVER:
			_recover(delta)
		State.STUN:
			state = State.APPROACH
	Level.move_ground_enemy(self)
	queue_redraw()


func _fall(delta: float) -> void:
	if not is_on_floor():
		velocity.y = minf(velocity.y + GRAVITY * delta, MAX_FALL)


func _approach(delta: float) -> void:
	if not _has_target():
		velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
		return
	var offset := target.global_position - global_position
	if absf(offset.x) > 4.0:
		facing = 1 if offset.x > 0.0 else -1
	if absf(offset.x) <= SLAM_RANGE and absf(offset.y) <= SLAM_VERTICAL \
		and slam_cd <= 0.0:
		_begin_raise()
		return
	var dir := 0.0
	if absf(offset.x) <= chase_range:
		dir = signf(offset.x)
	velocity.x = move_toward(velocity.x, dir * speed, 900.0 * delta)


func _begin_raise() -> void:
	state = State.RAISE
	state_t = slam_time
	velocity.x = 0.0
	InkFx.dust(global_position.x, global_position.y + 22.0, 10, 0.0)
	CombatFx.floor_mark(self, global_position + Vector2(0.0, 22.0), 0.8)
	InkFx.add_shake(0.8)
	queue_redraw()


func _raise(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	state_t = maxf(0.0, state_t - delta)
	if state_t <= 0.0:
		_slam()


func _slam() -> void:
	state = State.SLAM
	state_t = SLAM_TIME
	slam_cd = SLAM_COOLDOWN
	var dir := float(facing)
	var impact := global_position + Vector2(dir * 44.0, 22.0)
	CombatFx.floor_mark(self, impact, 1.35)
	InkFx.dust(impact.x, impact.y, 20, 0.0)
	InkFx.add_shake(3.0)
	SND.hit(true)
	var wave := WAVE_SCENE.instantiate() as InkWave
	wave.global_position = global_position + Vector2(dir * 46.0, 10.0)
	wave.velocity = Vector2(dir * InkWave.SPEED, 0.0)
	wave.damage = touch_damage
	wave.source = self
	wave.parryable = parryable_projectile
	get_parent().add_child(wave)
	queue_redraw()


func _slam_tick(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	state_t = maxf(0.0, state_t - delta)
	if state_t <= 0.0:
		state = State.RECOVER
		state_t = RECOVER_TIME


func _recover(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
	state_t = maxf(0.0, state_t - delta)
	if state_t <= 0.0:
		state = State.APPROACH
		state_t = 0.0


## Волну парировали: танк теряет полсекунды и не успевает повторить удар.
func on_parried(duration: float) -> void:
	if dead:
		return
	stun_t = maxf(stun_t, duration)
	state = State.STUN
	state_t = 0.0
	velocity = Vector2.ZERO
	queue_redraw()


## Ставит зачёркивание: следующий удар по врагу сильнее, смерть даёт взрыв.
func mark(duration := CombatMark.TIME) -> void:
	if dead:
		return
	marked_t = maxf(marked_t, duration)
	queue_redraw()


func is_armored() -> bool:
	return armor > 0 and armor_t <= 0.0


func hit(damage: int, from_dir: int, _knock: float = KNOCKBACK, raw := false, heavy := false) -> void:
	if dead:
		return
	if from_dir != 0:
		facing = int(signf(-from_dir))
	var marked := marked_t > 0.0
	if marked and not raw:
		marked_t = 0.0
		damage = CombatMark.boosted(damage)
	if heavy and armor > 0:
		if armor_t <= 0.0:
			var point := global_position + Vector2(0.0, -28.0)
			InkFx.sparks(point.x, point.y, 0.0, 12, InkR.RED)
			CombatFx.burst(self, point, Vector2.UP, CombatFx.RED, 16)
			# Broken plate chips read as armour, not as a generic red hit.
			InkFx.ink_burst(point.x, point.y - 6.0, 7, 190, [ARMOR, ARMOR_DARK, BONE], 3, false, null, 0, 0, 900)
			InkFx.ring(point.x, point.y, 5.0, 30.0, ARMOR, 0.3, 2.0)
			InkFx.add_shake(3.0)
			SND.deflect()
		armor_t = ARMOR_BREAK_TIME
	if is_armored() and not raw and not heavy:
		damage = maxi(1, damage - armor)
	hp -= damage
	InkFx.text_fx(global_position.x, global_position.y - 42, "-%d" % damage, 22, InkR.RED, false)
	InkFx.ink_burst(global_position.x, global_position.y, 11, 170,
		[InkR.INK, InkR.RED], 4, false, null, 0, 0, 1000, global_position.y + 25)
	hit_t = HURT_TIME
	if hp <= 0:
		InkFx.ink_burst(global_position.x, global_position.y, 26, 280, null, 6, true,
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
	var f := float(facing)
	var flash := hit_t > 0.0 and int(hit_t * 50.0) % 2 == 0
	var arm := _arm_point()
	var gait := clampf(absf(velocity.x)/maxf(1,speed),0,1)
	var step := sin(_stride)*gait
	var shock := sin(PI*state_t/SLAM_TIME) if state==State.SLAM else 0.0
	var bob := sin(_wob*2.7)*1.1 + shock*5 - absf(step)*2
	InkR.ellipse_shadow(0,22,32,5,0.2)
	draw_set_transform(Vector2(0,22),0,Vector2(f,1))
	for side in [-1,1]:
		var foot := Vector2(side*11+cos(_stride)*gait*side*6, minf(0,step*side*6))
		draw_line(foot,foot+Vector2(0,-17),INK,19,true)
		draw_line(foot+Vector2(0,-3),foot+Vector2(0,-16),InkR.CREAM,14,true)
	draw_texture_rect(preload("res://assets/illustrations/golem_body.svg"),Rect2(-31,-65+bob,62,60-bob),false,
		Color.SALMON if flash else Color.WHITE)
	if not is_armored():
		draw_polyline(PackedVector2Array([Vector2(-7,-31),Vector2(2,-23),Vector2(-4,-21),Vector2(3,-10)]),INK,3,true)
	for side in [-1,1]:
		var hand := arm if side == 1 else Vector2(-34-4*step,-13+step*3+bob)
		var shoulder := Vector2(side*21,-44+bob*0.6)
		draw_circle(shoulder,10.5,INK,true,-1,true)
		draw_circle(shoulder,7.5,InkR.CREAM,true,-1,true)
		draw_line(shoulder,hand,INK,21,true)
		draw_line(shoulder,hand,InkR.CREAM,15,true)
		var mid := shoulder.lerp(hand,0.5)
		var seam := (hand-shoulder).normalized().orthogonal()*7
		draw_line(mid-seam,mid+seam,BONE,2,true)
		draw_texture_rect(preload("res://assets/illustrations/fist.svg"),Rect2(hand-Vector2(13,15),Vector2(26,28)),false)
	draw_set_transform_matrix(Transform2D.IDENTITY)

	# Ground warning while the fist is up, then the impact blast.
	var impact := Vector2(f * 44.0, 22.0)
	if state == State.RAISE:
		var warn := 1.0 - state_t / maxf(slam_time, 0.01)
		var pulse := 0.5 + 0.5 * sin(_wob * 13.0)
		CombatFx.warning_path(self, impact + Vector2(f * 12, -6), impact + Vector2(f * 94, -6), warn, 3)
		var fist := Vector2(arm.x * f, arm.y + 22.0)
		# Dashed fall line ties the raised fist to the floor reticle.
		for i in 5:
			var t0 := 0.18 + float(i) * 0.15
			var p0 := fist.lerp(impact, t0)
			var p1 := fist.lerp(impact, minf(1.0, t0 + 0.075))
			InkR.line(p0.x, p0.y, p1.x, p1.y, 1.6, RED, 0.18 + 0.28 * warn, 0.5)
		for i in 5:
			var a0 := _wob * 1.7 + float(i) * TAU / 5.0
			InkR.arc(impact.x, impact.y, 32.0 - 20.0 * warn, a0, a0 + 0.72,
				2.4, INK, 0.18 + 0.2 * warn, 0.6)
			InkR.arc(impact.x, impact.y, 32.0 - 20.0 * warn, a0 + 0.04, a0 + 0.68,
				1.8, RED, 0.34 + 0.42 * warn, 0.5)
		InkR.fill_circle_color(impact.x, impact.y, 5.0 + 9.0 * warn * pulse, RED, 0.18 + 0.2 * warn)
	if state == State.SLAM and state_t > 0.0:
		var k := state_t / SLAM_TIME
		InkR.arc(impact.x, impact.y, 11.0 + (1.0 - k) * 42.0 + 2.0, PI + 0.18, TAU - 0.18,
			4.8, INK, 0.34 * k, 0.7)
		InkR.arc(impact.x, impact.y, 11.0 + (1.0 - k) * 42.0, PI + 0.18, TAU - 0.18,
			3.6, RED, 0.9 * k, 0.6)
		InkR.fill_circle_color(impact.x, impact.y, 9.0 + 11.0 * (1.0 - k), RED, 0.50 * k)
		InkR.fill_circle_color(impact.x, impact.y, 7.0, INK, 0.18 * k)
		InkR.fill_circle_color(impact.x, impact.y, 4.0, BONE, 0.30 * k)
		for i in 4:
			var a := PI + 0.45 + float(i) * 0.72
			var r0 := 12.0 + (1.0 - k) * 8.0
			var r1 := r0 + 16.0 * (1.0 - k)
			InkR.line(impact.x + cos(a) * r0, impact.y + sin(a) * r0,
				impact.x + cos(a) * r1, impact.y + sin(a) * r1, 2.2, INK, 0.6 * k, 0.5)
	if marked_t > 0.0:
		CombatMark.draw_slash(self, Vector2(-26, -48), Vector2(26, 18))
	if stun_t > 0.0:
		CombatFx.parry_outline(self, Vector2(52, 52))
	_draw_pips()


func _arm_point() -> Vector2:
	if state == State.RAISE:
		var k := 1.0 - state_t / maxf(slam_time, 0.01)
		k = clampf(k, 0.0, 1.0)
		var lift := smoothstep(0.0,0.68,k)
		var drop := smoothstep(0.78,1.0,k)
		return Vector2(34+10*drop+11*sin(PI*k),-11-61*lift+63*drop)
	if state == State.SLAM:
		return Vector2(44.0,-9.0)
	var idle := Vector2(34+sin(_stride)*3,-13+sin(_wob*2.7)*1.7)
	if state == State.RECOVER:
		return Vector2(44,-9).lerp(idle,smoothstep(0.0,0.28,RECOVER_TIME-state_t))
	return idle


func _draw_pips() -> void:
	if hp >= max_hp or max_hp >= 20:
		return
	for i in range(max_hp):
		var px := (float(i) - (max_hp - 1.0) / 2.0) * 8.0
		if float(i) < hp:
			InkR.circle(px, -70.0, 2.4, RED, null, 2.0, 0.7, 0.3, 6, false)
		else:
			InkR.circle(px, -70.0, 2.0, null, INK, 1.0, 0.35, 0.3, 6)
