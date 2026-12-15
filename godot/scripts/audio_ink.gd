class_name SNDCore
extends Node

## Полный порт Core/Audio.cs — синтез звука тонами/шумом.
## Все голоса (ToneVoice/NoiseVoice) и Mixer переписаны 1:1;
## вывод — через один AudioStreamPlayer с AudioStreamGenerator (22050 Гц, моно).

const TAU := 6.283185307179586
const SAMPLE_RATE := 22050

var muted := false

var _voice_list: Array = []
var _clip_list: Array = []  # Clip: готовые сэмплы одноразовых звуков
var _clips: Dictionary = {}  # ключ звука -> Array из PackedFloat32Array (варианты)
var _clip_pending: Dictionary = {}  # ключ -> число незавершённых рендеров
var _clip_jobs: Array = []  # ClipJob: фоновые рендеры одноразовых звуков
var _warming := false
var _started := false
var _ambient_on := false
var _target_master := 0.72
var _master := 0.0
var _ambient_t := 0.0
var _wind_lp := 0.0
var _wind_a := 1.0 - exp(-TAU * 420.0 / SAMPLE_RATE)
var _seed := 1234567

var _player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _mix_buf := PackedVector2Array()


func _ready() -> void:
	_init_out()


func _init_out() -> void:
	if _player != null:
		return
	# Без звукового драйвера (headless-тесты и сервер) генератор не нужен:
	# незакрытый поток иначе висит до самого выхода процесса.
	if DisplayServer.get_name() == "headless":
		return
	_player = AudioStreamPlayer.new()
	var stream := AudioStreamGenerator.new()
	stream.mix_rate = SAMPLE_RATE
	# Буфер — это и есть задержка вывода: при 0.35 с звук отставал от картинки
	# примерно на треть секунды. 0.09 с даёт ~90 мс и ещё оставляет запас
	# на подкачку раз в кадр.
	stream.buffer_length = 0.09
	_player.stream = stream
	_player.volume_db = 0.0
	add_child(_player)
	_player.play()
	_playback = _player.get_stream_playback()
	for mode in MUSIC:
		var player := AudioStreamPlayer.new()
		player.volume_db = MUSIC_OFF_DB
		add_child(player)
		_music_players[mode] = player
		_render_theme_async(mode)
	_warm_up()


func unlock() -> void:
	_init_out()
	if _started:
		return
	_started = true
	_ambient_on = true


## Поток генератора — единственный объект, который иначе остаётся живым
## до самого выхода: останавливаем плеер и отпускаем воспроизведение.
func _exit_tree() -> void:
	# Фоновый рендер не должен пережить узел: дождёмся его задач.
	for mode in _music_jobs:
		WorkerThreadPool.wait_for_task_completion(_music_jobs[mode].task)
	_music_jobs.clear()
	for job in _clip_jobs:
		WorkerThreadPool.wait_for_task_completion(job.task)
	_clip_jobs.clear()
	for mode in _music_players:
		_music_players[mode].stop()
	_music_players.clear()
	if _player != null:
		_player.stop()
	_playback = null
	_player = null


func set_muted(m: bool) -> void:
	muted = m
	_target_master = 0.0 if muted else 0.72
	_apply_music()


## Одноразовые звуки: параметры голоса рендерятся в фоне один раз, дальше звук
## играет готовыми сэмплами. Живой синтез стоил ~2 мкс на голос и сэмпл, и шесть
## голосов удара съедали миллисекунды кадра. Шумовой голос тянет одно случайное
## число, как и раньше, поэтому поток случайных чисел игры не меняется.
const NOISE_VARIANTS := 3
const NOISE_SEEDS := [1009, 4217, 8803]
const CLIP_CACHE_MAX := 160
const UNIT_GAIN := {"gain": 1.0}


class Clip extends RefCounted:
	var data := PackedFloat32Array()
	var size := 0
	var pos := 0
	var gain := 1.0

	func _init(samples: PackedFloat32Array, g: float) -> void:
		data = samples
		size = samples.size()
		gain = g


class ClipJob extends RefCounted:
	var task := -1
	var key := ""
	var data := PackedFloat32Array()


func tone(o: Dictionary) -> void:
	_voice(false, o)


func noise(o: Dictionary) -> void:
	_voice(true, o)


func _voice(is_noise: bool, o: Dictionary) -> void:
	if _warming:
		_queue_clip(is_noise, o)
		return
	if _playback == null or muted:
		return
	var key := _clip_key(is_noise, o)
	var variants: Array = _clips.get(key, [])
	if variants.is_empty():
		# Звук ещё не отрендерен: играем живым голосом и заказываем клип на потом.
		_voice_list.append(_new_voice(is_noise, o))
		_queue_clip(is_noise, o)
		return
	var pick := 0
	if is_noise and not o.has("seed"):
		pick = randi_range(1, 2147483647)
	var gain := float(o.get("gain", 0.12 if is_noise else 0.16))
	_clip_list.append(Clip.new(variants[pick % variants.size()], gain))


func _queue_clip(is_noise: bool, o: Dictionary) -> void:
	var key := _clip_key(is_noise, o)
	if _clips.has(key) or _clip_pending.has(key):
		return
	if _clips.size() + _clip_pending.size() >= CLIP_CACHE_MAX:
		return
	var want := NOISE_VARIANTS if is_noise and not o.has("seed") else 1
	_clip_pending[key] = want
	for v in want:
		var job := ClipJob.new()
		job.key = key
		var voice = _new_voice(is_noise, _variant_dict(o, is_noise, v))
		job.task = WorkerThreadPool.add_task(_render_clip.bind(job, voice), false, "sfx clip")
		_clip_jobs.append(job)


func _poll_clip_jobs() -> void:
	for i in range(_clip_jobs.size() - 1, -1, -1):
		var job: ClipJob = _clip_jobs[i]
		if not WorkerThreadPool.is_task_completed(job.task):
			continue
		WorkerThreadPool.wait_for_task_completion(job.task)
		_clip_jobs.remove_at(i)
		var variants: Array = _clips.get(job.key, [])
		variants.append(job.data)
		_clips[job.key] = variants
		var left: int = _clip_pending.get(job.key, 1) - 1
		if left <= 0:
			_clip_pending.erase(job.key)
		else:
			_clip_pending[job.key] = left


## Все одноразовые звуки игры ставятся в очередь заранее: без живого синтеза
## на первом ударе и без задержек при проигрывании.
func _warm_up() -> void:
	_warming = true
	slash(1)
	slash(2)
	slash(3)
	hit(false)
	hit(true)
	jump()
	land(1.0)
	dash()
	kill()
	hurt()
	heal()
	heal_loop()
	pickup()
	reward()
	gate(true)
	gate(false)
	death()
	deflect()
	spawn()
	ui()
	ui_confirm()
	_warming = false


func _clip_key(is_noise: bool, o: Dictionary) -> String:
	# Громкость не входит в ключ: клип рендерится при gain 1, громкость множит при проигрывании.
	return ("n" if is_noise else "t") + var_to_str(o.merged(UNIT_GAIN, true))


func _new_voice(is_noise: bool, o: Dictionary):
	return NoiseVoice.new(o, SAMPLE_RATE) if is_noise else ToneVoice.new(o, SAMPLE_RATE)


func _variant_dict(o: Dictionary, is_noise: bool, variant: int) -> Dictionary:
	var d := o.merged(UNIT_GAIN, true)
	if is_noise and not d.has("seed"):
		d["seed"] = NOISE_SEEDS[variant]
	return d


static func _render_clip(job: ClipJob, voice) -> void:
	job.data = render_voice(voice)


## Голос целиком в сэмплы: тот же next(), что и при живом проигрывании.
static func render_voice(voice) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	while (voice.delay_samples > 0 or not voice.finished()) and out.size() < SAMPLE_RATE * 4:
		out.append(voice.next(SAMPLE_RATE))
	return out

# ---------- музыка: по одной теме на режим, цикл рендерится в фоне ----------
const MUSIC_OFF_DB := -60.0
const MUSIC_FADE := 0.6
## Громкость готового цикла: RMS около -26 дБFS, пик не выше 0.5 (ниже эффектов).
const MUSIC_RMS := 0.05
const MUSIC_PEAK := 0.5
## Тема — цикл из 16 долей. Ноты: [доля, MIDI-номер, вид]. Высота — по MIDI.
const MUSIC := {
	&"explore": {
		"bpm": 66.0, "steps": 16, "gain": 0.55,
		"notes": [
			[0, 45, "low"], [8, 52, "low"],
			[0, 69, "bell"], [2, 72, "bell"], [4, 76, "bell"], [6, 74, "bell"],
			[8, 69, "bell"], [10, 67, "bell"], [12, 64, "bell"], [14, 67, "bell"],
		],
	},
	&"boss": {
		"bpm": 104.0, "steps": 16, "gain": 0.75,
		"notes": [
			[0, 45, "pulse"], [2, 45, "pulse"], [4, 48, "pulse"], [6, 45, "pulse"],
			[8, 45, "pulse"], [10, 48, "pulse"], [12, 43, "pulse"], [14, 45, "pulse"],
			[2, 0, "hat"], [6, 0, "hat"], [10, 0, "hat"], [14, 0, "hat"],
			[0, 57, "lead"], [3, 60, "lead"], [6, 62, "lead"],
			[8, 64, "lead"], [11, 62, "lead"], [14, 60, "lead"],
		],
	},
}

var _music_players := {}  # режим -> AudioStreamPlayer; создаются вместе с выходом звука
var _music_loops := {}  # режим -> AudioStreamWAV с готовым циклом
var _music_jobs := {}  # режим -> MusicLoop, пока цикл рендерится в фоне
var _music_tweens := {}  # режим -> Tween громкости
var _music_want := &""


## Цикл одной темы: пишет фоновый поток, читает основной после завершения задачи.
class MusicLoop extends RefCounted:
	var task := -1
	var bytes := PackedByteArray()


## Переключает тему. Пустой режим — тишина. Старая тема плавно затихает,
## новая начинается с первой доли.
func music(mode: StringName) -> void:
	if _music_want == mode:
		return
	_music_want = mode
	_render_theme_async(mode)
	_apply_music()


func _apply_music() -> void:
	for mode in _music_players:
		var player: AudioStreamPlayer = _music_players[mode]
		var on: bool = mode == _music_want and not muted and _music_loops.has(mode)
		if on and not player.playing:
			player.stream = _music_loops[mode]
			player.volume_db = MUSIC_OFF_DB
			player.play()
		if on or player.playing:
			_fade_music(mode, player, 0.0 if on else MUSIC_OFF_DB)


func _fade_music(mode: StringName, player: AudioStreamPlayer, target_db: float) -> void:
	if _music_tweens.has(mode):
		_music_tweens[mode].kill()
	var tween := create_tween()
	_music_tweens[mode] = tween
	tween.tween_property(player, "volume_db", target_db, MUSIC_FADE)
	if target_db <= MUSIC_OFF_DB:
		tween.tween_callback(player.stop)


func _render_theme_async(mode: StringName) -> void:
	if not MUSIC.has(mode) or _music_loops.has(mode) or _music_jobs.has(mode):
		return
	var job := MusicLoop.new()
	job.task = WorkerThreadPool.add_task(_render_job.bind(mode, job), false, "music %s" % mode)
	_music_jobs[mode] = job


func _poll_music_jobs() -> void:
	for mode in _music_jobs.keys():
		var job: MusicLoop = _music_jobs[mode]
		if not WorkerThreadPool.is_task_completed(job.task):
			continue
		WorkerThreadPool.wait_for_task_completion(job.task)
		_music_jobs.erase(mode)
		_music_loops[mode] = _make_loop(job.bytes)
		_apply_music()


static func _render_job(mode: StringName, job: MusicLoop) -> void:
	job.bytes = render_theme(mode)


static func _make_loop(pcm: PackedByteArray) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = pcm.size() >> 1
	wav.data = pcm
	return wav


## Рендер одного цикла в 16-бит моно. Чистая функция без узлов и общего
## состояния: безопасна в фоновом потоке.
static func render_theme(mode: StringName) -> PackedByteArray:
	var spec: Dictionary = MUSIC[mode]
	var step_len := 30.0 / float(spec.bpm)
	var frames := int(round(step_len * float(spec.steps) * SAMPLE_RATE))
	var mix := PackedFloat32Array()
	mix.resize(frames)
	for step in int(spec.steps):
		for voice in _music_step_voices(spec, step, step_len):
			# Хвост ноты, выходящий за конец цикла, ложится в начало: шва не слышно.
			var n: int = voice.delay_samples + int(ceil(voice.dur * SAMPLE_RATE))
			var start: int = voice.delay_samples
			voice.delay_samples = 0
			for k in range(start, n):
				mix[k % frames] += voice.next(SAMPLE_RATE)
	# Громкость выравниваем по RMS, но пик не даём выйти за MUSIC_PEAK.
	var sum := 0.0
	var peak := 0.0
	for i in frames:
		sum += mix[i] * mix[i]
		peak = maxf(peak, absf(mix[i]))
	var gain := minf(MUSIC_RMS / maxf(sqrt(sum / frames), 0.000001), MUSIC_PEAK / maxf(peak, 0.000001))
	var pcm := PackedByteArray()
	pcm.resize(frames * 2)
	for i in frames:
		pcm.encode_s16(i * 2, roundi(clampf(mix[i] * gain, -1.0, 1.0) * 32767.0))
	return pcm


## Голоса одной доли. Шум на фиксированном seed: цикл одинаков при каждом рендере.
static func _music_step_voices(spec: Dictionary, step: int, step_len: float) -> Array:
	var out: Array = []
	var gain: float = spec.gain
	var at := float(step) * step_len
	for row in spec.notes:
		if int(row[0]) != step:
			continue
		var f := _midi(row[1])
		match String(row[2]):
			"bell":
				out.append(ToneVoice.new({"type": "sine", "freq": f, "dur": 1.4, "gain": 0.050 * gain, "attack": 0.01, "delay": at}, SAMPLE_RATE))
				out.append(ToneVoice.new({"type": "triangle", "freq": f * 2.0, "dur": 0.7, "gain": 0.014 * gain, "delay": at}, SAMPLE_RATE))
			"low":
				out.append(ToneVoice.new({"type": "sine", "freq": f, "dur": 3.6, "gain": 0.075 * gain, "attack": 0.4, "delay": at}, SAMPLE_RATE))
			"pulse":
				out.append(ToneVoice.new({"type": "square", "freq": f, "dur": 0.16, "gain": 0.055 * gain, "attack": 0.004, "filter": 300.0, "delay": at}, SAMPLE_RATE))
			"hat":
				out.append(NoiseVoice.new({"freq": 5200.0, "dur": 0.05, "gain": 0.030 * gain, "type": "highpass", "delay": at, "seed": 1000 + step * 37}, SAMPLE_RATE))
			"lead":
				out.append(ToneVoice.new({"type": "sawtooth", "freq": f, "dur": 0.55, "gain": 0.040 * gain, "attack": 0.02, "filter": 900.0, "delay": at}, SAMPLE_RATE))
	return out


static func _midi(note) -> float:
	return 440.0 * pow(2.0, (float(note) - 69.0) / 12.0)


# ---------- эффекты (точный порт Audio.cs) ----------

func jump() -> void:
	tone({"type": "triangle", "freq": 300.0, "freq2": 540.0, "dur": 0.14, "gain": 0.10})
	noise({"freq": 1600.0, "dur": 0.09, "gain": 0.035, "type": "highpass"})


func land(force: float) -> void:
	var f: float = clampf(force, 0.0, 1.0)
	tone({"type": "sine", "freq": 110.0, "freq2": 55.0, "dur": 0.11, "gain": 0.12 * f})
	noise({"freq": 700.0, "dur": 0.08, "gain": 0.05 * f, "type": "lowpass"})


func dash() -> void:
	noise({"freq": 900.0, "freq2": 2800.0, "dur": 0.18, "gain": 0.10, "q": 0.8})
	tone({"type": "sawtooth", "freq": 160.0, "freq2": 90.0, "dur": 0.14, "gain": 0.04, "filter": 900.0})


func slash(step: int) -> void:
	var p: int = clampi(step, 1, 3)
	noise({"freq": 2400.0 - p * 260.0, "freq2": 700.0, "dur": 0.1 + p * 0.015, "gain": 0.08, "q": 1.2})
	tone({"type": "triangle", "freq": 700.0 - p * 90.0, "freq2": 220.0, "dur": 0.09, "gain": 0.05})


func hit(heavy: bool) -> void:
	var h: float = 1.25 if heavy else 1.0
	tone({"type": "square", "freq": 150.0 / h, "freq2": 60.0, "dur": 0.08, "gain": 0.10, "filter": 700.0})
	tone({"type": "sine", "freq": 90.0, "freq2": 44.0, "dur": 0.12, "gain": 0.14 * h})
	noise({"freq": 1500.0, "freq2": 500.0, "dur": 0.07, "gain": 0.08})
	tone({"type": "sine", "freq": 1250.0, "freq2": 900.0, "dur": 0.05, "gain": 0.03})


func kill() -> void:
	tone({"type": "sawtooth", "freq": 320.0, "freq2": 60.0, "dur": 0.42, "gain": 0.08, "filter": 1100.0})
	noise({"freq": 1800.0, "freq2": 300.0, "dur": 0.35, "gain": 0.09})
	tone({"type": "sine", "freq": 70.0, "freq2": 38.0, "dur": 0.35, "gain": 0.12})


func hurt() -> void:
	tone({"type": "sawtooth", "freq": 240.0, "freq2": 70.0, "dur": 0.28, "gain": 0.14, "filter": 800.0})
	tone({"type": "square", "freq": 120.0, "freq2": 50.0, "dur": 0.18, "gain": 0.07})
	noise({"freq": 900.0, "freq2": 200.0, "dur": 0.22, "gain": 0.10})


func heal() -> void:
	var notes: Array = [523.25, 659.25, 783.99]
	for i in range(notes.size()):
		tone({"type": "sine", "freq": notes[i], "dur": 0.5, "gain": 0.055,
			"delay": i * 0.1, "attack": 0.02})
	noise({"freq": 3000.0, "dur": 0.4, "gain": 0.02, "type": "highpass"})


func heal_loop() -> void:
	tone({"type": "sine", "freq": 392.0, "freq2": 523.0, "dur": 0.3, "gain": 0.02})


## Мелкая находка: чернила, пометка, имя.
func pickup() -> void:
	tone({"type": "sine", "freq": 880.0, "freq2": 1320.0, "dur": 0.2, "gain": 0.06, "attack": 0.01})
	tone({"type": "triangle", "freq": 1320.0, "freq2": 1760.0, "dur": 0.24, "gain": 0.03, "delay": 0.07})
	noise({"freq": 3600.0, "dur": 0.12, "gain": 0.015, "type": "highpass", "delay": 0.04})


## Крупная награда: осколок сердца, способность, оружие. Восходящее арпеджио.
func reward() -> void:
	var notes: Array = [392.0, 523.25, 659.25, 783.99, 1046.5]
	for i in range(notes.size()):
		tone({"type": "sine", "freq": notes[i], "dur": 1.0, "gain": 0.06, "delay": i * 0.09, "attack": 0.015})
		tone({"type": "triangle", "freq": notes[i] * 2.0, "dur": 0.6, "gain": 0.016, "delay": i * 0.09 + 0.02})
	tone({"type": "sine", "freq": 98.0, "freq2": 130.0, "dur": 1.2, "gain": 0.08, "attack": 0.05})
	noise({"freq": 3000.0, "dur": 0.6, "gain": 0.02, "type": "highpass", "delay": 0.3})


## Печать запирает или отпирает зал.
func gate(opening: bool) -> void:
	var from_f := 180.0 if opening else 70.0
	var to_f := 70.0 if opening else 180.0
	tone({"type": "sawtooth", "freq": from_f, "freq2": to_f, "dur": 0.45, "gain": 0.08, "filter": 500.0})
	noise({"freq": 500.0, "freq2": 120.0, "dur": 0.4, "gain": 0.08, "type": "lowpass"})
	tone({"type": "sine", "freq": 60.0, "freq2": 40.0, "dur": 0.5, "gain": 0.12, "delay": 0.38 if not opening else 0.0})


func death() -> void:
	tone({"type": "sawtooth", "freq": 200.0, "freq2": 30.0, "dur": 1.1, "gain": 0.13, "filter": 600.0})
	tone({"type": "sine", "freq": 90.0, "freq2": 28.0, "dur": 1.3, "gain": 0.12})
	noise({"freq": 1200.0, "freq2": 90.0, "dur": 1.0, "gain": 0.08, "type": "lowpass"})


func deflect() -> void:
	tone({"type": "triangle", "freq": 1400.0, "freq2": 2100.0, "dur": 0.09, "gain": 0.07})
	noise({"freq": 3200.0, "dur": 0.06, "gain": 0.05, "type": "highpass"})


func spawn() -> void:
	noise({"freq": 200.0, "freq2": 1400.0, "dur": 0.3, "gain": 0.05, "q": 0.7})
	tone({"type": "sine", "freq": 120.0, "freq2": 300.0, "dur": 0.3, "gain": 0.04})


func ui() -> void:
	tone({"type": "triangle", "freq": 900.0, "freq2": 700.0, "dur": 0.045, "gain": 0.04})


func ui_confirm() -> void:
	tone({"type": "triangle", "freq": 520.0, "freq2": 840.0, "dur": 0.12, "gain": 0.06})


# ---------- синтез ----------

static func _env_k(dur: float, attack: float) -> float:
	var rest: float = maxf(0.001, dur - attack)
	return 9.21034 / rest


static func _envelope(t: float, peak: float, attack: float, k: float) -> float:
	if t < 0.0:
		return 0.0
	if t < attack:
		return peak * (t / maxf(0.0001, attack))
	return peak * exp(-k * (t - attack))


static func _fgen(seed_: int) -> int:
	# xorshift32
	var x: int = seed_ & 0xFFFFFFFF
	x = x ^ ((x << 13) & 0xFFFFFFFF)
	x = x ^ (x >> 17)
	x = x ^ ((x << 5) & 0xFFFFFFFF)
	return x & 0xFFFFFFFF


class ToneVoice extends RefCounted:
	const SINE := 0
	const TRIANGLE := 1
	const SAWTOOTH := 2
	const SQUARE := 3

	var type: String
	var kind := SINE
	var f0: float
	var f1: float
	var dur: float
	var peak: float
	var attack: float
	var filter_: float
	var env_k := 0.0
	var filter_a := 0.0
	var delay_samples := 0
	var t := 0.0
	var phase := 0.0
	var lp := 0.0

	func _init(o: Dictionary, sr: int) -> void:
		type = o.get("type", "sine")
		f0 = maxf(20.0, float(o.get("freq", 220.0)))
		f1 = maxf(20.0, float(o.get("freq2", f0)))
		dur = float(o.get("dur", 0.2))
		peak = float(o.get("gain", 0.16))
		attack = float(o.get("attack", 0.005))
		filter_ = float(o.get("filter", 0.0))
		delay_samples = int(float(o.get("delay", 0.0)) * sr)
		match type:
			"triangle":
				kind = TRIANGLE
			"sawtooth":
				kind = SAWTOOTH
			"square":
				kind = SQUARE
		env_k = SNDCore._env_k(dur, attack)
		filter_a = 1.0 - exp(-TAU * filter_ / sr)

	func finished() -> bool:
		return t >= dur

	func next(sr: int) -> float:
		if delay_samples > 0:
			delay_samples -= 1
			return 0.0
		var tt := t
		if tt >= dur:
			return 0.0
		var u := tt / dur
		var f := f0 * pow(f1 / f0, u)
		phase += f / sr
		if phase >= 1.0:
			phase -= floor(phase)
		var s: float
		match kind:
			TRIANGLE:
				s = 1.0 - 4.0 * absf(phase - 0.5)
			SAWTOOTH:
				s = phase * 2.0 - 1.0
			SQUARE:
				s = 1.0 if phase < 0.5 else -1.0
			_:
				s = sin(phase * TAU)
		if filter_ > 0.0:
			lp += (s - lp) * filter_a
			s = lp
		t += 1.0 / sr
		return s * SNDCore._envelope(tt, peak, attack, env_k)


class NoiseVoice extends RefCounted:
	const BANDPASS := 0
	const LOWPASS := 1
	const HIGHPASS := 2

	var f0: float
	var f1: float
	var dur: float
	var peak: float
	var attack: float
	var rate: float
	var type: String
	var kind := BANDPASS
	var env_k := 0.0
	var delay_samples := 0
	var t := 0.0
	var lp := 0.0
	var lp2 := 0.0
	var seed_: int = 1

	func _init(o: Dictionary, sr: int) -> void:
		f0 = float(o.get("freq", 1200.0))
		f1 = float(o.get("freq2", f0))
		dur = float(o.get("dur", 0.2))
		peak = float(o.get("gain", 0.12))
		attack = float(o.get("attack", 0.004))
		rate = float(o.get("rate", 1.0))
		type = o.get("type", "bandpass")
		match type:
			"lowpass":
				kind = LOWPASS
			"highpass":
				kind = HIGHPASS
		delay_samples = int(float(o.get("delay", 0.0)) * sr)
		seed_ = int(o["seed"]) if o.has("seed") else randi_range(1, 2147483647)
		env_k = SNDCore._env_k(dur, attack)

	func finished() -> bool:
		return t >= dur

	func next(sr: int) -> float:
		if delay_samples > 0:
			delay_samples -= 1
			return 0.0
		var tt := t
		if tt >= dur:
			return 0.0
		var u := tt / dur
		var f := f0 * pow(maxf(40.0, f1) / maxf(40.0, f0), u)
		seed_ = SNDCore._fgen(seed_)
		var n := float(seed_) / 4294967296.0 * 2.0 - 1.0
		var a := 1.0 - exp(-TAU * clampf(f, 20.0, sr * 0.45) / sr)
		lp += (n - lp) * a
		lp2 += (lp - lp2) * a
		var s: float
		match kind:
			LOWPASS:
				s = lp
			HIGHPASS:
				s = n - lp
			_:
				s = lp - lp2
		t += (1.0 / sr) * maxf(0.1, rate)
		return s * SNDCore._envelope(tt, peak, attack, env_k)


# ---------- mixer

func _mix_frame() -> float:
	var mix := 0.0
	for i in range(_voice_list.size() - 1, -1, -1):
		var v = _voice_list[i]
		mix += v.next(SAMPLE_RATE)
		if v.finished():
			_voice_list.remove_at(i)
	for i in range(_clip_list.size() - 1, -1, -1):
		var c: Clip = _clip_list[i]
		mix += c.data[c.pos] * c.gain
		c.pos += 1
		if c.pos >= c.size:
			_clip_list.remove_at(i)

	if _ambient_on:
		_ambient_t += 1.0 / SAMPLE_RATE
		var drone: float = sin(_ambient_t * TAU * 55.0) * 0.5 \
			+ sin(_ambient_t * TAU * 82.5) * 0.24 \
			+ sin(_ambient_t * TAU * 110.2) * 0.08
		var lfo: float = 0.05 + sin(_ambient_t * TAU * 0.07) * 0.02
		mix += drone * lfo * 0.55

		_seed = SNDCore._fgen(_seed)
		var n := float(_seed) / 4294967296.0 * 2.0 - 1.0
		_wind_lp += (n - _wind_lp) * _wind_a
		var wlfo: float = 0.018 + sin(_ambient_t * TAU * 0.045) * 0.008
		mix += _wind_lp * wlfo * 0.55

	_master += (_target_master - _master) * 0.002
	return tanh(mix * 1.1) * _master


func _process(_delta: float) -> void:
	_poll_music_jobs()
	_poll_clip_jobs()
	if _playback == null:
		return
	var avail := _playback.get_frames_available()
	if avail <= 0:
		return
	# Не вырабатываем больше четверти секунды за раз (защита от зависаний),
	# и отправляем кадры одним push_buffer вместо push_frame на каждый сэмпл:
	# 22050 вызовов в секунду заметно грели главный поток.
	var total := mini(avail, SAMPLE_RATE / 4)
	if _mix_buf.size() != total:
		_mix_buf.resize(total)
	for i in range(total):
		var v := _mix_frame()
		_mix_buf[i] = Vector2(v, v)
	_playback.push_buffer(_mix_buf)

