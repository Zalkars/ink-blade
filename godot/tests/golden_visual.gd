extends Node

## Windowed visual golden test: drives the real game through fixed screens,
## saves each frame as PNG and writes manifest.json (SHA-256 per PNG).
## Run from the snapshot, windowed, fixed 60 fps:
##   Godot --path godot --fixed-fps 60 res://tests/golden_visual.tscn -- --out=<dir>
## Every wait is a fixed count of process frames. No wall-clock timing here.

const SEED := 20260517
const STATE_PLAY := 1 ## GameFlow.State.PLAY (TITLE = 0, PLAY = 1)
const TITLE_WAIT := 40
const CUT_WAIT := 4
const SETTLE := 10
const IDLE_WAIT := 60
const ATTACK_FRAME := 6
const DIALOGUE_WAIT := 60
const PAUSE_WAIT := 30
const SETTINGS_WAIT := 30
const GUIDE_WAIT := 30
const BOSS_WARMUP := 90

var _out := ""
var _flow = null
var _hashes: Dictionary = {}
var _deltas := PackedFloat64Array()
var _frame := 0
var _failed := false
var _contaminated := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# The test drives every screen itself: OS hover or clicks must not move menus.
	get_viewport().gui_disable_input = true
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=").replace("\\", "/")
	if _out.is_empty():
		push_error("golden_visual: missing --out=<dir>")
		get_tree().quit(2)
		return
	DirAccess.make_dir_recursive_absolute(_out)
	_run()


func _process(delta: float) -> void:
	_frame += 1
	_deltas.append(delta)


## A focus loss or a real key or button press means the OS touched this run. The game
## pauses itself on focus loss, so such a run is not comparable and exits with code 3.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_mark_contaminated("focus-out")


func _input(event: InputEvent) -> void:
	if event is InputEventKey or event is InputEventMouseButton or event is InputEventJoypadButton:
		_mark_contaminated(event.as_text())


func _mark_contaminated(reason: String) -> void:
	if _contaminated.is_empty():
		_contaminated = reason


func _run() -> void:
	# Seed before any game object exists. Cleared autosave keeps the run fresh.
	SaveGame.erase_slot(SaveGame.AUTOSAVE)
	seed(SEED)
	_flow = preload("res://scenes/flow/game_flow.tscn").instantiate()
	add_child(_flow)

	# 1. Title screen (the flow shows it on _ready).
	await _wait(TITLE_WAIT)
	await _shot("01_title")

	# 2. First cutscene slide. The title is hidden as the start path would do.
	_flow.title_screen.hide()
	_seed_stage()
	_flow.start_run(true)
	_seed_stage()
	await _wait(CUT_WAIT)
	await _shot("02_cutscene_slide1")
	var guard := 0
	while _flow.cutscene.visible and guard < 60:
		_flow.cutscene.advance()
		await _wait(SETTLE)
		guard += 1
	if _flow.cutscene.visible or _flow.get("state") != STATE_PLAY:
		_fail("cutscene did not finish")

	# 3. First room, idle.
	_seed_stage()
	_protect()
	await _wait(IDLE_WAIT)
	await _shot("03_room_idle")

	# 4. Mid attack swing: attack starts at frame 0 of the wait, shot at ATTACK_FRAME.
	_seed_stage()
	_flow.player.facing = 1
	_protect()
	await _wait(SETTLE)
	if not _flow.player._try_attack():
		_fail("attack did not start")
	await _wait(ATTACK_FRAME)
	await _shot("04_attack_mid")
	await _wait(SETTLE * 2)

	# 5. Dialogue box open (real archivist dialogue file), then close it.
	_seed_stage()
	_protect()
	if not _flow.play_dialogue("archivist"):
		_fail("dialogue did not open")
	await _wait(DIALOGUE_WAIT)
	await _shot("05_dialogue")
	guard = 0
	while _flow.dialogue.visible and guard < 60:
		_flow.dialogue.advance()
		await _wait(SETTLE)
		guard += 1
	if _flow.dialogue.visible or _flow.get("state") != STATE_PLAY:
		_fail("dialogue did not close")

	# 6. Pause overlay.
	_seed_stage()
	_flow._pause()
	await _wait(PAUSE_WAIT)
	await _shot("06_pause")

	# 7. Settings screen, opened from the pause overlay; then back to play.
	_flow.open_settings()
	await _wait(SETTINGS_WAIT)
	await _shot("07_settings")
	_flow.settings.go_back()
	if _flow.settings.visible:
		_flow.close_settings()
	await _wait(SETTLE)
	_flow._resume()
	await _wait(SETTLE)

	# 8. Control guide, opened as start_new_story() does; dismissed afterwards.
	_seed_stage()
	_flow._open_control_guide()
	await _wait(GUIDE_WAIT)
	await _shot("08_control_guide")
	_flow.control_guide.dismiss()
	await _wait(SETTLE)
	if _flow.get("state") != STATE_PLAY:
		_fail("control guide did not dismiss")

	# 9. Boss arena: warp as tests/perf.gd does, wait fixed frames, shot 3 frames.
	_seed_stage()
	_flow.player.unlock_weapon("weapon.brush", true)
	# Mark every level trigger as fired, so no story dialogue covers the arena.
	for spec in _flow.level.triggers:
		var tid := String(spec.get("id", ""))
		if not tid.is_empty() and not _flow.level.fired_triggers.has(tid):
			_flow.level.fired_triggers.append(tid)
	if not _flow.level.fired_triggers.has("archivist"):
		_flow.level.fired_triggers.append("archivist")
	_flow.player.global_position = Vector2(13000.0, 520.0)
	_flow.player.velocity = Vector2.ZERO
	_protect()
	await _wait(BOSS_WARMUP)
	await _shot("09_boss_a")
	await _wait(1)
	await _shot("09_boss_b")
	await _wait(1)
	await _shot("09_boss_c")

	_write_outputs()
	if not _contaminated.is_empty():
		print("GOLDEN_CONTAMINATED reason=%s" % _contaminated)
		get_tree().quit(3)
		return
	get_tree().quit(1 if _failed else 0)


## Seeds every RNG a stage can reach: the global RNG and the ink layer's own generator.
func _seed_stage() -> void:
	seed(SEED)
	if _flow != null and is_instance_valid(_flow.player):
		CombatFx.layer(_flow.player)._rng.seed = SEED


## Full health and invulnerability, so enemies cannot change the screen state.
func _protect() -> void:
	if _flow == null or not is_instance_valid(_flow.player):
		return
	var p = _flow.player
	p.hp = p.MAX_HP
	p.iframes = 999.0


func _wait(frames: int) -> void:
	for i in frames:
		await get_tree().process_frame


func _shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		_fail("empty viewport for " + shot_name)
		return
	var file := shot_name + ".png"
	var path := _out.path_join(file)
	img.save_png(path)
	_hashes[file] = FileAccess.get_sha256(path)
	print("GOLDEN_SHOT frame=%d %s %dx%d sha256=%s" % [_frame, file, img.get_width(), img.get_height(), _hashes[file]])


func _fail(msg: String) -> void:
	_failed = true
	push_error("GOLDEN_FAIL " + msg)
	print("GOLDEN_FAIL ", msg)


func _write_outputs() -> void:
	var manifest := FileAccess.open(_out.path_join("manifest.json"), FileAccess.WRITE)
	manifest.store_string(JSON.stringify(_hashes, "  ", true) + "\n")
	manifest.close()
	# Per-frame process delta, so the fixed-fps claim can be checked.
	var lines := PackedStringArray()
	var off := 0
	for i in _deltas.size():
		lines.append("%d %.9f" % [i, _deltas[i]])
		if absf(_deltas[i] - 1.0 / 60.0) > 1e-7:
			off += 1
	var frames := FileAccess.open(_out.path_join("frames.txt"), FileAccess.WRITE)
	frames.store_string("\n".join(lines) + "\n")
	frames.close()
	print("GOLDEN_DELTA frames=%d not_1_60=%d failed=%s" % [_deltas.size(), off, str(_failed)])
