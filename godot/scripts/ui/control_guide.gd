extends Control

## A paused introduction on the real world; highlighted controls are never copies.
signal dismissed
const TITLE := preload("res://assets/fonts/Underdog-Regular.ttf")
const BOLD := preload("res://assets/fonts/PTSerif-Bold.ttf")
const TEXT := preload("res://assets/fonts/PTSerif-Regular.ttf")
const INK := Color("#17130f")
const RED := Color("#9c1f24")
const PAPER := Color("#f1e6d0")
const ACTIONS := ["move", "jump", "attack", "parry", "dash", "heal", "swap", "pause"]
var flow: Node
var step := 0
var _guard := 0.0
var _button: Button
var _skip: Button
var _touch_id := -1
var _touch_start := Vector2.ZERO
var _touch_target := ""
var _card := Rect2()
var _layout_inputs_seen: Array = []
var _time := 0.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_button = _make_button()
	_button.pressed.connect(advance)
	_skip = _make_button()
	_skip.pressed.connect(dismiss)
	resized.connect(_layout)
	_layout()
	visible = false

func _make_button() -> Button:
	var button := Button.new()
	button.add_theme_font_override("font", BOLD)
	button.add_theme_font_size_override("font_size", 19)
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		var style := StyleBoxFlat.new()
		style.bg_color = RED if state in ["hover", "pressed", "hover_pressed"] else PAPER
		style.draw_center = state != "focus"
		style.border_color = RED if state == "focus" else INK
		style.set_border_width_all(2)
		style.set_corner_radius_all(0)
		style.shadow_color = Color(INK, 0.14)
		style.shadow_size = 2
		style.shadow_offset = Vector2(2, 2)
		button.add_theme_stylebox_override(state, style)
	button.add_theme_color_override("font_color", INK)
	button.add_theme_color_override("font_hover_color", PAPER)
	button.add_theme_color_override("font_pressed_color", PAPER)
	button.add_theme_color_override("font_focus_color", INK)
	button.add_theme_color_override("font_disabled_color", Color(INK, 0.5))
	button.add_theme_color_override("font_hover_pressed_color", PAPER)
	button.set_meta("rest_style", button.get_theme_stylebox("normal"))
	add_child(button)
	return button

func open() -> void:
	_consume_navigation()
	_touch_id = -1
	step = 0
	_guard = 0.3
	visible = true
	_layout()
	_touch_feedback()
	_button.grab_focus()
	queue_redraw()

func advance() -> void:
	if not visible or _guard > 0.0:
		return
	if step == ACTIONS.size() - 1:
		dismiss()
		return
	_consume_navigation()
	_touch_id = -1
	step += 1
	_touch_feedback()
	_guard = 0.18
	_layout()

func dismiss() -> void:
	if not visible or _guard > 0.0:
		return
	_consume_navigation()
	_touch_id = -1
	visible = false
	_touch_feedback()
	dismissed.emit()

func _physics_process(delta: float) -> void:
	if not visible:
		return
	_time += delta
	_guard = maxf(0.0, _guard - delta)
	_button.disabled = _guard > 0.0
	_skip.disabled = _guard > 0.0
	if _layout_inputs() != _layout_inputs_seen:
		_layout()
	if _guard <= 0.0:
		if CTL.back():
			dismiss()
		elif CTL.confirm():
			if _skip.has_focus():
				dismiss()
			else:
				advance()
	queue_redraw()

func binding(action: String) -> String:
	if action == "parry":
		return binding("attack")
	if CTL.device == "touch":
		return {"move": "↔", "jump": "A", "attack": "X", "dash": "B", "heal": "Y", "swap": "⇄", "pause": "Ⅱ"}.get(action, "")
	if action == "move":
		return CTL.label_pad("left") if CTL.device == "gamepad" else CTL.label_move()
	return CTL.label_pad(action) if CTL.device == "gamepad" else CTL.label_key(action)

func _is_touch() -> bool:
	return CTL.touch_enabled and CTL.device != "gamepad"

func _phone_layout() -> bool:
	return CTL.touch_enabled or OS.has_feature("mobile")

func _touch_feedback() -> void:
	# These taps are owned by the guide, so the GUI Button itself never sees
	# their down event. Reflect that genuine held pointer without toggling it.
	for item in [["next", _button], ["skip", _skip]]:
		var button: Button = item[1]
		var held: bool = _touch_id >= 0 and _touch_target == item[0]
		button.add_theme_stylebox_override("normal", button.get_theme_stylebox("pressed") if held else button.get_meta("rest_style"))
		button.add_theme_color_override("font_color", PAPER if held else INK)
		button.add_theme_color_override("font_focus_color", PAPER if held else INK)

## Viewport coordinates, refreshed to follow custom layout, safe area and resize.
func target_center() -> Vector2:
	if flow != null and _is_touch():
		var mobile = flow.mobile_controls
		var action: String = ACTIONS[step]
		var button: String = "attack" if action == "parry" else action
		var point: Vector2 = mobile.home_center() if action == "move" else mobile.buttons()[button]
		return mobile.get_global_transform_with_canvas() * point
	if flow != null and is_instance_valid(flow.player):
		return flow.player.get_global_transform_with_canvas().origin
	return Vector2(size.x * 0.5, size.y * 0.75)

func target_radius() -> float:
	if not _is_touch() or flow == null:
		return 44.0
	var action: String = "attack" if ACTIONS[step] == "parry" else ACTIONS[step]
	return flow.mobile_controls.element_radius(action) + 12.0

func _draw() -> void:
	InkR.init_static()
	InkR.set_canvas(self)
	InkR.begin_frame(_time)
	# The guide card uses the same rough double frame and corner ticks as the pause panel.
	InkR.srand(701)
	InkR.save()
	InkR.alpha_push(0.32)
	InkR.fill_rect_color(_card.position.x + 7.0, _card.position.y + 8.0, _card.size.x, _card.size.y, INK, 1.0)
	InkR.restore()
	InkR.rect(_card.position.x, _card.position.y, _card.size.x, _card.size.y,
		InkR.rgba(246, 237, 218, 250), INK, 2.4, 1.0, 1.1)
	InkR.rect(_card.position.x + 6.0, _card.position.y + 6.0, _card.size.x - 12.0, _card.size.y - 12.0,
		null, InkR.rgba(23, 19, 15, 46), 1.0, 1.0, 0.7)
	var m := 12.0
	for c in [
		[_card.position.x + m, _card.position.y + m, 1.0, 1.0],
		[_card.end.x - m, _card.position.y + m, -1.0, 1.0],
		[_card.position.x + m, _card.end.y - m, 1.0, -1.0],
		[_card.end.x - m, _card.end.y - m, -1.0, -1.0],
	]:
		InkR.line(c[0], c[1], c[0] + 12.0 * c[2], c[1], 1.4, InkR.rgba(23, 19, 15, 92), 1.0, 0.8)
		InkR.line(c[0], c[1], c[0], c[1] + 12.0 * c[3], 1.4, InkR.rgba(23, 19, 15, 92), 1.0, 0.8)
	InkR.line(_card.position.x + 28.0, _card.position.y + 64.0, _card.end.x - 28.0, _card.position.y + 64.0,
		2.0, InkR.rgba(156, 33, 41, 155), 1.0, 1.0)
	InkR.rect(_card.position.x + 1.0, _card.position.y + 16.0, 4.0, 44.0,
		RED, null, 0.0, 1.0, 0.5, false)
	draw_string(TITLE, _card.position + Vector2(22, 36), L10N.t("guide.title"), HORIZONTAL_ALIGNMENT_LEFT, _card.size.x - 136, 25, INK)
	draw_string(TEXT, Vector2(_card.end.x - 100, _card.position.y + 35), L10N.t("guide.progress", [step + 1, ACTIONS.size()]), HORIZONTAL_ALIGNMENT_RIGHT, 78, 17, RED)
	var action: String = ACTIONS[step]
	var text := L10N.t("guide.touch." + action) if _is_touch() else L10N.t("guide.step." + action, [binding(action)])
	if _is_touch() and action == "move" and CTL.touch_style == "dpad":
		text = L10N.t("guide.touch.move_dpad")
	var paragraph := TextParagraph.new()
	paragraph.width = _card.size.x - 44
	paragraph.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
	var font_size := 25 if _phone_layout() else 22
	paragraph.add_string(text, TEXT, font_size)
	while paragraph.get_size().y > _card.size.y - (172 if _phone_layout() else 134) and font_size > 21:
		font_size -= 1
		paragraph.clear()
		paragraph.add_string(text, TEXT, font_size)
	paragraph.draw(get_canvas_item(), _card.position + Vector2(22, 61), INK)
	var point := get_global_transform_with_canvas().affine_inverse() * target_center()
	var radius := target_radius()
	var pulse := sin(_time * 3.0) * 2.0
	draw_arc(point, radius + pulse, 0, TAU, 72, Color(PAPER, 0.92), 6.0, true)
	draw_arc(point, radius + pulse, 0, TAU, 72, RED, 2.5, true)
	var start := _card.get_center()
	var direction := (point - start).normalized()
	var sx := absf((_card.size.x * 0.5 + 8) / direction.x) if absf(direction.x) > 0.001 else INF
	var sy := absf((_card.size.y * 0.5 + 8) / direction.y) if absf(direction.y) > 0.001 else INF
	start += direction * minf(sx, sy)
	var end := point - direction * (radius + 8)
	if start.distance_to(point) > radius + 18:
		draw_line(start, end, Color(PAPER, 0.95), 5, true)
		draw_line(start, end, RED, 2, true)
		var side := direction.orthogonal()
		draw_polyline(PackedVector2Array([end - direction * 13 + side * 6, end, end - direction * 13 - side * 6]), RED, 3, true)

func _consume_navigation() -> void:
	for action in ["jump", "attack", "dash", "heal", "swap", "pause", "back", "up", "down"]:
		CTL.consume(action)
	CTL.clear_touch()

func _layout_inputs() -> Array:
	var inputs := [size, step, visible, _phone_layout(), _is_touch(), L10N.lang]
	if _is_touch():
		inputs.append_array([target_center(), target_radius()])
	return inputs

func _layout() -> void:
	if _button == null:
		return
	var phone := _phone_layout()
	var width := minf(920 if phone else 740, size.x - 48)
	var height := minf(300 if phone else 220, size.y - 48)
	var left := (size.x - width) * 0.5
	var top := clampf(size.y * 0.12 if phone else size.y * 0.16, 24, 118)
	# Move only the card if a saved control layout puts the target beneath it.
	if visible and _is_touch():
		var point := get_global_transform_with_canvas().affine_inverse() * target_center()
		if Rect2(left, top, width, height).grow(target_radius()).has_point(point):
			top = size.y - height - 24 if point.y < size.y * 0.5 else 24.0
	_card = Rect2(left, top, width, height)
	var button_height := 78.0 if phone else 46.0
	var button_width := (width - 60) * 0.5 if phone else 204.0
	_button.position = Vector2(_card.end.x - 22 - button_width, _card.end.y - button_height - 18)
	_button.size = Vector2(button_width, button_height)
	_skip.position = Vector2(_card.position.x + 22, _card.end.y - button_height - 18)
	_skip.size = Vector2(button_width if phone else 180.0, button_height)
	for button in [_button, _skip]:
		button.add_theme_font_size_override("font_size", 26 if phone else 19)
	_button.text = L10N.t("guide.play" if step == ACTIONS.size() - 1 else "guide.next")
	_skip.text = L10N.t("guide.skip")
	_layout_inputs_seen = _layout_inputs()
	queue_redraw()

func _hit_target(point: Vector2) -> String:
	for item in [["next", _button], ["skip", _skip]]:
		var local: Vector2 = item[1].get_global_transform_with_canvas().affine_inverse() * point
		if Rect2(Vector2.ZERO, item[1].size).has_point(local):
			return item[0]
	if _is_touch() and point.distance_to(target_center()) <= target_radius():
		return "action"
	return ""

func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventScreenTouch:
		if CTL.touch_enabled:
			CTL.device = "touch"
		if event.pressed:
			if _guard <= 0.0 and _touch_id == -1 and not event.canceled:
				_touch_id = event.index
				_touch_start = event.position
				_touch_target = _hit_target(event.position)
				_touch_feedback()
		elif event.index == _touch_id:
			var activate: bool = not event.canceled and not _touch_target.is_empty() and _hit_target(event.position) == _touch_target and event.position.distance_to(_touch_start) <= 24.0
			var action := _touch_target
			_touch_id = -1
			_touch_feedback()
			if activate:
				if action == "skip":
					dismiss()
				else:
					advance()
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		if event.index == _touch_id and (event.position.distance_to(_touch_start) > 24.0 or _hit_target(event.position) != _touch_target):
			_touch_target = ""
			_touch_feedback()
		get_viewport().set_input_as_handled()
