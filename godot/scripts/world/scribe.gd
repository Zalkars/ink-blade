class_name Scribe
extends Node2D

## Старый Переписчик: ждёт игрока в Архиве, отдаёт кисть.
## Пока только вид и лёгкое дыхание; разговор запускает триггер уровня.

const INK := Color("#17130f")
const RED := Color("#9c1f24")
const PAPER := Color("#f1e6d0")

var _t := 0.0


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	var sway := sin(_t * 1.1) * 1.2
	var breath := sin(_t * 1.7) * 0.8
	InkR.init_static()
	InkR.set_canvas(self)
	InkR.begin_frame(_t)
	InkR.save()
	InkR.t_translate(sway, 0.0)

	# Мягкая тень: Переписчик стоит на полу, а не парит над ним.
	InkR.ellipse_shadow(0.0, -1.0, 24.0, 5.0, 0.22)

	# Ряса с неровным подолом и складками, а не плоский чёрный клин.
	var robe := [
		Vector2(-20.0, 0.0), Vector2(-18.0, -22.0), Vector2(-16.0, -45.0),
		Vector2(-14.0, -58.0 + breath), Vector2(14.0, -58.0 + breath),
		Vector2(16.0, -44.0), Vector2(18.0, -21.0), Vector2(20.0, 0.0),
		Vector2(12.0, -2.0), Vector2(5.0, 0.0), Vector2(-4.0, -2.0), Vector2(-12.0, 1.0),
	]
	InkR.srand(733)
	InkR.fill_poly(robe, INK, 1.0, 0.7)
	InkR.poly(robe, 1.6, InkR.rgba(23, 19, 15, 220), 1.0, 0.7, true)
	# Складки: два холодных штриха и один тёплый блик по краю.
	InkR.line(-8.0, -52.0, -11.0, -8.0, 1.4, InkR.rgba(240, 228, 204, 30), 1.0, 0.5)
	InkR.line(7.0, -50.0, 10.0, -10.0, 1.2, InkR.rgba(240, 228, 204, 22), 1.0, 0.5)
	InkR.line(14.0, -38.0, 17.0, -5.0, 2.2, InkR.rgba(156, 33, 41, 90), 1.0, 0.4)

	# Капюшон: два слоя и узкая тень внутри, чтобы силуэт не был кружком.
	InkR.blob(0.0, -64.0 + breath, 13.0, INK, InkR.rgba(23, 19, 15, 230), 1.1, 1.0, 0.42, 12, 0.1)
	InkR.blob(1.5, -65.0 + breath, 8.5, InkR.rgba(28, 23, 18, 255), null, 1.0, 0.95, 0.25, 10, 0.1, false)
	InkR.line(-6.0, -72.0 + breath, -10.0, -60.0 + breath, 1.0, InkR.rgba(240, 228, 204, 42), 1.0, 0.4)
	# Один красный глаз и бледная кисть лица под капюшоном.
	InkR.line(2.4, -65.0 + breath, 7.0, -65.6 + breath, 1.6, RED, 0.95, 0.15)
	InkR.blob(5.8, -65.0 + breath, 1.5, RED, null, 1.0, 0.95, 0.2, 8, 0.08, false)
	InkR.line(-2.0, -55.0 + breath, 3.0, -55.6 + breath, 1.1, InkR.rgba(240, 228, 204, 55), 1.0, 0.3)

	# Рукав и кисть с чернильной кистью.
	InkR.line(12.0, -42.0 + breath, 28.0, -22.0, 7.0, INK, 0.9, 0.6)
	InkR.line(12.0, -42.0 + breath, 28.0, -22.0, 4.6, InkR.rgba(35, 29, 23, 255), 1.0, 0.6)
	InkR.blob(29.0, -21.0, 2.4, InkR.rgba(20, 16, 12, 255), null, 1.0, 0.95, 0.25, 8, 0.1, false)
	InkR.line(30.0, -20.0, 40.0, -7.0, 3.2, InkR.rgba(23, 19, 15, 230), 1.0, 0.4)
	InkR.line(39.0, -8.0, 42.0, -4.0, 3.4, RED, 0.95, 0.3)
	InkR.blob(43.0, -3.0, 2.0, RED, InkR.rgba(23, 19, 15, 160), 0.8, 0.9, 0.3, 8, 0.1)

	# Лист на полу: бумага, две строки и загнутый угол.
	InkR.rect(-46.0, -5.0, 21.0, 14.0, InkR.rgba(241, 230, 208, 236), INK, 1.2, 1.0, 0.5)
	InkR.line(-42.0, -1.0, -29.0, -1.0, 1.0, InkR.rgba(23, 19, 15, 70), 0.9, 0.2)
	InkR.line(-42.0, 2.0, -33.0, 2.0, 1.0, InkR.rgba(23, 19, 15, 55), 0.9, 0.2)
	InkR.line(-25.0, -5.0, -30.0, -1.0, 1.0, InkR.rgba(23, 19, 15, 80), 0.8, 0.2)

	InkR.restore()
	InkR.set_canvas(null)
