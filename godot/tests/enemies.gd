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
var smudge: Smudge
var renegade: Renegade
var worm: Worm
var golem: Golem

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


func reset_renegade() -> void:
	renegade.hp = renegade.max_hp
	renegade.dead = false
	renegade.state = Renegade.State.APPROACH
	renegade.state_t = 0.0
	renegade.attack_t = 0.0
	renegade.attack = Renegade.Attack.LUNGE
	renegade.attack_index = 0
	renegade.attack_dir = -1.0
	renegade.facing = -1
	renegade.stun_t = 0.0
	renegade.guard_break_t = 0.0
	renegade.deflect_t = 0.0
	renegade.hit_t = 0.0
	renegade.marked_t = 0.0
	renegade.velocity = Vector2.ZERO
	renegade.target = player
	renegade.position = Vector2(340, 300)
	player.position = Vector2(300, 297)
	player.facing = 1
	player.hp = 5
	player.ink = 60.0
	player.attack_t = 0.0
	player.attack_cd = 0.0
	player.hurt_t = 0.0
	player.dash_t = 0.0
	player.parry_t = 0.0
	player.iframes = 0.0


func reset_worm() -> void:
	worm.hp = worm.max_hp
	worm.dead = false
	worm.state = Worm.State.BURIED
	worm.state_t = Worm.BURROW_DELAY
	worm.rise = 0.0
	worm.emerge_pos = Vector2(340, 300)
	worm.hit_t = 0.0
	worm.marked_t = 0.0
	worm._struck = false
	worm.collision_layer = 0
	worm.target = player
	worm.position = Vector2(340, 300)
	player.position = Vector2(300, 297)
	player.facing = 1
	player.hp = 5
	player.ink = 60.0
	player.attack_t = 0.0
	player.attack_cd = 0.0
	player.hurt_t = 0.0
	player.dash_t = 0.0
	player.parry_t = 0.0
	player.iframes = 0.0


func reset_golem() -> void:
	for child in room.get_children():
		if child is InkWave:
			child.free()
	golem.hp = golem.max_hp
	golem.dead = false
	golem.state = Golem.State.APPROACH
	golem.state_t = 0.0
	golem.armor_t = 0.0
	golem.slam_cd = 0.0
	golem.facing = -1
	golem.hit_t = 0.0
	golem.marked_t = 0.0
	golem.stun_t = 0.0
	golem.velocity = Vector2.ZERO
	golem.target = player
	golem.position = Vector2(340, 300)
	player.position = Vector2(300, 297)
	player.facing = 1
	player.hp = 5
	player.ink = 60.0
	player.attack_t = 0.0
	player.attack_cd = 0.0
	player.hurt_t = 0.0
	player.dash_t = 0.0
	player.parry_t = 0.0
	player.iframes = 0.0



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

	room.data = {"one_ways": [
		{"x": 500, "y": 240, "w": 128, "h": 32},
		{"x": 760, "y": 240, "w": 128, "h": 32},
	]}
	room._build_tiles()
	check(room.platform_count() == 2, "test room builds two one-way platforms")
	check(room.spawn_enemy("enemy.smudge", Vector2(450, 180)), "smudge card spawns through the level")
	smudge = room.enemies.back()
	smudge.set_physics_process(false)
	smudge.target = player
	var smudge_def := DB.get_def(&"enemy.smudge")
	check(smudge.max_hp == 2 and smudge.touch_damage == 0,
		"smudge card has 2 HP and deals no damage")
	check(smudge_def != null and smudge_def.ai_profile.kind == AIProfile.Kind.DISRUPTOR,
		"smudge card uses the DISRUPTOR role")
	check(smudge_def != null and smudge_def.tags.has("air")
		and smudge_def.display_name_key == "entity.smudge.name",
		"smudge card is tagged and localised")
	check(smudge._pick_platform() == 0, "smudge picks the shelf ahead of the player")
	smudge._start_cast()
	var cell: Vector2i = room._platform_cells[0][0]
	smudge._cast(0.81)
	check(room.is_platform_erased(0) and room.erased_platform_count() == 1,
		"smudge erases one platform")
	check(room.tile_layer.get_cell_atlas_coords(cell) == Vector2i(-1, -1),
		"erased platform loses its collision tile")
	check(room.data.one_ways.size() == 2 and int(room.data.one_ways[0].w) == 128,
		"erasing does not rewrite level geometry")
	check(smudge.state == Smudge.State.FLEE and smudge.cooldown_t > 4.0,
		"after erasing smudge flees and waits for a cooldown")
	check(smudge._pick_platform() == -1 or smudge._pick_platform() != 0,
		"smudge does not pick the same shelf while it is still erased")
	var flee_x := smudge.global_position.x
	smudge._physics_process(0.2)
	check(smudge.global_position.x > flee_x, "smudge moves away from the player while fleeing")
	room._tick_erased_platforms(3.9)
	check(room.is_platform_erased(0), "platform stays erased before four seconds")
	room._tick_erased_platforms(0.11)
	check(not room.is_platform_erased(0)
		and room.tile_layer.get_cell_atlas_coords(cell) == Vector2i(InkTileset.ONE_WAY, 0),
		"platform and collision return after four seconds")
	smudge.state = Smudge.State.HOVER
	smudge.cooldown_t = 0.0
	smudge.global_position = Vector2(450, 180)
	smudge._physics_process(0.1)
	check(smudge.state == Smudge.State.CAST, "smudge starts erasing by itself")
	smudge._physics_process(0.81)
	check(room.is_platform_erased(0), "automatic cast erases the shelf")
	room._tick_erased_platforms(4.1)
	smudge.hit(1, 1, 0.0)
	check(smudge.hp == 1, "smudge takes damage from a light hit")
	smudge.hit(1, 1, 0.0)
	check(smudge.dead, "second light hit kills smudge")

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

	blotter.position = Vector2(900, 300)
	check(room.spawn_enemy("enemy.renegade", Vector2(360, 300)), "renegade card spawns through the level")
	renegade = room.enemies.back() as Renegade
	renegade.set_physics_process(false)
	var renegade_def := DB.get_def(&"enemy.renegade")
	check(renegade.max_hp == 5 and renegade.touch_damage == 1,
		"renegade card has 5 HP and 1 damage")
	check(renegade_def != null and renegade_def.ai_profile.kind == AIProfile.Kind.DUELIST,
		"renegade card uses the DUELIST role")
	check(renegade_def != null and renegade_def.tags.has("duelist")
		and renegade_def.display_name_key == "entity.renegade.name",
		"renegade card is tagged and localised")
	check(is_equal_approx(renegade.lunge_time, 0.5), "card gives the lunge a half-second telegraph")

	check(room.spawn_enemy("enemy.worm", Vector2(600, 300)), "worm card spawns through the level")
	worm = room.enemies.back() as Worm
	worm.set_physics_process(false)
	var worm_def := DB.get_def(&"enemy.worm")
	check(worm.max_hp == 3 and worm.touch_damage == 1,
		"worm card has 3 HP and 1 damage")
	check(is_equal_approx(worm.emerge_time, 0.6) and not worm.parryable_melee,
		"card gives the worm a 0.6 s dust warning and an unparryable bite")
	check(worm_def != null and worm_def.ai_profile.kind == AIProfile.Kind.BURROWER,
		"worm card uses the BURROWER role")
	check(worm_def != null and worm_def.tags.has("burrower") and worm_def.tags.has("ambush")
		and worm_def.display_name_key == "entity.worm.name",
		"worm card is tagged and localised")
	check(L10N.t("entity.worm.name") != "entity.worm.name",
		"worm display name resolves through the catalogue")
	var ru := JSON.parse_string(FileAccess.get_file_as_string("res://locale/ru.json")) as Dictionary
	var en := JSON.parse_string(FileAccess.get_file_as_string("res://locale/en.json")) as Dictionary
	var ru_strings: Dictionary = ru.get("strings", {})
	var en_strings: Dictionary = en.get("strings", {})
	check(ru_strings.get("entity.worm.name", "") != "" and en_strings.get("entity.worm.name", "") != "",
		"worm name is written in both locale files")

	check(room.spawn_enemy("enemy.golem", Vector2(600, 300)), "golem card spawns through the level")
	golem = room.enemies.back() as Golem
	golem.set_physics_process(false)
	var golem_def := DB.get_def(&"enemy.golem")
	check(golem.max_hp == 10 and golem.touch_damage == 2,
		"golem card has 10 HP and 2 damage")
	check(golem.armor == 1 and not golem.parryable_melee and golem.parryable_projectile
		and not golem.contact_damage,
		"golem card has armor and only its wave is parryable")
	check(is_equal_approx(golem.slam_time, 0.7),
		"card gives the golem a 0.7 s arm-raise warning")
	check(golem_def != null and golem_def.ai_profile.kind == AIProfile.Kind.TANK,
		"golem card uses the TANK role")
	check(golem_def != null and golem_def.tags.has("armored") and golem_def.tags.has("tank")
		and golem_def.display_name_key == "entity.golem.name",
		"golem card is tagged and localised")
	check(L10N.t("entity.golem.name") != "entity.golem.name",
		"golem display name resolves through the catalogue")
	var golem_ru := JSON.parse_string(FileAccess.get_file_as_string("res://locale/ru.json")) as Dictionary
	var golem_en := JSON.parse_string(FileAccess.get_file_as_string("res://locale/en.json")) as Dictionary
	var golem_ru_strings: Dictionary = golem_ru.get("strings", {})
	var golem_en_strings: Dictionary = golem_en.get("strings", {})
	check(golem_ru_strings.get("entity.golem.name", "") != ""
		and golem_en_strings.get("entity.golem.name", "") != "",
		"golem name is written in both locale files")

	reset_renegade()
	renegade.state = Renegade.State.STANCE
	renegade.hit(2, 1, 0.0)
	check(renegade.hp == 5 and renegade.state == Renegade.State.LUNGE and renegade.deflect_t > 0.0,
		"light hit into the stance is parried and answered with a lunge")
	renegade._physics_process(0.51)
	check(player.hp == 4, "deflected light is answered by a real lunge")
	reset_renegade()
	renegade.state = Renegade.State.STANCE
	renegade.facing = 1
	renegade.hit(2, 1, 0.0)
	check(renegade.hp == 3, "light hit from behind bypasses the stance")
	reset_renegade()
	renegade.state = Renegade.State.STANCE
	renegade.facing = 1
	renegade.hit(2, 1, 0.0, false, true)
	check(renegade.hp == 3 and renegade.stun_t == 0.0 and renegade.guard_break_t == 0.0,
		"heavy hit from behind does not break the stance")
	reset_renegade()
	renegade.state = Renegade.State.STANCE
	renegade.hit(2, 1, 0.0, false, true)
	check(renegade.hp == 3 and is_equal_approx(renegade.stun_t, 1.5),
		"heavy hit from the front breaks the stance for 1.5 seconds and still damages")
	renegade.hit(1, 1, 0.0)
	check(renegade.hp == 2, "broken stance no longer deflects light hits")
	renegade._physics_process(1.51)
	check(renegade.stun_t == 0.0, "stance break expires after 1.5 seconds")
	renegade.state = Renegade.State.STANCE
	renegade.hit(1, 1, 0.0)
	check(renegade.hp == 2 and renegade.state == Renegade.State.LUNGE,
		"restored stance parries a light hit again")

	reset_renegade()
	renegade.state = Renegade.State.STANCE
	renegade.hit(1, 1, 0.0, true)
	check(renegade.hp == 4, "raw blast damage ignores the stance")
	reset_renegade()
	renegade.state = Renegade.State.RECOVER
	renegade.mark()
	renegade.hit(2, 1, 0.0)
	check(renegade.hp == 2 and renegade.marked_t == 0.0,
		"mark boosts a hit through the open guard")

	reset_renegade()
	renegade._physics_process(0.1)
	check(renegade.state == Renegade.State.STANCE, "renegade enters the stance in range")
	renegade._physics_process(0.31)
	check(renegade.state == Renegade.State.LUNGE, "stance turns into a lunge")
	renegade._physics_process(0.51)
	check(player.hp == 4 and renegade.state == Renegade.State.RECOVER,
		"unparried lunge deals one damage and starts recovery")
	renegade._physics_process(0.56)
	renegade._physics_process(0.1)
	renegade._physics_process(0.31)
	check(renegade.state == Renegade.State.SPIN, "second stance attack is a spin")

	reset_renegade()
	renegade.state = Renegade.State.LUNGE
	renegade.attack_dir = -1.0
	renegade.facing = -1
	player.parry_t = Player.PARRY_WINDOW
	renegade._strike(true)
	check(player.hp == 5 and is_equal_approx(player.ink, 80.0) and is_equal_approx(renegade.stun_t, 0.5),
		"lunge can be parried for 20 ink and a half-second stun")
	renegade._physics_process(0.51)
	renegade._physics_process(0.6)
	check(renegade.state == Renegade.State.APPROACH,
		"parried renegade is open for half a second and then recovers")

	reset_renegade()
	renegade.state = Renegade.State.SPIN
	renegade.attack_dir = -1.0
	renegade.facing = -1
	player.parry_t = Player.PARRY_WINDOW
	renegade._strike(false)
	check(player.hp == 5 and is_equal_approx(player.ink, 80.0) and is_equal_approx(renegade.stun_t, 0.5),
		"spin can be parried for the same reward")

	reset_renegade()
	renegade.state = Renegade.State.SPIN
	renegade.attack_dir = -1.0
	renegade.facing = -1
	player.position = Vector2(400, 297)
	renegade._strike(false)
	check(player.hp == 4, "spin hits a player behind the renegade")
	reset_renegade()
	renegade.state = Renegade.State.SPIN
	renegade.attack_dir = -1.0
	renegade.facing = -1
	player.position = Vector2(400, 250)
	renegade._strike(false)
	check(player.hp == 5, "jump clears the spin")

	reset_renegade()
	renegade.state = Renegade.State.STANCE
	player.weapon = WDB.get_weapon(&"weapon.blade")
	await get_tree().physics_frame
	check(player._try_attack(false), "light swing starts against the renegade")
	player._strike()
	check(renegade.hp == 5 and is_equal_approx(player.ink, 60.0)
		and renegade.deflect_t > 0.0 and renegade.state == Renegade.State.LUNGE,
		"player light hit is parried without ink")
	reset_renegade()
	renegade.state = Renegade.State.STANCE
	player.weapon = WDB.get_weapon(&"weapon.blade")
	player.ink = 100.0
	await get_tree().physics_frame
	check(player._try_attack(true), "heavy swing starts against the renegade")
	player._strike()
	check(renegade.hp == 3 and is_equal_approx(renegade.stun_t, 1.5)
		and is_equal_approx(player.ink, 87.0),
		"player heavy hit breaks the stance and earns heavy ink")
	reset_renegade()
	renegade.state = Renegade.State.STANCE
	renegade.facing = 1
	player.weapon = WDB.get_weapon(&"weapon.blade")
	await get_tree().physics_frame
	check(player._try_attack(false), "light swing starts behind the renegade")
	player._strike()
	check(renegade.hp == 4 and is_equal_approx(player.ink, 67.0),
		"player light hit from behind bypasses the stance and earns ink")

	reset_renegade()
	renegade.state = Renegade.State.APPROACH
	renegade.hit(1, 1, 0.0)
	check(renegade.hp == 4 and renegade.state == Renegade.State.RECOVER,
		"approach is open before the renegade takes its stance")
	reset_renegade()
	renegade.state = Renegade.State.LUNGE
	renegade.hit(1, 1, 0.0)
	check(renegade.hp == 4 and renegade.state == Renegade.State.RECOVER,
		"light hit lands during the lunge telegraph")
	reset_renegade()
	renegade.attack_index = 1
	renegade.state = Renegade.State.STANCE
	renegade.state_t = 0.0
	renegade._physics_process(0.01)
	check(renegade.state == Renegade.State.SPIN, "second stance attack is the spin")

	reset_renegade()
	renegade.state = Renegade.State.RECOVER
	renegade.hit(1, 1, 0.0)
	renegade.hit(1, 1, 0.0)
	check(renegade.hp == 3, "renegade takes damage while the guard is open")
	renegade.hit(5, 1, 0.0)
	check(renegade.dead, "renegade dies at zero HP")

	reset_worm()
	check(worm.state == Worm.State.BURIED and not worm.is_exposed() and worm.collision_layer == 0
		and is_equal_approx(worm.state_t, Worm.BURROW_DELAY),
		"worm starts buried and cannot be hit")
	worm.hit(2, 1, 0.0)
	check(worm.hp == 3, "buried worm ignores damage")
	worm._physics_process(0.1)
	check(worm.state == Worm.State.BURIED,
		"worm waits a short delay under the surface before hunting")
	worm._physics_process(0.02)
	check(worm.global_position.x < 340.0 and worm.state == Worm.State.BURIED,
		"buried worm moves under the player")
	reset_worm()
	worm.state_t = 0.0
	player.position = Vector2(340, 220)
	worm._physics_process(0.1)
	check(worm.state == Worm.State.BURIED,
		"worm does not ambush a player on another floor")
	player.position = Vector2(340, 300)
	reset_worm()
	worm.state_t = 0.0
	worm._physics_process(0.1)
	check(worm.state == Worm.State.TELEGRAPH and is_equal_approx(worm.state_t, 0.6)
		and is_equal_approx(worm.emerge_pos.x, 300.0) and not worm.is_exposed(),
		"worm pins the player position for the 0.6 s dust warning")
	var pinned_x := worm.global_position.x
	worm._physics_process(0.1)
	check(is_equal_approx(worm.global_position.x, pinned_x) and not worm.is_exposed(),
		"worm stays put and invulnerable during the dust warning")
	player.position = Vector2(500, 297)
	worm._physics_process(0.51)
	check(worm.state == Worm.State.EMERGE and not worm.is_exposed() and worm.collision_layer == 4,
		"worm starts below ground when the dust ends")
	worm._physics_process(0.12)
	check(worm.is_exposed() and player.hp == 5,
		"worm becomes vulnerable only as it rises")
	worm._physics_process(0.11)
	check(worm.state == Worm.State.SURFACE and player.hp == 5,
		"moving out of the dust makes the bite miss")

	reset_worm()
	worm.state_t = 0.0
	worm._physics_process(0.1)
	worm._physics_process(0.61)
	worm._physics_process(0.23)
	check(player.hp == 4 and worm.state == Worm.State.SURFACE,
		"standing in the dust takes one bite and exposes the worm")
	worm._physics_process(0.23)
	check(player.hp == 4, "one emerge cannot bite twice")
	reset_worm()
	worm.position = Vector2(300, 300)
	worm.state = Worm.State.EMERGE
	worm.state_t = 0.1
	worm.rise = 0.5
	worm.collision_layer = 4
	player.parry_t = Player.PARRY_WINDOW
	worm._bite()
	check(player.hp == 4 and is_equal_approx(player.ink, 40.0),
		"worm bite cannot be parried and spills ink")

	reset_worm()
	worm.state = Worm.State.SURFACE
	worm.state_t = 1.2
	worm.rise = 1.0
	worm.collision_layer = 4
	worm.mark()
	worm.hit(1, 1, 0.0)
	check(worm.hp == 1 and worm.marked_t == 0.0,
		"mark boosts a hit on the surfaced worm")
	reset_worm()
	worm.state = Worm.State.EMERGE
	worm.state_t = 0.1
	worm.rise = 0.5
	worm.collision_layer = 4
	worm.hit(1, 1, 0.0)
	check(worm.state == Worm.State.SURFACE and is_equal_approx(worm.rise, 1.0)
		and is_equal_approx(worm.state_t, Worm.SURFACE_TIME),
		"hitting a rising worm finishes its emergence")
	reset_worm()
	worm.state = Worm.State.SURFACE
	worm.state_t = 1.2
	worm.rise = 1.0
	worm.collision_layer = 4
	player.position = Vector2(340, 240)
	player.weapon = WDB.get_weapon(&"weapon.blade")
	player.attack_dir = "down"
	player.attack_t = 0.2
	player.attack_windup = 0.0
	player.attack_facing = 1
	player.swing_reach = Vector2(66, 58)
	player._struck = false
	player._hit_targets.clear()
	await get_tree().physics_frame
	player._strike()
	check(worm.hp == 2, "down attack from above hits the surfaced worm")

	reset_worm()
	worm.state = Worm.State.SURFACE
	worm.state_t = 0.0
	worm.rise = 1.0
	worm.collision_layer = 4
	worm._physics_process(0.01)
	check(worm.state == Worm.State.BURIED and worm.collision_layer == 0,
		"worm burrows again after its surface window")
	worm.hit(1, 1, 0.0)
	check(worm.hp == 3, "worm is invulnerable again after burrowing")
	reset_worm()
	worm.on_parried(0.5)
	check(worm.state == Worm.State.BURIED and worm.collision_layer == 0,
		"parry cannot expose a buried worm")

	reset_worm()
	worm.state_t = 0.0
	worm._physics_process(0.1)
	worm._physics_process(0.61)
	worm._physics_process(0.23)
	check(worm.state == Worm.State.SURFACE, "worm cycle reaches the surface")
	worm._physics_process(1.21)
	check(worm.state == Worm.State.BURIED, "worm cycle returns underground")

	reset_worm()
	worm.state = Worm.State.SURFACE
	worm.state_t = 1.2
	worm.rise = 1.0
	worm.collision_layer = 4
	worm.hp = 1
	worm.hit(1, 1, 0.0)
	check(worm.dead and not room.enemies.has(worm), "worm dies and leaves the enemy list")

	reset_golem()
	golem.hit(2, 1, 0.0)
	check(golem.hp == 9 and golem.is_armored(),
		"armor shaves one point off a light hit")
	golem.hit(2, 1, 0.0, false, true)
	check(golem.hp == 7 and not golem.is_armored(),
		"heavy hit breaks armor and deals full damage")
	golem.hit(1, 1, 0.0)
	check(golem.hp == 6, "broken armor lets light hits through")
	reset_golem()
	golem.hit(2, 1, 0.0, false, true)
	golem.target = null
	golem._physics_process(2.9)
	check(not golem.is_armored(), "armor stays broken before three seconds")
	golem._physics_process(0.11)
	check(golem.is_armored(), "armor returns after three seconds")
	golem.hit(2, 1, 0.0)
	check(golem.hp == 7, "returned armor reduces the next light hit")
	reset_golem()
	golem.hit(2, 1, 0.0, false, true)
	golem.armor_t = 1.0
	golem.hit(2, 1, 0.0, false, true)
	check(golem.hp == 6 and is_equal_approx(golem.armor_t, 3.0),
		"another heavy hit refreshes the armor break")
	reset_golem()
	golem.hit(1, 1, 0.0, true)
	check(golem.hp == 9, "raw mark blast ignores armor")
	reset_golem()
	golem.mark()
	golem.hit(2, 1, 0.0)
	check(golem.hp == 8 and golem.marked_t == 0.0,
		"mark boosts a light hit, then armor shaves one")

	reset_golem()
	golem._physics_process(0.1)
	check(golem.state == Golem.State.RAISE and is_equal_approx(golem.state_t, 0.7)
		and is_zero_approx(golem.velocity.x),
		"golem raises its arm for 0.7 s before the slam")
	golem._physics_process(0.71)
	check(golem.state == Golem.State.SLAM and golem.slam_cd > 0.0,
		"slam starts a cooldown")
	var wave: InkWave = null
	for child in room.get_children():
		if child is InkWave:
			wave = child as InkWave
	check(wave != null and wave.damage == 2 and wave.velocity.x < 0.0 and wave.parryable,
		"slam sends a parryable wave toward the player")
	golem._physics_process(0.19)
	check(golem.state == Golem.State.RECOVER, "slam has a recovery")
	golem._physics_process(0.86)
	check(golem.state == Golem.State.APPROACH, "golem returns to approach after recovery")

	reset_golem()
	golem.slam_cd = 0.5
	golem._physics_process(0.1)
	check(golem.state == Golem.State.APPROACH,
		"slam cooldown prevents an immediate second raise")
	reset_golem()
	player.position = golem.position + Vector2(40, -150)
	golem._physics_process(0.1)
	check(golem.state == Golem.State.APPROACH,
		"golem does not slam at a player on a different level")
	reset_golem()
	golem._physics_process(0.1)
	golem.hit(1, 1, 0.0)
	check(golem.state == Golem.State.RAISE and golem.hp == 9,
		"a light hit does not cancel the arm raise")

	reset_golem()
	golem._physics_process(0.1)
	golem._physics_process(0.71)
	var parried_wave: InkWave = null
	for child in room.get_children():
		if child is InkWave:
			parried_wave = child as InkWave
	player.parry_t = Player.PARRY_WINDOW
	parried_wave._on_body_entered(player)
	check(player.hp == 5 and is_equal_approx(player.ink, 80.0)
		and parried_wave.is_queued_for_deletion() and golem.stun_t > 0.0
		and golem.state == Golem.State.STUN,
		"parrying the wave saves the player and stuns the golem")
	var waves_before_stun := 0
	for child in room.get_children():
		if child is InkWave:
			waves_before_stun += 1
	var stun_x := golem.global_position.x
	golem.slam_cd = 0.0
	golem._physics_process(0.1)
	var waves_after_stun := 0
	for child in room.get_children():
		if child is InkWave:
			waves_after_stun += 1
	check(golem.state == Golem.State.STUN and waves_after_stun == waves_before_stun
		and is_equal_approx(golem.global_position.x, stun_x),
		"stun holds the golem and suppresses another slam")
	golem._physics_process(0.41)
	check(golem.state == Golem.State.APPROACH and golem.stun_t == 0.0,
		"parry stun expires into approach")

	reset_golem()
	golem._physics_process(0.1)
	golem._physics_process(0.71)
	var hit_wave: InkWave = null
	for child in room.get_children():
		if child is InkWave:
			hit_wave = child as InkWave
	hit_wave._on_body_entered(player)
	check(player.hp == 3 and is_equal_approx(player.ink, 40.0)
		and hit_wave.is_queued_for_deletion(),
		"unparried wave deals two damage and spends ink")
	reset_golem()
	player.position = Vector2(600, 297)
	golem._physics_process(0.1)
	check(golem.state == Golem.State.APPROACH and golem.global_position.x > 340.0,
		"golem walks slowly toward a distant player")
	player.position = Vector2(400, 297)
	golem._physics_process(0.1)
	check(golem.state == Golem.State.RAISE, "golem closes in and raises its arm")

	reset_golem()
	var frozen_x := golem.global_position.x
	room.hitstop = 0.1
	golem._physics_process(0.1)
	check(golem.state == Golem.State.APPROACH
		and is_equal_approx(golem.global_position.x, frozen_x),
		"level freeze holds the golem")
	room.hitstop = 0.0

	reset_golem()
	player.weapon = WDB.get_weapon(&"weapon.brush")
	player.ink = 100.0
	golem.position = player.position + Vector2(50, 0)
	await get_tree().physics_frame
	check(player._try_attack(true), "brush heavy starts against the golem")
	player._strike()
	check(golem.hp == 6 and not golem.is_armored()
		and is_equal_approx(player.ink, 87.0),
		"brush heavy breaks golem armor and deals full damage")

	reset_golem()
	golem.position = Vector2(1600, 300)
	var victim := preload("res://scenes/actors/golem.tscn").instantiate() as Golem
	victim.position = Vector2(1650, 300)
	room.add_child(victim)
	victim.set_physics_process(false)
	victim.hp = 3
	victim.dead = false
	victim.target = player
	await get_tree().physics_frame
	var blasts: Array[int] = []
	golem.mark_blast.connect(func(hits: int): blasts.append(hits))
	golem.mark()
	golem.hp = 1
	golem.hit(1, 1, 0.0)
	check(golem.dead and not room.enemies.has(golem)
		and victim.hp == 2 and blasts == [1],
		"marked golem death blasts a nearby enemy and leaves the list")
	victim.queue_free()

	# --- 0.6.8: элитные модификаторы ---
	check(DB.get_def(&"enemy.elite_armored") != null
		and DB.get_def(&"enemy.elite_armored").elite == EliteMod.ARMORED,
		"elite armored card carries its modifier")
	room._add_enemy({
		"id": "elite_test_armored",
		"def_id": "enemy.grunt",
		"x": 700,
		"y": 300,
		"overrides": {"elite": "elite.armored"},
	})
	var armored := room.enemies.back() as Grunt
	armored.set_physics_process(false)
	check(armored.max_hp == 4 and armored.hp == 4
		and EliteMod.elite_id(armored) == EliteMod.ARMORED,
		"armored elite adds two HP after configure")
	check(armored.get_node_or_null("EliteMark") is EliteMark,
		"armored elite gets a visible seal")
	check(EliteMod.modify_damage(armored, 2, false, false) == 1
		and is_equal_approx(EliteMod.knock_scale(armored), 0.5),
		"armored elite shaves light damage and halves knockback")
	check(EliteMod.modify_damage(armored, 2, false, true) == 2
		and EliteMod.is_armor_broken(armored),
		"heavy hit breaks elite armor and deals full damage")
	check(EliteMod.armor_broken_until(armored) - Time.get_ticks_msec() > 2000,
		"elite armor stays broken for three seconds")
	armored.set_meta(EliteMod.META_BREAK_UNTIL, 0)
	check(EliteMod.modify_damage(armored, 2, false, false) == 1,
		"elite armor returns after its timer")
	check(not EliteMod.apply(armored, EliteMod.FRENZIED),
		"an enemy accepts only one elite modifier")

	player.position = Vector2(630, 297)
	armored.position = Vector2(680, 300)
	player.weapon = WDB.get_weapon(&"weapon.blade")
	player.attack_cd = 0.0
	player.attack_t = 0.0
	player.hurt_t = 0.0
	player.dead = false
	player.facing = 1
	player.ink = 100.0
	player._try_attack(false)
	player._strike()
	check(armored.hp == 3, "real blade hit is reduced by elite armor")
	player.weapon = WDB.get_weapon(&"weapon.brush")
	player.attack_cd = 0.0
	player.hurt_t = 0.0
	player.ink = 100.0
	player._try_attack(true)
	player._strike()
	check(armored.dead and EliteMod.is_armor_broken(armored),
		"real heavy hit breaks elite armor")
	armored.queue_free()

	room._add_enemy({
		"id": "elite_test_frenzied",
		"def_id": "enemy.golem",
		"x": 900,
		"y": 300,
		"overrides": {"elite": "elite.frenzied"},
	})
	var frenzied := room.enemies.back() as Golem
	frenzied.set_physics_process(false)
	check(frenzied.max_hp == 9 and frenzied.hp == 9
		and is_equal_approx(frenzied.speed, 71.5)
		and is_equal_approx(frenzied.slam_time, 0.49),
		"frenzied elite gains speed, loses HP and shortens telegraph")
	frenzied.queue_free()

	player.position = Vector2(740, 297)
	player.hp = 5
	player.iframes = 0.0
	player.hurt_t = 0.0
	room._add_enemy({
		"id": "elite_test_volatile",
		"def_id": "enemy.grunt",
		"x": 700,
		"y": 300,
		"overrides": {"elite": "elite.volatile"},
	})
	var volatile := room.enemies.back() as Grunt
	volatile.set_physics_process(false)
	volatile.hit(99, 1, 0.0)
	check(volatile.dead and player.hp == 4,
		"volatile elite explodes on death inside its radius")

	room._add_enemy({
		"id": "elite_test_warded",
		"def_id": "enemy.sentry",
		"x": 1100,
		"y": 300,
		"overrides": {"elite": "elite.warded"},
	})
	var warded := room.enemies.back() as Sentry
	warded.set_physics_process(false)
	var warded_hp := warded.hp
	warded.hit(1, 1, 0.0)
	check(EliteMod.blocks_projectiles(warded) and warded.hp == warded_hp - 1,
		"warded elite blocks projectiles but still takes melee damage")
	warded.queue_free()

	room._add_enemy({
		"id": "elite_test_twin",
		"def_id": "enemy.grunt",
		"x": 1300,
		"y": 300,
		"overrides": {"elite": "elite.twin"},
	})
	var twin := room.enemies.back() as Grunt
	twin.set_physics_process(false)
	twin.hp = 2
	var before_twin := room.enemy_count()
	player.position = Vector2(1250, 297)
	twin.position = Vector2(1300, 300)
	player.weapon = WDB.get_weapon(&"weapon.blade")
	player.attack_cd = 0.0
	player.attack_t = 0.0
	player.hurt_t = 0.0
	player.dead = false
	player.facing = 1
	player.ink = 100.0
	player._try_attack(false)
	player._strike()
	EliteMod.on_damaged(twin)
	check(twin.hp == 1 and room.enemy_count() == before_twin + 1,
		"twin elite spawns exactly one copy at half HP")
	var clone := room.enemies.back() as Grunt
	check(String(clone.get_meta("placement_id", "")).begins_with("twin_")
		and String(clone.get_meta(EliteMod.META, "")).is_empty()
		and bool(clone.get_meta("elite_copy", false)),
		"twin copy is temporary, non-elite and marked as a copy")
	var ink_before_clone := player.ink
	clone.hit(99, 1, 0.0)
	check(is_equal_approx(player.ink, ink_before_clone),
		"twin copy gives no ink loot")

	var campaign: Array = LVL.get_level("ch01_hall").world.get("placements", [])
	var shown := {}
	for spec in campaign:
		shown[String(spec.get("def_id", ""))] = true
	check(campaign.size() == 30, "campaign keeps thirty stable placements")
	for def_id in ["enemy.blotter", "enemy.smudge", "enemy.renegade", "enemy.worm", "enemy.golem", "enemy.elite_armored"]:
		check(shown.has(def_id), "campaign shows " + def_id)

	print("ENEMIES: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
