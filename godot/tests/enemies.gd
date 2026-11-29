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
var blotter: Blotter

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
	player.set_physics_process(false)
	player.position = Vector2(300, 297)
	player.facing = 1
	player.hp = 5
	player.ink = 60.0
	player.attack_t = 0.0
	player.attack_cd = 0.0
	player.hurt_t = 0.0
	player.dash_t = 0.0
	player.parry_t = 0.0
	blotter.hp = 6
	blotter.dead = false
	blotter.guard_up = true
	blotter.guard_t = 0.0
	blotter.block_t = 0.0
	blotter.marked_t = 0.0
	blotter.stun_t = 0.0
	blotter.attack_t = 0.0
	blotter.hit_t = 0.0
	blotter.facing = -1
	blotter.velocity = Vector2.ZERO
	blotter.target = null
	blotter.position = Vector2(500, 300)
	room.freezes.clear()
	InkFx.reset()


func _ready() -> void:
	CTL.reset_bindings()
	room = TestRoom.new()
	add_child(room)
	room.enemies_enabled = true
	var floor_body := StaticBody2D.new()
	floor_body.position = Vector2(400, 340)
	floor_body.collision_layer = 1
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(1200, 40)
	shape.shape = rect
	floor_body.add_child(shape)
	room.add_child(floor_body)
	player = preload("res://scenes/actors/player.tscn").instantiate() as Player
	player.position = Vector2(300, 280)
	room.add_child(player)
	room.bind_player(player)
	check(room.spawn_enemy("enemy.blotter", Vector2(500, 300)), "blotter card spawns through the level")
	blotter = room.enemies.back()
	blotter.set_physics_process(false)
	blotter.position = Vector2(500, 300)
	for i in 25:
		await get_tree().physics_frame
	reset()

	check(blotter.max_hp == 4 and blotter.touch_damage == 1 and is_equal_approx(blotter.shield_arc, 120.0),
		"card gives the shield 4 HP, 1 damage and a 120 degree arc")
	var def := DB.get_def(&"enemy.blotter")
	check(def != null and def.ai_profile.kind == AIProfile.Kind.SHIELDER and def.stats.shield_arc == 120.0,
		"card uses the SHIELDER role")
	check(def != null and def.tags.has("shield") and def.display_name_key == "entity.blotter.name",
		"card is tagged and localised")

	blotter.hit(2, 1, 0.0)
	check(blotter.hp == 6 and blotter.guard_up and blotter.block_t > 0.0,
		"light hit on the shield deals no damage")
	blotter.hit(2, -1, 0.0)
	check(blotter.hp == 4 and blotter.guard_up, "light hit from behind deals full damage")

	reset()
	blotter.hit(2, 1, 0.0, false, true)
	check(blotter.hp == 4 and not blotter.guard_up and is_equal_approx(blotter.guard_t, 3.0),
		"heavy hit from the front breaks the shield for three seconds and still damages")
	blotter.hit(2, 1, 0.0)
	check(blotter.hp == 2 and not blotter.guard_up, "broken shield lets the next light hit through")
	blotter._physics_process(2.9)
	check(not blotter.guard_up, "shield stays broken before three seconds")
	blotter._physics_process(0.11)
	check(blotter.guard_up, "shield returns after three seconds")
	blotter.hit(2, 1, 0.0)
	check(blotter.hp == 2 and blotter.block_t > 0.0, "restored shield blocks again")

	blotter.hit(1, 1, 0.0, true)
	check(blotter.hp == 1 and blotter.guard_up, "raw blast damage ignores the shield")
	reset()
	blotter.hit(2, -1, 0.0, false, true)
	check(blotter.hp == 4 and blotter.guard_up, "heavy hit from behind neither breaks nor blocks")
	reset()
	blotter.guard_up = false
	blotter.guard_t = 2.0
	blotter.mark()
	blotter.hit(2, 1, 0.0)
	check(blotter.hp == 3 and blotter.marked_t == 0.0, "mark boosts a hit through a broken shield")

	reset()
	player.position = Vector2(300, 297)
	blotter.position = Vector2(330, 297)
	blotter.target = player
	blotter.attack_dir = -1.0
	player.parry_t = Player.PARRY_WINDOW
	blotter._strike()
	check(player.hp == 5 and is_equal_approx(player.ink, 80.0) and is_equal_approx(blotter.stun_t, 0.5),
		"shield bash can be parried for 20 ink and a stun")
	reset()
	blotter.position = Vector2(330, 297)
	blotter.target = player
	blotter.attack_dir = -1.0
	blotter._strike()
	check(player.hp == 4 and is_equal_approx(player.ink, 40.0), "unparried shield bash deals one damage")

	reset()
	blotter.facing = -1
	blotter.target = player
	player.position = blotter.position + Vector2(220, 0)
	blotter._physics_process(0.1)
	blotter._physics_process(0.1)
	check(blotter.facing == -1, "shield does not snap to a player who crossed behind it")
	blotter._physics_process(0.11)
	check(blotter.facing == 1, "shield turns after a short delay")

	reset()
	player.weapon = WDB.get_weapon(&"weapon.blade")
	blotter.position = player.position + Vector2(40, 0)
	blotter.facing = -1
	await get_tree().physics_frame
	check(player._try_attack(false), "light swing starts for the shield check")
	player._strike()
	check(blotter.hp == 6 and blotter.block_t > 0.0 and is_equal_approx(player.ink, 60.0),
		"player light hit is blocked without ink")
	reset()
	player.weapon = WDB.get_weapon(&"weapon.blade")
	player.ink = 100.0
	blotter.position = player.position + Vector2(40, 0)
	blotter.facing = -1
	await get_tree().physics_frame
	check(player._try_attack(true), "heavy swing starts for the shield check")
	player._strike()
	check(blotter.hp == 4 and not blotter.guard_up and is_equal_approx(player.ink, 87.0),
		"player heavy hit breaks the shield and earns heavy ink")
	reset()
	player.weapon = WDB.get_weapon(&"weapon.blade")
	blotter.position = player.position + Vector2(40, 0)
	blotter.facing = 1
	await get_tree().physics_frame
	check(player._try_attack(false), "light swing starts behind the shield")
	player._strike()
	check(blotter.hp == 5 and is_equal_approx(player.ink, 67.0),
		"player hit from behind bypasses the shield and earns ink")

	print("ENEMIES: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
