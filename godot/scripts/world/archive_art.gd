extends RefCounted

const WINDOWS := preload("res://assets/archive/windows.svg")
const STACKS := preload("res://assets/archive/stacks.svg")
const RAYS := preload("res://assets/archive/rays.svg")
const SHELF := preload("res://assets/archive/shelf.svg")
const PENNANT := preload("res://assets/archive/pennant.svg")
const PULLEY := preload("res://assets/archive/pulley.svg")
const BOOK := preload("res://assets/archive/book.svg")
const FLOOR := preload("res://assets/archive/floor.svg")
const EDGE := Color("#321b16")
const THREAD := Color("#b33723")


static func backdrop(cv: CanvasItem, area: Rect2, focus: float, tint: Color) -> void:
	var w := area.size.y * 2.0
	for layer in [WINDOWS, STACKS, RAYS]:
		var speed := 0.33 if layer == STACKS else 0.12
		var shift := w * 0.20 if layer == RAYS else 0.0
		var x := area.position.x - fposmod(area.position.x - focus + w * 0.5 + (focus - 3200.0) * speed - shift, w)
		while x < area.end.x:
			var dest := Rect2(x, area.position.y, w, area.size.y)
			if layer == RAYS:
				dest.size.x *= 0.75
			var clip := dest.intersection(area)
			if clip.has_area():
				var ratio: Vector2 = layer.get_size() / dest.size
				cv.draw_texture_rect_region(layer, clip, Rect2((clip.position - dest.position) * ratio, clip.size * ratio), tint)
			x += w


static func shelf(cv: CanvasItem, r: Rect2) -> void:
	var src := SHELF.get_size()
	src.y = minf(src.y, src.x * r.size.y / r.size.x)
	cv.draw_texture_rect_region(SHELF, r, Rect2(Vector2.ZERO, src), Color(1, 0.94, 0.84, 0.79))


static func suspension(cv: CanvasItem, r: Rect2) -> void:
	if r.size.x < 128 or r.position.y < 180 or int(r.position.x / 32.0) % 3 != 0:
		return
	var hub := Vector2(r.get_center().x, r.position.y - 143)
	for end in [hub * Vector2.RIGHT, r.position + Vector2(18, -5), Vector2(r.end.x - 18, r.position.y - 5)]:
		cv.draw_line(hub, end, EDGE, 3.8, true)
		cv.draw_line(hub, end, THREAD, 2, true)
		cv.draw_circle(end, 5.5, EDGE)
		cv.draw_circle(end, 3.5, Color("#f7b752"))
		cv.draw_circle(end, 2, EDGE)
	cv.draw_texture_rect(PULLEY, Rect2(hub - Vector2(31, 34), Vector2(62, 65)), false)


static func book(cv: CanvasItem, r: Rect2) -> void:
	var h := minf(40.0, r.size.y)
	var left := minf(38, r.size.x * 0.36)
	var right := minf(10, r.size.x * 0.13)
	var dx := [0.0, left, r.size.x - right, r.size.x]
	var sx := [0, 76, 492, 512]
	for i in 3:
		cv.draw_texture_rect_region(BOOK, Rect2(r.position.x + dx[i], r.position.y, dx[i+1] - dx[i], h),
			Rect2(sx[i], 0, sx[i+1] - sx[i], 80))
	if r.size.x >= 56:
		var p := r.position + Vector2(r.size.x * 0.74, h - 5)
		var flag := PackedVector2Array([p, p + Vector2(15, 0), p + Vector2(15, 23), p + Vector2(7, 16), p + Vector2(0, 23), p])
		cv.draw_colored_polygon(flag, THREAD)
		cv.draw_polyline(flag, EDGE, 2.2, true)


static func ground(cv: CanvasItem, r: Rect2) -> void:
	var tile := FLOOR.get_size() * 0.5
	var y := r.position.y
	while y < r.end.y:
		var x := r.position.x
		while x < r.end.x:
			var u := fposmod(x, tile.x)
			var part := Vector2(minf(tile.x - u, r.end.x - x), minf(tile.y, r.end.y - y))
			cv.draw_texture_rect_region(FLOOR, Rect2(Vector2(x,y), part), Rect2(Vector2(u * 2, 0), part * 2))
			x += part.x
		y += tile.y
	cv.draw_line(r.position, Vector2(r.end.x, r.position.y), EDGE, 4.5)
	cv.draw_line(Vector2(r.position.x, r.end.y), r.end, EDGE, 3)
