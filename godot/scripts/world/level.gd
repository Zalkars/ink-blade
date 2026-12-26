class_name Level
extends Node2D

## Уровень как сцена + данные.
## Гибридный фон: параллакс-небо с затмением и холмами + запечённые полосы по 1280 px
## с декором 4 зон + живые свечи, трава и пыль в видимой области камеры.

signal cleared
signal checkpoint_reached(id: String, pos: Vector2)
signal enemy_died(id: String)
signal trigger_reached(id: String, spec: Dictionary)
signal prop_collected(display_name_key: String, kind: String)

const DEFAULT_DATA := "res://content/levels/arena_01.json"
## Временные ID не попадают в сохранение: дети деления, призывы босса,
## двойники элит и debug-спавн.
const TEMP_ID_PREFIXES := ["split_", "summon_", "spawn_", "twin_"]
const LevelDecor := preload("res://scripts/world/level_decor.gd")
## Враги дальше этого радиуса от игрока не тикают. Радиус заметно больше
## кадра (включая широкие экраны), поэтому пробуждение не видно.
const ENEMY_ACTIVE_RADIUS := 2200.0
const ENEMY_SLEEP_RADIUS := 2600.0
const ENEMY_CULL_INTERVAL := 0.2

const PAPER := Color("#f1e6d0")

@export_file("*.json") var data_path := DEFAULT_DATA

var spawn_point := Vector2.ZERO
var entrance_point := Vector2.ZERO
var devices: RoomDevices
var water: WaterZones
var bounds := Rect2(0.0, 0.0, 2560.0, 720.0)
var enemies: Array = []
var checkpoints: Array = []
var checkpoint_nodes: Dictionary = {}
var killed_ids: Array[String] = []
var collected_props: Array[String] = []
var _split_serial := 0
var _summon_serial := 0
var _twin_serial := 0
var triggers: Array = []
var fired_triggers: Array[String] = []
var boss
var tile_layer: TileMapLayer
var one_way_cells := 0
var _one_way_tiles: Dictionary[Vector2i, Vector2i] = {}
var _platform_rects: Array[Rect2] = []
var _platform_cells: Array = []
## Индекс платформы -> сколько секунд она ещё стёрта.
var _erased_platforms: Dictionary = {}
## Клетка -> индекс стёртой платформы, чтобы вернуть её по таймеру.
var _erased_cells: Dictionary = {}
var enemies_enabled := true
var _platforms_enabled := true
var _background_enabled := true
var hitstop := 0.0
var data: Dictionary = {}
## Состояние мира из автосейва: какой чекпоинт пройден и кого уже нет.
## Задаётся до add_child(), потому что _ready() сразу строит уровень.
var world_state: Dictionary = {}

var _player: Player
var _backdrop: _BackdropLayer
var _frame: _FrameLayer
var _strips_root: Node2D
var _fallback: _FallbackLayer
var _dynamic: _DynamicDecorLayer
var _platform_art: _PlatformLayer
var _baked_strips: Dictionary = {}
var _baking := false
var _candles: Array = []
var _grass: Array = []
var _dust: Array = []
var _cull_accum := 0.0
var _sleeping_enemies: Dictionary = {}


class _BackdropLayer extends Node2D:
	var owner_level: Level
	var cam_x := 640.0
	var cam_y := 360.0
	var vp_w := 1280.0
	var vp_h := 720.0
	var paper: Texture2D
	## Фон пересобирается только при движении камеры; на 120 Гц это каждый
	## кадр. Параллакс настолько медленный, что 60 Гц пересборки не отличимы,
	## зато вдвое реже триангулируют солнце и гребни.
	const REDRAW_INTERVAL := 1.0 / 60.0
	var _redraw_wait := 0.0
	var _redraw_pending := false

	func _process(delta: float) -> void:
		var cam := get_viewport().get_camera_2d()
		var vp := get_viewport_rect().size
		var center := cam.get_screen_center_position() if cam != null else Vector2(640.0, 360.0)
		var width := maxf(1280.0, vp.x)
		var height := maxf(720.0, vp.y)
		if center.x != cam_x or center.y != cam_y or width != vp_w or height != vp_h or paper != InkR.tex_paper:
			cam_x = center.x
			cam_y = center.y
			vp_w = width
			vp_h = height
			paper = InkR.tex_paper
			_redraw_pending = true
		_redraw_wait -= delta
		if _redraw_pending and _redraw_wait <= 0.0:
			_redraw_pending = false
			_redraw_wait = REDRAW_INTERVAL
			queue_redraw()

	func _draw() -> void:
		if is_instance_valid(owner_level):
			var tint := LevelDecor.zone_tint(cam_x) if owner_level.uses_hall_zones() else Color.WHITE
			LevelDecor.draw_backdrop(self, Vector2(cam_x, cam_y), Vector2(vp_w, vp_h), owner_level.bounds, tint)


class _FrameLayer extends Node2D:
	## Кромка по краям кадра: держит цвет зоны и не закрывает героя в центре.
	var owner_level: Level

	func _process(_delta: float) -> void:
		queue_redraw()

	func _draw() -> void:
		if not is_instance_valid(owner_level):
			return
		var cam := get_viewport().get_camera_2d()
		var center := cam.get_screen_center_position() if cam != null else Vector2(640.0, 360.0)
		var edge := LevelDecor.zone_edge(center.x) if owner_level.uses_hall_zones() else LevelDecor.INK_DARK
		LevelDecor.draw_frame(self, center, get_viewport_rect().size, edge)


class _FallbackLayer extends Node2D:
	var owner_level: Level
	var _last_strips := Vector2i(-1, -1)

	func _process(_delta: float) -> void:
		if is_instance_valid(owner_level):
			if owner_level._all_strips_baked():
				# Все полосы запечены: слой скрыт. Процесс не отключаем, иначе он
				# не вернётся, если полосы снова станут незапечёнными.
				visible = false
				return
			visible = owner_level._background_enabled
			var strips := _visible_strips()
			if visible and strips != _last_strips:
				_last_strips = strips
				queue_redraw()

	func _visible_strips() -> Vector2i:
		var cam := get_viewport().get_camera_2d()
		var cam_x := cam.get_screen_center_position().x if cam != null else 640.0
		var half_w := maxf(640.0, get_viewport_rect().size.x * 0.5) + 120.0
		return Vector2i(
			maxi(0, ceili((cam_x - half_w) / LevelDecor.STRIP_W) - 1),
			mini(owner_level._strip_count() - 1, floori((cam_x + half_w) / LevelDecor.STRIP_W)))

	func _draw() -> void:
		if not is_instance_valid(owner_level):
			return
		var strips := _visible_strips()
		InkR.init_static()
		InkR.set_canvas(self)
		InkR.begin_frame(0.0)
		for i in range(strips.x, strips.y + 1):
			if owner_level._baked_strips.has(i):
				continue
			var sx0 := float(i) * LevelDecor.STRIP_W
			var sx1 := sx0 + LevelDecor.STRIP_W
			for spec in owner_level.data.get("solids", []):
				var r := owner_level._rect_of(spec)
				if r.end.x >= sx0 - 32.0 and r.position.x <= sx1 + 32.0:
					LevelDecor.draw_surface(r, false, owner_level.bounds, owner_level.data.get("solids", []))


class _PlatformLayer extends Node2D:
	var owner_level: Level
	## Индекс платформы -> готовый спрайт из запечённой текстуры.
	var baked: Dictionary = {}

	func _draw() -> void:
		# Пока текстура платформы не запечена, рисуем её старым способом:
		# уровень не мигает, а после запекания слой не даёт ни одной команды.
		var specs: Array = owner_level.data.get("one_ways", [])
		var pending := false
		for i in specs.size():
			if baked.has(i):
				continue
			pending = true
			break
		if not pending:
			return
		InkR.init_static()
		InkR.set_canvas(self)
		InkR.begin_frame(0.0)
		for i in specs.size():
			if baked.has(i) or owner_level.is_platform_erased(i):
				continue
			LevelDecor.draw_surface(owner_level._rect_of(specs[i]), true, owner_level.bounds)


class _DynamicDecorLayer extends Node2D:
	var owner_level: Level
	var t := 0.0
	var _redraw_accum := 0.0

	func _process(delta: float) -> void:
		t += delta
		# Свечи и трава меняются плавно; 60 Гц достаточно, а на 120 Гц
		# повторная сборка геометрии только тратит кадр.
		_redraw_accum += delta
		if _redraw_accum >= 1.0 / 60.0:
			_redraw_accum = 0.0
			queue_redraw()

	func _draw() -> void:
		if not is_instance_valid(owner_level):
			return
		var cam := get_viewport().get_camera_2d()
		var cam_x := cam.get_screen_center_position().x if cam != null else 640.0
		var half_w := maxf(640.0, get_viewport_rect().size.x * 0.5) + 140.0
		var vx0 := cam_x - half_w
		var vx1 := cam_x + half_w
		InkR.init_static()
		InkR.set_canvas(self)
		InkR.begin_frame(t)
		for c in owner_level._candles:
			if c.x >= vx0 and c.x <= vx1:
				LevelDecor.draw_candle_dynamic(c.x, c.y, t, c.s)
		for g in owner_level._grass:
			if g.x >= vx0 and g.x <= vx1:
				LevelDecor.draw_grass_tuft(g.x, g.y, t, g.seed)
		# Ambient dust is scenery, not a combat particle. It must stay visible
		# when the debug menu disables particles.
		var fans: Array = []
		var alphas: Array = []
		for d in owner_level._dust:
			if d.x >= vx0 and d.x <= vx1:
				var yy: float = d.y + sin(t * d.sp + d.ph) * 14.0
				fans.append(Transform2D(Vector2(d.r, 0.0), Vector2(0.0, d.r), Vector2(d.x + sin(t * 0.25 + d.ph) * 6.0, yy)))
				alphas.append(d.a)
		InkR.fill_discs(fans, InkR.INK, alphas)


func _ready() -> void:
	if data.is_empty():
		_load_data()
	_build()
	_build_visual_layers()
	queue_redraw()


func _load_data() -> void:
	data = LevelData.read_json(data_path)
	if data.is_empty():
		push_error("level: не читается JSON " + data_path)


func _build() -> void:
	if data.has("bounds"):
		var b: Dictionary = data["bounds"]
		bounds = Rect2(float(b.get("x", 0)), float(b.get("y", 0)), float(b.get("w", 2560)), float(b.get("h", 720)))

	if data.has("spawn"):
		var s: Dictionary = data["spawn"]
		# Точка спавна задаётся по ногам, актёр стоит центром.
		spawn_point = Vector2(float(s.get("x", 120)), float(s.get("y", 600)) - 23.0)

	for id in world_state.get("killed", []):
		killed_ids.append(String(id))

	entrance_point = spawn_point
	_build_checkpoints()
	_build_tiles()
	_build_triggers()
	_build_props()
	water = WaterZones.new()
	water.name = "Water"
	add_child(water)
	water.setup(data.get("water", []))
	devices = RoomDevices.new()
	devices.name = "RoomDevices"
	add_child(devices)
	var saved_switches = world_state.get("switches", [])
	devices.setup(data, saved_switches if saved_switches is Array else [])
	for spec in triggers:
		if fired_triggers.has(String(spec.get("id", ""))):
			_move_trigger_water(spec, true)
	for id in killed_ids:
		_apply_kill_effects(id, true)

	var index := 0
	for spec in data.get("placements", []):
		_add_enemy(spec, index)
		index += 1

	# Старый формат: type вместо def_id. Оставлен для чтения прежних уровней.
	for spec in data.get("enemies", []):
		_add_enemy(spec, index)
		index += 1


func _build_props() -> void:
	for id in world_state.get("props", []):
		collected_props.append(str(id))
	for spec in data.get("props", []):
		var id := str(spec.get("id", ""))
		if id.is_empty() or collected_props.has(id):
			continue
		var definition := PDB.get_def(StringName(spec.get("def_id", "")))
		if definition == null:
			continue
		var instance := definition.scene.instantiate()
		if not instance is SoulPickup:
			instance.free()
			continue
		var pickup := instance as SoulPickup
		pickup.definition = definition
		pickup.placement_id = id
		pickup.position = Vector2(float(spec.x), float(spec.y))
		pickup.collected.connect(_on_prop_collected)
		add_child(pickup)


func _on_prop_collected(id: String, display_name_key: String, kind: String) -> void:
	if not collected_props.has(id):
		collected_props.append(id)
		prop_collected.emit(display_name_key, kind)


func _build_visual_layers() -> void:
	_backdrop = _BackdropLayer.new()
	_backdrop.name = "Backdrop"
	_backdrop.z_index = -10
	_backdrop.owner_level = self
	add_child(_backdrop)

	_strips_root = Node2D.new()
	_strips_root.name = "Strips"
	_strips_root.z_index = -5
	add_child(_strips_root)

	_fallback = _FallbackLayer.new()
	_fallback.name = "StripFallback"
	_fallback.z_index = -4
	_fallback.owner_level = self
	add_child(_fallback)
	_platform_art = _PlatformLayer.new()
	_platform_art.name = "PlatformArt"
	_platform_art.owner_level = self
	_platform_art.z_index = -3
	add_child(_platform_art)

	_populate_dynamic_decor()
	_dynamic = _DynamicDecorLayer.new()
	_dynamic.name = "DynamicDecor"
	_dynamic.z_index = -2
	_dynamic.owner_level = self
	add_child(_dynamic)

	_frame = _FrameLayer.new()
	_frame.name = "EdgeFrame"
	_frame.owner_level = self
	_frame.z_index = 6
	add_child(_frame)

	var has_renderer := DisplayServer.get_name() != "headless"
	set_process(has_renderer)
	if has_renderer:
		_bake_strips_async()
		if _platform_art != null:
			_bake_platforms_async()


## Ориентиры зон и их палитра есть только у ch01_hall.
func uses_hall_zones() -> bool:
	return str(data.get("landmarks", data.get("id", ""))) == "ch01_hall"


func _populate_dynamic_decor() -> void:
	_candles.clear()
	_grass.clear()
	_dust.clear()
	var lid := str(data.get("landmarks", data.get("id", "ch01_hall")))
	if lid == "ch01_hall":
		var candle_x := [92.0, 520.0, 1320.0, 2370.0, 3210.0, 3320.0, 3810.0, 4480.0, 5720.0, 6830.0, 7160.0, 8400.0, 9390.0, 10280.0, 11350.0, 12780.0, 13910.0]
		var candle_s := [0.85, 1.0, 0.78, 0.92]
		for i in candle_x.size():
			var x: float = candle_x[i]
			var feet := LevelDecor._floor_y_at(x, data)
			# The old hall varied candle heights; a single scale flattened the
			# row into identical props.
			_candles.append({"x": x, "y": feet,
				"s": float(candle_s[i % candle_s.size()]) * (1.1 if x >= 11264.0 else 1.0)})
	elif lid in ["arena_01", "test_gallery"]:
		for x in [92.0, 1240.0, 2360.0]:
			var floor := LevelDecor.support_at(data, x, 576.0, 12.0)
			if not is_inf(floor):
				_candles.append({"x": x, "y": floor, "s": 0.9})

	var gi := 0
	for spec in data.get("solids", []):
		var r := _rect_of(spec)
		if r.position.x < 2560.0 and r.size.y >= 96.0 and r.size.x >= 400.0:
			var gx := r.position.x + 90.0
			while gx < r.end.x - 90.0:
				_grass.append({"x": gx, "y": r.position.y, "seed": gi})
				gx += 173.0 + float((gi * 97) % 229)
				gi += 1

	var seed_v := 713
	var rnd := func() -> float:
		seed_v = int((seed_v * 16807) % 2147483647)
		return float(seed_v - 1) / 2147483646.0
	# Slightly denser than the perf pass left it: the first hall showed about
	# thirty motes per screen, and they were part of the paper texture.
	var count := maxi(40, int(bounds.size.x / 95.0))
	for i in count:
		_dust.append({
			"x": 40.0 + rnd.call() * (bounds.size.x - 80.0),
			"y": 90.0 + rnd.call() * 440.0,
			"r": 1.1 + rnd.call() * 2.2,
			"a": 0.06 + rnd.call() * 0.13,
			"sp": 0.25 + rnd.call() * 0.55,
			"ph": rnd.call() * 10.0,
		})


func _strip_count() -> int:
	return maxi(1, int(ceil(bounds.size.x / LevelDecor.STRIP_W)))


func _all_strips_baked() -> bool:
	return _baked_strips.size() >= _strip_count()


func _bake_focus_x() -> float:
	if is_instance_valid(_player):
		return _player.global_position.x
	var camera := get_viewport().get_camera_2d()
	return camera.get_screen_center_position().x if camera != null else spawn_point.x


func _process(_delta: float) -> void:
	if _baking or not is_instance_valid(_strips_root) or _all_strips_baked():
		return
	# Полосы запекаются все: уровень не возвращается к живой отрисовке
	# при движении назад и не тратит кадры на перестройку геометрии.
	_bake_strips_async()


func _bake_strips_async() -> void:
	_baking = true
	var total := _strip_count()
	var lid := String(data.get("id", "ch01_hall"))
	while is_instance_valid(self) and is_inside_tree():
		var focus_x := _bake_focus_x()
		var best := -1
		var best_dist := INF
		for i in total:
			if _baked_strips.has(i):
				continue
			var cx := (float(i) + 0.5) * LevelDecor.STRIP_W
			var d := absf(cx - focus_x)
			if d < best_dist:
				best_dist = d
				best = i
		if best < 0:
			break
		var strip_i := best
		# Keep the frozen render target as the sprite texture. Reading it back
		# and re-uploading it synchronously stalls the first frames in a new area.
		var sub := SubViewport.new()
		sub.size = Vector2i(int(LevelDecor.STRIP_W), maxi(int(LevelDecor.STRIP_H), ceili(bounds.end.y)))
		sub.disable_3d = true
		sub.transparent_bg = true
		sub.render_target_update_mode = SubViewport.UPDATE_ONCE
		var node := InkBakeNode.new()
		node.fn = func(cv: CanvasItem):
			InkR.init_static()
			InkR.set_canvas(cv)
			InkR.begin_frame(0.0)
			InkR.t_translate(-float(strip_i) * LevelDecor.STRIP_W, 0.0)
			LevelDecor.draw_strip_decor(strip_i, lid, data, bounds)
			InkR.set_canvas(null)
		sub.add_child(node)
		add_child(sub)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		if not is_instance_valid(self) or not is_instance_valid(sub):
			break
		node.queue_free()
		var sp := Sprite2D.new()
		sp.name = "Strip_%d" % strip_i
		sp.centered = false
		sp.position = Vector2(float(strip_i) * LevelDecor.STRIP_W, 0.0)
		sp.texture = sub.get_texture()
		_strips_root.add_child(sp)
		_baked_strips[strip_i] = sp
		_fallback.queue_redraw()
	_baking = false


## Запекает рисунок каждой односторонней платформы в маленькую текстуру.
## Живой рисунок платформы — это сотни команд на кадр (штриховка, цепочки,
## пунктир); запечённый спрайт — одна. Кадр уровня не мигает: до готовности
## текстуры платформа рисуется старым слоем.
func _bake_platforms_async() -> void:
	var specs: Array = data.get("one_ways", [])
	for i in specs.size():
		if not is_instance_valid(self) or not is_inside_tree():
			return
		if _platform_art.baked.has(i):
			continue
		var rect := _rect_of(specs[i])
		var tile := float(InkTileset.SIZE)
		rect = Rect2((rect.position / tile).round() * tile,
			(rect.end / tile).round() * tile - (rect.position / tile).round() * tile)
		if rect.size.x <= 0.0 or rect.size.y <= 0.0:
			continue
		var offset := Vector2(rect.position.x - 10.0, rect.position.y - 60.0)
		var size := Vector2i(ceili(rect.size.x + 20.0), ceili(rect.size.y + 88.0))
		var sub := SubViewport.new()
		sub.size = size
		sub.disable_3d = true
		sub.transparent_bg = true
		sub.render_target_update_mode = SubViewport.UPDATE_ONCE
		var node := InkBakeNode.new()
		node.fn = func(cv: CanvasItem):
			InkR.init_static()
			InkR.set_canvas(cv)
			InkR.begin_frame(0.0)
			InkR.t_translate(-offset.x, -offset.y)
			LevelDecor.draw_surface(rect, true, bounds)
			InkR.set_canvas(null)
		sub.add_child(node)
		add_child(sub)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		if not is_instance_valid(self) or not is_instance_valid(sub):
			return
		node.queue_free()
		var sp := Sprite2D.new()
		sp.name = "Platform_%d" % i
		sp.centered = false
		sp.position = offset
		sp.texture = sub.get_texture()
		sp.visible = not is_platform_erased(i)
		_platform_art.add_child(sp)
		_platform_art.baked[i] = sp
		_platform_art.queue_redraw()


## Триггеры — точки сюжета. Срабатывают один раз, когда игрок доходит до x.
## Сам разговор запускает game_flow: уровень не знает про UI.
func _build_triggers() -> void:
	for spec in data.get("triggers", []):
		var id := String(spec.get("id", ""))
		if id.is_empty():
			continue
		triggers.append(spec)
		if world_state.get("triggers", []).has(id):
			fired_triggers.append(id)
		if spec.get("depart", false) and fired_triggers.has(id) and world_state.get("dialogue", {}).get("id", "") != id:
			continue
		if String(spec.get("npc", "")) == "scribe":
			var npc := Scribe.new()
			npc.name = "Scribe_" + id
			npc.position = Vector2(float(spec.get("x", 0)), float(spec.get("y", 600)))
			add_child(npc)


func is_frozen() -> bool:
	return hitstop > 0.0


static func move_ground_enemy(enemy: CharacterBody2D) -> void:
	var room := enemy.get_parent() as Level
	# The chapter's floor is a static TileMapLayer. Settled bodies still
	# evaluate attacks and targeting, but have no motion to submit.
	if room != null and room.tile_layer != null and enemy.is_on_floor() \
		and enemy.velocity == Vector2.ZERO and enemy.get_platform_velocity() == Vector2.ZERO:
		return
	enemy.move_and_slide()


func _physics_process(delta: float) -> void:
	_tick_erased_platforms(delta)
	_update_enemy_activity(delta)
	if _player == null or not is_instance_valid(_player):
		return
	for spec in triggers:
		var id := String(spec.get("id", ""))
		if fired_triggers.has(id):
			continue
		if _player.global_position.x >= float(spec.get("x", 0)) and _unlocked(spec):
			fired_triggers.append(id)
			_move_trigger_water(spec, false)
			trigger_reached.emit(id, spec)
			# A second crossed trigger must wait until the active conversation ends.
			if get_tree().paused:
				break


## Дальние враги не тикают: глава длиной 14 080 px держит 30 актёров,
## и их физика на телефоне съедала бюджет 120 Гц. Радиус с запасом больше
## кадра, а пробуждение проверяется 5 раз в секунду — граница незаметна.
func _update_enemy_activity(delta: float) -> void:
	if _player == null or not is_instance_valid(_player):
		return
	_cull_accum += delta
	if _cull_accum < ENEMY_CULL_INTERVAL:
		return
	_cull_accum = 0.0
	var focus := _player.global_position
	for enemy in enemies:
		if not is_instance_valid(enemy) or not enemy is Node2D:
			continue
		if is_boss(enemy) and enemy.engaged:
			continue
		var distance := (enemy as Node2D).global_position.distance_to(focus)
		var sleeping := _sleeping_enemies.has(enemy)
		if sleeping and distance < ENEMY_ACTIVE_RADIUS:
			_sleeping_enemies.erase(enemy)
			enemy.set_physics_process(true)
			enemy.set_process(true)
		elif not sleeping and distance > ENEMY_SLEEP_RADIUS:
			_sleeping_enemies[enemy] = true
			enemy.set_physics_process(false)
			enemy.set_process(false)


## Создаёт метки чекпоинтов и переносит точку входа на пройденную.
func _build_checkpoints() -> void:
	var saved_id := String(world_state.get("checkpoint", ""))
	var list: Array = data.get("checkpoints", [])
	for i in list.size():
		var c: Dictionary = list[i]
		var cp_id := String(c.get("id", "cp_%d" % i))
		var feet := Vector2(float(c.get("x", 0)), float(c.get("y", 0)))
		var node := Checkpoint.new()
		node.name = "Checkpoint_" + cp_id
		node.setup(cp_id, feet)
		node.reached.connect(_on_checkpoint_reached)
		add_child(node)
		checkpoints.append(node)
		checkpoint_nodes[cp_id] = node
		if cp_id == saved_id:
			node.activate()
			spawn_point = feet - Vector2(0.0, 23.0)


func _rect_of(d: Dictionary) -> Rect2:
	return Rect2(float(d.get("x", 0)), float(d.get("y", 0)), float(d.get("w", 0)), float(d.get("h", 0)))


## Геометрия уровня растеризуется в TileMapLayer: коллизия и картинка
## берутся из одного тайлсета.
func _build_tiles() -> void:
	tile_layer = TileMapLayer.new()
	tile_layer.name = "Tiles"
	tile_layer.self_modulate.a = 0.0
	tile_layer.tile_set = InkTileset.build()
	# Слой нужен только для коллизий: картинку рисуют запечённые полосы.
	# Скрытие убирает из кадра десятки тысяч прозрачных тайлов.
	tile_layer.visible = false
	add_child(tile_layer)

	for solid in data.get("solids", []):
		_paint_rect(_rect_of(solid), false)

	for plat in data.get("one_ways", []):
		var rect := _rect_of(plat)
		_platform_rects.append(rect)
		_platform_cells.append(_paint_rect(rect, true))


func _paint_rect(rect: Rect2, one_way: bool) -> Array[Vector2i]:
	var tile := float(InkTileset.SIZE)
	var x0 := int(round(rect.position.x / tile))
	var y0 := int(round(rect.position.y / tile))
	var x1 := int(round(rect.end.x / tile))
	var y1 := int(round(rect.end.y / tile))
	var cells: Array[Vector2i] = []
	for ty in range(y0, y1):
		for tx in range(x0, x1):
			var cell := Vector2i(tx, ty)
			var atlas := Vector2i(InkTileset.ONE_WAY, 0) if one_way else Vector2i(
				InkTileset.SOLID_TOP if ty == y0 else InkTileset.SOLID, 0)
			if one_way:
				if not _one_way_tiles.has(cell):
					_one_way_tiles[cell] = tile_layer.get_cell_atlas_coords(cell)
				one_way_cells += 1
			tile_layer.set_cell(cell, 0, atlas)
			cells.append(cell)
	return cells


## Ближайшая односторонняя платформа к точке в радиусе; -1, если нет.
## above_y ограничивает выбор платформами не ниже этой линии (цель прыжка).
func nearest_platform(point: Vector2, radius: float, above_y: float = INF) -> int:
	var best := -1
	var best_d := radius
	for i in _platform_rects.size():
		var rect := _platform_rects[i]
		if _erased_platforms.has(i):
			continue
		if rect.position.y > above_y:
			continue
		var closest := Vector2(
			clampf(point.x, rect.position.x, rect.end.x),
			clampf(point.y, rect.position.y, rect.end.y))
		var distance := point.distance_to(closest)
		if distance <= best_d:
			best_d = distance
			best = i
	return best


func platform_rect(index: int) -> Rect2:
	if index < 0 or index >= _platform_rects.size():
		return Rect2()
	return _platform_rects[index]


func is_platform_erased(index: int) -> bool:
	return _erased_platforms.has(index)


func platform_count() -> int:
	return _platform_rects.size()


func erased_platform_count() -> int:
	return _erased_platforms.size()


## Стирает платформу целиком на seconds секунд: исчезают и коллизия, и рисунок.
func erase_platform(index: int, seconds: float = 4.0) -> bool:
	if tile_layer == null or index < 0 or index >= _platform_cells.size():
		return false
	if _erased_platforms.has(index):
		return false
	_erased_platforms[index] = maxf(0.1, seconds)
	for cell in _platform_cells[index]:
		if _erased_cells.has(cell):
			continue
		_erased_cells[cell] = index
		tile_layer.erase_cell(cell)
	if _platform_art != null:
		var sprite: Sprite2D = _platform_art.baked.get(index)
		if sprite != null:
			sprite.visible = false
		_platform_art.queue_redraw()
	return true


func _restore_platform(index: int) -> void:
	if not _erased_platforms.has(index):
		return
	_erased_platforms.erase(index)
	for cell in _platform_cells[index]:
		if int(_erased_cells.get(cell, -1)) != index:
			continue
		_erased_cells.erase(cell)
		_apply_one_way_cell(cell)
	if _platform_art != null:
		var sprite: Sprite2D = _platform_art.baked.get(index)
		if sprite != null:
			sprite.visible = true
		_platform_art.queue_redraw()


func _tick_erased_platforms(delta: float) -> void:
	for index in _erased_platforms.keys():
		if not _erased_platforms.has(index):
			continue
		_erased_platforms[index] = float(_erased_platforms[index]) - delta
		if float(_erased_platforms[index]) <= 0.0:
			_restore_platform(int(index))


## Возвращает клетку односторонней платформы в состояние текущего режима.
## Стёртые Помаркой клетки не трогает: они вернутся по своему таймеру.
func _apply_one_way_cell(cell: Vector2i) -> void:
	if _erased_cells.has(cell):
		return
	var atlas := Vector2i(InkTileset.ONE_WAY, 0)
	if not _platforms_enabled:
		atlas = _one_way_tiles.get(cell, Vector2i(-1, -1))
	if atlas == Vector2i(-1, -1):
		tile_layer.erase_cell(cell)
	else:
		tile_layer.set_cell(cell, 0, atlas)


func set_debug_environment(show_enemies: bool, show_platforms: bool, show_background: bool) -> void:
	if enemies_enabled != show_enemies:
		enemies_enabled = show_enemies
		for child in get_children():
			if child in enemies or child is EnemyProjectile:
				child.visible = show_enemies
				child.process_mode = Node.PROCESS_MODE_INHERIT if show_enemies else Node.PROCESS_MODE_DISABLED
	if _platforms_enabled != show_platforms:
		_platforms_enabled = show_platforms
		for cell in _one_way_tiles:
			_apply_one_way_cell(cell)
	_background_enabled = show_background
	_backdrop.visible = show_background
	_frame.visible = show_background
	_dynamic.visible = show_background
	_dynamic.set_process(show_background)
	_dynamic.queue_redraw()
	_strips_root.visible = show_background
	_platform_art.visible = show_platforms
	_fallback.visible = _strips_root.visible and not _all_strips_baked()
	queue_redraw()


func _draw() -> void:
	if _background_enabled:
		return
	InkR.init_static()
	InkR.set_canvas(self)
	InkR.begin_frame(0.0)
	var solids: Array = data.get("solids", [])
	for solid in solids:
		LevelDecor.draw_surface(_rect_of(solid), false, bounds, solids)


func _add_enemy(spec: Dictionary, index: int = 0) -> void:
	var placement_id := String(spec.get("id", "auto_%d" % index))
	if killed_ids.has(placement_id):
		return
	var def_id := String(spec.get("def_id", spec.get("type", "")))
	if def_id.is_empty():
		push_warning("level: у спавна нет def_id")
		return
	# Старый формат хранил короткий тип: grunt -> enemy.grunt.
	if not def_id.contains("."):
		def_id = "enemy." + def_id
	var overrides: Dictionary = spec.get("overrides", {})
	var node := DB.instantiate(StringName(def_id), overrides)
	if node == null:
		return
	node.set_meta("placement_id", placement_id)
	node.set_meta(EliteMod.META_DEF_ID, def_id)
	if node is Node2D:
		(node as Node2D).position = Vector2(float(spec.get("x", 0)), float(spec.get("y", 600))) - Vector2(0.0, 20.0)
	if "target" in node:
		node.set("target", _player)
	node.add_to_group("enemies")
	if node.has_signal("died"):
		node.died.connect(_on_enemy_died)
	if node.has_signal("mark_blast"):
		node.mark_blast.connect(award_mark_blast)
	# Клякса просит уровень создать детей ДО сигнала смерти,
	# иначе «зал очищен» сработает раньше, чем появятся малые.
	if node.has_signal("split"):
		node.split.connect(_on_enemy_split)
	if is_boss(node):
		boss = node
		if node.has_signal("summon"):
			node.summon.connect(_on_boss_summon)
	if node is Warden:
		node.water = water
	add_child(node)
	enemies.append(node)


## Делит кляксу на двух малых. Дети — обычные враги уровня: их можно бить,
## они попадают в группу enemies и учитываются в enemy_count().
func _on_enemy_split(pos: Vector2, def_id: StringName) -> void:
	for i in 2:
		_split_serial += 1
		var offset := -12.0 if i == 0 else 12.0
		_add_enemy({
			"id": "split_%d" % _split_serial,
			"def_id": String(def_id),
			"x": pos.x + offset,
			"y": pos.y + 20.0,
			"overrides": {"generation": 1},
		})


## Босс призывает клякс. Они обычные враги уровня и не попадают в сохранение:
## после смерти игрока бой начинается заново с полным набором.
## Призванная клякса не делится: один призыв остаётся одним врагом.
func _on_boss_summon(pos: Vector2, def_id: StringName, count: int) -> void:
	for i in count:
		_summon_serial += 1
		_add_enemy({
			"id": "summon_%d" % _summon_serial,
			"def_id": String(def_id),
			"x": pos.x,
			"y": pos.y,
			"overrides": {"splits": false},
		})


## Двойник элиты появляется на 50% HP. Это временный враг без элитного слоя:
## он не делится дальше и не попадает в сохранение.
func spawn_elite_twin(source: Node2D) -> void:
	if source == null or not is_instance_valid(source):
		return
	if "dead" in source and bool(source.get("dead")):
		return
	var def_id := String(source.get_meta(EliteMod.META_DEF_ID, ""))
	if def_id.is_empty():
		return
	_twin_serial += 1
	var facing := 1
	if "facing" in source:
		facing = int(source.get("facing"))
	var pos := source.global_position
	_add_enemy({
		"id": "twin_%d" % _twin_serial,
		"def_id": def_id,
		"x": pos.x + EliteMod.TWIN_OFFSET * float(facing),
		"y": pos.y + 20.0,
		"overrides": {"elite": ""},
	})
	if enemies.is_empty():
		return
	var clone: Node = enemies.back()
	if clone is Node2D:
		clone.set_meta("elite_copy", true)
		EliteMark.attach(clone as Node2D, EliteMod.TWIN)


## Точка входа для debug-консоли: создать врага по ID карточки.
func spawn_enemy(kind: String, pos: Vector2) -> bool:
	if not enemies_enabled:
		return false
	var def_id := kind
	if not def_id.contains("."):
		def_id = "enemy." + def_id
	if not DB.has(StringName(def_id)):
		return false
	_add_enemy({
		"id": "spawn_%d" % Time.get_ticks_usec(),
		"def_id": def_id,
		"x": pos.x,
		"y": pos.y,
	})
	return true


func bind_player(p: Player) -> void:
	_player = p
	for e in enemies:
		if "target" in e:
			e.set("target", p)


func enemy_count() -> int:
	return enemies.size()


func checkpoint_count() -> int:
	return checkpoints.size()


## Позиция центра тела на чекпоинте: по ней игрок появляется после смерти.
func checkpoint_position(id: String) -> Vector2:
	var node = checkpoint_nodes.get(id, null)
	if node == null:
		return Vector2.ZERO
	return node.position + Vector2(0.0, Checkpoint.FOOT_OFFSET) - Vector2(0.0, 23.0)


func activate_checkpoint(id: String) -> void:
	var node = checkpoint_nodes.get(id, null)
	if node != null:
		node.activate()


## Куда ставить игрока при старте: точка входа или пройденный чекпоинт.
func resume_position() -> Vector2:
	return spawn_point


func entry_position(id: String) -> Vector2:
	var entry := RoomLinks.find(data, "entries", id)
	return entrance_point if entry.is_empty() else RoomLinks.point(entry) - Vector2(0, 23)


func _on_checkpoint_reached(id: String, pos: Vector2) -> void:
	checkpoint_reached.emit(id, pos)


## Временные ID не попадают в сохранение: это дети деления, призывы босса
## и отладочный спавн. Постоянные расстановки уровня приходят из JSON.
func is_temporary_id(id: String) -> bool:
	for prefix in TEMP_ID_PREFIXES:
		if id.begins_with(prefix):
			return true
	return false


## Босс ведёт полосу здоровья в HUD и свою музыку. Общий признак — тип.
static func is_boss(node: Object) -> bool:
	return node is Keeper or node is Warden


## Линия воды по данным триггера: `water: {zone, to, seconds}`.
func _move_trigger_water(spec: Dictionary, instant: bool) -> void:
	var effect: Dictionary = spec.get("water", {})
	if effect.is_empty():
		return
	_move_water(String(effect.get("zone", "")), float(effect.get("to", 0.0)), float(effect.get("seconds", 0.0)), instant)


## Триггер ждёт события, если задан `after`: id врага, которого нужно убить.
func _unlocked(spec: Dictionary) -> bool:
	var after := String(spec.get("after", ""))
	return after.is_empty() or killed_ids.has(after)


## Убийство открывает флаги (RoomDevices.on_killed) и сливает воду зон с `after`.
func _apply_kill_effects(placement_id: String, instant := false) -> void:
	if devices != null:
		devices.on_killed(placement_id)
	for zone in data.get("water", []):
		if String(zone.get("after", "")) == placement_id:
			_move_water(String(zone.get("id", "")), float(zone.get("to", 0.0)), float(zone.get("seconds", 0.0)), instant)


func _move_water(zone_id: String, level_y: float, seconds: float, instant: bool) -> void:
	if water == null or zone_id.is_empty():
		return
	if instant:
		water.set_surface(zone_id, level_y)
	else:
		water.set_target(zone_id, level_y, seconds)


func _on_enemy_died(node: Node) -> void:
	if node is Node2D:
		EliteMod.on_death(node as Node2D, _player)
	var placement_id := String(node.get_meta("placement_id", ""))
	if not placement_id.is_empty() and not is_temporary_id(placement_id) \
		and not killed_ids.has(placement_id):
		killed_ids.append(placement_id)
		_apply_kill_effects(placement_id)
	enemies.erase(node)
	_sleeping_enemies.erase(node)
	if is_boss(node):
		for e in enemies.duplicate():
			if is_instance_valid(e) and String(e.get_meta("placement_id", "")).begins_with("summon_"):
				enemies.erase(e)
				e.queue_free()
	enemy_died.emit(placement_id)
	var objective := String(data.get("victory_target", ""))
	if (enemies.is_empty() if objective.is_empty() else placement_id == objective):
		cleared.emit()


func objective_complete() -> bool:
	var objective := String(data.get("victory_target", ""))
	return killed_ids.has(objective) if not objective.is_empty() else enemies.is_empty()


## Награда за взрыв зачёркивания: +10 чернил, если взрыв задел хотя бы одного врага.
func award_mark_blast(hits: int) -> void:
	if hits <= 0 or _player == null or not is_instance_valid(_player):
		return
	_player.gain_ink(CombatMark.INK_REWARD)


func camera_limits() -> Dictionary:
	return {
		"left": int(bounds.position.x),
		"top": int(bounds.position.y),
		"right": int(bounds.end.x),
		"bottom": int(bounds.end.y),
	}
