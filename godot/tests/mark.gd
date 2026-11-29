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
var lead: Grunt
var neighbour: Grunt
var far: Grunt
var lone: Grunt
var keeper: Keeper

const LEAD_HOME := Vector2(560, 320)
const NEIGHBOUR_HOME := Vector2(600, 320)
const FAR_HOME := Vector2(760, 320)
const LONE_HOME := Vector2(150, 320)
const KEEPER_HOME := Vector2(1000, 320)

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("  %s %s" % ["OK" if ok else "FAIL", label])


func spawn(def_id: String, at: Vector2):
	room.spawn_enemy(def_id, at)
	var node = room.enemies.back()
	node.set_physics_process(false)
	node.position = at
	return node


func reset_enemy(e, home: Vector2, hp := 2) -> void:
	if not is_instance_valid(e) or e.is_queued_for_deletion():
		return
	e.hp = hp
	e.marked_t = 0.0
	e.dead = false
	e.stun_t = 0.0
	e.velocity = Vector2.ZERO
	e.target = null
	e.position = home
	e.queue_redraw()


func reset() -> void:
	CTL._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	CTL.clear_touch()
	CTL.update(0.0)
	player.respawn()
	player.set_physics_process(false)
	player.position = Vector2(300, 297)
	player.facing = 1
	player.ink = 60.0
	player.attack_t = 0.0
	player.attack_cd = 0.0
	player.hurt_t = 0.0
	player.dash_t = 0.0
	reset_enemy(lead, LEAD_HOME, 10)
	reset_enemy(neighbour, NEIGHBOUR_HOME, 2)
	reset_enemy(far, FAR_HOME, 2)
	reset_enemy(lone, LONE_HOME, 2)
	keeper.hp = keeper.max_hp
	keeper.marked_t = 0.0
	keeper.dead = false
	keeper.stun_t = 0.0
	keeper.seal_open = false
	keeper.state = Keeper.State.RECOVER
	keeper.position = KEEPER_HOME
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
	rect.size = Vector2(800, 40)
	shape.shape = rect
	floor_body.add_child(shape)
	room.add_child(floor_body)
	player = preload("res://scenes/actors/player.tscn").instantiate() as Player
	player.position = Vector2(300, 280)
	room.add_child(player)
	room.bind_player(player)
	lead = spawn("enemy.grunt", LEAD_HOME)
	neighbour = spawn("enemy.grunt", NEIGHBOUR_HOME)
	far = spawn("enemy.grunt", FAR_HOME)
	lone = spawn("enemy.grunt", LONE_HOME)
	keeper = spawn("boss.keeper", KEEPER_HOME)
	for i in 25:
		await get_tree().physics_frame
	reset()
	check(CombatMark.TIME == 6.0 and CombatMark.BLAST_RADIUS == 96.0 and CombatMark.INK_REWARD == 10.0,
		"mark lasts 6 s, blast radius is 96 px and reward is 10 ink")
	check(CombatMark.boosted(2) == 3 and CombatMark.boosted(3) == 5 and CombatMark.boosted(1) == 2,
		"next hit is boosted by half and rounded up")
	var blade := WDB.get_weapon(&"weapon.blade")
	var brush := WDB.get_weapon(&"weapon.brush")
	check(blade.heavy_marks and brush.heavy_marks, "both weapons carry heavy_marks in their cards")

	lead.mark()
	check(is_equal_approx(lead.marked_t, 6.0), "mark() lasts six seconds on a grunt")
	lead.hit(1, 1, 0.0, true)
	check(lead.hp == 9 and lead.marked_t > 0.0, "raw blast damage neither boosts nor consumes the mark")
	lead.hit(2, 1, 0.0)
	check(lead.hp == 6 and lead.marked_t == 0.0, "marked hit deals 3 instead of 2 and consumes the mark")
	lead.hit(2, 1, 0.0)
	check(lead.hp == 4, "the following hit is normal again")
	lead.mark(1.0)
	lead.mark()
	check(is_equal_approx(lead.marked_t, 6.0), "re-marking refreshes instead of shortening")
	lead.marked_t = 1.0
	lead._physics_process(0.5)
	check(lead.marked_t > 0.0, "mark survives its first half second")
	lead._physics_process(0.51)
	check(lead.marked_t == 0.0, "mark expires after its own duration")

	reset()
	keeper.hit(2, 1, 0.0)
	keeper.mark()
	keeper.hit(2, 1, 0.0)
	check(keeper.hp == keeper.max_hp and keeper.marked_t > 0.0, "closed seal blocks damage and keeps the mark")
	keeper.open_seal(5.0)
	var khp := keeper.hp
	keeper.hit(2, 1, 0.0)
	check(keeper.hp == khp - 4 and keeper.marked_t == 0.0,
		"open seal turns a marked hit into 3 + 1 bonus damage")

	reset()
	player.weapon = WDB.get_weapon(&"weapon.blade")
	player._try_attack(false)
	player.attack_step = 1
	check(not player._strike_marks(), "first blade hit does not mark")
	player.attack_step = 2
	check(not player._strike_marks(), "second blade hit does not mark")
	player.attack_step = 3
	check(player._strike_marks(), "third blade hit marks")
	player.swing_heavy = true
	check(player._strike_marks(), "heavy blade hit marks")
	player.attack_t = 0.0
	player.attack_cd = 0.0
	player.weapon = WDB.get_weapon(&"weapon.brush")
	player.swing_heavy = false
	player._try_attack(false)
	player.attack_step = 3
	check(not player._strike_marks(), "brush light combo never marks even on its third hit")
	player.respawn()
	player.set_physics_process(false)
	player.position = Vector2(300, 297)
	player.facing = 1
	player.ink = 60.0
	player.attack_t = 0.0
	player.attack_cd = 0.0
	player.weapon = WDB.get_weapon(&"weapon.brush")
	check(player._try_attack(true), "brush heavy starts")
	check(player.swing_heavy and player._strike_marks() and player.ink == 35.0,
		"brush heavy spends 25 ink and carries a mark")

	reset()
	player.attack_t = 0.0
	player.attack_cd = 0.0
	player.weapon = WDB.get_weapon(&"weapon.blade")
	lead.position = player.position + Vector2(40, 0)
	await get_tree().physics_frame
	check(player._try_attack(false), "third blade hit starts")
	player.attack_step = 3
	player._strike()
	check(lead.hp == 9 and is_equal_approx(lead.marked_t, 6.0),
		"third blade hit in play damages first and marks the survivor")

	reset()
	player.ink = 0.0
	lone.hp = 1
	lone.mark()
	var lone_blasts := []
	lone.mark_blast.connect(func(hits: int) -> void: lone_blasts.append(hits))
	lone.hit(1, 1, 0.0)
	check(lone.dead and room.enemy_count() == 4, "a marked grunt still dies from the boosted hit")
	check(lone_blasts.is_empty() and player.ink == 0.0, "death without enemies in range gives no blast and no ink")

	reset()
	player.ink = 0.0
	lead.hp = 1
	lead.mark()
	var blasts := []
	lead.mark_blast.connect(func(hits: int) -> void: blasts.append(hits))
	lead.hit(1, 1, 0.0)
	check(lead.dead and room.enemy_count() == 3, "marked lead dies and leaves the enemy list")
	check(blasts == [1], "blast reports exactly the one enemy in range")
	check(neighbour.hp == 1, "blast deals one damage inside the radius")
	check(far.hp == 2, "blast spares enemies beyond the radius")
	check(is_equal_approx(player.ink, 10.0), "blast that hits at least one enemy pays ten ink")

	print("MARK: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
