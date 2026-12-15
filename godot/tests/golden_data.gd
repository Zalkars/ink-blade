extends Node

## Headless golden dump: InkR textures, SND music PCM, SND sfx PCM hashes.
## Run with the user arg --out=<file>. timings_ms is informational only.

const SEED := 1234
const SFX_LIST := [
	["jump", "jump", []],
	["land_1", "land", [1.0]],
	["land_05", "land", [0.5]],
	["dash", "dash", []],
	["slash_1", "slash", [1]],
	["slash_2", "slash", [2]],
	["slash_3", "slash", [3]],
	["hit", "hit", [false]],
	["hit_heavy", "hit", [true]],
	["kill", "kill", []],
	["hurt", "hurt", []],
	["heal", "heal", []],
	["heal_loop", "heal_loop", []],
	["pickup", "pickup", []],
	["reward", "reward", []],
	["gate_open", "gate", [true]],
	["gate_close", "gate", [false]],
	["death", "death", []],
	["deflect", "deflect", []],
	["spawn", "spawn", []],
	["ui", "ui", []],
	["ui_confirm", "ui_confirm", []],
]


## Records tone()/noise() option dicts instead of playing them (no audio in headless).
class SfxRec extends SNDCore:
	var calls: Array = []

	func tone(o: Dictionary) -> void:
		calls.append({"k": "tone", "o": o})

	func noise(o: Dictionary) -> void:
		calls.append({"k": "noise", "o": o})


func _ready() -> void:
	var out_path := _out_path()
	if out_path.is_empty():
		push_error("golden_data: missing --out=<file>")
		get_tree().quit(2)
		return
	var tex := _textures()
	var data := {
		"textures": tex["items"],
		"music": _music(),
		"sfx": _sfx(),
		"timings_ms": {"init_static": tex["ms"]},
	}
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f == null:
		push_error("golden_data: cannot open %s" % out_path)
		get_tree().quit(3)
		return
	f.store_string(JSON.stringify(data, "  ", true) + "\n")
	f.close()
	get_tree().quit(0)


static func _out_path() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			return a.substr(6)
	return ""


static func _sha(bytes: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish().hex_encode()


func _textures() -> Dictionary:
	var t0 := Time.get_ticks_usec()
	InkR.init_static()
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0
	var map := {
		"tex_hatch": InkR.tex_hatch,
		"tex_radial_center": InkR.tex_radial_center,
		"tex_radial_edge": InkR.tex_radial_edge,
		"tex_vgrad": InkR.tex_vgrad,
		"tex_floor_grad": InkR.tex_floor_grad,
		"tex_pit_grad": InkR.tex_pit_grad,
		"tex_soul_liq": InkR.tex_soul_liq,
		"tex_vignette": InkR.tex_vignette,
	}
	var items := {}
	for k in map:
		var img: Image = map[k].get_image()
		items[k] = {
			"width": img.get_width(),
			"height": img.get_height(),
			"format": img.get_format(),
			"sha256": _sha(img.get_data()),
		}
	return {"items": items, "ms": ms}


func _music() -> Dictionary:
	var names: Array = []
	for m in SNDCore.MUSIC:
		names.append(String(m))
	names.sort()
	var out := {}
	for n in names:
		seed(SEED)
		var pcm := SNDCore.render_theme(StringName(n))
		out[n] = {
			"sample_rate": SNDCore.SAMPLE_RATE,
			"samples": pcm.size() >> 1,
			"sha256": _sha(pcm),
		}
	return out


func _sfx() -> Dictionary:
	var rec := SfxRec.new()
	var out := {}
	for e in SFX_LIST:
		rec.calls.clear()
		rec.callv(e[1], e[2])
		seed(SEED)
		var pcm := _synth(rec.calls)
		out[e[0]] = {
			"voices": rec.calls.size(),
			"samples": pcm.size(),
			"sha256": _sha(pcm.to_byte_array()),
		}
	rec.free()
	return out


## Mirrors SNDCore mixing for these voices only (no master gain or tanh).
static func _synth(calls: Array) -> PackedFloat32Array:
	var sr: int = SNDCore.SAMPLE_RATE
	var voices: Array = []
	var frames := 0
	for c in calls:
		var o: Dictionary = c["o"]
		var v = SNDCore.ToneVoice.new(o, sr) if c["k"] == "tone" else SNDCore.NoiseVoice.new(o, sr)
		voices.append(v)
		frames = maxi(frames, v.delay_samples + int(ceil(v.dur * sr)) + 1)
	var out := PackedFloat32Array()
	out.resize(frames)
	for v in voices:
		for i in frames:
			out[i] += v.next(sr)
	return out
