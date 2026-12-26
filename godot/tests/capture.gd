extends Node

## Снимает несколько кадров каркаса в PNG (для показа и для docs).
## Запуск: Godot --path godot tests/capture.tscn

var output_dir := "user://captures/"

func _init() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output-dir="):
			output_dir = arg.trim_prefix("--output-dir=").path_join("")
	DirAccess.make_dir_recursive_absolute(output_dir)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	SaveGame.erase_slot(SaveGame.AUTOSAVE)
	await get_tree().process_frame
	var flow = preload("res://scenes/flow/game_flow.tscn").instantiate()
	add_child(flow)
	await get_tree().process_frame

	await _wait(12)
	await _shot("skeleton-title")

	flow.start_run(true)
	flow.player.iframes = 9999.0
	await _wait(4)
	await _shot("skeleton-cutscene")
	for i in 4:
		flow.cutscene.advance()
	await _wait(15)

	var p = flow.player
	p.global_position = Vector2(800.0, 520.0)
	p.velocity = Vector2.ZERO
	await _wait(40)
	p.facing = 1
	p._try_attack()
	await _wait(4)
	await _shot("skeleton-play")

	flow.play_dialogue("archivist")
	await _wait(6)
	await _shot("skeleton-dialogue")
	for i in 6:
		flow.dialogue.advance()
	await _wait(2)
	if not flow.level.fired_triggers.has("archivist"):
		flow.level.fired_triggers.append("archivist")

	flow.console.open()
	flow.console.execute("warp 3200 520")
	flow.console.close()
	await _wait(40)
	await _shot("zone-archive")
	await _wait(155)
	await _shot("archive-interior")

	flow.console.open()
	flow.console.execute("warp 8200 520")
	flow.console.close()
	await _wait(40)
	await _shot("zone-gallery")

	flow.console.open()
	flow.console.execute("warp 700 500")
	flow.console.execute("spawn sentry 900 420")
	flow.console.execute("spawn blot 1060 576")
	flow.console.close()
	await _wait(60)
	await _shot("skeleton-enemies")

	# Босс: арена, полоса здоровья и открытая печать.
	flow.console.open()
	flow.console.execute("warp 13000 520")
	flow.console.close()
	await _wait(70)
	await _finish_dialogues(flow)
	await _wait(24)
	var keeper = flow.level.boss
	if keeper != null and is_instance_valid(keeper):
		keeper.open_seal(3.0)
	await _wait(6)
	await _shot("skeleton-boss")

	# Финал: последний слайд с пером над городом.
	flow.play_cutscene("finale")
	await _wait(4)
	flow.cutscene.advance()
	flow.cutscene.advance()
	await _wait(4)
	await _shot("skeleton-finale")
	for i in 4:
		if not flow.cutscene.visible:
			break
		flow.cutscene.advance()
	await _wait(2)

	flow._pause()
	await _wait(4)
	await _shot("skeleton-pause")

	flow._resume()
	flow.player.iframes = 0.0
	flow.player.take_damage(99, -1.0)
	await _wait(140)
	await _shot("skeleton-death")
	flow.continue_run()
	await _wait(12)

	flow.console.open()
	flow.console.execute("help")
	flow.console.execute("warp 900 480")
	flow.console.execute("spawn grunt")
	flow.console.execute("fps")
	await _wait(4)
	await _shot("skeleton-console")
	flow.console.close()

	if flow.load_level("ch02_cistern"):
		flow.player.iframes = 9999.0
		flow.player.global_position = Vector2(4770, 806)
		await _finish_dialogues(flow)
		await _wait(58)
		var w := flow.level.boss as Warden
		if is_instance_valid(w):
			flow.player.iframes = 0.0
			w.set_physics_process(false)
			w.phase = 2
			w.hp = floori(w.max_hp * 0.5)
			w.state = Warden.State.WINDUP_GEYSER
			w.state_t = 0.14
			w.geyser_xs = w._geyser_xs_now()
			w.queue_redraw()
			await _wait(4)
			await _shot("cistern-warning")
			w.state = Warden.State.RECOVER
			w.geyser_t = Warden.GEYSER_TIME
			w.open_core(Warden.VALVE_WINDOW_PHASE_TWO)
			await _wait(4)
			await _shot("cistern-geyser")
	if flow.load_level("ch02_vault"):
		flow.player.global_position = Vector2(4280, 776)
		flow.player.iframes = 0.0
		await _finish_dialogues(flow)
		await _wait(47)
		await _shot("vault-arrival")
		var vault := flow.level.boss as Keeper
		vault.open_seal()
		vault.hit(23, 1)
		await _wait(95)
		await _shot("vault-flood")
		vault.open_seal()
		vault.hit(99, 1)
		await _wait(125)
		for i in flow.cutscene.slide_count():
			await _shot("ending-%d" % i)
			flow.cutscene.advance()
			await _wait(4)
		await _shot("chapter-complete")
		PGS.add_name(&"name_ch02_apprentice")
		flow.play_cutscene("ch02_finale")
		await _wait(5)
		if flow.cutscene.slide_count() != 6:
			push_error("Missing bonus slide")
		flow.cutscene.close()
	get_tree().quit()


func _finish_dialogues(flow: Node) -> void:
	for i in flow.level.triggers.size() + 1:
		await _wait(5)
		if not flow.dialogue.visible:
			return
		while flow.dialogue.visible:
			flow.dialogue.advance()


func _wait(frames: int) -> void:
	for i in frames:
		await get_tree().process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(output_dir.path_join(name + ".png"))
	print("SHOT ", name, " ", img.get_size())
