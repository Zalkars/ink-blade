extends RefCounted
## Один вид строк меню для титула, паузы и модальных окон на ПК и на телефоне:
## бумажная плашка, красная рамка и полоска слева у выбранного пункта.

const FONT_BOLD := preload("res://assets/fonts/PTSerif-Bold.ttf")

const INK := Color("#17130f")
const RED := Color("#9c1f24")
const PAPER := Color("#f1e6d0")

## Пункты, которые открывают вложенный список. Справа у них знак «›».
const SUBMENU := ["play", "slots", "settings", "debug"]


## Наибольший размер шрифта, при котором подпись укладывается в ширину.
static func fit_size(label: String, width: float, start: int, floor_size: int) -> int:
	var size := start
	while size > floor_size and FONT_BOLD.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > width:
		size -= 1
	return size


## Подсказка управления для клавиатуры и геймпада. На сенсорном экране её нет.
static func hint_text() -> String:
	if CTL.touch_enabled:
		return ""
	if CTL.device == "gamepad":
		return L10N.t("ui.menu.hint", ["D-pad", CTL.label_pad("jump"), CTL.label_pad("back")])
	return L10N.t("ui.menu.hint", ["↑ ↓", CTL.key_label(KEY_ENTER), CTL.label_key("back")])


## Плашка пункта. Холст уже выставлен через InkR.set_canvas.
static func draw_frame(rect: Rect2, selected: bool, idle: Color, seed_id: int) -> void:
	InkR.srand(500 + seed_id)
	if selected:
		InkR.rect(rect.position.x, rect.position.y, rect.size.x, rect.size.y,
			Color(PAPER, 0.92), Color(RED, 0.75), 2.0, 1.0, 0.9)
		InkR.rect(rect.position.x + 1.0, rect.position.y + 2.0, 4.0, rect.size.y - 4.0,
			RED, null, 0.0, 1.0, 0.5, false)
	else:
		InkR.rect(rect.position.x, rect.position.y, rect.size.x, rect.size.y,
			idle, null, 0.0, 1.0, 0.6, false)


## Подпись пункта и знак подменю. Подпись оставляет место справа под «›».
static func draw_label(canvas: CanvasItem, rect: Rect2, label: String, selected: bool, size: int, submenu: bool) -> void:
	var baseline := rect.position.y + (rect.size.y + FONT_BOLD.get_ascent(size) - FONT_BOLD.get_descent(size)) * 0.5
	canvas.draw_string(FONT_BOLD, Vector2(rect.position.x + 26.0, baseline), label,
		HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 60.0, size, RED if selected else INK)
	if submenu:
		canvas.draw_string(FONT_BOLD, Vector2(rect.end.x - 30.0, baseline), "›",
			HORIZONTAL_ALIGNMENT_RIGHT, 18.0, 22, Color(RED if selected else INK, 0.9 if selected else 0.5))
