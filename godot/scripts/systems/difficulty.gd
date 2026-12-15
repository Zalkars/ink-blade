class_name Difficulty
extends RefCounted

## Пресеты сложности 0.6.9. Значения совпадают с таблицей 03-combat.md:
## урон врагов, окно парирования, длительность телеграфов и доход чернил.
## «Свои» хранит те же четыре числа и включается любым ползунком.
## Число зарядов лечения на привал (чекпоинт, новая комната) задаёт пресет.

const STORY := &"story"
const NORMAL := &"normal"
const INK := &"ink"
const CUSTOM := &"custom"

const PRESETS := {
	STORY: {"damage": 0.5, "parry": 0.20, "telegraph": 1.2, "ink": 1.25, "heals": 3},
	NORMAL: {"damage": 1.0, "parry": 0.14, "telegraph": 1.0, "ink": 1.0, "heals": 1},
	INK: {"damage": 1.5, "parry": 0.11, "telegraph": 0.85, "ink": 0.9, "heals": 1},
}
const ORDER: Array[StringName] = [STORY, NORMAL, INK, CUSTOM]
const DAMAGE_MIN := 0.5
const DAMAGE_MAX := 2.0
const PARRY_MIN := 0.10
const PARRY_MAX := 0.24
const TELEGRAPH_MIN := 0.70
const TELEGRAPH_MAX := 1.30
const INK_MIN := 0.75
const INK_MAX := 1.25

## Поля актёров, которые получают долю пресета после configure().
const DAMAGE_FIELDS := ["touch_damage", "bolt_damage", "damage"]
const TELEGRAPH_FIELDS := ["slam_time", "cast_time", "emerge_time", "lunge_time", "windup"]

static var preset_id: StringName = NORMAL
static var enemy_damage_scale := 1.0
static var parry_window := 0.14
static var telegraph_scale := 1.0
static var ink_scale := 1.0
static var heal_charges := 1


static func ids() -> Array[StringName]:
	return ORDER.duplicate()


static func has_preset(id: StringName) -> bool:
	return PRESETS.has(id) or id == CUSTOM


static func use_preset(id: StringName) -> bool:
	if not has_preset(id):
		return false
	preset_id = id
	if id != CUSTOM:
		var values: Dictionary = PRESETS[id]
		enemy_damage_scale = float(values.damage)
		parry_window = float(values.parry)
		telegraph_scale = float(values.telegraph)
		ink_scale = float(values.ink)
		heal_charges = int(values.heals)
	return true


static func set_custom(field: StringName, value: float) -> void:
	match field:
		&"damage":
			enemy_damage_scale = clampf(value, DAMAGE_MIN, DAMAGE_MAX)
		&"parry":
			parry_window = clampf(value, PARRY_MIN, PARRY_MAX)
		&"telegraph":
			telegraph_scale = clampf(value, TELEGRAPH_MIN, TELEGRAPH_MAX)
		&"ink":
			ink_scale = clampf(value, INK_MIN, INK_MAX)
		_:
			return
	preset_id = CUSTOM


static func value(field: StringName) -> float:
	match field:
		&"damage":
			return enemy_damage_scale
		&"parry":
			return parry_window
		&"telegraph":
			return telegraph_scale
		&"ink":
			return ink_scale
	return 1.0


static func reset() -> void:
	use_preset(NORMAL)


static func load_cfg(cfg: ConfigFile) -> void:
	use_preset(NORMAL)
	var saved := StringName(str(cfg.get_value("game", "difficulty", String(NORMAL))))
	if saved == CUSTOM:
		preset_id = CUSTOM
		enemy_damage_scale = clampf(float(cfg.get_value("game", "difficulty_damage", 1.0)), DAMAGE_MIN, DAMAGE_MAX)
		parry_window = clampf(float(cfg.get_value("game", "difficulty_parry", 0.14)), PARRY_MIN, PARRY_MAX)
		telegraph_scale = clampf(float(cfg.get_value("game", "difficulty_telegraph", 1.0)), TELEGRAPH_MIN, TELEGRAPH_MAX)
		ink_scale = clampf(float(cfg.get_value("game", "difficulty_ink", 1.0)), INK_MIN, INK_MAX)
		heal_charges = clampi(int(cfg.get_value("game", "difficulty_heals", 1)), 1, 3)
	elif PRESETS.has(saved):
		use_preset(saved)


static func save_cfg(cfg: ConfigFile) -> void:
	cfg.set_value("game", "difficulty", String(preset_id))
	cfg.set_value("game", "difficulty_damage", enemy_damage_scale)
	cfg.set_value("game", "difficulty_parry", parry_window)
	cfg.set_value("game", "difficulty_telegraph", telegraph_scale)
	cfg.set_value("game", "difficulty_ink", ink_scale)
	cfg.set_value("game", "difficulty_heals", heal_charges)


## Масштабирует числа уже настроенного актёра: configure() остаётся
## источником базовых значений карточки, пресет не меняет сами карточки.
static func apply_enemy(actor: Node) -> void:
	if actor == null or not actor.has_method("hit"):
		return
	for field in DAMAGE_FIELDS:
		if field in actor:
			var damage := int(actor.get(field))
			if damage > 0:
				actor.set(field, maxi(1, roundi(float(damage) * enemy_damage_scale)))
	for field in TELEGRAPH_FIELDS:
		if field in actor:
			var seconds := float(actor.get(field))
			if seconds > 0.0:
				actor.set(field, maxf(0.05, seconds * telegraph_scale))
