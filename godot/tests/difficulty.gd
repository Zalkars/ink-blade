extends Node2D

## 0.6.9: пресеты сложности, их сохранение и тестовая арена с пятью встречами.

var checks := 0
var failures := 0


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("  %s %s" % ["OK" if ok else "FAIL", label])


func _ready() -> void:
	Difficulty.reset()
	check(is_equal_approx(Difficulty.enemy_damage_scale, 1.0)
		and is_equal_approx(Difficulty.parry_window, 0.14)
		and is_equal_approx(Difficulty.telegraph_scale, 1.0)
		and is_equal_approx(Difficulty.ink_scale, 1.0), "normal preset keeps the base numbers")

	check(Difficulty.use_preset(Difficulty.STORY)
		and is_equal_approx(Difficulty.enemy_damage_scale, 0.5)
		and is_equal_approx(Difficulty.parry_window, 0.20)
		and is_equal_approx(Difficulty.telegraph_scale, 1.2)
		and is_equal_approx(Difficulty.ink_scale, 1.25), "story preset matches the difficulty table")
	check(Difficulty.use_preset(Difficulty.INK)
		and is_equal_approx(Difficulty.enemy_damage_scale, 1.5)
		and is_equal_approx(Difficulty.parry_window, 0.11)
		and is_equal_approx(Difficulty.telegraph_scale, 0.85)
		and is_equal_approx(Difficulty.ink_scale, 0.9), "ink preset matches the difficulty table")
	check(not Difficulty.use_preset(&"missing") and Difficulty.preset_id == Difficulty.INK,
		"unknown preset is rejected")

	Difficulty.set_custom(&"damage", 9.0)
	Difficulty.set_custom(&"parry", 0.0)
	Difficulty.set_custom(&"telegraph", 0.1)
	Difficulty.set_custom(&"ink", 9.0)
	check(Difficulty.preset_id == Difficulty.CUSTOM
		and is_equal_approx(Difficulty.enemy_damage_scale, 2.0)
		and is_equal_approx(Difficulty.parry_window, 0.10)
		and is_equal_approx(Difficulty.telegraph_scale, 0.70)
		and is_equal_approx(Difficulty.ink_scale, 1.25), "custom sliders clamp to documented ranges")

	var cfg := ConfigFile.new()
	Difficulty.use_preset(Difficulty.STORY)
	Difficulty.save_cfg(cfg)
	Difficulty.reset()
	Difficulty.load_cfg(cfg)
	check(Difficulty.preset_id == Difficulty.STORY
		and is_equal_approx(Difficulty.parry_window, 0.20)
		and is_equal_approx(Difficulty.ink_scale, 1.25), "preset survives settings.cfg")

	Difficulty.use_preset(Difficulty.STORY)
	var story_player := preload("res://scenes/actors/player.tscn").instantiate() as Player
	add_child(story_player)
	check(is_equal_approx(story_player.parry_window, 0.20),
		"player reads the story parry window when spawned")
	story_player.ink = 0.0
	story_player.gain_ink(10.0)
	check(is_equal_approx(story_player.ink, 12.5), "story gives +25% ink")
	Difficulty.use_preset(Difficulty.NORMAL)
	story_player.ink = 0.0
	story_player.gain_ink(10.0)
	check(is_equal_approx(story_player.ink, 10.0), "normal keeps base ink gain")
	story_player.queue_free()

	Difficulty.use_preset(Difficulty.NORMAL)
	var normal_golem := DB.instantiate(&"enemy.golem") as Golem
	check(normal_golem.touch_damage == 2 and is_equal_approx(normal_golem.slam_time, 0.7),
		"normal golem keeps card damage and telegraph")
	Difficulty.use_preset(Difficulty.STORY)
	var story_golem := DB.instantiate(&"enemy.golem") as Golem
	check(story_golem.touch_damage == 1 and is_equal_approx(story_golem.slam_time, 0.84),
		"story halves golem damage and lengthens its telegraph")
	Difficulty.use_preset(Difficulty.INK)
	var ink_golem := DB.instantiate(&"enemy.golem") as Golem
	check(ink_golem.touch_damage == 3 and is_equal_approx(ink_golem.slam_time, 0.595),
		"ink raises golem damage and shortens its telegraph")
	normal_golem.queue_free()
	story_golem.queue_free()
	ink_golem.queue_free()
	Difficulty.reset()

	var definition := LVL.get_level("test_combat")
	check(definition != null and definition.qa_only, "test_combat is registered as a QA level")
	if definition == null:
		_finish()
		return
	var data := LevelData.read_json(definition.data_path)
	var encounters: Array = data.get("encounters", [])
	var placements: Array = data.get("placements", [])
	check(encounters.size() == 5, "test_combat declares five encounters")
	var groups := {}
	for spec in placements:
		if spec is Dictionary:
			var encounter := String(spec.get("encounter", ""))
			groups[encounter] = int(groups.get(encounter, 0)) + 1
	var complete := true
	for encounter in encounters:
		if not encounter is Dictionary or int(groups.get(String(encounter.get("id", "")), 0)) <= 0:
			complete = false
	check(complete and groups.size() == 5, "every encounter has at least one enemy")
	check(placements.size() == 10 and int(data.get("bounds", {}).get("w", 0)) == 5600,
		"arena has ten placements along its playable width")

	var packed := load(definition.scene_path) as PackedScene
	var room: Level = null
	if packed != null:
		room = packed.instantiate() as Level
	check(room != null, "test_combat scene loads")
	if room != null:
		add_child(room)
		await get_tree().physics_frame
		check(room.enemy_count() == placements.size(), "scene spawns every encounter placement")
		check(room.spawn_point == Vector2(128, 553), "arena starts at its entry checkpoint")
		room.queue_free()
		await get_tree().process_frame

	_finish()


func _finish() -> void:
	Difficulty.reset()
	print("DIFFICULTY: %d checks, %d failures" % [checks, failures])
	get_tree().quit(0 if failures == 0 else 1)
