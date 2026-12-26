extends Node2D

## Warden regression: arena ink, valves, core window, phases and attacks.
## Godot --headless --path godot tests/warden.tscn

class TestRoom extends Level:
	func _ready() -> void:
		pass

## Временная замена WaterZones: реального класса в проекте пока нет. Повторяет API
## из спеки (surface, lower, set_target, contains) и ведёт журнал вызовов.
class FakeWater extends RefCounted:
	var level := 780.0
	var calls: Array = []

	func surface(_zone: String) -> float:
		return level

	func lower(zone: String, px: float) -> void:
		calls.append(["lower", zone, px])
		level = minf(832.0, level + px)

	func set_target(zone: String, y: float, seconds: float) -> void:
		calls.append(["set_target", zone, y, seconds])

	func contains(point: Vector2) -> bool:
		return point.y >= level

const FLOOR_Y := 832.0

var failures := 0
var checks := 0
var room: TestRoom
var player: Player
var warden: Warden
var water: FakeWater
var phase_changes := 0
var died_count := 0
var died_by: Warden = null


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("  %s %s" % ["OK" if ok else "FAIL", label])


func make_water() -> FakeWater:
	return FakeWater.new()


func make_warden(pos: Vector2) -> void:
	water = make_water()
	warden = preload("res://scenes/actors/warden.tscn").instantiate() as Warden
	warden.position = pos
	warden.water = water
	warden.zone_id = "arena"
	warden.target = player
	phase_changes = 0
	warden.phase_changed.connect(func(_p: int) -> void:
		phase_changes += 1)
	warden.died.connect(func(w: Warden) -> void:
		died_count += 1
		died_by = w)
	room.add_child(warden)
	warden.set_physics_process(false)


func has_set_target(y: float, seconds: float) -> bool:
	for entry in water.calls:
		if entry[0] == "set_target" and is_equal_approx(entry[2], y) and is_equal_approx(entry[3], seconds):
			return true
	return false


func test_boss_flow() -> void:
	var def := load("res://content/entities/boss_warden.tres") as EntityDef
	check(def != null, "boss_warden card loads")
	var probe := Warden.new()
	room.add_child(probe)
	probe.configure(def)
	check(probe.max_hp == 24 and probe.hp == 24 and probe.damage == 1 and is_equal_approx(probe.speed, 70.0),
		"card gives 24 HP, damage 1, speed 70")
	probe.queue_free()

	make_warden(Vector2(5200.0, FLOOR_Y))
	check(warden.hp == 24 and warden.phase == 1 and not warden.engaged, "fresh boss: 24 HP, phase 1, idle")
	check(warden.valves.size() == 3 and warden.valves[0].collision_layer == 4,
		"three valves sit on the attack layer")
	warden.hit(3, 1)
	check(warden.hp == 24, "closed core ignores a direct hit")
	warden._physics_process(1.0 / 120.0)
	check(warden.engaged and has_set_target(700.0, 90.0), "entering the fight raises the ink to 700 over 90 s")

	var surface_before: float = water.level
	warden.valves[0].hit(1, 1)
	check(is_equal_approx(water.level, surface_before + 0.25 * (FLOOR_Y - surface_before)),
		"valve lowers the ink by exactly 25 percent of depth")
	check(warden.core_open and is_equal_approx(warden.stun_t, 3.0), "valve stuns for 3 s and opens the core")
	var hp_before_core := warden.hp
	warden.hit(2, 1)
	check(warden.hp == hp_before_core - 2, "open core takes damage")
	var level_after := water.level
	warden.valves[0].hit(1, 1)
	check(is_equal_approx(water.level, level_after), "the same valve cannot open twice in one phase")
	warden.valves[1].hit(1, 1)
	check(water.level > level_after, "another valve still works in phase one")
	warden._tick_timers(3.01)
	check(not warden.core_open and warden.stun_t == 0.0, "core and stun end after 3 s")

	warden.open_core(4.0)
	warden.hit(10, 1)
	check(warden.hp == 12 and warden.phase == 2 and phase_changes == 1, "12 HP starts phase two exactly once")
	check(warden.valves[0].hp == 0 and not warden.core_open and warden.state == Warden.State.WINDUP_WAVE,
		"phase two warns before the counterattack and closes the core")
	warden._think(warden.windup)
	check(warden.wave_again > 0.0, "transition schedules a second wave")
	warden._tick_timers(warden.valve_reset_t)
	check(warden.valves[0].hp == 1 and warden.valves[1].hp == 1, "valves return after the counterattack")
	warden.valves[2].hit(1, 1)
	check(is_equal_approx(warden.stun_t, 2.0) and is_equal_approx(warden.core_t, 2.0),
		"phase two valve stuns and opens core for 2 s")
	warden.hit(4, 1)
	check(warden.hp == 8 and phase_changes == 1, "further damage keeps a single phase change")

	warden._tick_puddle(0.7)
	check(warden.puddle_live > 0.0, "phase two puddle appears after its telegraph")
	player.hp = 5
	player.iframes = 0.0
	player.global_position = Vector2(warden.puddle_x, FLOOR_Y)
	warden._tick_puddle(0.1)
	check(player.hp == 4, "puddle hurts a player standing in it")
	warden._tick_puddle(2.6)
	check(warden.puddle_live == 0.0, "puddle ends after its lifetime")

	warden.open_core(5.0)
	warden.hit(8, 1)
	check(warden.dead and warden.hp == 0 and not warden.engaged, "zero HP kills the boss and ends the engagement")
	check(died_count == 1 and died_by == warden, "died fires once with the boss")


func test_attacks() -> void:
	make_warden(Vector2(5200.0, FLOOR_Y))
	warden.engaged = true
	player.hp = 5
	player.iframes = 0.0
	player.global_position = Vector2(5000.0, FLOOR_Y)

	var before := room.get_child_count()
	warden._spawn_wave(1.0)
	check(room.get_child_count() == before + 1, "wave spawns into the room")

	var wave := room.get_child(-1) as InkWave
	check(is_equal_approx(wave.global_position.y + InkWave.RADIUS, FLOOR_Y), "wave rests above the arena floor")
	var time := warden._t
	warden._tick_timers(0.1)
	check(warden._t > time, "warden visual clock advances")
	warden.phase = 2
	before = room.get_child_count()
	warden.state = Warden.State.WINDUP_WAVE
	warden._strike()
	check(room.get_child_count() == before + 1, "phase two wave strike adds one wave now")
	warden._tick_timers(Warden.WAVE_GAP)
	check(room.get_child_count() == before + 2, "second phase two wave follows after 1.2 s")

	warden.phase = 1
	for v in warden.valves:
		check(v.position.x < 5800.0, "valve is on the accessible side of the sluice door")
		v.hit(1, 1)
	warden._tick_timers(Warden.VALVE_WINDOW + 0.01)
	check(not warden.core_open and warden.valve_reset_t > 0, "spent valves recharge after the opening")
	warden._tick_timers(Warden.VALVE_RESET)
	check(warden.valves.all(func(v): return v.hp == 1), "missing all windows cannot softlock the fight")
	warden.on_parried(0.5)
	check(warden.core_open and warden.core_t > 1, "parry offers a close range counterattack")
	player.hp = 5
	player.global_position = Vector2(5000.0, FLOOR_Y)
	warden.state = Warden.State.WINDUP_GEYSER
	warden.geyser_xs = warden._geyser_xs_now()
	warden._strike()
	check(player.hp == 4, "geyser column hurts a player standing under it")

	player.global_position = Vector2(5000.0, 600.0)
	player.velocity = Vector2.ZERO
	warden.chain_t = 0.5
	warden._tick_chain(1.0 / 60.0)
	check(player.velocity.y > 0.0, "chain pulls a jumping player down toward the ink")
	player.global_position = Vector2(5000.0, 820.0)
	player.velocity = Vector2.ZERO
	warden.chain_t = 0.5
	warden._tick_chain(1.0 / 60.0)
	check(is_equal_approx(player.velocity.y, 0.0), "chain does not drag a player already in the ink")


func _fight(weapon: String) -> void:
	var arena := preload("res://scenes/level/ch02_cistern.tscn").instantiate() as Level
	add_child(arena)
	var boss := arena.boss as Warden
	for enemy in arena.enemies.duplicate():
		if enemy != boss:
			arena.enemies.erase(enemy)
			enemy.queue_free()
	var p := preload("res://scenes/actors/player.tscn").instantiate() as Player
	p.position = Vector2(4520, FLOOR_Y - 23)
	arena.add_child(p)
	p.unlock_weapon("weapon.brush", false)
	p.equip_weapon(weapon)
	arena.bind_player(p)
	var ticks := 0
	var last_hp := boss.hp
	var hits := 0
	while ticks < 5400 and not p.dead and not boss.dead:
		await get_tree().physics_frame
		ticks += 1
		var goal := boss.position.x - 56 if boss.core_open else 4510.0
		CTL.move_x = signf(goal - p.position.x) if absf(goal - p.position.x) > 8 else 0.0
		CTL.edge.jump = false
		for child in arena.get_children():
			if child is InkWave and p.is_on_floor() and absf(child.position.x - p.position.x) < 124 and (p.position.x - child.position.x) * child.velocity.x > 0:
				CTL.edge.jump = true
		if absf(goal - p.position.x) > 182 and p.is_on_floor() and not CTL.edge.jump:
			p.facing = int(signf(goal - p.position.x))
			p._try_dash()
		if boss.core_open:
			p.facing = 1 if boss.position.x > p.position.x else -1
			if absf(boss.position.x - p.position.x) < 84:
				p._try_attack()
		elif absf(p.position.x - 4510) < 12:
			if boss.valves[1].hp > 0:
				p.facing = -1
				p._try_attack()
			elif boss.valves[0].hp > 0:
				if p.is_on_floor() and p.position.y > 750:
					CTL.edge.jump = true
				elif p.position.y < 688:
					p.facing = -1
					p._try_attack()
			elif p.is_on_floor() and p.position.y < 740:
				CTL.move_x = 1.0
		if boss.hp < last_hp:
			hits += 1
			last_hp = boss.hp
	print("CISTERN_FIGHT ", weapon, " seconds=", ticks / 120.0, " hits=", hits, " hp=", p.hp, " boss=", boss.hp)
	check(boss.dead and not p.dead, weapon + " wins through physical valve hits and core strikes")
	CTL.move_x = 0.0
	CTL.edge.jump = false
	arena.queue_free()
	await get_tree().physics_frame


func _ready() -> void:
	PGS.reset()
	Difficulty.reset()
	room = TestRoom.new()
	room.data = {"arena": {"x": 4400, "w": 1600}}
	add_child(room)
	var floor_body := StaticBody2D.new()
	floor_body.position = Vector2(5200.0, FLOOR_Y + 32.0)
	floor_body.collision_layer = 1
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(1600.0, 64.0)
	shape.shape = rect
	floor_body.add_child(shape)
	room.add_child(floor_body)
	player = preload("res://scenes/actors/player.tscn").instantiate() as Player
	player.position = Vector2(5000.0, FLOOR_Y)
	room.add_child(player)
	player.set_physics_process(false)

	test_boss_flow()
	test_attacks()

	player.global_position = Vector2(5310.0, FLOOR_Y - 23.0)
	player.iframes = 0.0
	player.hp = 5
	for i in 50:
		await get_tree().physics_frame
		if player.hp < 5:
			break
	check(player.hp == 4, "a travelling wave reaches a standing player")
	room.queue_free()
	await get_tree().physics_frame
	await _fight("weapon.brush")
	await _fight("weapon.blade")
	print("WARDEN: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("WARDEN_RESULT=OK (%d checks)" % checks)
	get_tree().quit(1 if failures > 0 else 0)
