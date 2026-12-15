extends Node2D

## Music regression: rendered loops (length, level, headroom, determinism),
## the background render job and theme bookkeeping. Optional WAV export for
## listening: -UserArgs "export=<dir>".
## Run: pwsh .tmp\rt.ps1 -Scene "res://tests/music.tscn"

var failures := 0
var checks := 0


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("  %s %s" % ["OK" if ok else "FAIL", label])


func frames_for(mode: StringName) -> int:
	var spec: Dictionary = SNDCore.MUSIC[mode]
	return int(round(30.0 / float(spec.bpm) * float(spec.steps) * SNDCore.SAMPLE_RATE))


## Пиковая и среднеквадратичная амплитуда первых count сэмплов (0..1).
func measure(pcm: PackedByteArray, count: int) -> Vector2:
	var peak := 0.0
	var sum := 0.0
	var n := mini(count, pcm.size() >> 1)
	for i in n:
		var s := float(pcm.decode_s16(i * 2)) / 32767.0
		peak = maxf(peak, absf(s))
		sum += s * s
	return Vector2(peak, sqrt(sum / maxf(1.0, float(n))))


func _le(value: int, size: int) -> PackedByteArray:
	var bytes := PackedByteArray()
	for i in size:
		bytes.append((value >> (8 * i)) & 0xFF)
	return bytes


func wav_header(data_size: int, rate: int) -> PackedByteArray:
	var h := PackedByteArray()
	h.append_array("RIFF".to_ascii_buffer())
	h.append_array(_le(36 + data_size, 4))
	h.append_array("WAVEfmt ".to_ascii_buffer())
	h.append_array(_le(16, 4))
	h.append_array(_le(1, 2))
	h.append_array(_le(1, 2))
	h.append_array(_le(rate, 4))
	h.append_array(_le(rate * 2, 4))
	h.append_array(_le(2, 2))
	h.append_array(_le(16, 2))
	h.append_array("data".to_ascii_buffer())
	h.append_array(_le(data_size, 4))
	return h


func _ready() -> void:
	check(absf(SNDCore._midi(69) - 440.0) < 0.01, "MIDI 69 is 440 Hz")
	check(absf(SNDCore._midi(81) - 880.0) < 0.01, "MIDI 81 is 880 Hz")

	var export_dir := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("export="):
			export_dir = arg.substr(7)

	for mode in [&"explore", &"boss"]:
		var started := Time.get_ticks_usec()
		var pcm := SNDCore.render_theme(mode)
		var ms := (Time.get_ticks_usec() - started) / 1000.0
		var frames := frames_for(mode)
		var whole := measure(pcm, frames)
		var opening := measure(pcm, int(0.2 * SNDCore.SAMPLE_RATE))
		print("  %s: %d samples, peak %.1f dBFS, rms %.1f dBFS, rendered in %.0f ms" % [
			mode, frames, linear_to_db(whole.x), linear_to_db(whole.y), ms])
		check(pcm.size() == frames * 2, "%s loop is one bar long" % mode)
		check(whole.x > 0.1 and whole.x <= SNDCore.MUSIC_PEAK + 0.001, "%s peak is under MUSIC_PEAK and not silent" % mode)
		check(absf(linear_to_db(whole.y) - linear_to_db(SNDCore.MUSIC_RMS)) < 0.5, "%s loudness sits on the target RMS" % mode)
		check(opening.y > 0.01, "%s sounds from the first beat" % mode)
		check(SNDCore.render_theme(mode) == pcm, "%s renders the same bytes every time" % mode)

	# Фоновый путь: темы рендерятся задачами WorkerThreadPool, потом читаются как петли.
	var snd := SNDCore.new()
	snd.music(&"explore")
	snd.music(&"boss")
	var waited := 0
	while (not snd._music_loops.has(&"explore") or not snd._music_loops.has(&"boss")) and waited < 60000:
		snd._process(0.0)
		OS.delay_msec(10)
		waited += 10
	check(snd._music_loops.has(&"explore") and snd._music_loops.has(&"boss"),
		"both themes render in the background (%d ms)" % waited)
	for mode in [&"explore", &"boss"]:
		if snd._music_loops.has(mode):
			var wav: AudioStreamWAV = snd._music_loops[mode]
			check(wav.loop_mode == AudioStreamWAV.LOOP_FORWARD and wav.loop_end == frames_for(mode),
				"%s loops over its whole bar" % mode)
			check(wav.format == AudioStreamWAV.FORMAT_16_BITS and wav.mix_rate == SNDCore.SAMPLE_RATE and not wav.stereo,
				"%s is 16-bit mono at the mix rate" % mode)
	check(snd._music_jobs.is_empty(), "no render job is left once the loops are ready")
	snd.music(&"explore")
	snd.music(&"")
	snd.set_muted(true)
	snd.music(&"boss")
	snd.set_muted(false)
	check(snd._music_jobs.is_empty(), "a ready theme starts no new render")
	snd.free()

	if export_dir != "":
		for mode in [&"explore", &"boss"]:
			var pcm: PackedByteArray = SNDCore.render_theme(mode)
			var path := "%s/%s.wav" % [export_dir, mode]
			var file := FileAccess.open(path, FileAccess.WRITE)
			if file == null:
				check(false, "export to %s" % path)
				continue
			file.store_buffer(wav_header(pcm.size(), SNDCore.SAMPLE_RATE))
			file.store_buffer(pcm)
			file.close()
			print("  exported %s" % path)

	if DisplayServer.get_name() == "headless":
		print("  skip the player path: it needs a display (run with -Window)")
	else:
		await player_path(get_node("/root/SND"))

	print("MUSIC: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("MUSIC_RESULT=OK (%d checks)" % checks)
	get_tree().quit(1 if failures > 0 else 0)


## Настоящие плееры SND: запуск, смена темы с затуханием, отключение звука.
func player_path(sound) -> void:
	var waited := 0
	while not (sound._music_loops.has(&"explore") and sound._music_loops.has(&"boss")) and waited < 600:
		await get_tree().create_timer(0.1).timeout
		waited += 1
	check(sound._music_loops.has(&"explore") and sound._music_loops.has(&"boss"), "windowed: both loops are ready")
	var explore: AudioStreamPlayer = sound._music_players[&"explore"]
	var boss: AudioStreamPlayer = sound._music_players[&"boss"]
	sound.music(&"explore")
	await get_tree().create_timer(0.8).timeout
	check(explore.playing and explore.volume_db > -1.0, "explore plays at full level")
	sound.music(&"boss")
	await get_tree().create_timer(1.5).timeout
	check(not explore.playing and boss.playing and boss.volume_db > -1.0, "boss replaces explore after the fade")
	sound.set_muted(true)
	await get_tree().create_timer(1.2).timeout
	check(not boss.playing, "mute stops the music")
	sound.set_muted(false)
	await get_tree().create_timer(0.8).timeout
	check(boss.playing and boss.volume_db > -1.0, "unmute brings the boss theme back")
	sound.music(&"")
	await get_tree().create_timer(1.2).timeout
	check(not boss.playing and not explore.playing, "an empty theme goes silent")
