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
	dummy.set_physics_process(false)
	await get_tree().process_frame

	if "--motion" in OS.get_cmdline_user_args():
		await _motion_gallery()
		get_tree().quit()
		return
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
	await _variants()
	await _warden_cases()
	await _projectile_cases()
	await _clear()
	await _lineup()
	dummy.queue_free()
	await get_tree().process_frame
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
	p.set_physics_process(false)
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
	p._visual.run_phase = 0.6
	for i in 30:
		p._visual.t += 1.0 / 60.0
		p._visual.scarf_step()
	p._visual.stride = 1.0
	await _shot("player_run")
	p._visual.stride = 0.0
	p._visual.vx = 0.0
	p._visual.grounded = false
	p._visual.vy = -260.0
	for i in 24:
		p._visual.t += 1.0 / 60.0
		p._visual.scarf_step()
	p._visual.airborne = 1.0
	await _shot("player_jump")
	p._visual.airborne = 0.0
	p._visual.grounded = true
	p._visual.vy = 0.0
	p._visual.run_phase = 2.4
	for i in 30:
		p._visual.t += 1.0 / 60.0
		p._visual.scarf_step()

	p._visual.attack = {"step": 1, "dir": "fwd", "t": 0.03, "windup": 0.05, "active": 0.10}
	await _shot("player_windup")
	p._visual.attack = {"step": 1, "dir": "fwd", "t": 0.14, "windup": 0.05, "active": 0.10}
	await _shot("player_swing")
	p._visual.attack = {"step": 3, "dir": "fwd", "t": 0.18, "windup": 0.07, "active": 0.12}
	await _shot("player_swing3")
	p._visual.attack = {"step": 1, "dir": "up", "t": 0.13, "windup": 0.05, "active": 0.10}
	await _shot("player_up")
	p._visual.attack = {"step": 1, "dir": "down", "t": 0.13, "windup": 0.05, "active": 0.10}
	p._visual.grounded = false
	await _shot("player_down")
	p._visual.grounded = true
	p._visual.weapon_id = "weapon.brush"
	p._visual.attack = {"step":3,"dir":"fwd","t":0.11,"windup":0.18,"active":0.36}
	await _shot("player_brush_raise")
	p._visual.attack.t = 0.36
	await _shot("player_brush_hit")
	p._visual.weapon_id = "weapon.blade"
	p._visual.attack = null
	p._visual.dash_active = true
	p._visual.dash_pose = 1.0
	p._visual.iframes = 0.1
	await _shot("player_dash")
	p._visual.dash_active = false
	p._visual.dash_pose = 0.0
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
	s._gaze = Vector2(-0.9,0.45)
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
	k.facing = -1
	await _shot("keeper_left")
	k.facing = 1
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
	k.open_seal(2.0)
	_cue(k)
	await _shot("keeper_seal")
	k.phase = 2
	k.seal_open = false
	k.state = Keeper.State.STAGGER
	k.state_t = 0.5
	_cue(k)
	await _shot("keeper_phase2")


func _warden_cases() -> void:
	await _clear()
	var w := _spawn("res://scenes/actors/warden.tscn", Vector2(5200, Warden.FLOOR_Y)) as Warden
	cam.zoom = Vector2(2.5, 2.5)
	cam.position = w.position + Vector2(0, -106)
	cam.force_update_scroll()
	dummy.position = w.position + Vector2(-134, -54)
	_cue(w)
	w.facing = -1
	w.state_t = 0.12
	w.state = Warden.State.WINDUP_WAVE
	await _shot("warden_wave")
	w.state = Warden.State.WINDUP_GEYSER
	w.geyser_xs = [5070.0, 5330.0]
	await _shot("warden_warning")
	w.state = Warden.State.RECOVER
	w.geyser_t = Warden.GEYSER_TIME
	await _shot("warden_geyser")
	w.geyser_t = 0.0
	w.chain_t = 0.5
	w.puddle_x = 5310.0
	w.puddle_live = 1.0
	w.core_open = true
	w.phase = 2
	await _shot("warden_chain")
	cam.position = C
	cam.zoom = Vector2(3, 3)
	cam.force_update_scroll()
	dummy.position = Vector2(560, 317)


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

func _variants() -> void:
	for kind in [EliteMod.ARMORED, EliteMod.FRENZIED, EliteMod.TWIN, EliteMod.WARDED, EliteMod.VOLATILE]:
		await _clear()
		var scene := "grunt"
		if kind == EliteMod.WARDED:
			scene = "sentry"
		elif kind == EliteMod.VOLATILE:
			scene = "blot"
		var actor := _spawn("res://scenes/actors/%s.tscn" % scene)
		if "facing" in actor:
			actor.set("facing",1)
		EliteMod.apply(actor,kind)
		_cue(actor)
		await _shot(String(kind))
	await _clear()
	var book := _spawn("res://scenes/actors/vault.tscn") as Keeper
	_cue(book)
	await _shot("vault_idle")

# All production sprites at one zoom for comparing sizes and silhouettes.
func _lineup() -> void:
	cam.position = C
	cam.zoom = Vector2(1.65,1.65)
	cam.force_update_scroll()
	var scenes := ["grunt","sentry","blot","blot","blotter","smudge","renegade",
		"worm","golem","grunt","grunt","grunt","sentry","blot","keeper","warden","vault"]
	var kinds := [EliteMod.ARMORED,EliteMod.FRENZIED,EliteMod.TWIN,EliteMod.WARDED,EliteMod.VOLATILE]
	var feet := [20,34,20,14,20,32,22,20,22,20,20,20,34,20,20,0,20]
	var cast: Array[Node2D] = []
	for i in scenes.size():
		var offset := Vector2((i%7-3)*106, -113 if i<7 else 5)
		if i >= 14:
			offset = Vector2((i-15)*242,175)
		var actor := _spawn("res://scenes/actors/%s.tscn" % scenes[i],C+offset-Vector2(0,feet[i]))
		cast.append(actor)
		if "facing" in actor:
			actor.set("facing",1)
		if i == 3:
			actor.scale = Vector2.ONE*0.72
		if actor is Worm:
			actor.state = Worm.State.SURFACE
			actor.rise = 1.0
		if i >= 9 and i < 14:
			EliteMod.apply(actor,kinds[i-9])
		_cue(actor)
	await _shot("lineup")
	for actor in cast:
		actor.queue_free()
	await get_tree().process_frame

# Render the same production draw routines at 30 fps. A common timebase keeps
# anticipation, contact and recovery reproducible independently of GPU speed.
func _motion_gallery() -> void:
	var directory := OUT.path_join("motion")
	DirAccess.make_dir_recursive_absolute(directory)
	var heroes: Array[Player] = []
	for i in 4:
		var actor := _spawn("res://scenes/actors/player.tscn",C+Vector2(-112+(i%2)*210,-40 if i<2 else 72)) as Player
		actor.set_physics_process(false)
		actor._process(0.0)
		actor.set_process(false)
		actor._visual.reset_scarf()
		actor._visual.ground_y = actor.position.y+23
		heroes.append(actor)
	cam.force_update_scroll()
	for frame in 90:
		var sec := frame/30.0
		for i in 4:
			var a = heroes[i]._visual
			var cycle := fmod(sec,1.5)
			a.t = sec
			a.vx = 158.0 if i==0 else 0.0
			a.vy = 0.0
			a.run_phase = sec*TAU*3
			a.grounded = true
			a.attack = null
			a.blink_t = 1.24-sec + 0.035*i
			if i==1:
				for j in 3:
					var d := cycle-0.25-j*0.34
					if d>=0 and d<0.33:
						a.attack = {"step":j+1,"dir":"fwd","t":d,"windup":0.07,"active":0.12,"recover":0.14}
			elif i==2:
				var jump := clampf((cycle-0.2)/0.82,0,1)
				a.grounded = jump<=0 or jump>=1
				a.vy = 470*(2*jump-1) if not a.grounded else 0
				heroes[i].position.y = C.y+72-33*sin(PI*jump)
				a.y = heroes[i].position.y-23
				if cycle>=0.28 and cycle<0.64:
					a.attack = {"step":1,"dir":"up","t":cycle-0.28,"windup":0.06,"active":0.15,"recover":0.15}
				elif cycle>=0.68 and cycle<0.99:
					a.attack = {"step":1,"dir":"down","t":cycle-0.68,"windup":0.05,"active":0.12,"recover":0.14}
			elif i==3:
				a.weapon_id = "weapon.brush"
				if cycle>0.34 and cycle<1.26:
					a.attack = {"step":3,"dir":"fwd","t":cycle-0.34,"windup":0.18,"active":0.36,"recover":0.38}
			a.advance_motion(1.0/30,a.grounded,false)
			a.scarf_step()
			a.scarf_step()
			heroes[i].queue_redraw()
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(directory.path_join("hero%03d.png"%frame))
	for hero in heroes:
		hero.queue_free()
	await get_tree().process_frame
	cam.zoom = Vector2(1.65,1.65)
	cam.force_update_scroll()
	var actors: Array[Node2D] = []
	var scenes := ["grunt","blot","blotter","smudge","sentry","worm","golem","renegade","keeper","warden","vault"]
	var offsets := [Vector2(-293,-125),Vector2(-157,-125),Vector2(-26,-125),Vector2(103,-145),
		Vector2(252,-145),Vector2(-299,-16),Vector2(-135,-16),Vector2(56,-16),
		Vector2(-274,160),Vector2(0,180),Vector2(250,160)]
	for i in scenes.size():
		var a := _spawn("res://scenes/actors/%s.tscn"%scenes[i],C+offsets[i])
		a.set_physics_process(false)
		if "facing" in a:
			a.set("facing",1)
		actors.append(a)
	for frame in 90:
		var sec := frame/30.0
		var cycle := fmod(sec,1.5)
		var walk := (1.0-smoothstep(0.32,0.65,cycle))+smoothstep(1.25,1.5,cycle)
		for a in actors:
			if "_wob" in a:
				a.set("_wob",sec)
			if "_t" in a:
				a.set("_t",sec)
			if "_stride" in a:
				a.set("_stride",sec*TAU*2)
			a.set("velocity",Vector2(72*walk,0))
			a.queue_redraw()
		var dog := actors[0] as Grunt
		dog._visual.leg_phase = sec*TAU*3
		dog.attack_t = 1.1-cycle if cycle>0.72 and cycle<1.1 else 0.0
		var blob := actors[1] as Blot
		blob.position.y = C.y-125-31*absf(sin(cycle*TAU))
		blob.velocity.y = -220*cos(cycle*TAU)*signf(sin(cycle*TAU))
		actors[2].set("attack_t",1.24-cycle if cycle>0.82 and cycle<1.24 else 0.0)
		var smudge := actors[3] as Smudge
		smudge.position.y = C.y-145+sin(sec*TAU)*7
		smudge._pen_angle = -0.5+sin(sec*TAU)*0.45
		var sentry := actors[4] as Sentry
		sentry.position.y = C.y-145+sin(sec*TAU*2)*4
		sentry.shot_dir = Vector2.RIGHT
		sentry.recoil_t = clampf(0.22-fmod(sec,0.75),0,0.22)
		sentry.muzzle_t = maxf(0,sentry.recoil_t-0.1)
		sentry._gaze = Vector2(1,sin(sec*TAU)*0.5)
		var worm := actors[5] as Worm
		worm.state = Worm.State.EMERGE
		worm.rise = smoothstep(0,0.33,cycle)*(1-smoothstep(1.16,1.48,cycle))
		worm._jaw = maxf(0,sin((cycle-0.1)*TAU))
		var golem := actors[6] as Golem
		golem.state = Golem.State.RAISE if cycle<1.0 else (Golem.State.SLAM if cycle<1.18 else Golem.State.RECOVER)
		golem.state_t = (1-cycle)*golem.slam_time if cycle<1 else (1.18-cycle if cycle<1.18 else Golem.RECOVER_TIME-(cycle-1.18))
		var duelist := actors[7] as Renegade
		duelist.state = Renegade.State.APPROACH if cycle<0.4 else (Renegade.State.LUNGE if cycle<0.9 else Renegade.State.RECOVER)
		duelist.attack_t = maxf(0,0.9-cycle)
		duelist.state_t = maxf(0,1.45-cycle)
		for i in [8,10]:
			var boss := actors[i] as Keeper
			boss.state = Keeper.State.WINDUP_SWEEP if cycle<1 else Keeper.State.RECOVER
			boss.state_t = (1-cycle)*boss._windup_time() if cycle<1 else 1.5-cycle
			boss._follow = clampf(1-(cycle-1)*3.4,0,1) if cycle>=1 else 0
		var w := actors[9] as Warden
		w.state = Warden.State.WINDUP_WAVE if cycle<1 else Warden.State.RECOVER
		w.state_t = (1-cycle)*w.windup
		w._last_hand = Vector2(66,-13)
		w._release = clampf(1-(cycle-1)*3.5,0,1) if cycle>=1 else 0
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(directory.path_join("mobs%03d.png"%frame))
	for actor in actors:
		actor.queue_free()
	await get_tree().process_frame
	print("MOTION done")
