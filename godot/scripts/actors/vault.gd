extends Keeper

## The binding shares the seal and parry contract with the first boss.
## Its attacks alternate between the aisle and the shelves above it.
var _spread := 1.0


func _ready() -> void:
	super()
	phase_changed.connect(_flood)


func _flood(next: int) -> void:
	var room := get_parent() as Level
	if next == 2 and room != null and room.water != null:
		room.water.set_target("vault_ink", global_position.y - 20.0, 8.0)


func _windup_time() -> float:
	return windup * (0.85 if phase == 3 else 1.0)


func _rupture_threshold() -> int:
	return 8


func hit(amount: int, from_dir: int, knock: float = KNOCKBACK, raw := false, heavy := false) -> void:
	super(amount, from_dir, knock, raw, heavy)
	if not dead and ruptured and phase == 2:
		phase = 3
		phase_changed.emit(phase)


# As the binding tears, two pages sweep inward through the gaps between columns.
func _rupture_strike() -> void:
	super()
	for side in [-1, 1]:
		var wave := WAVE_SCENE.instantiate() as InkWave
		wave.position = Vector2(_rupture_columns[1] + side * 398.0, position.y + 6.0)
		wave.velocity = Vector2(-side * InkWave.SPEED, 0)
		wave.source = self
		wave.damage = damage
		wave.parryable = parryable_projectile
		get_parent().add_child(wave)


func _tick_stalk(delta: float) -> void:
	# Use the summon beat for a five-column rain instead of spawning adds.
	super(delta)
	if state == State.SUMMON:
		_rain()
		state = State.RECOVER
		state_t = 1.9
		rain_t = 5.0
	elif state == State.WINDUP_SLAM:
		_spread = 1.0 if slam_x < (min_x + max_x) * 0.5 else -1.0


func _rain() -> void:
	var center := clampf(target.global_position.x, min_x + 256, max_x - 256)
	for i in range(-2, 3):
		_drop_at(center + i * 128, 0.9 + absf(i) * 0.08)
	attack_cd = maxf(attack_cd, 2.0)


func _drop_at(x: float, delay: float) -> void:
	var drop := DROP_SCENE.instantiate() as InkDrop
	drop.position = Vector2(x, global_position.y - 540)
	drop.floor_y = _floor_below(x)
	drop.source = self
	drop.damage = damage
	drop.parryable = parryable_projectile
	drop.warning_time = delay * Difficulty.telegraph_scale
	get_parent().add_child(drop)


func _slam() -> void:
	super()
	if phase >= 2:
		_drop_at(slam_x + _spread * 142.0, 0.8)


func _draw() -> void:
	if not engaged and not get_viewport_rect().grow(180).has_point(get_global_transform_with_canvas().origin):
		return
	var k := 1.0 - state_t / _windup_time() if state in [State.WINDUP_SWEEP, State.WINDUP_SLAM] else 0.0
	var fold := smoothstep(0,0.8,k)*(1-smoothstep(0.8,1,k))
	var gait := clampf(absf(velocity.x)/maxf(1,speed),0,1)
	var lift := sin(_t*2.4)*3.0 - 14*fold + 6*_follow - absf(sin(_stride))*3*gait
	var center := Vector2(0, -39 + lift)
	draw_line(Vector2(-45,20),Vector2(45,20),Color(INK,0.26),5,true)
	for side in [-1,1]:
		var f := float(side)
		for j in 2:
			var hip := center + Vector2(f*(20+j*20),12)
			var knee := Vector2(f*(29+j*29+sin(_t*4+j)*3), -4 + lift*0.4)
			var step := _stride*1.6 + j*PI + f*PI*0.5
			var foot := Vector2(f*(24+j*38)+sin(step)*10*gait,20-minf(1,maxf(0,cos(step)))*10*gait)
			knee.x += sin(step+0.4)*6*gait
			draw_polyline(PackedVector2Array([hip,knee,foot]),INK,6,true)
	var flutter := sin(_t*3)*0.024
	draw_set_transform(center,flutter,Vector2(1-fold*0.15+_follow*0.1,1+fold*0.3-_follow*0.15))
	draw_texture_rect(preload("res://assets/illustrations/codex.svg"), Rect2(-70,-50,140,96),false,
		Color.SALMON if hit_t>0 else Color.WHITE)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	draw_circle(center,17,INK,true,-1,true)
	draw_circle(center,13,PAPER,true,-1,true)
	var gaze := Vector2(facing,-0.5)
	if is_instance_valid(target):
		gaze = (to_local(target.global_position)-center).normalized()
	var iris := center + gaze*4
	draw_circle(iris,8,RED_BRIGHT if phase>=2 else RED,true,-1,true)
	draw_circle(iris,4.8,INK,true,-1,true)
	draw_circle(iris+Vector2(2,-2),1.8,PAPER,true,-1,true)
	if seal_open:
		draw_arc(center,20,-PI/2,-PI/2+TAU*seal_t/maxf(seal_duration,0.01),40,RED_BRIGHT,4,true)
	if hit_t>0 or clang_t>0:
		draw_arc(center,23,0,TAU,28,PAPER,3,true)
	if phase >= 2 and state == State.WINDUP_SLAM:
		var x := slam_x + _spread * 142.0 - global_position.x
		CombatFx.warning_path(self, Vector2(x, -96), Vector2(x, 15), k, 3)
	if state == State.RUPTURE and not _rupture_struck:
		var mid := _rupture_columns[1] - position.x
		for side in [-1, 1]:
			CombatFx.warning_path(self, Vector2(mid + side * 398, 12), Vector2(mid + side * 234, 12),
				(RUPTURE_TIME - state_t) / RUPTURE_WINDUP, 4)
	_draw_attack_cues()
	if touch_windup > 0 and parryable_melee:
		CombatFx.parry_glint(self, center + Vector2(24 * facing, 0))
