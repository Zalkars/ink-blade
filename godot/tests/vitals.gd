extends Node2D

## Vitals regression: heal charges per rest, dynamic max HP, heart shards,
## ink vessels, double jump, pickup rewards and chapter clearing.
## Godot --headless --path godot tests/vitals.tscn
class TestRoom extends Level:
	var debug_rules := {"damage": false, "god": false, "flight": false}

	func _ready() -> void:
		pass

	func add_combo() -> void:
		pass

	func freeze(seconds: float) -> void:
		hitstop = maxf(hitstop, seconds)

var failures := 0
var checks := 0
var room: Level
var player: Player
var denied := 0
var charge_log: Array[int] = []


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("  %s %s" % ["OK" if ok else "FAIL", label])


func ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func solid(pos: Vector2, size: Vector2) -> void:
	var body := StaticBody2D.new()
	body.position = pos
	body.collision_layer = 1
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = size
	shape.shape = rect
	body.add_child(shape)
	room.add_child(body)


func step(seconds: float) -> void:
	var remaining := seconds
	while remaining > 0.00001:
		var dt := minf(remaining, 1.0 / 120.0)
		room.hitstop = 0.0
		player._physics_process(dt)
		remaining -= dt


func clear_input() -> void:
	for action in ["heal", "jump", "attack", "dash"]:
		CTL.state[action] = false
		CTL.edge[action] = false
	CTL.move_x = 0.0


func press(action: String) -> void:
	CTL.state[action] = true
	CTL.edge[action] = true
	step(1.0 / 120.0)
	CTL.edge[action] = false


func release(action: String) -> void:
	CTL.state[action] = false
	CTL.edge[action] = false


func heal_once() -> void:
	player.ink = player.max_ink
	player.hurt_t = 0.0
	press("heal")
	step(player.HEAL_TIME + 0.1)
	release("heal")
	step(0.05)


func land() -> void:
	player.velocity = Vector2.ZERO
	player.global_position = Vector2(300, 280)
	step(0.5)


func _ready() -> void:
	# Игра гоняет физику на 120 Гц; тест шагает вручную тем же шагом.
	Engine.physics_ticks_per_second = 120
	PGS.reset()
	Difficulty.reset()
	room = TestRoom.new()
	add_child(room)
	solid(Vector2(400, 340), Vector2(800, 40))
	player = preload("res://scenes/actors/player.tscn").instantiate() as Player
	player.position = Vector2(300, 280)
	room.add_child(player)
	await ticks(25)
	player.set_physics_process(false)
	player.heal_denied.connect(func(): denied += 1)
	player.heal_charges_changed.connect(func(n: int): charge_log.append(n))
	check(player.is_on_floor(), "player grounded")

	# --- Progression numbers -------------------------------------------------
	check(PGS.max_hp_for(0) == 5 and PGS.max_hp_for(2) == 5, "no hearts without three shards")
	check(PGS.max_hp_for(3) == 6 and PGS.max_hp_for(6) == 7 and PGS.max_hp_for(9) == 8,
		"every three shards add one heart up to eight")
	check(PGS.max_hp_for(40) == 8 and PGS.max_hp_for(-3) == 5, "heart limit is clamped both ways")
	var closed := [PGS.add_shard(), PGS.add_shard(), PGS.add_shard()]
	check(closed == [false, false, true] and PGS.max_hp() == 6, "third shard closes a heart")
	for i in 10:
		PGS.add_shard()
	check(PGS.shards == PGS.MAX_SHARDS and not PGS.add_shard(), "shard counter stops at nine")
	PGS.reset()
	check(PGS.max_ink() == 100, "fresh profile has the base inkwell")
	for i in 5:
		PGS.add_vessel()
	check(PGS.vessels == PGS.MAX_VESSELS and PGS.max_ink() == 175, "three vessels give 175 ink and no more")
	PGS.reset()
	PGS.clear_chapter(&"ch01_hall")
	PGS.clear_chapter(&"ch01_hall")
	check(PGS.chapters_cleared == [&"ch01_hall"], "chapter is recorded once")
	var saved := PGS.save_dict()
	PGS.reset()
	PGS.load_dict(saved)
	check(PGS.chapters_cleared == [&"ch01_hall"], "cleared chapters survive a save round trip")
	PGS.reset()

	# --- Heal charges --------------------------------------------------------
	clear_input()
	Difficulty.use_preset(Difficulty.NORMAL)
	player.rest()
	check(player.heal_charges == 1, "normal difficulty gives one heal per rest")
	player.hp = 2
	player.ink = player.max_ink
	check(player.can_start_heal(), "heal is available with a charge")
	heal_once()
	check(player.hp == 3 and player.heal_charges == 0, "first heal restores a heart and spends the charge")
	check(not player.can_start_heal(), "heal is unavailable without charges")
	var before_hp := player.hp
	denied = 0
	player.ink = player.max_ink
	press("heal")
	step(player.HEAL_TIME + 0.2)
	release("heal")
	check(player.hp == before_hp, "second heal does nothing before a rest")
	check(denied >= 1, "holding heal without charges raises heal_denied")
	player.rest()
	check(player.heal_charges == 1 and can_heal_again(), "rest returns the charge")
	heal_once()
	check(player.hp == before_hp + 1, "heal works again after the rest")
	check(charge_log.has(0) and charge_log.has(1), "charge changes are announced")

	Difficulty.use_preset(Difficulty.STORY)
	player.rest()
	check(player.heal_charges == 3, "story difficulty gives three heals per rest")
	Difficulty.use_preset(Difficulty.INK)
	player.rest()
	check(player.heal_charges == 1, "ink difficulty keeps a single heal")
	Difficulty.reset()

	# --- Dynamic max HP ------------------------------------------------------
	player.rest()
	player.hp = 5
	player.max_hp = 5
	for i in 3:
		PGS.add_shard()
	player.refresh_capacity(true)
	check(player.max_hp == 6 and player.hp == 6, "new heart appears filled")
	player.hp = 2
	player.refresh_capacity(true)
	check(player.hp == 2, "refresh without growth keeps current health")
	player.hp = 1
	PGS.reset()
	player.refresh_capacity(false)
	check(player.max_hp == 5 and player.hp == 1, "capacity follows progression downward")

	# --- Rewards via card ----------------------------------------------------
	PGS.reset()
	player.refresh_capacity(false)
	var heart: PropDef = PDB.get_def(&"prop.heart_shard")
	var vessel: PropDef = PDB.get_def(&"prop.ink_vessel")
	var jump: PropDef = PDB.get_def(&"prop.ability.double_jump")
	check(heart != null and vessel != null and jump != null, "reward cards are registered")
	if heart != null and vessel != null and jump != null:
		for i in 3:
			SoulPickup.apply(heart, player)
		check(PGS.shards == 3 and player.max_hp == 6 and player.hp == 6, "three heart cards raise max HP")
		player.ink = 10.0
		SoulPickup.apply(vessel, player)
		check(PGS.vessels == 1 and player.max_ink == 125.0 and is_equal_approx(player.ink, 125.0),
			"vessel widens and refills the inkwell")
		check(not PGS.has_ability(Player.DOUBLE_JUMP), "double jump is locked on a fresh profile")
		SoulPickup.apply(jump, player)
		check(PGS.has_ability(Player.DOUBLE_JUMP), "ability card unlocks double jump")
		SoulPickup.apply(jump, player)
		check(PGS.abilities.count(Player.DOUBLE_JUMP) == 1, "ability is granted once")

	# --- Double jump ---------------------------------------------------------
	PGS.reset()
	clear_input()
	land()
	check(player.is_on_floor(), "back on the floor")
	press("jump")
	step(0.20)
	release("jump")
	var vy_first := player.velocity.y
	check(not player.is_on_floor() and vy_first < 0.0, "first jump leaves the ground")
	step(0.12)
	var vy_probe := player.velocity.y
	press("jump")
	check(player.velocity.y >= vy_probe, "second jump is refused without the ability")
	release("jump")
	land()

	PGS.grant_ability(Player.DOUBLE_JUMP)
	press("jump")
	step(0.20)
	release("jump")
	step(0.12)
	press("jump")
	release("jump")
	check(player.velocity.y <= -Player.AIR_JUMP_VELOCITY + 40.0, "second jump fires in the air with the ability")
	check(not player.air_jump_ready, "air jump is spent")
	step(0.12)
	vy_probe = player.velocity.y
	press("jump")
	release("jump")
	check(player.velocity.y >= vy_probe, "no third jump before landing")
	land()
	check(player.air_jump_ready, "landing returns the air jump")

	var apex_start := player.global_position.y
	var apex_single := apex_start
	press("jump")
	for i in 120:
		step(1.0 / 120.0)
		apex_single = minf(apex_single, player.global_position.y)
	release("jump")
	land()
	var apex_double := player.global_position.y
	press("jump")
	var armed := true
	for i in 240:
		step(1.0 / 120.0)
		if armed and player.velocity.y > -60.0:
			armed = false
			press("jump")
			release("jump")
		apex_double = minf(apex_double, player.global_position.y)
	release("jump")
	check(apex_start - apex_double > (apex_start - apex_single) + 100.0,
		"double jump climbs at least 100 px above a single jump")
	land()

	clear_input()
	print("VITALS: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("VITALS_RESULT=OK (%d checks)" % checks)
	get_tree().quit(1 if failures > 0 else 0)


func can_heal_again() -> bool:
	player.ink = player.max_ink
	return player.can_start_heal()
