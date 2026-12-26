class_name WaterZones
extends Node2D
## Вода уровня. Каждая зона — прямоугольник от поверхности до дна.
## Поверхность плавно меняется (`set_target`) или сразу (`set_surface`, `lower`).
## Тело «в воде», когда его центр ниже поверхности: тогда оно идёт медленнее,
## прыгает ниже и теряет сердце раз в 1,2 с. Рисуется поверх актёров (z 1),
## поэтому тело в воде выглядит погружённым.

const FILL := Color("#16262c")
const CREST := Color("#b9d4cf")
const SHIMMER := Color("#dfeee9")
const WAVE_STEP := 18.0
const WAVE_HEIGHT := 2.2
const SHIMMER_STEP := 140.0

var _zones: Array[Dictionary] = []
var _time := 0.0
var _depth := Node2D.new()


func _init() -> void:
	z_index = 1
	# Keep deep ink behind actors. Only the surface wash tints their silhouettes.
	_depth.z_index = -2
	_depth.draw.connect(_draw_depth)
	add_child(_depth)


## Каждая запись: id, x, y (поверхность), w, h (расстояние от поверхности до дна).
func setup(specs: Array) -> void:
	_zones.clear()
	for spec in specs:
		if not spec is Dictionary or String(spec.get("id", "")).is_empty():
			continue
		var x := float(spec.get("x", 0.0))
		var top := float(spec.get("y", 0.0))
		_zones.append({
			"id": String(spec.id),
			"x0": x,
			"x1": x + float(spec.get("w", 0.0)),
			"surface": top,
			"target": top,
			"rate": 0.0,
			"bottom": top + float(spec.get("h", 0.0)),
		})
	set_process(not _zones.is_empty())
	_refresh_water()


## Текущая высота поверхности зоны; для неизвестной зоны — INF (воды нет).
func surface(zone_id: String) -> float:
	var zone := _find(zone_id)
	return float(zone.surface) if not zone.is_empty() else INF


## Сразу ставит поверхность: восстановление из сохранения, уже случившееся событие.
func set_surface(zone_id: String, y: float) -> void:
	var zone := _find(zone_id)
	if zone.is_empty():
		return
	zone.surface = y
	zone.target = y
	zone.rate = 0.0
	_refresh_water()


## Плавно ведёт поверхность к `y`; `seconds` — время на путь от текущего уровня.
func set_target(zone_id: String, y: float, seconds: float) -> void:
	var zone := _find(zone_id)
	if zone.is_empty():
		return
	zone.target = y
	zone.rate = absf(y - float(zone.surface)) / maxf(seconds, 0.01)


## Опускает поверхность сразу на `px` (удар по клапану); дальше она идёт к цели.
func lower(zone_id: String, px: float) -> void:
	var zone := _find(zone_id)
	if zone.is_empty() or px <= 0.0:
		return
	zone.surface = minf(float(zone.surface) + px, float(zone.bottom))
	_refresh_water()


## Глубина точки ниже поверхности: больше нуля — точка в воде.
## Вне зон и ниже дна возвращает -INF.
func depth_at(point: Vector2) -> float:
	for zone in _zones:
		if point.x >= float(zone.x0) and point.x <= float(zone.x1) and point.y <= float(zone.bottom):
			return point.y - float(zone.surface)
	return -INF


func _process(delta: float) -> void:
	_time += delta
	for zone in _zones:
		var current := float(zone.surface)
		var goal := float(zone.target)
		if current != goal:
			zone.surface = move_toward(current, goal, float(zone.rate) * delta)
	_refresh_water()


func _refresh_water() -> void:
	queue_redraw()
	_depth.queue_redraw()


func _draw_depth() -> void:
	for zone in _zones:
		var top := float(zone.surface)
		var height := float(zone.bottom) - top
		if height > 0.0:
			_depth.draw_rect(Rect2(zone.x0, top, zone.x1 - zone.x0, height), Color(FILL, 0.48))


func _draw() -> void:
	for zone in _zones:
		var top := float(zone.surface)
		var bottom := float(zone.bottom)
		if top >= bottom:
			continue
		var x0 := float(zone.x0)
		var x1 := float(zone.x1)
		draw_rect(Rect2(x0, top, x1 - x0, bottom - top), Color(FILL, 0.20))
		var crest := PackedVector2Array()
		var x := x0
		while x < x1:
			crest.append(Vector2(x, _crest_y(top, x)))
			x += WAVE_STEP
		crest.append(Vector2(x1, _crest_y(top, x1)))
		draw_polyline(crest, Color(CREST, 0.7), 2.0, true)
		_draw_shimmer(x0, x1, top, bottom)


func _crest_y(top: float, x: float) -> float:
	return top + sin(_time * 2.2 + x * 0.04) * WAVE_HEIGHT


## Редкие блики медленно дрейфуют: глубина читается без ярких пятен.
func _draw_shimmer(x0: float, x1: float, top: float, bottom: float) -> void:
	var count := int((x1 - x0) / SHIMMER_STEP)
	var span := maxf(1.0, bottom - top - 14.0)
	for i in count:
		var base := x0 + SHIMMER_STEP * (float(i) + 0.5)
		var x := base + fmod(_time * 9.0 + float(i) * 53.0, SHIMMER_STEP) - SHIMMER_STEP * 0.5
		var y := top + 8.0 + fmod(float(i) * 29.0, span)
		draw_line(Vector2(x, y), Vector2(x + 16.0, y), Color(SHIMMER, 0.2), 2.0)


func _find(zone_id: String) -> Dictionary:
	for zone in _zones:
		if zone.id == zone_id:
			return zone
	return {}
