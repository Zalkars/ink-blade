extends Node2D

class TestRoom extends Level:
	var freezes: Array[float] = []
	var debug_rules := {"damage": false, "god": false, "flight": false}

	func _ready() -> void:
		pass

	func freeze(seconds: float) -> void:
		freezes.append(seconds)

	func add_combo() -> void:
		pass

var checks := 0
var failures := 0
var room: TestRoom
var player: Player
var grunt: Grunt

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("  %s %s" % ["OK" if ok else "FAIL", label])

func reset() -> void:
	CTL._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	CTL.clear_touch()
	CTL.update(0.0)
	player.respawn()
	player.parry_window = Player.PARRY_WINDOW
	player.set_physics_process(false)
	player.position = Vector2(300, 297)
	player.facing = -1 # The light must not interrupt the enemy used for incoming-hit tests.
	player.ink = 40.0
	grunt.position = player.position + Vector2(24, 0)
	grunt.target = player
	grunt.attack_dir = -1.0
	grunt.touch_cd = 0.8
	grunt.attack_t = 0.0
	grunt.stun_t = 0.0
	grunt.parryable_melee = true
	grunt.velocity = Vector2.ZERO
	room.freezes.clear()
	InkFx.reset()

func press() -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_J
	event.keycode = KEY_J
	event.pressed = true
	CTL._input(event)
	CTL.update(0.0)
	player._handle_weapon_input(0.0)
	CTL.edge["attack"] = false

func advance(seconds: float) -> void:
	var remaining := seconds
	while remaining > 0.000001:
		var dt := minf(remaining, 1.0 / 120.0)
		player._physics_process(dt)
		remaining -= dt

func _ready() -> void:
	CTL.reset_bindings()
	room = TestRoom.new()
	add_child(room)
	var floor_body := StaticBody2D.new()
	floor_body.position = Vector2(400, 340)
	floor_body.collision_layer = 1
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(800, 40)
	shape.shape = rect
	floor_body.add_child(shape)
	room.add_child(floor_body)
	player = preload("res://scenes/actors/player.tscn").instantiate() as Player
	player.position = Vector2(300, 280)
	room.add_child(player)
	grunt = preload("res://scenes/actors/grunt.tscn").instantiate() as Grunt
	room.add_child(grunt)
	grunt.set_physics_process(false)
	for i in 25:
		await get_tree().physics_frame
	reset()
	check(is_equal_approx(player.parry_window, 0.14), "default window is 0.14 seconds")
	press()
	check(is_equal_approx(player.parry_t, 0.14) and player.attack_t > 0.0,
		"keyboard press arms parry and immediately starts the free light")
	advance(0.139)
	grunt._strike()
	check(player.hp == 5 and player.ink == 60.0, "melee at 139 ms prevents damage and gives exactly 20 ink")
	check(is_equal_approx(grunt.stun_t, 0.5) and grunt.attack_t == 0.0, "parry cancels the enemy attack and stuns for 0.5 s")
	check(room.freezes == [0.06] and InkFx.flash_color == Color.WHITE and InkFx.flash > 0.0
		and InkFx.shake == 3.0 and not InkFx.rings.is_empty(), "success has 0.06 hitstop, white flash, ring and small shake")
	check(player.parry_t == 0.0 and player.attack_t == 0.0 and not player.heavy_ready and not player._attack_down,
		"success consumes window and cancels light and heavy preparation")
	check(not player.try_parry(&"melee", grunt) and player.ink == 60.0, "same press cannot reward a second parry")
	var frozen_pos := grunt.position
	grunt._physics_process(0.49)
	check(grunt.position == frozen_pos and grunt.stun_t > 0.0, "enemy cannot move or attack during stun")
	grunt._physics_process(0.01)
	check(is_zero_approx(grunt.stun_t), "stun expires at half a second")

	reset()
	press()
	advance(0.141)
	grunt._strike()
	check(player.hp == 4 and player.ink == 20.0, "melee at 141 ms deals normal damage and spills 20 ink")
	reset()
	press()
	advance(0.15)
	check(not player.try_parry(&"melee") and player.hp == 5 and player.ink == 40.0
		and player.attack_step == 1, "a missed parry remains a normal light with no extra penalty")
	reset()
	press()
	advance(0.10)
	CTL.edge["attack"] = true
	player._handle_weapon_input(0.0)
	CTL.edge["attack"] = false
	check(player.parry_t < 0.05, "pressing again during recovery does not refresh the window")
	reset()
	press()
	check(not player.try_parry(&"hazard") and not player.try_parry(&"grab"), "hazard and grab cannot be parried")
	player.take_damage(1, 1.0)
	check(player.hp == 4 and player.ink == 20.0 and player.parry_t == 0.0, "legacy hazard callers bypass parry and clear its window")

	for blocked in ["hurt_t", "dash_t", "dead"]:
		reset()
		player.set(blocked, true if blocked == "dead" else 0.1)
		press()
		check(player.parry_t == 0.0 and not player.try_parry(&"melee"), "cannot arm parry while " + blocked)
	reset()
	press()
	player.iframes = 0.1
	check(not player.try_parry(&"melee") and player.ink == 40.0, "invulnerability cannot farm parry rewards")
	reset()
	player.ink = 95
	press()
	grunt._strike()
	check(player.ink == 100.0, "parry reward respects ink maximum")
	reset()
	press()
	player.respawn()
	check(player.parry_t == 0.0, "respawn clears parry")
	press()
	player.equip_weapon("weapon.blade")
	check(player.parry_t == 0.0, "equip clears parry")

	var def := DB.get_def(&"enemy.grunt").duplicate(true) as EntityDef
	def.stats.parryable_melee = false
	reset()
	grunt.configure(def)
	press()
	grunt._strike()
	check(player.hp == 4 and grunt.stun_t == 0.0, "card parryable_melee=false is respected")

	for kind in ["bolt", "wave", "drop"]:
		reset()
		var projectile: EnemyProjectile
		match kind:
			"bolt": projectile = InkBolt.new()
			"wave": projectile = InkWave.new()
			"drop":
				projectile = InkDrop.new()
				projectile.falling = true
		projectile.position = Vector2(500, 200)
		projectile.source = grunt
		room.add_child(projectile)
		projectile.set_physics_process(false)
		press()
		projectile._on_body_entered(player)
		check(projectile.is_queued_for_deletion() and player.hp == 5 and player.ink == 60.0,
			kind + " collision destroys projectile and awards 20, not 5 or 25")
		projectile._on_body_entered(player)
		check(player.ink == 60.0 and grunt.stun_t == 0.5, kind + " cannot reward twice and stuns its source")

	reset()
	var blocked_bolt := InkBolt.new()
	blocked_bolt.parryable = false
	room.add_child(blocked_bolt)
	blocked_bolt.set_physics_process(false)
	press()
	blocked_bolt._on_body_entered(player)
	check(player.hp == 4 and player.ink == 20.0, "non-parryable projectile deals normal damage")
	reset()
	var dodged := InkBolt.new()
	room.add_child(dodged)
	dodged.set_physics_process(false)
	press()
	player.dash_t = 0.1
	dodged._on_body_entered(player)
	check(not dodged._done and player.ink == 40.0 and player.hp == 5, "dash keeps projectile and gives no reward")
	dodged.queue_free()

	reset()
	var boss := Keeper.new()
	boss.position = Vector2(500, 297)
	room.add_child(boss)
	boss.set_physics_process(false)
	boss.target = player
	boss.engaged = true
	boss.state = Keeper.State.WINDUP_SWEEP
	var wave := InkWave.new()
	wave.source = boss
	wave.position = Vector2(500, 200)
	room.add_child(wave)
	wave.set_physics_process(false)
	press()
	wave._on_body_entered(player)
	check(boss.seal_open and boss.seal_t == Keeper.SEAL_TIME and boss.state == Keeper.State.RECOVER
		and boss.stun_t == 0.5, "boss projectile parry opens seal, interrupts attack and stuns")
	boss.stun_t = 0.0
	boss.state = Keeper.State.STAGGER
	boss.on_parried(0.5)
	check(boss.state == Keeper.State.STAGGER, "parry cannot skip the boss phase transition")
	boss.queue_free()

	reset()
	var blot := Blot.new()
	blot.position = player.position + Vector2(24, 0)
	blot.target = player
	room.add_child(blot)
	blot.set_physics_process(false)
	blot._touch_player(-24)
	check(player.hp == 5 and is_equal_approx(blot.attack_t, 0.12), "blot contact telegraphs for 0.12 seconds")
	press()
	blot._physics_process(0.121)
	check(player.hp == 5 and player.ink == 60 and blot.stun_t == 0.5, "blot contact can be parried")
	blot.queue_free()

	reset()
	var glint_bolt := InkBolt.new()
	room.add_child(glint_bolt)
	glint_bolt.set_physics_process(false)
	await get_tree().physics_frame
	glint_bolt.position = player.position + Vector2(14 + InkBolt.RADIUS + InkBolt.SPEED * 0.121, 0)
	glint_bolt.update_parry_glint(Vector2(-InkBolt.SPEED, 0), InkBolt.RADIUS)
	check(not glint_bolt.parry_glint, "projectile glint stays off before 0.12 s contact horizon")
	glint_bolt.position = player.position + Vector2(14 + InkBolt.RADIUS + InkBolt.SPEED * 0.119, 0)
	glint_bolt.update_parry_glint(Vector2(-InkBolt.SPEED, 0), InkBolt.RADIUS)
	check(glint_bolt.parry_glint, "white projectile glint begins at the 0.12 s contact horizon")
	glint_bolt.parryable = false
	glint_bolt.update_parry_glint(Vector2(-InkBolt.SPEED, 0), InkBolt.RADIUS)
	check(not glint_bolt.parry_glint, "unparryable projectile never shows the white cue")
	glint_bolt.queue_free()

	reset()
	CTL.touch_enter("attack")
	CTL.update(0.0)
	player._handle_weapon_input(0.0)
	CTL.touch_exit("attack")
	CTL.update(0.0)
	check(is_equal_approx(player.parry_t, 0.14), "touch uses the same attack edge and default window")
	grunt._strike()
	check(player.hp == 5 and player.ink == 60, "touch attack successfully parries melee")
	reset()
	player.parry_window = 0.20
	press()
	advance(0.19)
	grunt._strike()
	check(player.hp == 5 and player.ink == 60, "configurable 0.20 s assist window, without adding difficulty UI")

	print("PARRY_RESULT=%s (%d checks)" % ["OK" if failures == 0 else "FAIL", checks])
	get_tree().quit(0 if failures == 0 else 1)
