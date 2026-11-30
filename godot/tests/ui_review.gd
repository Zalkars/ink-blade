extends Node

## Isolated APPDATA required. --capture saves representative UI frames at both aspects.
var failures := 0
var checks := 0
var flow
var capture := false

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print(("OK " if ok else "FAIL ") + label)

func frames(count := 4) -> void:
	for i in count:
		await get_tree().physics_frame

func shot(label: String) -> void:
	if not capture or DisplayServer.get_name() == "headless":
		return
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var path := "res://../builds/ui-review/"
	DirAccess.make_dir_recursive_absolute(path)
	get_viewport().get_texture().get_image().save_png(path + label + ".png")
	print("SHOT ", label)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	capture = "--capture" in OS.get_cmdline_user_args()
	# Preview staged translations without mutating shared locale files.
	var staged = JSON.parse_string(FileAccess.get_file_as_string("res://../docs/ui-strings-0.4.2.json"))
	for language in staged:
		L10N._strings[language].merge(staged[language], true)
	flow = preload("res://scenes/flow/game_flow.tscn").instantiate()
	add_child(flow)
	await frames()
	check(L10N.t("ui.title.version") == L10N.version_label() and L10N.version_label().begins_with("v"),
		"title version comes from project settings")
	flow.start_run()
	flow.player.hp = 3
	flow._autosave(false)
	flow.save_to_slot("slot_1")
	flow._show_title()
	var title = flow.title_screen
	var original := SaveGame.read_slot(SaveGame.AUTOSAVE)
	var manual := SaveGame.read_slot("slot_1")
	SaveGame.current_slot = "slot_1"
	title.input_guard = 0
	title.activate(title.actions.find("play"))
	title.activate(title.actions.find("normal"))
	check(title._confirm_play and title.selected == 0 and title.actions[0] == "cancel_new", "new game defaults to explicit cancel")
	check(SaveGame.read_slot(SaveGame.AUTOSAVE) == original, "opening confirmation preserves autosave")
	title.activate(1)
	check(flow.state == flow.State.TITLE, "rapid repeated confirm cannot overwrite")
	await frames(40)
	title.activate(0)
	check(not title._confirm_play and SaveGame.read_slot(SaveGame.AUTOSAVE) == original and SaveGame.current_slot == "slot_1", "cancel preserves progress and selected slot")
	title.activate(title.actions.find("normal"))
	check(title.handle_back() and not title._confirm_play, "Back cancels confirmation")
	for dimensions in [Vector2i(1280, 720), Vector2i(1560, 720), Vector2i(1600, 720)]:
		get_window().size = dimensions
		await frames(8)
		await shot("title-%d" % dimensions.x)
		title.input_guard = 0
		title.activate(title.actions.find("normal"))
		await frames(16)
		check(Rect2(Vector2.ZERO, title.size).encloses(title.item_rect(1)), "confirmation stays in safe canvas %d" % dimensions.x)
		await shot("confirm-%d" % dimensions.x)
		title.handle_back()
		flow.open_settings()
		await frames()
		await shot("settings-%d" % dimensions.x)
		if dimensions.x == 1560:
			flow.settings.pages.current_tab = 1
			await frames()
			flow.settings.pages.get_tab_bar().grab_focus()
			var pad := InputEventJoypadButton.new()
			pad.button_index = JOY_BUTTON_DPAD_DOWN
			pad.pressed = true
			Input.parse_input_event(pad)
			Input.flush_buffered_events()
			await frames()
			pad.pressed = false
			Input.parse_input_event(pad)
			var focused := get_viewport().gui_get_focus_owner()
			check(focused != null and focused.is_visible_in_tree(), "controller navigation keeps visible settings focus")
			await shot("settings-gamepad-1560")
			flow.settings.pages.current_tab = 3
			await frames()
			var preset: OptionButton = null
			for child in flow.settings.pages.get_child(3).find_children("*", "OptionButton", true, false):
				if child.item_count == 4 and child.get_item_text(0) == L10N.t("controls.difficulty_story"):
					preset = child
					break
			check(preset != null, "difficulty presets are visible in general settings")
			if preset != null:
				preset.select(0)
				preset.item_selected.emit(0)
				await frames()
				check(Difficulty.preset_id == Difficulty.STORY and flow.settings.difficulty_note.visible,
					"story settings show the separate 0.20 s parry hint")
				await shot("settings-story-1560")
				preset.select(1)
				preset.item_selected.emit(1)
		flow.settings.go_back()
	check(SaveGame.read_slot("slot_1") == manual, "UI navigation preserves manual save")
	SaveGame.current_slot = SaveGame.AUTOSAVE
	flow.start_run()
	await frames(4)
	flow.host.process_mode = Node.PROCESS_MODE_DISABLED
	flow.player.set_physics_process(false)
	flow.level.set_physics_process(false)
	for enemy in flow.level.enemies:
		enemy.set_physics_process(false)
	flow.player.global_position = Vector2(600, 540)
	flow.camera.global_position = Vector2(780, 360)
	flow.camera.reset_smoothing()
	flow.player.hp = 2
	flow.player.ink = 54
	flow.hud.show_banner("Ink Blade", "")
	await frames(20)
	await shot("hud-wide")
	flow.player.hp = 3
	flow.player.ink = 80
	flow.hud._ink_before = 80.0
	flow.hud._ink_shown = 80.0
	flow.player.iframes = 0.0
	flow.player.hurt_t = 0.0
	flow.hud.set_process(false)
	flow.player.take_damage(1, -1)
	flow.hud._process(0.016)
	flow.hud._ink_shown = flow.player.ink
	check(flow.hud._ink_spill > 0.0, "damage leaves a visible ink drop on the HUD")
	await shot("hud-spill")
	flow.player.attack_cd = 0.0
	flow.player.hurt_t = 0.0
	flow.player.dash_t = 0.0
	flow.player.ink = 100.0
	flow.player.global_position = Vector2(300, 540)
	flow.player.facing = 1
	flow.player._process(0.016)
	flow.player.queue_redraw()
	check(flow.player._try_attack(true), "heavy attack starts for capture")
	flow.player.attack_windup = 0.0
	flow.player._strike()
	flow.hud._ink_before = 100.0
	flow.hud._ink_shown = 75.0
	flow.hud.queue_redraw()
	flow.level.queue_redraw()
	check(flow.player.swing_heavy, "capture uses the heavy swing profile")
	await shot("heavy-swing")
	flow.player.attack_t = 0.0
	flow.player.attack_cd = 0.0
	flow.player.swing_heavy = false
	InkFx.reset()
	flow.player.iframes = 0.0
	flow.player.ink = 50.0
	flow.player.attack_windup = 0.0
	var parry_enemy := preload("res://scenes/actors/grunt.tscn").instantiate() as Grunt
	parry_enemy.position = flow.player.position + Vector2(38, 0)
	flow.level.add_child(parry_enemy)
	parry_enemy.set_physics_process(false)
	parry_enemy.target = flow.player
	parry_enemy.facing = -1
	parry_enemy.attack_dir = -1.0
	parry_enemy.attack_t = 0.275
	parry_enemy.queue_redraw()
	await shot("parry-glint")
	CTL.edge["attack"] = true
	flow.player._handle_weapon_input(0.0)
	CTL.edge["attack"] = false
	parry_enemy._strike()
	check(flow.player.ink == 70.0 and flow.player.hp == 2 and parry_enemy.stun_t == 0.5,
		"capture parry prevents damage, adds 20 ink and stuns")
	flow.player._process(0.016)
	flow.hud._ink_before = 70.0
	flow.hud._ink_shown = 70.0
	flow.hud.queue_redraw()
	await shot("parry-success")
	parry_enemy.queue_free()
	var mark_enemy := preload("res://scenes/actors/grunt.tscn").instantiate() as Grunt
	mark_enemy.position = flow.player.position + Vector2(110, 0)
	flow.level.add_child(mark_enemy)
	mark_enemy.set_physics_process(false)
	mark_enemy.target = flow.player
	mark_enemy.facing = -1
	mark_enemy.mark()
	mark_enemy.queue_redraw()
	flow.level.queue_redraw()
	await frames(4)
	await shot("mark")
	check(mark_enemy.marked_t > 0.0, "capture shows a marked enemy")
	mark_enemy.queue_free()
	var blotter_enemy := preload("res://scenes/actors/blotter.tscn").instantiate() as Blotter
	blotter_enemy.position = flow.player.position + Vector2(190, 0)
	flow.level.add_child(blotter_enemy)
	blotter_enemy.set_physics_process(false)
	blotter_enemy.target = flow.player
	blotter_enemy.facing = -1
	blotter_enemy.queue_redraw()
	flow.level.queue_redraw()
	await frames(4)
	await shot("blotter-shield")
	check(blotter_enemy.guard_up, "capture shows the raised shield")
	blotter_enemy.guard_up = false
	blotter_enemy.guard_t = 3.0
	blotter_enemy.queue_redraw()
	await frames(3)
	await shot("blotter-broken")
	check(not blotter_enemy.guard_up, "capture shows the broken shield")
	blotter_enemy.queue_free()
	var renegade_enemy := preload("res://scenes/actors/renegade.tscn").instantiate() as Renegade
	renegade_enemy.position = flow.player.position + Vector2(260, 0)
	flow.level.add_child(renegade_enemy)
	renegade_enemy.set_physics_process(false)
	renegade_enemy.target = flow.player
	renegade_enemy.facing = -1
	renegade_enemy.state = Renegade.State.STANCE
	renegade_enemy.state_t = 0.1
	renegade_enemy.queue_redraw()
	flow.level.queue_redraw()
	await frames(4)
	await shot("renegade-stance")
	check(renegade_enemy._guarding(), "capture shows the renegade stance")
	renegade_enemy.state = Renegade.State.LUNGE
	renegade_enemy.attack = Renegade.Attack.LUNGE
	renegade_enemy.attack_t = 0.5
	renegade_enemy.attack_dir = -1.0
	renegade_enemy.queue_redraw()
	await frames(3)
	await shot("renegade-lunge")
	check(renegade_enemy.attack_t > 0.0 and not renegade_enemy._guarding(),
		"capture shows the unguarded renegade lunge telegraph")
	renegade_enemy.state = Renegade.State.SPIN
	renegade_enemy.attack = Renegade.Attack.SPIN
	renegade_enemy.attack_t = 0.45
	renegade_enemy.queue_redraw()
	await frames(3)
	await shot("renegade-spin")
	check(renegade_enemy.state == Renegade.State.SPIN, "capture shows the renegade spin")
	renegade_enemy.state = Renegade.State.STANCE
	renegade_enemy.hit(2, 1, 0.0, false, true)
	await frames(3)
	await shot("renegade-broken")
	check(renegade_enemy.guard_break_t > 0.0 and not renegade_enemy._guarding(),
		"capture shows the broken renegade stance")
	renegade_enemy.queue_free()
	var worm_enemy := preload("res://scenes/actors/worm.tscn").instantiate() as Worm
	worm_enemy.position = flow.player.position + Vector2(110, 0)
	flow.level.add_child(worm_enemy)
	worm_enemy.set_physics_process(false)
	worm_enemy.target = flow.player
	worm_enemy.state = Worm.State.BURIED
	worm_enemy.queue_redraw()
	flow.level.queue_redraw()
	await frames(4)
	await shot("worm-burrow")
	check(not worm_enemy.is_exposed(), "capture shows the worm still buried")
	worm_enemy._begin_telegraph()
	check(worm_enemy.state == Worm.State.TELEGRAPH and worm_enemy.collision_layer == 0
		and is_equal_approx(worm_enemy.emerge_pos.x, flow.player.global_position.x),
		"capture shows dust pinned to the player while the worm is untouchable")
	flow.player.position.x += 220.0
	await frames(3)
	await shot("worm-telegraph")
	worm_enemy._start_emerge()
	check(worm_enemy.state == Worm.State.EMERGE and not worm_enemy.is_exposed()
		and worm_enemy.collision_layer == 4, "capture starts the worm below ground")
	worm_enemy.state_t = 0.11
	worm_enemy.rise = 0.5
	worm_enemy.queue_redraw()
	await frames(3)
	await shot("worm-emerge")
	check(worm_enemy.is_exposed(), "capture shows the worm rising from the dust")
	worm_enemy._emerge(0.23)
	worm_enemy.queue_redraw()
	await frames(3)
	await shot("worm-surface")
	check(worm_enemy.state == Worm.State.SURFACE and worm_enemy.is_exposed(),
		"capture shows the surfaced worm")
	worm_enemy.queue_free()
	var smudge_enemy := preload("res://scenes/actors/smudge.tscn").instantiate() as Smudge
	smudge_enemy.position = flow.player.position + Vector2(170, -120)
	flow.level.add_child(smudge_enemy)
	smudge_enemy.set_physics_process(false)
	smudge_enemy.target = flow.player
	smudge_enemy.state = Smudge.State.CAST
	var platform_index := int(flow.level.nearest_platform(
		flow.player.position + Vector2(150, -90), 300.0, flow.player.position.y - 8.0))
	if platform_index >= 0:
		smudge_enemy.target_platform = platform_index
		smudge_enemy.target_pos = flow.level.platform_rect(platform_index).get_center()
	else:
		smudge_enemy.target_pos = flow.player.position + Vector2(150, -90)
	smudge_enemy.cooldown_t = 1.0
	smudge_enemy.queue_redraw()
	flow.level.queue_redraw()
	await frames(4)
	await shot("smudge-cast")
	check(smudge_enemy.state == Smudge.State.CAST, "capture shows smudge winding up")
	smudge_enemy.state = Smudge.State.HOVER
	smudge_enemy.queue_redraw()
	await frames(3)
	await shot("smudge")
	check(smudge_enemy.state == Smudge.State.HOVER, "capture shows smudge hovering")
	if platform_index >= 0:
		flow.level.erase_platform(platform_index, 4.0)
		await frames(3)
		await shot("smudge-erased")
		check(flow.level.is_platform_erased(platform_index), "capture hides the erased shelf")
		flow.level._tick_erased_platforms(4.1)
		await frames(2)
	smudge_enemy.queue_free()
	var golem_enemy := preload("res://scenes/actors/golem.tscn").instantiate() as Golem
	golem_enemy.position = flow.player.position + Vector2(160, 0)
	flow.level.add_child(golem_enemy)
	golem_enemy.set_physics_process(false)
	golem_enemy.target = flow.player
	golem_enemy.facing = 1
	golem_enemy.state = Golem.State.RAISE
	golem_enemy.state_t = 0.35
	golem_enemy.queue_redraw()
	flow.level.queue_redraw()
	flow.player.position.x += 500.0
	await frames(4)
	await shot("golem-raise")
	check(golem_enemy.state == Golem.State.RAISE and golem_enemy.is_armored(),
		"capture shows the golem raising its armored arm")
	golem_enemy._slam()
	var golem_wave: InkWave = null
	for child in flow.level.get_children():
		if child is InkWave:
			golem_wave = child as InkWave
			child.set_physics_process(false)
	golem_enemy.queue_redraw()
	await frames(3)
	await shot("golem-slam")
	check(golem_enemy.state == Golem.State.SLAM and golem_enemy.slam_cd > 0.0
		and golem_wave != null,
		"capture shows the golem slam and its wave")
	golem_enemy.hit(2, 1, 0.0, false, true)
	golem_enemy.queue_redraw()
	await frames(3)
	await shot("golem-broken")
	check(not golem_enemy.is_armored() and golem_enemy.armor_t > 0.0,
		"capture shows the golem armor cracked by a heavy hit")
	for child in flow.level.get_children():
		if child is InkWave:
			child.free()
	golem_enemy.queue_free()
	for elite_capture in [
		{"card": &"enemy.elite_armored", "shot": "elite-armored", "label": "armored"},
		{"card": &"enemy.elite_frenzied", "shot": "elite-frenzied", "label": "frenzied"},
		{"card": &"enemy.elite_volatile", "shot": "elite-volatile", "label": "volatile"},
		{"card": &"enemy.elite_warded", "shot": "elite-warded", "label": "warded"},
		{"card": &"enemy.elite_twin", "shot": "elite-twin", "label": "twin"},
	]:
		var elite_enemy := DB.instantiate(elite_capture.card) as Node2D
		elite_enemy.position = flow.player.position + Vector2(160, 0)
		flow.level.add_child(elite_enemy)
		elite_enemy.set_physics_process(false)
		if "target" in elite_enemy:
			elite_enemy.set("target", flow.player)
		elite_enemy.queue_redraw()
		await frames(4)
		await shot(elite_capture.shot)
		check(elite_enemy.get_node_or_null("EliteMark") is EliteMark,
			"capture shows the %s elite seal" % elite_capture.label)
		elite_enemy.queue_free()
		await frames(2)
	flow.hud.set_process(true)
	flow.player.hp = 3
	flow.player.ink = 54
	flow.player.iframes = 0.0
	flow.player.hurt_t = 0.0
	get_window().size = Vector2i(1560, 720)
	CTL.touch_enabled = true
	CTL.device = "touch"
	flow.mobile_controls.visible = true
	flow.mobile_controls.set_process(true)
	flow.mobile_controls.set_process_input(true)
	flow.mobile_controls._layout()
	await frames(8)
	await shot("hud-touch-1560")
	flow._pause()
	await frames()
	await shot("pause-wide")
	flow._resume()
	flow.play_cutscene("intro")
	await frames()
	await shot("cutscene-wide")
	print("UI_REVIEW_RESULT=%s (%d checks)" % ["OK" if failures == 0 else "FAIL", checks])
	get_tree().quit(1 if failures else 0)
