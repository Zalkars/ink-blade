extends Node

## Маршрут главы II «Цистерна»: бот проходит уровень от входа до выхода реальной
## физикой игрока — ходьба, прыжки, двойной прыжок, вода, рычаги и двери.
## Смотритель снимается прямым ударом по открытому ядру: бой этот тест не
## проверяет, только путь после него.

const STEP_LIMIT := 9.0
const EDGE_DX := 40.0
## Двойной прыжок берётся у вершины: модуль вертикальной скорости меньше этой.
const APEX_BAND := 150.0

## [x, y, действие, аргумент]. y — уровень ног цели, кратен 32 как тайлы уровня.
## "" дойти, "jump" прыгнуть с места (если цель выше, в вершине берётся двойной
## прыжок), "lever" рычаг (аргумент — дверь, которую он открывает), "kill" босс,
## "exit" выход в следующую главу.
const ROUTE := [
	[900, 832, ""],
	[960, 768, ""],
	[1040, 704, "lever", "sluice_gate"],
	[1080, 704, "jump"],
	[1240, 576, "jump"],
	[1500, 416, ""],
	[1840, 832, "jump"],
	[2000, 704, ""],
	[2080, 704, "jump"],
	[2280, 576, ""],
	[2360, 576, "jump"],
	[2620, 704, ""],
	[2680, 704, "jump"],
	[2800, 576, "lever", "pump_gate"],
	[2900, 576, ""],
	[3060, 704, ""],
	[3140, 704, "jump"],
	[3300, 576, "jump"],
	[3600, 416, ""],
	[3800, 832, ""],
	[4000, 768, ""],
	[4100, 704, "lever", "arena_gate"],
	[4300, 832, ""],
	[4500, 832, "kill"],
	[5540, 832, ""],
	[5900, 832, "exit"],
]

var level: Level
var p: Player
var failures: Array[String] = []
var exit_requested := false
var hp_lost := 0
var _last_hp := 0


func _ready() -> void:
	PGS.grant_ability(&"ability.double_jump")
	level = (load("res://scenes/level/ch02_cistern.tscn") as PackedScene).instantiate()
	add_child(level)
	p = (load("res://scenes/actors/player.tscn") as PackedScene).instantiate()
	p.position = level.spawn_point
	level.add_child(p)
	level.bind_player(p)
	level.devices.travel_requested.connect(func(_exit: Dictionary) -> void: exit_requested = true)
	p.hp_changed.connect(_on_hp_changed)
	_last_hp = p.hp
	await get_tree().physics_frame
	for e in level.enemies.duplicate():
		if e != level.boss:
			level.enemies.erase(e)
			e.queue_free()
	await _walk_route()
	CTL.stick_on = false
	CTL.stick_x = 0.0
	CTL.update(1.0 / float(Engine.physics_ticks_per_second))
	print("CISTERN_ROUTE hp_lost=%d final_hp=%d" % [hp_lost, p.hp])
	print("CISTERN_ROUTE_RESULT=" + ("OK" if failures.is_empty() else "FAIL"))
	get_tree().quit(0 if failures.is_empty() else 1)


func _walk_route() -> void:
	var dt := 1.0 / float(Engine.physics_ticks_per_second)
	for i in ROUTE.size():
		var wp: Array = ROUTE[i]
		var target := Vector2(float(wp[0]), float(wp[1]))
		var act := String(wp[2])
		var arg := String(wp[3]) if wp.size() > 3 else ""
		var waited := 0.0
		var trace: Array[String] = []
		while true:
			var feet := p.global_position + Vector2(0.0, 23.0)
			var dx := target.x - feet.x
			var dy := target.y - feet.y
			if p.is_on_floor() and absf(dx) <= 12.0 and absf(dy) <= 14.0:
				break
			if waited > STEP_LIMIT:
				var msg := "waypoint %d (%d, %d) not reached, bot at %s vel=%s floor=%s air_ready=%s" % [i, target.x, target.y, str(feet), str(p.velocity), str(p.is_on_floor()), str(p.air_jump_ready)]
				failures.append(msg)
				print("FAIL " + msg)
				for line in trace.slice(maxi(0, trace.size() - 24)):
					print(line)
				return
			if int(waited / dt) % 6 == 0:
				trace.append("  t=%.2f feet=%s vel=%s floor=%s dx=%.0f dy=%.0f" % [waited, str(feet), str(p.velocity), str(p.is_on_floor()), dx, dy])
			_drive(dx, dy, dt)
			await get_tree().physics_frame
			waited += dt
		await _act(i, act, arg, p.global_position + Vector2(0.0, 23.0))
		print("WP %2d (%4d, %3d) %-6s hp=%d t=%.1fs" % [i, target.x, target.y, act, p.hp, waited])


## Ведёт игрока к точке: шаг по горизонтали пропорционален расстоянию, прыжок
## с места у кромки, двойной прыжок у вершины, если цель выше текущих ног.
func _drive(dx: float, dy: float, dt: float) -> void:
	CTL.stick_on = true
	CTL.stick_x = clampf(dx / 30.0, -1.0, 1.0)
	CTL.update(dt)
	if p.is_on_floor():
		if dy < -10.0 and absf(dx) <= EDGE_DX:
			p.jump_buf = p.JUMP_BUFFER
	elif dy < -10.0 and p.air_jump_ready and absf(p.velocity.y) < APEX_BAND:
		p.jump_buf = p.JUMP_BUFFER
	await get_tree().physics_frame


func _act(index: int, act: String, arg: String, feet: Vector2) -> void:
	match act:
		"jump":
			p.jump_buf = p.JUMP_BUFFER
		"lever":
			var lever: Dictionary = level.devices.nearest(feet)
			var used := level.devices.interact(lever)
			_check(used, "lever at waypoint %d is reachable from the route" % index)
			await get_tree().physics_frame
			_check(level.devices.is_open(arg), "lever at waypoint %d opens %s" % [index, arg])
		"kill":
			var boss = level.boss
			_check(boss != null and not boss.dead, "warden is alive when the route reaches the arena")
			_check(not level.devices.is_open("sluice_door"), "sluice door stays shut while the warden lives")
			if boss != null:
				boss.open_core(5.0)
				boss.hit(99, 1)
			await get_tree().physics_frame
			_check(boss != null and boss.dead and level.devices.is_open("sluice_door"),
				"warden falls and its key opens the sluice door")
		"exit":
			var exit_spec: Dictionary = level.devices.nearest(feet)
			_check(level.devices.interact(exit_spec) and exit_requested,
				"the Cistern exit opens the Scriptorium route after every switch")
		_:
			pass


func _on_hp_changed(hp: int, _max_hp: int) -> void:
	if hp < _last_hp:
		hp_lost += _last_hp - hp
	_last_hp = hp


func _check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok:
		failures.append(message)
