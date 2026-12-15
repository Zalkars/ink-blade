class_name EliteMod
extends RefCounted

## Элитные модификаторы врагов.
## Карточка или переопределение уровня задаёт ровно один модификатор;
## сами эффекты живут здесь, чтобы не менять девять разных актёров.

const ARMORED := &"elite.armored"
const FRENZIED := &"elite.frenzied"
const VOLATILE := &"elite.volatile"
const WARDED := &"elite.warded"
const TWIN := &"elite.twin"

const ARMOR_HP := 2
const ARMOR_REDUCTION := 1
const ARMOR_BREAK_TIME := 3.0
const ARMOR_KNOCK_SCALE := 0.5
const FRENZY_SPEED_SCALE := 1.3
const FRENZY_TELEGRAPH_SCALE := 0.7
const FRENZY_HP_DELTA := -1
const VOLATILE_RADIUS := 90.0
const VOLATILE_DAMAGE := 1
const TWIN_THRESHOLD := 0.5
const TWIN_OFFSET := 24.0

const META := &"elite"
const META_BREAK_UNTIL := &"elite_break_until"
const META_TWIN_DONE := &"elite_twin_done"
const META_DEF_ID := &"def_id"

const TELEGRAPH_FIELDS := [&"cast_time", &"emerge_time", &"lunge_time", &"slam_time",
	&"windup", &"attack_time", &"telegraph_time"]


static func is_known(elite_id: StringName) -> bool:
	return elite_id in [ARMORED, FRENZIED, VOLATILE, WARDED, TWIN]


static func elite_id(actor: Node) -> StringName:
	if actor == null or not is_instance_valid(actor):
		return &""
	return StringName(actor.get_meta(META, &""))


## Навешивает модификатор после configure(): HP и скорость карточки уже заданы.
## Повторный вызов не складывает эффекты: на враге может быть только один элитный слой.
static func apply(actor: Node, elite_id_value: StringName) -> bool:
	if actor == null or not is_instance_valid(actor) or elite_id_value.is_empty():
		return false
	if not is_known(elite_id_value):
		push_warning("elite: неизвестный модификатор " + String(elite_id_value))
		return false
	if Level.is_boss(actor):
		return false
	if not elite_id(actor).is_empty():
		return false

	actor.set_meta(META, elite_id_value)
	if actor is Node2D:
		EliteMark.attach(actor as Node2D, elite_id_value)

	match elite_id_value:
		ARMORED:
			_add_max_hp(actor, ARMOR_HP)
			actor.set_meta(META_BREAK_UNTIL, 0)
			if "armor" in actor:
				actor.set("armor", maxi(1, int(actor.get("armor"))))
		FRENZIED:
			_add_max_hp(actor, FRENZY_HP_DELTA)
			if "speed" in actor:
				actor.set("speed", float(actor.get("speed")) * FRENZY_SPEED_SCALE)
			for field in TELEGRAPH_FIELDS:
				if field in actor:
					actor.set(field, float(actor.get(field)) * FRENZY_TELEGRAPH_SCALE)
		VOLATILE:
			pass
		WARDED:
			pass
		TWIN:
			actor.set_meta(META_TWIN_DONE, false)
	return true


## Сколько HP осталось бы после удара с учётом элитной брони.
## Тяжёлый удар не уменьшает урон, но открывает окно в 3 секунды.
static func modify_damage(actor: Node, damage: int, raw: bool, heavy: bool) -> int:
	if damage <= 0 or elite_id(actor) != ARMORED or raw:
		return damage
	if heavy:
		var was_broken := is_armor_broken(actor)
		actor.set_meta(META_BREAK_UNTIL, Time.get_ticks_msec() + int(ARMOR_BREAK_TIME * 1000.0))
		if not was_broken:
			_armor_break_fx(actor)
		return damage
	if is_armor_broken(actor):
		return damage
	# У голема уже есть своя броня: не вычитаем её второй раз.
	if "armor" in actor and int(actor.get("armor")) > 0:
		return damage
	return maxi(1, damage - ARMOR_REDUCTION)


static func knock_scale(actor: Node) -> float:
	return ARMOR_KNOCK_SCALE if elite_id(actor) == ARMORED else 1.0


static func is_armor_broken(actor: Node) -> bool:
	if actor == null or not is_instance_valid(actor):
		return false
	return Time.get_ticks_msec() < int(actor.get_meta(META_BREAK_UNTIL, 0))


static func armor_broken_until(actor: Node) -> int:
	if actor == null or not is_instance_valid(actor):
		return 0
	return int(actor.get_meta(META_BREAK_UNTIL, 0))


## Вызывается после попадания игрока или взрыва метки.
## Двойник появляется один раз на пороге 50% HP.
static func on_damaged(actor: Node) -> void:
	if elite_id(actor) != TWIN:
		return
	if bool(actor.get_meta(META_TWIN_DONE, false)):
		return
	var hp_value = actor.get("hp")
	var max_value = actor.get("max_hp")
	if hp_value == null or max_value == null:
		return
	if int(hp_value) <= 0 or int(hp_value) > int(max_value) * TWIN_THRESHOLD:
		return
	actor.set_meta(META_TWIN_DONE, true)
	var parent := actor.get_parent()
	if parent != null and parent.has_method("spawn_elite_twin"):
		parent.call("spawn_elite_twin", actor)


## Взрыв нестабильного элитного врага. Бьёт только игрока:
## цепная реакция через соседних врагов превратила бы бой в случайный.
static func on_death(actor: Node2D, player: Player) -> void:
	if actor == null or not is_instance_valid(actor) or elite_id(actor) != VOLATILE:
		return
	if player == null or not is_instance_valid(player):
		return
	var pos := actor.global_position
	if pos.distance_to(player.global_position) > VOLATILE_RADIUS:
		return
	var dir := signf(player.global_position.x - pos.x)
	if is_zero_approx(dir):
		dir = 1.0
	player.take_damage(VOLATILE_DAMAGE, dir)
	InkFx.ring(pos.x, pos.y, 8.0, VOLATILE_RADIUS, InkR.RED, 0.35, 4.0)
	InkFx.ink_burst(pos.x, pos.y, 18, 260, [InkR.INK, InkR.RED], 5, false)
	InkFx.add_shake(4.0)


static func blocks_projectiles(actor: Node) -> bool:
	return elite_id(actor) == WARDED


static func _add_max_hp(actor: Node, delta: int) -> void:
	if "max_hp" not in actor:
		return
	var next_max := maxi(1, int(actor.get("max_hp")) + delta)
	actor.set("max_hp", next_max)
	# configure() уже выставил полное здоровье; элита тоже входит в бой целой.
	if "hp" in actor:
		actor.set("hp", next_max)


static func _armor_break_fx(actor: Node) -> void:
	if actor is not Node2D:
		return
	var pos := (actor as Node2D).global_position
	InkFx.ring(pos.x, pos.y, 8.0, 34.0, InkR.CREAM, 0.28, 3.0)
	InkFx.sparks(pos.x, pos.y, 0.0, 9, InkR.CREAM)
	InkFx.add_shake(2.0)
