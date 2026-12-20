extends Node2D

## Temporary visual gallery for actor review. Not part of the test suite.
## Godot --path godot res://tests/_actors.tscn

const OUT := "res://../builds/actors/after/"
const C := Vector2(320.0, 300.0)

var cam: Camera2D
var dummy: Player
var current: Node2D


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(OUT)
	cam = Camera2D.new()
	cam.position = C
	cam.zoom = Vector2(3.0, 3.0)
	add_child(cam)
	cam.make_current()
	dummy = preload("res://scenes/actors/player.tscn").instantiate() as Player
	dummy.position = Vector2(560.0, 317.0)
	dummy.set_physics_process(false)
	dummy.set_process(false)
	dummy.visible = false
	add_child(dummy)
	await get_tree().process_frame

	await _player_cases()
	await _grunt_cases()
	await _blot_cases()
	await _blotter_cases()
	await _sentry_cases()
	await _smudge_cases()
	await _renegade_cases()
	await _worm_cases()
	await _golem_cases()
	await _keeper_cases()
	await _projectile_cases()
	print("GALLERY done")
	get_tree().quit()


func _clear() -> void:
	if current != null and is_instance_valid(current):
		current.queue_free()
	current = null
	InkFx.reset()
	for child in get_children():
		if child == cam or child == dummy:
			continue
		if child is EnemyProjectile:
			child.queue_free()
	# CombatFx climbs past a parentless gallery and attaches to the Window root.
	_purge_combat_fx(get_tree().root)
	await get_tree().process_frame


func _purge_combat_fx(node: Node) -> void:
	for child in node.get_children():
		if child is CombatFx or String(child.name).contains("CombatStains"):
			child.queue_free()
		else:
			_purge_combat_fx(child)


func _spawn(scene: String, pos := C) -> Node2D:
	var node := (load(scene) as PackedScene).instantiate() as Node2D
	node.position = pos
	node.set_physics_process(false)
	add_child(node)
	# Enemy poses must not simulate; otherwise a worm bite emits dust into the
	# next "frozen" shot. The player keeps physics so its scarf and weapon state
	# are synced for the pose.
	if not node is Player:
		node.set_physics_process(false)
	current = node
	return node


func _cue(node: Node2D, wob := 1.7) -> void:
	if "target" in node:
		node.set("target", dummy)
	if "_wob" in node:
		node.set("_wob", wob)
	if "_t" in node:
		node.set("_t", wob)
	node.queue_redraw()


func _shot(name: String) -> void:
	if current != null and is_instance_valid(current):
		current.queue_redraw()
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(OUT.path_join(name + ".png"))
	print("SHOT ", name)


func _player_cases() -> void:
	await _clear()
	var p := _spawn("res://scenes/actors/player.tscn", Vector2(C.x, 317.0)) as Player
	# One real sync pass picks the equipped blade and its trail color before the
	# gallery freezes the player and drives the pose by hand.
	p._process(0.0)
	p.set_process(false)
	p._visual.x = C.x - 14.0
	p._visual.y = 317.0 - 23.0
	p._visual.ground_y = 317.0 + 23.0
	p._visual.t = 1.7
	p._visual.grounded = true
	p._visual.run_phase = 2.4
	p._visual.reset_scarf()
	for i in 120:
		p._visual.t += 1.0 / 60.0
		p._visual.scarf_step()
	await _shot("player_idle")
	p._visual.vx = 120.0
	p._visual.run_phase = 1.15
	for i in 30:
		p._visual.t += 1.0 / 60.0
		p._visual.scarf_step()
	await _shot("player_run")
	p._visual.vx = 0.0
	p._visual.grounded = false
	p._visual.vy = -260.0
	for i in 24:
		p._visual.t += 1.0 / 60.0
		p._visual.scarf_step()
	await _shot("player_jump")
	p._visual.grounded = true
	p._visual.vy = 0.0
	p._visual.run_phase = 2.4
	for i in 30:
		p._visual.t += 1.0 / 60.0
		p._visual.scarf_step()

	p._visual.attack = {"step": 1, "dir": "fwd", "t": 0.08, "windup": 0.05, "active": 0.10}
	await _shot("player_windup")
	p._visual.attack = {"step": 1, "dir": "fwd", "t": 0.14, "windup": 0.05, "active": 0.10}
	await _shot("player_swing")
	p._visual.attack = {"step": 3, "dir": "fwd", "t": 0.18, "windup": 0.07, "active": 0.12}
	await _shot("player_swing3")
	p._visual.attack = {"step": 1, "dir": "up", "t": 0.13, "windup": 0.05, "active": 0.10}
	await _shot("player_up")
	p._visual.attack = {"step": 1, "dir": "down", "t": 0.13, "windup": 0.05, "active": 0.10}
	await _shot("player_down")
	p._visual.attack = null
	p._visual.dash_active = true
	p._visual.iframes = 0.1
	await _shot("player_dash")
	p._visual.dash_active = false
	p._visual.iframes = 0.0
	p._visual.hurt_t = 0.2
	p._visual.squash = 1.08
	await _shot("player_hurt")
	p._visual.hurt_t = 0.0
	p._visual.squash = 0.91
	p._visual.healing = true
	p._visual.heal_t = 0.5
	await _shot("player_heal")


func _grunt_cases() -> void:
	await _clear()
	var g := _spawn("res://scenes/actors/grunt.tscn") as Grunt
	g.max_hp = 2
	g.hp = 1
	g.facing = 1
	_cue(g)
	await _shot("grunt_idle")
	g.attack_t = 0.30
	g.attack_dir = 1.0
	_cue(g)
	await _shot("grunt_windup")
	g.attack_t = 0.10
	_cue(g)
	await _shot("grunt_swing")


func _blot_cases() -> void:
	await _clear()
	var b := _spawn("res://scenes/actors/blot.tscn") as Blot
	b.max_hp = 3
	b.hp = 2
	_cue(b)
	await _shot("blot_idle")
	b.attack_t = 0.06
	_cue(b)
	await _shot("blot_attack")
	b.generation = 1
	b.scale = Vector2(0.72, 0.72)
	b.max_hp = 1
	b.hp = 1
	b.attack_t = 0.0
	_cue(b)
	await _shot("blot_small")


func _blotter_cases() -> void:
	await _clear()
	var b := _spawn("res://scenes/actors/blotter.tscn") as Blotter
	b.max_hp = 4
	b.hp = 3
	b.facing = 1
	_cue(b)
	await _shot("blotter_idle")
	b.attack_t = 0.32
	b.attack_dir = 1.0
	_cue(b)
	await _shot("blotter_windup")
	b.attack_t = 0.10
	_cue(b)
	await _shot("blotter_bash")
	b.attack_t = 0.0
	b.guard_up = false
	b.guard_t = 1.0
	_cue(b)
	await _shot("blotter_broken")


func _sentry_cases() -> void:
	await _clear()
	var s := _spawn("res://scenes/actors/sentry.tscn") as Sentry
	s.max_hp = 3
	s.hp = 2
	_cue(s)
	await _shot("sentry_idle")
	s.shoot_t = 0.18
	s._visual.look_pos = dummy.global_position - s.global_position
	_cue(s)
	await _shot("sentry_charge")
	s.shoot_t = 1.6
	s.recoil_t = 0.12
	s.muzzle_t = 0.12
	s.burst_left = 2
	s.shot_dir = Vector2(-0.8, 0.4)
	s.target = null
	s._visual.look_pos = Vector2(-60.0, 30.0)
	s.queue_redraw()
	await _shot("sentry_fire")


func _smudge_cases() -> void:
	await _clear()
	var s := _spawn("res://scenes/actors/smudge.tscn", Vector2(C.x, 240.0)) as Smudge
	s.max_hp = 2
	s.hp = 1
	_cue(s)
	await _shot("smudge_hover")
	s.state = Smudge.State.CAST
	s.cast_t = 0.4
	s.target_pos = Vector2(C.x + 30.0, 180.0)
	_cue(s)
	await _shot("smudge_cast")
	s.state = Smudge.State.FLEE
	s._flee_dir = 1.0
	_cue(s)
	await _shot("smudge_flee")


func _renegade_cases() -> void:
	await _clear()
	var r := _spawn("res://scenes/actors/renegade.tscn") as Renegade
	r.max_hp = 5
	r.hp = 3
	r.facing = 1
	_cue(r)
	await _shot("renegade_idle")
	r.state = Renegade.State.STANCE
	r.state_t = 0.08
	_cue(r)
	await _shot("renegade_stance")
	r.state = Renegade.State.LUNGE
	r.attack_t = 0.12
	r.attack_dir = 1.0
	r.state_t = 0.0
	_cue(r)
	await _shot("renegade_lunge")
	r.state = Renegade.State.SPIN
	r.attack_t = 0.25
	_cue(r)
	await _shot("renegade_spin")
	r.state = Renegade.State.APPROACH
	r.stun_t = 1.0
	r.guard_break_t = 1.0
	_cue(r)
	await _shot("renegade_break")


func _worm_cases() -> void:
	await _clear()
	var w := _spawn("res://scenes/actors/worm.tscn") as Worm
	w.max_hp = 3
	w.hp = 2
	_cue(w)
	await _shot("worm_buried")
	w.state = Worm.State.TELEGRAPH
	w.state_t = 0.3
	w.emerge_pos = Vector2(C.x, C.y)
	_cue(w)
	await _shot("worm_telegraph")
	w.state = Worm.State.EMERGE
	w.state_t = 0.11
	w.rise = 1.0 - 0.11 / 0.22
	w._jaw = 0.66
	_cue(w)
	await _shot("worm_emerge")
	w.state = Worm.State.SURFACE
	w.state_t = 1.0
	w.rise = 1.0
	_cue(w)
	await _shot("worm_surface")


func _golem_cases() -> void:
	await _clear()
	var g := _spawn("res://scenes/actors/golem.tscn") as Golem
	g.max_hp = 10
	g.hp = 7
	g.facing = 1
	_cue(g)
	await _shot("golem_idle")
	g.state = Golem.State.RAISE
	g.state_t = 0.12
	_cue(g)
	await _shot("golem_raise")
	g.state = Golem.State.SLAM
	g.state_t = 0.06
	_cue(g)
	await _shot("golem_slam")
	g.state = Golem.State.APPROACH
	g.armor_t = 1.0
	_cue(g)
	await _shot("golem_broken")


func _keeper_cases() -> void:
	await _clear()
	var k := _spawn("res://scenes/actors/keeper.tscn", Vector2(C.x, 300.0)) as Keeper
	k.max_hp = 40
	k.hp = 30
	k.engaged = true
	k.facing = 1
	_cue(k)
	await _shot("keeper_idle")
	k.state = Keeper.State.WINDUP_SWEEP
	k.state_t = 0.25
	_cue(k)
	await _shot("keeper_sweep")
	k.state = Keeper.State.WINDUP_SLAM
	k.state_t = 0.25
	k.slam_x = C.x
	_cue(k)
	await _shot("keeper_slam")
	k.state = Keeper.State.SUMMON
	k.state_t = 0.3
	_cue(k)
	await _shot("keeper_summon")
	k.state = Keeper.State.STALK
	k.seal_open = true
	k.seal_t = 2.0
	_cue(k)
	await _shot("keeper_seal")
	k.phase = 2
	k.seal_open = false
	k.state = Keeper.State.STAGGER
	k.state_t = 0.5
	_cue(k)
	await _shot("keeper_phase2")


func _projectile_cases() -> void:
	await _clear()
	var bolt := InkBolt.new()
	bolt.position = Vector2(C.x, C.y)
	bolt.velocity = Vector2(-360.0, -70.0)
	bolt.life = 2.4
	bolt.set_physics_process(false)
	add_child(bolt)
	current = bolt
	await _shot("bolt")

	await _clear()
	var wave := InkWave.new()
	wave.position = C
	wave.velocity = Vector2(360.0, 0.0)
	wave.set_physics_process(false)
	add_child(wave)
	current = wave
	await _shot("wave")

	await _clear()
	var drop := InkDrop.new()
	drop.position = Vector2(C.x, C.y - 60.0)
	drop.floor_y = 340.0
	drop.set_physics_process(false)
	add_child(drop)
	current = drop
	await _shot("drop_telegraph")
	drop.falling = true
	drop._t = 1.0
	drop.set_physics_process(false)
	drop.queue_redraw()
	await _shot("drop_fall")
