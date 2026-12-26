extends Control

## Катсцена-слайдшоу в чернильном стиле 0.2 через InkR: гравюра-вклейка, штриховка,
## живые контуры, бумага и виньетка внутри пластины с сохранением safe-area отступов.

signal finished

const DIR := "res://content/cutscenes"
const LevelDecor := preload("res://scripts/world/level_decor.gd")

const FONT_TITLE := preload("res://assets/fonts/Underdog-Regular.ttf")
const FONT_TEXT := preload("res://assets/fonts/PTSerif-Regular.ttf")
const UIText := preload("res://scripts/ui/ink_ui_text.gd")

const INK := Color("#17130f")
const RED := Color("#9c1f24")
const PAPER := Color("#f1e6d0")
const GRAY := Color(0.09, 0.07, 0.06, 0.55)

var slides: Array = []
var index := 0
var _t := 0.0
var _guard := 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	InkR.init_static()
	visible = false


func play(id: String) -> bool:
	var path := DIR + "/" + id + ".json"
	if not FileAccess.file_exists(path):
		push_error("cutscene: нет файла " + path)
		return false
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("cutscene: плохой JSON " + path)
		return false
	slides = []
	for slide in parsed.get("slides", []):
		var needed := StringName(slide.get("requires_name", ""))
		if needed.is_empty() or PGS.names.has(needed):
			slides.append(slide)
	if slides.is_empty():
		push_error("cutscene: нет слайдов " + path)
		return false
	index = 0
	_t = 0.0
	# Кадр, на котором открыли катсцену, не должен сразу листать слайд.
	_guard = 2
	visible = true
	queue_redraw()
	return true


func close() -> void:
	visible = false
	slides.clear()
	index = 0


func slide_count() -> int:
	return slides.size()


func advance() -> void:
	if not visible:
		return
	index += 1
	_t = 0.0
	if index >= slides.size():
		close()
		finished.emit()
		return
	queue_redraw()


func _physics_process(delta: float) -> void:
	if not visible:
		return
	_t += delta
	if _guard > 0:
		_guard -= 1
		return
	if CTL.confirm() or CTL.pressed("back"):
		advance()
		return
	queue_redraw()


func _draw() -> void:
	var vp := get_viewport_rect().size
	draw_rect(Rect2(-position, vp), PAPER)
	if slides.is_empty():
		return

	InkR.init_static()
	InkR.set_canvas(self)
	InkR.begin_frame(_t)

	var plate_w := minf(980.0, size.x - 160.0)
	var plate_x := (size.x - plate_w) * 0.5
	var plate := Rect2(plate_x, 42.0, plate_w, 368.0)

	# Гравюра-вклейка с бумагой, рамкой и внутренней виньеткой.
	if InkR.tex_paper != null:
		draw_texture_rect(InkR.tex_paper, plate, false)
	else:
		InkR.fill_rect_color(plate.position.x, plate.position.y, plate.size.x, plate.size.y, InkR.PAPER_LIGHT, 1.0)

	var slide: Dictionary = slides[index]
	_draw_art(String(slide.get("art", "")), plate)

	if InkR.tex_vignette != null:
		draw_texture_rect(InkR.tex_vignette, plate, false, Color(1, 1, 1, 0.72))

	InkR.srand(210 + index * 19)
	InkR.rect(plate.position.x, plate.position.y, plate.size.x, plate.size.y, null, INK, 2.2, 1.0, 0.9)
	InkR.rect(plate.position.x + 6.0, plate.position.y + 6.0, plate.size.x - 12.0, plate.size.y - 12.0,
		null, InkR.rgba(23, 19, 15, 58), 1.0, 1.0, 0.5)

	InkR.srand(240 + index)
	InkR.line(140.0, 434.0, size.x - 140.0, 434.0, 2.5, Color(RED, 0.72), 1.0, 1.4)
	var text := L10N.t(String(slide.get("text", "")))
	UIText.paragraph(self, FONT_TITLE, text, Rect2(120.0, 458.0, size.x - 240.0, size.y - 552.0), 36, INK)

	draw_string(FONT_TEXT, Vector2(size.x - 140.0, size.y - 52.0),
		"%d / %d" % [index + 1, slides.size()],
		HORIZONTAL_ALIGNMENT_RIGHT, 90.0, 13, GRAY)


func _draw_art(kind: String, plate: Rect2) -> void:
	var cx := plate.position.x + plate.size.x * 0.5
	var base := plate.end.y - 42.0
	InkR.srand(300 + index * 31)
	match kind:
		"vault", "blank", "names":
			var written := kind == "names"
			var fold := plate.position.y + 52.0
			for side in [-1, 1]:
				var f := float(side)
				var page := [Vector2(cx, fold + 24), Vector2(cx + f * 290, fold),
					Vector2(cx + f * 310, base - 12), Vector2(cx, base - 32)]
				InkR.fill_poly(page, Color("#fbf3de"), 1.0, 0.6, true, INK, 2.4)
				for i in 3:
					InkR.line(cx, base - 28 + i * 4, cx + 310 * f, base - 8 + i * 4, 1.6, INK, 0.7, 0.8)
				if written:
					for row in 7:
						var y := fold + 51 + row * 25
						for word in 3:
							var x := cx + (32 + word * 80) * f
							for stroke in 7:
								var px := x + stroke * 8 * f
								var rise := 3.0 + absf(sin(row * 12 + stroke * 7 + word)) * 10
								InkR.line(px, y, px + 6 * f, y - rise, 2.0, INK, 0.8, 0.7)
								InkR.line(px + 6 * f, y - rise, px + 8 * f, y, 1.3, INK, 0.7, 0.5)
					InkR.line(cx + f * 30, fold + 217, cx + f * 256, fold + 211, 3.0, RED, 0.9, 1.2)
			if kind == "vault":
				var palm := Vector2(cx + 124, fold + 148)
				InkR.blob(palm.x, palm.y, 36, RED, null, 1, 0.76, 1, 15, 0.16, false)
				for i in 5:
					var v := Vector2(-53 + i * 23, -78 + absf(i - 2) * 13)
					InkR.line(palm.x + v.x * 0.55, palm.y - 22, palm.x + v.x, palm.y + v.y, 11, RED, 0.76, 1.5)
				InkR.arc(cx - 145, fold + 119, 53, 0.35, PI + 0.12, 9, RED, 0.8, 1)
				InkR.arc(cx - 135, fold + 110, 53, PI + 0.28, TAU, 9, RED, 0.8, 1)
		"bakery":
			# A lit shop, seven waiting neighbours and a basket of warm loaves.
			InkR.circle(cx + 208, base - 220, 54, RED, INK, 1.8, 0.9, 0.8, 30)
			InkR.line(cx - 405, base, cx + 405, base, 4, INK, 0.9, 1.0)
			InkR.rect(cx - 66, base - 186, 328, 185, PAPER, INK, 3, 1, 0.9)
			InkR.fill_poly([Vector2(cx - 96, base - 184), Vector2(cx + 92, base - 282),
				Vector2(cx + 289, base - 184)], INK, 1, 1.3)
			InkR.rect(cx - 38, base - 111, 63, 109, INK, INK, 2, 1, 0.8)
			InkR.rect(cx + 53, base - 120, 179, 84, Color("#f7d695"), INK, 2, 1, 0.9)
			for i in 8:
				var x := cx - 74 + 43 * i
				InkR.fill_poly([Vector2(x, base - 174), Vector2(x + 43, base - 174),
					Vector2(x + 48, base - 132), Vector2(x - 1, base - 132)], RED if i % 2 == 0 else PAPER, 1, 0.5, true, INK, 1.5)
			for i in 3:
				var x := cx + 88 + 54 * i
				InkR.blob(x, base - 58, 18, Color("#bd7840"), INK, 1.6, 1, 0.6, 12, 0.1)
				for j in 3:
					InkR.line(x - 10 + j * 7, base - 61, x - 6 + j * 7, base - 70, 2, PAPER, 1, 0.4)
				InkR.line(x, base - 81, x + sin(_t * 2 + i) * 5, base - 106, 2, PAPER, 0.9, 1)
			for i in 7:
				var x := cx - 358 + 46 * i
				var y := base - 62 - (i * 13) % 33
				InkR.blob(x, y, 11, INK, null, 1, 1, 0.5, 10, 0.1, false)
				InkR.fill_poly([Vector2(x - 9, y + 10), Vector2(x + 10, y + 10),
					Vector2(x + 18, base), Vector2(x - 16, base)], INK, 1, 0.8)
				InkR.line(x - 11, y + 14, x + 12, y + 17, 3, RED, 1, 0.4)
		"city":
			_draw_town(plate)
		"ink":
			# Волны чернильного прилива и поднимающаяся тварь с красными глазами.
			for k in range(5):
				var pts: Array = []
				var wx := plate.position.x + 18.0
				var y0 := plate.position.y + 170.0 + float(k) * 36.0
				while wx <= plate.end.x - 18.0:
					pts.append(Vector2(wx, y0 + sin(wx * 0.015 + float(k) + _t * (1.2 + float(k) * 0.2)) * 16.0))
					wx += 26.0
				pts.append(Vector2(plate.end.x - 18.0, plate.end.y - 12.0))
				pts.append(Vector2(plate.position.x + 18.0, plate.end.y - 12.0))
				InkR.srand(350 + k)
				InkR.fill_poly(pts, InkR.rgba(23, 19, 15, 42 + k * 38), 1.0, 1.2)
				InkR.poly(pts.slice(0, pts.size() - 2), 2.2 + float(k) * 0.4, INK, 0.35 + float(k) * 0.12, 1.0)

			var mx := cx - 120.0
			var my := plate.position.y + 178.0
			InkR.srand(370)
			InkR.blob(mx, my, 68.0, InkR.rgba(20, 16, 12, 236), INK, 2.4, 1.0, 1.4, 14, 0.18)
			InkR.blob(mx + 42.0, my - 30.0, 32.0, InkR.rgba(20, 16, 12, 236), INK, 2.0, 1.0, 1.2, 10, 0.16)
			InkR.blob(mx - 36.0, my - 26.0, 24.0, InkR.rgba(20, 16, 12, 236), INK, 2.0, 1.0, 1.2, 10, 0.16)
			InkR.blob(mx + 14.0, my + 24.0, 6.5, InkR.RED_BRIGHT, null, 1.0, 0.95, 0.3, 8, 0.12, false)
			InkR.blob(mx - 10.0, my + 22.0, 5.0, InkR.RED_BRIGHT, null, 1.0, 0.95, 0.3, 8, 0.12, false)
			# Перечёркивающие мазки справа.
			for j in range(4):
				var sy := plate.position.y + 92.0 + float(j) * 44.0
				InkR.line(cx + 40.0, sy, cx + 290.0, sy + 8.0, 2.0, INK, 0.35, 1.0)
				InkR.line(cx + 30.0, sy + 6.0, cx + 300.0, sy - 6.0, 4.0, RED, 0.72, 1.6)

		"blade":
			# Чистый лист с печатью и перерезающий его чернильный клинок.
			var page := Rect2(cx - 170.0, plate.position.y + 62.0, 340.0, 242.0)
			InkR.srand(410)
			InkR.rect(page.position.x + 6.0, page.position.y + 7.0, page.size.x, page.size.y, InkR.rgba(23, 19, 15, 44), null, 0.0, 1.0, 0.4, false)
			InkR.rect(page.position.x, page.position.y, page.size.x, page.size.y, InkR.rgba(247, 239, 221, 240), INK, 2.0, 1.0, 0.9)
			for i in range(6):
				var ly := page.position.y + 42.0 + float(i) * 30.0
				InkR.line(page.position.x + 32.0, ly, page.end.x - 36.0, ly - 2.0, 1.6, InkR.rgba(23, 19, 15, 42), 1.0, 0.6)
			InkR.circle(page.end.x - 42.0, page.end.y - 38.0, 14.0, null, RED, 1.8, 0.75, 0.9, 12)
			InkR.text(L10N.t("PANEL_SEAL"), page.end.x - 42.0, page.end.y - 33.0, 14.0, InkR.F_DISPLAY, InkR.A_CENTER, RED, 0.75)
			# Клинок и широкая дуга разреза.
			var p0 := Vector2(cx - 250.0, base + 12.0)
			var p1 := Vector2(cx + 240.0, plate.position.y + 52.0)
			InkR.taper_arc(cx + 10.0, plate.position.y + 210.0, 160.0, -2.5, -0.55, 18.0, 4.0, InkR.rgba(156, 33, 41, 180), 0.9, 1.2)
			InkR.line(p0.x, p0.y, p1.x, p1.y, 10.0, INK, 0.95, 1.1)
			InkR.line(p0.x + 12.0, p0.y - 8.0, p1.x - 16.0, p1.y + 8.0, 3.0, RED, 0.85, 0.8)

		"hall":
			# Колонны, свод, лестница и печать Первого Взмаха.
			LevelDecor.draw_pillar(cx - 260.0, plate.position.y + 34.0, 44.0, base - plate.position.y - 34.0)
			LevelDecor.draw_pillar(cx + 216.0, plate.position.y + 34.0, 44.0, base - plate.position.y - 34.0)
			InkR.arc(cx, plate.position.y + 184.0, 238.0, PI, TAU, 10.0, InkR.rgba(23, 19, 15, 200), 1.0, 1.4, 24)
			var seal_pts := InkR.circle_pts(cx, plate.position.y + 168.0, 52.0, 20)
			InkR.fill_poly(seal_pts, InkR.rgba(156, 33, 41, 210), 1.0, 1.2)
			InkR.hatch(seal_pts, 8.0, 0.16, INK)
			UIText.engrave(seal_pts, 6.0, INK, 0.4)
			InkR.circle(cx, plate.position.y + 168.0, 62.0, null, InkR.rgba(156, 33, 41, 90), 2.0, 1.0, 1.2, 22)
			InkR.line(cx - 32.0, plate.position.y + 168.0, cx + 32.0, plate.position.y + 168.0, 3.0, InkR.CREAM, 0.85, 0.6)
			InkR.line(cx, plate.position.y + 136.0, cx, plate.position.y + 200.0, 3.0, InkR.CREAM, 0.85, 0.6)
			for step_i in range(4):
				var sw := 320.0 + float(step_i) * 60.0
				var sy := base - float(3 - step_i) * 14.0
				InkR.rect(cx - sw * 0.5, sy, sw, 14.0, InkR.rgba(23, 19, 15, 110 + step_i * 22), INK, 1.4, 1.0, 0.7)
			InkR.line(plate.position.x + 36.0, base + 14.0, plate.end.x - 36.0, base + 14.0, 2.4, INK, 0.8, 1.0)

		"pen":
			_draw_town(plate)
			var nib := Vector2(cx+12, plate.position.y+226+sin(_t*2)*4)
			draw_set_transform(nib, sin(_t*1.3)*0.024, Vector2.ONE*0.68)
			draw_texture_rect(preload("res://assets/illustrations/quill.svg"),Rect2(-10,-300,415,311),false)
			draw_set_transform_matrix(Transform2D.IDENTITY)
			var drop := fmod(_t, 2.0)
			var impact := Vector2(nib.x,plate.position.y+302)
			if drop < 1:
				draw_circle(nib.lerp(impact,pow(drop,6))+Vector2.DOWN*4,3+drop*4,RED,true,-1,true)
			else:
				draw_set_transform(impact,0,Vector2(1,0.28))
				draw_arc(Vector2.ZERO, 7+55*(drop-1),0,TAU,36,Color(RED,2-drop),6,true)
				draw_set_transform_matrix(Transform2D.IDENTITY)
		_:
			InkR.blob(cx, plate.position.y + 180.0, 82.0, InkR.rgba(23, 19, 15, 185), INK, 2.2)
			InkR.blob(cx - 24.0, plate.position.y + 158.0, 18.0, RED, null)

func _draw_town(plate: Rect2) -> void:
	draw_texture_rect(preload("res://assets/illustrations/town.svg"), plate.grow(-8), false)
	for i in 5:
		var wing := sin(_t*5+i)*3
		var bird := plate.position+Vector2(110+i*27+sin(_t*0.4)*67,62+abs(i-2)*12+wing)
		draw_polyline(PackedVector2Array([bird+Vector2(-7,-3-wing),bird,bird+Vector2(7,-3-wing)]),INK,2,true)
