extends RefCounted

## Уникальные мировые ориентиры четырёх зон главы I. Декор не принимает чернила.
## Используется для запекания 1280px полос уровня и живых элементов в кадре.

const PAPER := Color("#f1e6d0")
const RIDGE_FAR := Color("#d8ccb4")
const RIDGE_MID := Color("#c0b299")
const RIDGE_NEAR := Color("#998c77")
const INK_DARK := Color("#17130f")
const RED := Color("#9c1f24")
const DECOR_SIZES := LevelData.DECOR_SIZES

const STRIP_W := 1280.0
const STRIP_H := 720.0
## Палитра зон главы I: цвет бумаги и гребней, цвет кромки кадра. Границы те же,
## что у декора полос (2560, 7040, 11264); переход плавный, ±256 px.
const ZONE_BOUNDS := [2560.0, 7040.0, 11264.0]
const ZONE_TINTS := [Color(1.0, 0.98, 0.93), Color(0.985, 0.95, 0.88), Color(0.93, 0.95, 1.0), Color(1.0, 0.92, 0.9)]
const ZONE_EDGE_COLORS := [Color(0.09, 0.075, 0.06), Color(0.26, 0.18, 0.1), Color(0.18, 0.2, 0.23), Color(0.3, 0.06, 0.08)]


static func sun_position(camera: Vector2, viewport: Vector2, bounds: Rect2) -> Vector2:
	var progress := clampf((camera.x - bounds.position.x) / maxf(bounds.size.x, viewport.x), 0.0, 1.0)
	return camera + Vector2(viewport.x * (0.28 - 0.49 * progress), -viewport.y * 0.28 + 18.0 * sin(progress * PI))


static func draw_backdrop(cv: CanvasItem, camera: Vector2, viewport: Vector2, bounds: Rect2, tint := Color.WHITE) -> void:
	InkR.init_static()
	InkR.set_canvas(cv)
	InkR.begin_frame(0.0)

	# Бумага на весь экран в координатах камеры.
	var x0 := camera.x - viewport.x * 0.5 - 40.0
	var y0 := camera.y - viewport.y * 0.5
	var bw := viewport.x + 80.0
	var sky := Rect2(x0, y0 - 36.0, bw, viewport.y + 72.0)
	if InkR.tex_paper != null:
		cv.draw_texture_rect(InkR.tex_paper, sky, false, tint)
	else:
		cv.draw_rect(sky, PAPER * tint)

	var sun := sun_position(camera, viewport, bounds)
	var radius := viewport.y * 0.123
	InkR.srand(3)
	InkR.circle(sun.x, sun.y, radius, Color("#a8262c"), Color("#77242a"), 2.2, 0.92, 1.2, 48)
	# Uneven palm-printed washes inside the disc, like the title sun. Keeping
	# them inside 0.8R avoids touching the rim and costs a handful of blobs.
	for i in range(4):
		var ma := float(i) * 1.57 + 0.4
		var mx := sun.x + cos(ma) * radius * 0.42
		var my := sun.y + sin(ma) * radius * 0.38
		InkR.srand(40 + i)
		InkR.blob(mx, my, radius * (0.13 + float(i % 2) * 0.04), InkR.RED_DARK, null,
			1.0, 0.055, 0.55, 10, 0.2, false)
		InkR.blob(mx + radius * 0.07, my - radius * 0.05, radius * 0.08, PAPER, null,
			1.0, 0.045, 0.45, 9, 0.2, false)
	InkR.arc(sun.x, sun.y, radius + 7.0, 0.86, 4.68, 1.8, RED, 0.32, 0.8, 38)
	InkR.srand(12)
	# A short curved glint reads as a brush highlight; a full horizontal line looked like a glitch.
	InkR.arc(sun.x, sun.y, radius * 0.74, 3.55, 4.35, 2.0, PAPER, 0.22, 0.8, 24)
	InkR.arc(sun.x, sun.y, radius * 0.82, 5.3, 6.0, 3.0, InkR.RED_DARK, 0.10, 0.8, 12)
	var bottom := y0 + viewport.y
	_draw_parallax_ridge(cv, x0, bw, bottom, y0 + viewport.y * 0.66, 62.0, RIDGE_FAR * tint, camera.x * 0.14, 0.004, 0.0)
	_draw_parallax_ridge(cv, x0, bw, bottom, y0 + viewport.y * 0.80, 48.0, RIDGE_MID * tint, camera.x * 0.23, 0.006, 1.4)
	_draw_parallax_ridge(cv, x0, bw, bottom, y0 + viewport.y * 0.94, 36.0, RIDGE_NEAR * tint, camera.x * 0.32, 0.008, 2.6)


## Цвет зоны по X камеры. На границах палитра плавно смешивается.
static func zone_blend(x: float, palette: Array) -> Color:
	var c: Color = palette[0]
	for i in ZONE_BOUNDS.size():
		c = c.lerp(palette[i + 1], smoothstep(ZONE_BOUNDS[i] - 256.0, ZONE_BOUNDS[i] + 256.0, x))
	return c


static func zone_tint(x: float) -> Color:
	return zone_blend(x, ZONE_TINTS)


static func zone_edge(x: float) -> Color:
	return zone_blend(x, ZONE_EDGE_COLORS)


## Кромка кадра: четыре полосы с градиентом к прозрачности. Центр кадра не закрыт.
static func draw_frame(cv: CanvasItem, camera: Vector2, viewport: Vector2, edge: Color) -> void:
	var x0 := camera.x - viewport.x * 0.5
	var y0 := camera.y - viewport.y * 0.5
	var x1 := x0 + viewport.x
	var y1 := y0 + viewport.y
	# The paper vignette already holds the edges; the band is only a zone tint.
	var strong := Color(edge.r, edge.g, edge.b, 0.16)
	var clear := Color(edge.r, edge.g, edge.b, 0.0)
	cv.draw_polygon(PackedVector2Array([Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y0 + 110.0), Vector2(x0, y0 + 110.0)]), PackedColorArray([strong, strong, clear, clear]))
	cv.draw_polygon(PackedVector2Array([Vector2(x0, y1), Vector2(x1, y1), Vector2(x1, y1 - 150.0), Vector2(x0, y1 - 150.0)]), PackedColorArray([strong, strong, clear, clear]))
	cv.draw_polygon(PackedVector2Array([Vector2(x0, y0), Vector2(x0 + 150.0, y0), Vector2(x0 + 150.0, y1), Vector2(x0, y1)]), PackedColorArray([strong, clear, clear, strong]))
	cv.draw_polygon(PackedVector2Array([Vector2(x1 - 150.0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x1 - 150.0, y1)]), PackedColorArray([clear, strong, strong, clear]))


static func _draw_parallax_ridge(cv: CanvasItem, x0: float, w: float, h: float, base_y: float, amp: float, col: Color, scroll: float, freq: float, phase: float) -> void:
	var pts := PackedVector2Array()
	var step := 48.0
	# Anchor sampling in world space so the silhouette does not re-tessellate
	# every time the camera moves a fraction of a pixel.
	var x := floorf(x0 / step) * step - step
	while x <= x0 + w + step:
		var wx := x - scroll
		var y := base_y - sin(wx * freq + phase) * amp - sin(wx * (freq * 2.3) + 1.7) * amp * 0.35
		pts.append(Vector2(x, minf(y, h - 2.0)))
		x += step
	pts.append(Vector2(x0 + w + step, h + 10.0))
	pts.append(Vector2(x0 - step, h + 10.0))
	cv.draw_colored_polygon(pts, col)


static func draw_strip_decor(strip_index: int, level_id: String, data: Dictionary, bounds: Rect2) -> void:
	var x0 := float(strip_index) * STRIP_W
	var x1 := minf(x0 + STRIP_W, bounds.end.x)
	if x1 <= x0:
		return
	_draw_strip_dust(x0, x1, strip_index)
	# Draw fixed world landmarks through every intersecting bake strip. No strip-sized motif loop.
	if data.get("landmarks", level_id) == "ch01_hall":
		# The first version kept faint stone courses and hairline cracks across
		# the whole hall. They were lost when the stage moved to baked strips.
		_draw_wall_seams(x0, x1, strip_index)
		if x0 < 2560.0:
			_draw_threshold_strip(data)
		if x1 > 2560.0 and x0 < 7040.0:
			_draw_archive_strip(data)
		if x1 > 7040.0 and x0 < 11264.0:
			_draw_gallery_strip(data)
		if x1 > 11264.0:
			_draw_sanctum_strip(data)
	for spec in data.get("decor", []):
		var rect := decor_rect(spec, data)
		if rect.end.x >= x0 - 32.0 and rect.position.x <= x1 + 32.0:
			draw_decor(spec, data)

	# Односторонние платформы рисуются отдельным слоем, который можно отключить.
	for spec in data.get("solids", []):
		var r := _rect_of(spec)
		if r.end.x >= x0 - 32.0 and r.position.x <= x1 + 32.0:
			draw_surface(r, false, bounds, data.get("solids", []))

	# Угловые штриховки — передний план. Раньше они рисовались до рельефа и
	# полностью исчезали под непрозрачной заливкой земли.
	if strip_index == 0:
		InkR.srand(301)
		InkR.hatch([Vector2(0, 600), Vector2(110, 720), Vector2(0, 720)], 12.0, 0.1, InkR.INK, 1.0, true)
	if x1 >= bounds.end.x - 16.0:
		InkR.srand(302)
		InkR.hatch([Vector2(bounds.end.x, 600), Vector2(bounds.end.x, 720), Vector2(bounds.end.x - 140, 720)], 12.0, 0.1, InkR.INK, 1.0, true)


static func support_at(data: Dictionary, x: float, near_y: float, half_width := 0.0) -> float:
	var best := INF
	for row in data.get("solids", []):
		var rect := _rect_of(row)
		if x - half_width < rect.position.x or x + half_width > rect.end.x:
			continue
		if absf(rect.position.y - near_y) < absf(best - near_y):
			best = rect.position.y
	return best


static func decor_rect(spec: Dictionary, data: Dictionary) -> Rect2:
	var kind := str(spec.get("kind", ""))
	var dims: Vector2 = DECOR_SIZES.get(kind, Vector2(32, 32))
	var x := float(spec.get("x", 0))
	var y := float(spec.get("y", 0))
	if kind != "banner" and bool(spec.get("grounded", true)):
		var support := support_at(data, x, y, dims.x * 0.5)
		if not is_inf(support):
			y = support
	return Rect2(Vector2(x - dims.x * 0.5, y - dims.y), dims)


static func decor_has_support(spec: Dictionary, data: Dictionary) -> bool:
	var kind := str(spec.get("kind", ""))
	if kind == "banner" or not bool(spec.get("grounded", true)):
		return true
	var dims: Vector2 = DECOR_SIZES.get(kind, Vector2(32, 32))
	return not is_inf(support_at(data, float(spec.x), float(spec.y), dims.x * 0.5))


static func draw_decor(spec: Dictionary, data: Dictionary) -> void:
	if not decor_has_support(spec, data):
		return
	var rect := decor_rect(spec, data)
	var x := rect.position.x
	var y := rect.position.y
	var mid := rect.get_center().x
	var bottom := rect.end.y
	var kind := str(spec.get("kind", ""))
	if kind != "banner":
		InkR.ellipse_shadow(mid, bottom - 3.0, rect.size.x * 0.55, 6.0, 0.28)
	match kind:
		"gate":
			draw_gate(mid, y, bottom)
		"cabinet":
			_draw_archive_alcove(x, y, rect.size.x, rect.size.y, int(mid))
		"pillar":
			draw_pillar(x, y, rect.size.x, rect.size.y)
		"lantern":
			InkR.line(mid, bottom, mid, y + 12, 5.0, INK_DARK, 0.62, 0.4)
			InkR.rect(mid - 14, y + 4, 28, 29, Color("#db9e61"), INK_DARK, 2.4, 0.9, 0.5)
			InkR.line(mid - 20, y + 4, mid + 20, y + 4, 4.0, INK_DARK, 0.65, 0.5)
		"banner":
			draw_banner(x, y, rect.size.x, rect.size.y, 0.44, "")
		"tablet":
			draw_name_tablet(x, y, rect.size.x, rect.size.y, int(mid) % 19)


static func _floor_y_at(x: float, data: Dictionary) -> float:
	var best := 576.0
	for spec in data.get("solids", []):
		var r := _rect_of(spec)
		if x >= r.position.x and x <= r.end.x and r.size.y >= 80.0:
			best = r.position.y
			break
	return best


static func _rect_of(d: Dictionary) -> Rect2:
	return Rect2(float(d.get("x", 0)), float(d.get("y", 0)), float(d.get("w", 0)), float(d.get("h", 0)))


## Faint masonry courses and hairline cracks from the original hall. The lines
## are world-anchored, so neighbouring baked strips meet without a visible seam.
static func _draw_wall_seams(x0: float, x1: float, strip_index: int) -> void:
	var y := 120.0
	var row := 0
	while y < 600.0:
		var pts: Array = []
		var x := x0 - 16.0
		while x <= x1 + 16.0:
			pts.append(Vector2(x, y + sin((x + float(strip_index) * STRIP_W) * 0.02 + y) * 1.5))
			x += 40.0
		InkR.srand(31 + strip_index * 17 + row)
		InkR.poly(pts, 1.2, InkR.INK, 0.055, 0.0)
		y += 118.0
		row += 1
	for i in range(5):
		var xv := float(strip_index) * STRIP_W + 170.0 + float(i) * 235.0
		if xv < x0 - 20.0 or xv > x1 + 20.0:
			continue
		InkR.srand(100 + i + strip_index * 7)
		InkR.poly([
			Vector2(xv, 100.0), Vector2(xv + 8.0, 190.0),
			Vector2(xv - 4.0, 280.0), Vector2(xv + 5.0, 390.0),
		], 1.2, InkR.INK, 0.065, 2.5)


static func _draw_strip_dust(x0: float, x1: float, strip_index: int) -> void:
	var s := 991 + strip_index * 73
	for i in range(18):
		s = int((s * 16807) % 2147483647)
		var rx := float(s - 1) / 2147483646.0
		s = int((s * 16807) % 2147483647)
		var ry := float(s - 1) / 2147483646.0
		s = int((s * 16807) % 2147483647)
		var rr := 1.0 + (float(s - 1) / 2147483646.0) * 2.5
		InkR.fill_circle_color(x0 + 32.0 + rx * (x1 - x0 - 64.0), 84.0 + ry * 440.0, rr, InkR.INK, 0.07)


static func _draw_threshold_strip(data: Dictionary) -> void:
	# One entrance ruin, one lintel, then open country; no colonnade.
	draw_pillar(420.0, 120.0, 64.0, 456.0)
	InkR.line(420.0, 120.0, 1040.0, 92.0, 12.0, InkR.rgba(23, 19, 15, 65), 1.0, 1.0)
	draw_decor({"kind": "gate", "x": 790, "y": 480}, data)
	draw_banner(548.0, 126.0, 70.0, 192.0, 0.30, "I")
	InkR.text(L10N.t("WORLD_INK_REMEMBERS"), 790.0, 70.0, 19.0, InkR.F_DISPLAY, InkR.A_CENTER, InkR.INK, 0.32, 8.0)
	InkR.line(648.0, 83.0, 932.0, 83.0, 1.3, InkR.rgba(23, 19, 15, 52), 1.0, 1.0)
	# Rotated wall calligraphy survived the 0.2 stage but was not ported to the
	# strip decor. It gives the empty threshold wall a hand-painted anchor.
	InkR.save()
	InkR.t_translate(112.0, 544.0)
	InkR.t_rotate_deg(-90.0)
	InkR.text(L10N.t("WORLD_CALLIGRAPHY"), 0.0, 0.0, 44.0, InkR.F_DISPLAY, InkR.A_LEFT,
		InkR.INK, 0.07, 12.0)
	InkR.restore()
	InkR.srand(102)
	InkR.poly([Vector2(1760, 512), Vector2(1770, 244), Vector2(1850, 226), Vector2(1864, 416)], 9.0, InkR.rgba(23, 19, 15, 65), 1.0, 1.0)
	draw_decor({"kind": "tablet", "x": 2420, "y": 512}, data)


static func _draw_archive_strip(data: Dictionary) -> void:
	# Asymmetric storage bays: broad bookcase, hanging scrolls, sunken reading room.
	draw_decor({"kind": "cabinet", "x": 2810, "y": 576}, data)
	draw_banner(3170.0, 40.0, 84.0, 222.0, 0.28, "")
	InkR.text(L10N.t("zone.archive.title"), 3330.0, 100.0, 22.0, InkR.F_DISPLAY, InkR.A_CENTER, InkR.INK, 0.28, 6.0)
	draw_decor({"kind": "cabinet", "x": 3660, "y": 640}, data)
	InkR.srand(418)
	InkR.poly([Vector2(3910, 510), Vector2(3910, 220), Vector2(4050, 110), Vector2(4510, 110), Vector2(4670, 220), Vector2(4670, 410)], 7.0, InkR.rgba(23, 19, 15, 74), 1.0, 1.2)
	draw_decor({"kind": "cabinet", "x": 4140, "y": 640}, data)
	for x in [5150, 5260, 5490]:
		draw_decor({"kind": "tablet", "x": x, "y": 576}, data)
	draw_decor({"kind": "cabinet", "x": 6060, "y": 576}, data)
	draw_decor({"kind": "gate", "x": 6704, "y": 480}, data)


static func _draw_archive_alcove(x: float, y: float, w: float, h: float, seed_id: int) -> void:
	InkR.srand(seed_id)
	# Тёмная деревянная ниша: глубина за книгами, верхняя и нижняя обвязка.
	InkR.rect(x, y, w, h, InkR.rgba(92, 74, 52, 48), InkR.rgba(23, 19, 15, 128), 2.4, 1.0, 0.8)
	InkR.fill_poly([
		Vector2(x + 5.0, y + 6.0), Vector2(x + w - 5.0, y + 6.0),
		Vector2(x + w - 9.0, y + h - 8.0), Vector2(x + 9.0, y + h - 8.0),
	], InkR.rgba(30, 24, 18, 42), 1.0, 0.8)
	InkR.rect(x - 7.0, y - 6.0, w + 14.0, 10.0, InkR.rgba(120, 100, 70, 80), InkR.rgba(23, 19, 15, 120), 1.8)
	InkR.rect(x - 6.0, y + h - 12.0, w + 12.0, 12.0, InkR.rgba(120, 100, 70, 88), InkR.rgba(23, 19, 15, 118), 1.8)
	InkR.line(x + 5.0, y + 8.0, x + 7.0, y + h - 14.0, 1.6, InkR.rgba(23, 19, 15, 90), 1.0, 0.4)
	InkR.line(x + w - 6.0, y + 8.0, x + w - 9.0, y + h - 14.0, 1.6, InkR.rgba(23, 19, 15, 90), 1.0, 0.4)

	for row in range(4):
		var py := y + (float(row) + 1.0) * (h - 14.0) / 4.0
		# Полка — двойная линия с тенью, а не одна тонкая черта.
		InkR.line(x + 5.0, py, x + w - 5.0, py, 3.0, InkR.rgba(23, 19, 15, 118), 1.0, 0.5)
		InkR.line(x + 6.0, py + 2.0, x + w - 6.0, py + 2.0, 1.0, InkR.rgba(240, 228, 204, 44), 0.9, 0.4)
		for book in range(int(w / 20.0) - 1):
			var bx := x + 12.0 + float(book) * 18.5
			if bx + 12.0 > x + w - 8.0:
				break
			var bh := 18.0 + float((seed_id + row * 3 + book * 5) % 14)
			var tall := bh > 25.0
			var tone := (seed_id + row * 7 + book) % 4
			var fill := InkR.rgba(23, 19, 15, 118) if tone == 0 else (
				InkR.rgba(156, 33, 41, 112) if tone == 1 else
				InkR.rgba(84, 65, 44, 96) if tone == 2 else InkR.rgba(240, 228, 204, 118))
			var edge := InkR.rgba(23, 19, 15, 148)
			InkR.fill_poly([
				Vector2(bx, py - bh), Vector2(bx + 11.0, py - bh - (1.5 if tall else 0.0)),
				Vector2(bx + 12.0, py - 1.0), Vector2(bx + 1.0, py - 1.0),
			], fill, 1.0, 0.5)
			InkR.poly([
				Vector2(bx, py - bh), Vector2(bx + 11.0, py - bh - (1.5 if tall else 0.0)),
				Vector2(bx + 12.0, py - 1.0), Vector2(bx + 1.0, py - 1.0),
			], 0.8, edge, 0.8, 0.4, true)
			InkR.line(bx + 3.0, py - bh + 4.0, bx + 8.0, py - bh + 4.0,
				0.8, InkR.rgba(240, 228, 204, 90), 0.8, 0.2)


static func _draw_gallery_strip(data: Dictionary) -> void:
	# Broken memorial wall with three distinct groups, open space between them.
	InkR.srand(661)
	InkR.fill_poly([Vector2(7350, 576), Vector2(7350, 176), Vector2(7540, 132), Vector2(7770, 200), Vector2(7910, 480)], InkR.rgba(110, 119, 119, 28), 1.0, 1.0)
	draw_decor({"kind": "tablet", "x": 7440, "y": 576}, data)
	draw_decor({"kind": "tablet", "x": 8200, "y": 544}, data)
	InkR.poly([Vector2(8530, 448), Vector2(8530, 122), Vector2(8680, 98), Vector2(8710, 352)], 6.0, InkR.rgba(23, 19, 15, 68), 1.0, 1.0)
	draw_decor({"kind": "tablet", "x": 8960, "y": 352}, data)
	InkR.fill_poly([Vector2(9640, 544), Vector2(9710, 284), Vector2(10020, 244), Vector2(10180, 480)], InkR.rgba(110, 119, 119, 35), 1.0, 1.0)
	draw_decor({"kind": "tablet", "x": 9840, "y": 544}, data)
	draw_banner(10570.0, 40.0, 74.0, 196.0, 0.24, "")
	draw_decor({"kind": "tablet", "x": 11040, "y": 480}, data)


static func _draw_sanctum_strip(data: Dictionary) -> void:
	# One ceremonial doorway and one enormous seal, framed only at the arena edges.
	draw_decor({"kind": "pillar", "x": 11340, "y": 576}, data)
	draw_decor({"kind": "gate", "x": 12000, "y": 576}, data)
	draw_banner(11610.0, 56.0, 86.0, 244.0, 0.30, "")
	InkR.srand(701)
	InkR.circle(13350.0, 270.0, 208.0, InkR.rgba(156, 33, 41, 46), InkR.rgba(156, 33, 41, 148), 3.0, 1.0, 1.6, 48)
	# The seal is the arena's one landmark; a dry hatch keeps it from reading
	# as a flat vector disc behind the boss.
	InkR.hatch(InkR.circle_pts(13350.0, 270.0, 196.0, 22), 20.0, 0.10,
		InkR.rgba(156, 33, 41, 255), 1.0)
	InkR.circle(13350.0, 270.0, 172.0, null, InkR.rgba(23, 19, 15, 92), 2.0, 1.0, 1.0, 40)
	InkR.line(13260.0, 270.0, 13440.0, 270.0, 4.0, InkR.rgba(156, 33, 41, 128), 1.0, 1.0)
	InkR.line(13350.0, 180.0, 13350.0, 360.0, 4.0, InkR.rgba(156, 33, 41, 128), 1.0, 1.0)
	draw_banner(13810.0, 56.0, 90.0, 300.0, 0.30, L10N.t("PANEL_SEAL"))


static func draw_name_tablet(x: float, y: float, w: float, h: float, idx: int) -> void:
	InkR.srand(550 + idx)
	InkR.rect(x, y, w, h, InkR.rgba(246, 237, 218, 128), InkR.rgba(23, 19, 15, 72), 1.5, 1.0, 0.8)
	for row in range(5):
		var ly := y + 28.0 + float(row) * 26.0
		InkR.line(x + 18.0, ly, x + w - 18.0, ly, 1.4, InkR.rgba(23, 19, 15, 58), 1.0, 0.5)
		if (idx + row) % 2 == 0:
			InkR.line(x + 14.0, ly - 3.0, x + w - 14.0, ly + 4.0, 2.0, InkR.rgba(156, 33, 41, 95), 1.0, 0.6)


static func draw_pillar(x: float, y: float, w: float, h: float) -> void:
	InkR.srand(int(x + y))
	InkR.rect(x, y, w, h, InkR.rgba(120, 100, 70, 15), InkR.rgba(23, 19, 15, 48), 2.0)
	InkR.rect(x - 8.0, y + h - 26.0, w + 16.0, 26.0, InkR.rgba(120, 100, 70, 22), InkR.rgba(23, 19, 15, 56), 2.0)
	InkR.line(x + 10.0, y + 8.0, x + 10.0, y + h - 30.0, 1.0, InkR.rgba(23, 19, 15, 28), 1.0, 0.0)
	InkR.line(x + w - 12.0, y + 8.0, x + w - 12.0, y + h - 30.0, 1.0, InkR.rgba(23, 19, 15, 28), 1.0, 0.0)
	InkR.poly([
		Vector2(x + w * 0.2, y + 40.0), Vector2(x + w * 0.5, y + 120.0), Vector2(x + w * 0.35, y + 230.0),
	], 1.0, InkR.rgba(23, 19, 15, 34), 1.0, 0.0)


static func draw_gate(cx: float, top: float, bottom: float) -> void:
	var w := 150.0
	var pts: Array = [Vector2(cx - w / 2.0, bottom)]
	for i in range(15):
		var a := PI + float(i) / 14.0 * PI
		pts.append(Vector2(cx + cos(a) * (w / 2.0), top + 75.0 + sin(a) * 75.0))
	pts.append(Vector2(cx + w / 2.0, bottom))
	InkR.srand(41)
	InkR.fill_poly(pts, InkR.rgba(30, 24, 18, 72), 1.0, 0.8)
	InkR.poly(pts, 3.0, InkR.rgba(23, 19, 15, 136), 1.0, 1.15, true)

	for i in range(-2, 3):
		InkR.line(cx + float(i) * 27.0, top + 78.0, cx + float(i) * 27.0, bottom - 8.0, 2.0, InkR.rgba(240, 228, 204, 28), 1.0, 0.0)
	InkR.arc(cx, top + 75.0, w / 2.0 - 6.0, PI, PI * 2.0, 2.0, InkR.rgba(240, 228, 204, 34), 1.0, 0.0)

	chain(cx - 58.0, top + 78.0, bottom - 14.0, 2.0, 0.4)
	chain(cx + 62.0, top + 66.0, bottom - 30.0, -2.0, 0.35)
	InkR.line(cx - 62.0, top + 110.0, cx + 64.0, top + 130.0, 4.0, InkR.rgba(20, 16, 12, 128), 1.0, 0.0)
	InkR.line(cx - 62.0, top + 110.0, cx + 64.0, top + 130.0, 1.5, InkR.rgba(240, 228, 204, 32), 1.0, 0.0)


static func draw_banner(x: float, y: float, w: float, h: float, alpha: float, emblem := "") -> void:
	InkR.line(x - 12, y - 4, x + w + 12, y - 4, 4.0, INK_DARK, minf(alpha + 0.25, 0.8), 0.45)
	InkR.line(x + 7, y - 12, x + 7, y + 9, 3.0, INK_DARK, minf(alpha + 0.18, 0.8), 0.3)
	InkR.line(x + w - 7, y - 12, x + w - 7, y + 9, 3.0, INK_DARK, minf(alpha + 0.18, 0.8), 0.3)
	var pts: Array = Array(banner_polygon(x, y, w, h))
	InkR.srand(int(x))
	InkR.fill_poly(pts, InkR.rgba(156, 33, 41, int(alpha * 255.0)), 1.0, 1.2)
	InkR.poly(pts, 1.5, InkR.rgba(23, 19, 15, 89), 0.7, 1.2, true)
	InkR.circle(x + w / 2.0, y + h * 0.38, w * 0.2, null, InkR.rgba(240, 228, 204, 71), 1.5, 1.0, 0.8)
	InkR.line(x + w / 2.0, y + h * 0.2, x + w / 2.0, y + h * 0.56, 1.0, InkR.rgba(240, 228, 204, 51), 1.0, 0.0)
	InkR.line(x + w / 2.0, y, x + w / 2.0, y - 14.0, 2.0, InkR.rgba(23, 19, 15, 102), 1.0, 0.0)
	if not emblem.is_empty():
		InkR.text(emblem, x + w * 0.5, y + h * 0.44, 28.0, InkR.F_DISPLAY, InkR.A_CENTER,
			InkR.rgba(240, 228, 204, int(clampf(alpha + 0.18, 0.0, 0.55) * 255.0)))


static func chain(x: float, y0: float, y1: float, sway: float, alpha: float) -> void:
	var n := int(floor((y1 - y0) / 11.0))
	var pts: Array = []
	for i in range(n + 1):
		var y := y0 + float(i) * 11.0
		var xx := x + sin(float(i) * 0.35 + y0) * sway
		pts.append(Vector2(xx, y))
	InkR.poly(pts, 1.1, InkR.INK, alpha * 0.4, 0.3)
	for i in range(n + 1):
		var p: Vector2 = pts[i]
		if i % 2 == 0:
			InkR.circle(p.x, p.y, 2.8, null, InkR.INK, 1.1, alpha, 0.3, 7)
		else:
			InkR.line(p.x - 2.4, p.y - 4.0, p.x + 2.4, p.y + 4.0, 1.2, InkR.INK, alpha, 0.2)


static func draw_candle_dynamic(x: float, base_y: float, t: float, s: float) -> void:
	var flick := sin(t * 7.3 + x) * 2.0 + sin(t * 13.1 + x * 0.4) * 1.2
	InkR.radial_glow(x, base_y - 24.0 * s, 52.0 * s, Color(220.0 / 255.0, 150.0 / 255.0, 60.0 / 255.0), 0.18, x - 60.0, base_y - 90.0, 120.0, 100.0)
	InkR.srand(int(x + 5.0))
	InkR.rect(x - 5.0 * s, base_y - 26.0 * s, 10.0 * s, 26.0 * s, InkR.rgba(246, 237, 218, 217), InkR.INK, 1.4, 1.0, 0.6)
	InkR.line(x - 4.0 * s, base_y - 18.0 * s, x - 2.0 * s, base_y - 13.0 * s, 1.2, InkR.rgba(23, 19, 15, 77), 1.0, 0.2)
	InkR.blob(x + flick * 0.3, base_y - 34.0 * s, 4.4 * s, InkR.GOLD, InkR.rgba(23, 19, 15, 166), 1.0, 1.0, 0.8, 10, 0.2)
	InkR.blob(x + flick * 0.4, base_y - 33.0 * s, 2.1 * s, InkR.RED_BRIGHT, null, 2.0, 1.0, 0.5, 10, 0.25, false)
	InkR.line(x - 9.0 * s, base_y, x + 9.0 * s, base_y, 2.0, InkR.rgba(23, 19, 15, 128), 1.0, 0.0)


static func draw_grass_tuft(x: float, y: float, t: float, seed_id: int) -> void:
	InkR.srand(200 + seed_id)
	for j in range(4):
		var lean := sin(t * 0.9 + float(seed_id) * 0.4 + float(j) * 0.6)
		InkR.poly([
			Vector2(x + float(j) * 3.6 - 5.0, y),
			Vector2(x + float(j) * 4.6 - 8.0 + lean * 2.2,
				y - 7.0 - float(j) * 2.2),
		], 1.6 if j < 3 else 1.2, InkR.rgba(23, 19, 15, 150), 1.0, 0.6)


static func draw_surface(rect: Rect2, one_way: bool, bounds: Rect2, solids: Array = []) -> void:
	var tile := float(InkTileset.SIZE)
	var start := (rect.position / tile).round() * tile
	var end := (rect.end / tile).round() * tile
	var sz := end - start
	if sz.x <= 0.0 or sz.y <= 0.0:
		return
	if sz.y >= 96.0 and end.y >= bounds.end.y:
		# The historical gradient is translucent ink on paper, not solid ground.
		# Supply its original paper backing before compositing the unchanged wash.
		InkR.fill_rect_color(start.x, start.y, sz.x, sz.y, PAPER, 1.0)
		InkR.fill_rect_gradient(start.x, start.y, sz.x, sz.y, InkR.tex_floor_grad)
		InkR.line(start.x, start.y, end.x, start.y, 4.5, InkR.INK, 1.0, 0.8)
		InkR.line(start.x + 3.0, start.y + 6.0, end.x - 3.0, start.y + 6.0,
			1.4, InkR.INK, 0.25, 0.5)
		InkR.hatch([start + Vector2(0.0, 8.0), Vector2(end.x, start.y + 8.0),
			end, Vector2(start.x, end.y)], 17.0, 0.08)
		for edge in ground_side_edges(Rect2(start, sz), solids):
			InkR.line(edge[0].x, edge[0].y, edge[1].x, edge[1].y, 2.8, InkR.INK, 0.9, 0.45)
	else:
		platform(start.x, start.y, sz.x, sz.y, one_way)


## Outline only exposed faces, never the hidden seam inside adjacent ground.
static func ground_side_edges(rect: Rect2, solids: Array) -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array] = []
	var tile := float(InkTileset.SIZE)
	for side in [-1, 1]:
		var x := rect.position.x if side == -1 else rect.end.x
		var intervals: Array[Vector2] = [Vector2(rect.position.y, rect.end.y)]
		for spec in solids:
			var other := _rect_of(spec)
			var start := (other.position / tile).round() * tile
			var end := (other.end / tile).round() * tile
			other = Rect2(start, end - start)
			if other == rect:
				continue
			var covers := other.position.x < x - 0.1 and other.end.x >= x - 0.1 if side == -1 else other.position.x <= x + 0.1 and other.end.x > x + 0.1
			if not covers:
				continue
			var remaining: Array[Vector2] = []
			for interval in intervals:
				if other.position.y >= interval.y or other.end.y <= interval.x:
					remaining.append(interval)
					continue
				if other.position.y > interval.x:
					remaining.append(Vector2(interval.x, other.position.y))
				if other.end.y < interval.y:
					remaining.append(Vector2(other.end.y, interval.y))
			intervals = remaining
		for interval in intervals:
			if interval.y > interval.x:
				result.append(PackedVector2Array([Vector2(x, interval.x), Vector2(x, interval.y)]))
	return result


static func platform(x: float, y: float, w: float, h: float, one_way: bool) -> void:
	InkR.srand(int(x + y * 3.0))
	InkR.rect(x, y, w, h,
		Color("#eee2c9") if one_way else Color("#e2d3b2"),
		InkR.INK, 2.4, 1.0, 0.8)
	InkR.line(x + 3.0, y + 2.0, x + w - 3.0, y + 2.0, 1.6, InkR.rgba(250, 244, 228, 166), 1.0, 0.8)
	InkR.hatch([
		Vector2(x + 2.0, y + h - 2.0), Vector2(x + w - 2.0, y + h - 2.0),
		Vector2(x + w - 2.0, y + h + 18.0), Vector2(x + 2.0, y + h + 18.0),
	], 7.0, 0.16)

	if one_way:
		InkR.line(x + 3.0, y + h + 4.0, x + w - 3.0, y + h + 4.0, 1.0, InkR.rgba(23, 19, 15, 64), 1.0, 0.0, [5.0, 7.0])
		chain(x + 22.0, y - 44.0, y, 0.0, 0.42)
		chain(x + w - 26.0, y - 52.0, y, 0.0, 0.36)
	else:
		InkR.line(x + 10.0, y + h + 7.0, x + 8.0, y + h + 20.0, 1.2, InkR.rgba(23, 19, 15, 51), 1.0, 0.4)
		InkR.line(x + w - 12.0, y + h + 7.0, x + w - 10.0, y + h + 20.0, 1.2, InkR.rgba(23, 19, 15, 51), 1.0, 0.4)
		InkR.poly([
			Vector2(x + w * 0.3, y + h), Vector2(x + w * 0.4, y + h + 12.0), Vector2(x + w * 0.52, y + h),
		], 1.0, InkR.rgba(23, 19, 15, 41), 1.0, 0.0)

static func banner_polygon(x: float, y: float, w: float, h: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(x, y), Vector2(x + w, y), Vector2(x + w, y + h * 0.82),
		Vector2(x + w * 0.82, y + h), Vector2(x + w * 0.6, y + h * 0.86),
		Vector2(x + w * 0.42, y + h), Vector2(x + w * 0.22, y + h * 0.88), Vector2(x, y + h * 0.84)])
