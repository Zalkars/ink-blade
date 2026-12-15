class_name INKCtl
extends Node

signal bindings_changed

## Полный порт Core/Input.cs — клавиатура + геймпад + тач.
## update(dt) вызывается ОДИН раз за кадр (как в оригинале), чтобы
## все подшаги симуляции внутри кадра видели одинаковые edges.

const ACTIONS := [
	"left", "right", "up", "down",
	"jump", "attack", "dash", "heal", "swap", "interact",
	"pause", "back", "restart", "help", "hitboxes", "mute",
	"fullscreen", "screenshot",
]

# Действия, доступные для переназначения (в порядке экрана настроек).
const BINDABLE := [
	"left", "right", "up", "down",
	"jump", "attack", "dash", "heal", "swap", "interact",
	"pause", "back", "restart", "help", "hitboxes", "mute",
	"fullscreen", "screenshot",
]

# Значения по умолчанию. KEYBOARD — Godot-коды клавиш (как в Input.cs),
# PAD — слоты XInput (0=A, 1=B, 2=X, 3=Y, 4=LB, 5=RB, 6=LT, 7=RT,
# 8=BACK, 9=START, 10=LS, 11=RS, 12..15=D-pad).
const DEFAULT_KEYBOARD := {
	"left": [KEY_A, KEY_LEFT],
	"right": [KEY_D, KEY_RIGHT],
	"up": [KEY_W, KEY_UP],
	"down": [KEY_S, KEY_DOWN],
	"jump": [KEY_SPACE, KEY_Z],
	"attack": [KEY_J, KEY_X, -1],
	"dash": [KEY_K, KEY_C, KEY_SHIFT, -2],
	"heal": [KEY_L, KEY_V],
	"swap": [KEY_Q, KEY_TAB],
	"interact": [KEY_E],
	"pause": [KEY_ESCAPE],
	"back": [KEY_ESCAPE],
	"restart": [KEY_R],
	"help": [KEY_F1],
	"hitboxes": [KEY_F2, KEY_F],
	"mute": [KEY_M],
	"fullscreen": [KEY_F11],
	"screenshot": [KEY_F12],
}

const DEFAULT_PAD := {
	"jump": [0],
	"attack": [2, 5],
	"dash": [1, 4],
	"heal": [3],
	"swap": [7],
	"interact": [11],
	"pause": [9],
	"back": [1],
	"restart": [8],
}

# Слот B всегда остаётся кнопкой «назад» в меню (как Esc на клавиатуре).
const PAD_BACK_SLOT := 1
# Слот START — пауза/назад по умолчанию; им же отменяется захват клавиши.
const PAD_START_SLOT := 9

const PAD_LABELS := [
	"A", "B", "X", "Y", "LB", "RB", "LT", "RT",
	"BACK", "START", "LS", "RS", "↑", "↓", "←", "→",
]

# XInput-индекс -> Godot JoyButton / ось триггера
const PAD_BUTTON_JOY := [0, 1, 2, 3, 9, 10, -1, -2, 4, 6, 7, 8, 11, 12, 13, 14]
# -1 = левый триггер (ось 4), -2 = правый триггер (ось 5)

const DEADZONE := 0.32
const NO_BINDINGS: Array = []

var _mouse_buttons := {}
var _event_keys := {}
var _key_edges := {}
var mouse_gameplay_enabled := true
var pad_movement := "both"
var pad_deadzone := 0.32
var touch_style := "floating"
var touch_opacity := 0.8
# Удобства по образцу мобильной Dead Cells (все включены по умолчанию).
var swipe_dash := true
var slide_buttons := true
var touch_haptics := true
## Устаревшая настройка 0.5: авто-повтор удара убран в 0.6.4.
## Поле оставлено, чтобы старые settings.cfg открывались без ошибок.
var hold_attack := true
# Направление рывка, заданное свайпом; живёт ровно один кадр симуляции.
var dash_hint := 0.0
var _pending_dash_hint := 0.0
# Normalized centers and individual scales, relative to the safe viewport.
var touch_layout := {}
var touch_layout_legacy := false

var device := "keyboard"
var disabled := false
var vibration_enabled := true
# Тач-ввод разрешён только в Android-сборке: на ПК его нет вообще.
var touch_enabled := false
var pad_connected := false
var pad_id := ""
var pad_buttons: Array = []
var pad_axes := [0.0, 0.0]
## Перечисление джойстиков аллоцирует массив, а меняется оно редко:
## проверяем раз в полсекунды, а не на каждом физическом тике.
var _pad_joy := -1
var _pad_scan := 0.0
var move_x := 0.0
var move_y := 0.0

# Текущие назначения (заполняются reset_bindings и загружаются из settings.cfg).
var keyboard := {}
var pad_map := {}

var state := {}
var prev := {}
var edge := {}
var _repeat := {}
var _prev_enter := false
var _edge_enter := false

# тач-управление (наполняется из game.gd)
var touch_down := {}
var _touch_refs := {}
var _touch_edges := {}

# плавающий тач-стик (аналоговый)
var stick_on := false
var stick_x := 0.0
var stick_y := 0.0


func _ready() -> void:
	# Releases and menu keys must still arrive while the world is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in ACTIONS:
		state[a] = false
		prev[a] = false
		edge[a] = false
		_repeat[a] = -1.0
	pad_buttons = []
	for i in range(16):
		pad_buttons.append(false)
	reset_bindings()
	load_controls()


## Сбрасывает назначения клавиш и кнопок к значениям по умолчанию.
func reset_bindings() -> void:
	keyboard.clear()
	pad_map.clear()
	for a in ACTIONS:
		keyboard[a] = DEFAULT_KEYBOARD.get(a, []).duplicate()
		pad_map[a] = DEFAULT_PAD.get(a, []).duplicate()
	bindings_changed.emit()


## Клавиша-компенсация для действия, у которого забрали последнюю клавишу.
## Esc не отдаём никогда (она всегда «назад»), уже занятые клавиши — тоже.
func _spare_key(target: String, old: Array, taken: int) -> Array:
	for k in old:
		var c := int(k)
		if c != KEY_ESCAPE and c != taken and not _key_used(c, target):
			return [c]
	for k in DEFAULT_KEYBOARD.get(target, []):
		var c := int(k)
		if c != KEY_ESCAPE and c != taken and not _key_used(c, target):
			return [c]
	return []


func _key_used(code: int, except: String) -> bool:
	for a in keyboard.keys():
		if a == except:
			continue
		var arr: Array = keyboard[a]
		if arr.has(code):
			return true
	return false


## Назначает клавишу действию. Код забирается у других действий, чтобы одна
## клавиша не срабатывала дважды; если у них это была единственная клавиша,
## они получают свободную клавишу (сначала старую клавишу изменяемого действия).
## Esc зарезервирована за паузой и «назад» (выход из любого экрана) и не
## отдаётся другим действиям. Возвращает false, если назначить нельзя.
func set_key(action: String, code: int) -> bool:
	if not keyboard.has(action) or code == 0 or code < -9:
		return false
	if code == KEY_ESCAPE and not (action in ["pause", "back"]):
		return false
	var before := keyboard.duplicate(true)
	var old: Array = keyboard[action].duplicate()
	for a in keyboard.keys():
		if a == action:
			continue
		# Esc и так закреплена за паузой и «назад» — не отбираем.
		if code == KEY_ESCAPE and a in ["pause", "back"]:
			continue
		var arr: Array = keyboard[a]
		if not arr.has(code):
			continue
		var rest := arr.filter(func(k): return int(k) != code)
		keyboard[a] = _spare_key(a, old, code) if rest.is_empty() else rest
		if keyboard[a].is_empty():
			keyboard = before
			return false
	var next: Array = [code]
	# Esc навсегда остаётся клавишей паузы/назад, даже если их переназначили.
	if action in ["pause", "back"] and code != KEY_ESCAPE:
		next.append(KEY_ESCAPE)
	keyboard[action] = next
	bindings_changed.emit()
	return true


## Назначает кнопку геймпада (слот XInput) действию.
func set_pad(action: String, slot: int) -> bool:
	if not pad_map.has(action) or slot < 0 or slot >= 12:
		return false
	# Движение на геймпаде всегда стик / D-pad.
	if action in ["left", "right", "up", "down"]:
		return false
	var old: Array = pad_map[action].duplicate()
	for a in pad_map.keys():
		if a == action:
			continue
		# B закреплена за «назад»: даже если её назначают другому действию,
		# из меню всегда можно выйти.
		if a == "back" and slot == PAD_BACK_SLOT:
			continue
		var arr: Array = pad_map[a]
		if not arr.has(slot):
			continue
		var rest := arr.filter(func(s): return int(s) != slot)
		pad_map[a] = [old[0]] if (rest.is_empty() and not old.is_empty()) else rest
	var next: Array = [slot]
	if action == "back" and slot != PAD_BACK_SLOT:
		next.append(PAD_BACK_SLOT)
	pad_map[action] = next
	bindings_changed.emit()
	return true


## JoyButton -> слот XInput (или -1, если кнопка не поддерживается).
func slot_of_joy(button: int) -> int:
	return PAD_BUTTON_JOY.find(button)


func key_label(code: int) -> String:
	if code < 0:
		return L10N.t("controls.mouse") + " " + str(-code)
	match code:
		KEY_LEFT: return "←"
		KEY_RIGHT: return "→"
		KEY_UP: return "↑"
		KEY_DOWN: return "↓"
		KEY_SPACE: return L10N.t("KEY_SPACE")
		KEY_ESCAPE: return "ESC"
		KEY_ENTER, KEY_KP_ENTER: return "ENTER"
		KEY_BACKSPACE: return "BACKSPACE"
		KEY_TAB: return "TAB"
		KEY_SHIFT: return "SHIFT"
		KEY_CTRL: return "CTRL"
		KEY_ALT: return "ALT"
	var s := OS.get_keycode_string(code)
	return s.to_upper() if s != "" else "?"


func pad_label(slot: int) -> String:
	if slot >= 0 and slot < PAD_LABELS.size():
		return PAD_LABELS[slot]
	return "—"


## Первая (основная) клавиша действия — для подсказок в интерфейсе.
func first_key_label(a: String) -> String:
	var arr: Array = keyboard.get(a, [])
	if arr.is_empty():
		return "—"
	return key_label(int(arr[0]))


## Первая (основная) кнопка геймпада действия — для подсказок.
func first_pad_label(a: String) -> String:
	var arr: Array = pad_map.get(a, [])
	if arr.is_empty():
		return "—"
	return pad_label(int(arr[0]))


## Подпись клавиатурного назначения действия (все клавиши через «/»).
func label_key(a: String) -> String:
	if a == "attack_up":
		a = "up"
	var arr: Array = keyboard.get(a, [])
	if arr.is_empty():
		return "—"
	var parts := PackedStringArray()
	for k in arr:
		parts.append(key_label(int(k)))
	return " / ".join(parts)


## Подпись движения: клавиши влево/вправо вперемешку, как в памятке.
func label_move() -> String:
	var l: Array = keyboard.get("left", [])
	var r: Array = keyboard.get("right", [])
	var parts := PackedStringArray()
	for i in range(maxi(l.size(), r.size())):
		if i < l.size():
			parts.append(key_label(int(l[i])))
		if i < r.size():
			parts.append(key_label(int(r[i])))
	return " / ".join(parts) if not parts.is_empty() else "—"


## Подпись геймпад-назначения действия.
func label_pad(a: String) -> String:
	if a == "attack_up":
		a = "up"
	if a in ["left", "right", "up", "down"]:
		return L10N.t("controls." + pad_movement)
	var arr: Array = pad_map.get(a, [])
	if arr.is_empty():
		return "—"
	var parts := PackedStringArray()
	for s in arr:
		parts.append(pad_label(int(s)))
	return " / ".join(parts)


func touch_enter(a: String) -> void:
	_touch_refs[a] = int(_touch_refs.get(a, 0)) + 1
	touch_down[a] = true


func touch_exit(a: String) -> void:
	var c := int(_touch_refs.get(a, 0)) - 1
	_touch_refs[a] = maxi(0, c)
	if c <= 0:
		touch_down[a] = false
		touch_down.erase(a)


func touch_tap(a: String) -> void:
	_touch_edges[a] = true


## Рывок свайпом: направление берётся из жеста, а не из стика.
func touch_dash(dir: float) -> void:
	_pending_dash_hint = signf(dir)
	touch_tap("dash")


## Короткий тактильный отклик сенсорной кнопки.
func haptic(ms := 12) -> void:
	if vibration_enabled and touch_haptics:
		Input.vibrate_handheld(ms)


## Восемь секторов направления (как у стика Dead Cells): горизонталь занимает
## ±30°, поэтому бег с лёгким наклоном пальца не превращается в удар вверх
## или спрыгивание. Внутри секторов ввод цифровой — бег сразу на полной скорости.
static func sector(v: Vector2, deadzone: float) -> Vector2:
	if v.length() < deadzone:
		return Vector2.ZERO
	var angle := rad_to_deg(atan2(absf(v.y), absf(v.x)))
	if angle < 30.0:
		return Vector2(signf(v.x), 0.0)
	if angle < 60.0:
		return Vector2(signf(v.x), signf(v.y))
	return Vector2(0.0, signf(v.y))


func stick_start() -> void:
	stick_on = true
	stick_x = 0.0
	stick_y = 0.0


func stick_move(x: float, y: float) -> void:
	stick_x = clampf(x, -1.0, 1.0)
	stick_y = clampf(y, -1.0, 1.0)


func stick_end() -> void:
	stick_on = false
	stick_x = 0.0
	stick_y = 0.0


func down(a: String) -> bool:
	return state.get(a, false)


func pressed(a: String) -> bool:
	return edge.get(a, false)


## The screen opened by an action must not handle that same action again.
func consume(a: String) -> void:
	edge[a] = false


func axis_x() -> float:
	return move_x


func axis_y() -> float:
	return move_y


func confirm() -> bool:
	return pressed("jump") or pressed("attack") or _edge_enter


## Выход назад в меню: Esc / START (пауза) или отдельная кнопка «назад» (B).
func back() -> bool:
	return pressed("pause") or pressed("back")


func rumble(strong: float, weak: float, ms: int) -> void:
	if not vibration_enabled:
		return
	var s := clampf(strong, 0.0, 1.0)
	var w := clampf(weak, 0.0, 1.0)
	var dur := float(ms) / 1000.0
	# Godot: (device, weak_magnitude, strong_magnitude, duration)
	Input.start_joy_vibration(0, w, s, dur)
	Input.vibrate_handheld(ms)


func snapshot() -> Dictionary:
	return {
		"connected": pad_connected,
		"id": pad_id,
		"buttons": pad_buttons.duplicate(),
		"axes": pad_axes.duplicate(),
	}


func label_of(a: String) -> String:
	if a == "attack_up":
		return label_of("up")
	if device == "touch":
		var touch := {
			"left": L10N.t("KEY_STICK"), "right": L10N.t("KEY_STICK"), "up": L10N.t("KEY_STICK"), "down": L10N.t("KEY_STICK"),
			"jump": L10N.t("mobile.jump"), "attack": L10N.t("mobile.attack"), "dash": L10N.t("mobile.dash"), "swap": L10N.t("mobile.swap"), "heal": L10N.t("mobile.heal"),
			"pause": "Ⅱ", "restart": "—", "help": "—", "hitboxes": "—", "mute": "—",
			"fullscreen": "—", "screenshot": "—",
		}
		return touch.get(a, a)
	if device == "gamepad":
		return label_pad(a)
	return label_key(a)


func _update_pad(dt: float) -> void:
	_pad_scan -= dt
	if _pad_scan <= 0.0:
		_pad_scan = 0.5
		var pads := Input.get_connected_joypads()
		if pads.is_empty():
			_pad_joy = -1
			if pad_connected:
				pad_connected = false
				pad_id = ""
				pad_buttons = []
				for i in range(16):
					pad_buttons.append(false)
				pad_axes = [0.0, 0.0]
		else:
			pad_connected = true
			pad_id = L10N.t("PAD_NAME")
			# Берём реальный ID первого подключённого устройства, а не 0:
			# на Windows геймпад может прийти не нулевым, особенно если
			# в системе есть виртуальный контроллер или старый геймпад.
			_pad_joy = int(pads[0])
	if _pad_joy < 0:
		return
	var joy := _pad_joy
	var reused := []
	for i in range(16):
		reused.append(false)
	var used := false
	for i in range(16):
		var code: int = PAD_BUTTON_JOY[i]
		var v := false
		if code >= 0:
			v = Input.is_joy_button_pressed(joy, code)
		elif code == -1:
			v = Input.get_joy_axis(joy, JOY_AXIS_TRIGGER_LEFT) > 0.4
		elif code == -2:
			v = Input.get_joy_axis(joy, JOY_AXIS_TRIGGER_RIGHT) > 0.4
		reused[i] = v
		if v:
			used = true
	pad_buttons = reused
	var ax_x := Input.get_joy_axis(joy, JOY_AXIS_LEFT_X)
	var ax_y := Input.get_joy_axis(joy, JOY_AXIS_LEFT_Y)
	pad_axes = [ax_x, ax_y]
	if absf(ax_x) > 0.45 or absf(ax_y) > 0.45:
		used = true
	if used:
		device = "gamepad"


## Нажата ли клавиша: проверяем и логический, и физический код, чтобы
## назначения работали в любой раскладке.
func _key_down(code: int) -> bool:
	if code < 0:
		return mouse_gameplay_enabled and bool(_mouse_buttons.get(-code, false))
	return bool(_event_keys.get(code, false)) or Input.is_key_pressed(code) or Input.is_physical_key_pressed(code)


func _key_axis(neg: String, pos: String) -> float:
	var v := 0.0
	for k in keyboard.get(pos, NO_BINDINGS):
		if _key_down(int(k)):
			v += 1.0
			break
	for k in keyboard.get(neg, NO_BINDINGS):
		if _key_down(int(k)):
			v -= 1.0
			break
	return v


func update(dt: float) -> void:
	_update_pad(dt)
	dash_hint = _pending_dash_hint
	_pending_dash_hint = 0.0

	var enter_down: bool = _key_down(KEY_ENTER) or _key_down(KEY_KP_ENTER)
	_edge_enter = enter_down and not _prev_enter or _key_edges.has(KEY_ENTER) or _key_edges.has(KEY_KP_ENTER)
	_prev_enter = enter_down

	var kx: float = _key_axis("left", "right")
	var ky: float = _key_axis("up", "down")

	# Радиальная мёртвая зона и секторы: дрейф стика не двигает героя,
	# а диагональ даёт и бег, и направление удара.
	var pad_dir := sector(Vector2(pad_axes[0], pad_axes[1]), pad_deadzone)
	var sx: float = pad_dir.x
	var sy: float = pad_dir.y

	var dpad_x: float = (1.0 if pad_buttons[15] else 0.0) - (1.0 if pad_buttons[14] else 0.0)
	var dpad_y: float = (1.0 if pad_buttons[13] else 0.0) - (1.0 if pad_buttons[12] else 0.0)

	if pad_movement == "dpad":
		sx = 0.0
		sy = 0.0
	elif pad_movement == "stick":
		dpad_x = 0.0
		dpad_y = 0.0

	# тач-зоны (двоичные) + плавающий стик (аналоговый)
	var tpx: float = (1.0 if touch_down.get("right", false) else 0.0) \
		- (1.0 if touch_down.get("left", false) else 0.0)
	var tpy: float = (1.0 if touch_down.get("down", false) else 0.0) \
		- (1.0 if touch_down.get("up", false) else 0.0)
	var stx: float = stick_x if stick_on else 0.0
	var sty: float = stick_y if stick_on else 0.0

	var mx: float = kx
	if absf(sx) > absf(mx):
		mx = sx
	if dpad_x != 0.0:
		mx = dpad_x
	if tpx != 0.0:
		mx = tpx
	elif stick_on and absf(stx) >= 0.12:
		mx = stx
	move_x = clampf(mx, -1.0, 1.0)

	if ky != 0.0:
		move_y = clampf(ky, -1.0, 1.0)
	elif dpad_y != 0.0:
		move_y = dpad_y
	elif absf(sy) > 0.55:
		move_y = signf(sy)
	elif tpy != 0.0:
		move_y = tpy
	elif stick_on and absf(sty) > 0.3:
		move_y = sty
	else:
		move_y = 0.0

	for a in ACTIONS:
		var d: bool = false
		var keys: Array = keyboard.get(a, NO_BINDINGS)
		for k in keys:
			if _key_down(int(k)):
				d = true
				break
		if not d:
			for bi in pad_map.get(a, NO_BINDINGS):
				if pad_buttons[int(bi)]:
					d = true
					break
		if not d and touch_down.get(a, false):
			d = true

		if a == "left":
			d = d or dpad_x < 0.0 or sx < -0.5 or tpx < 0.0 or (stick_on and stx < -0.35)
		elif a == "right":
			d = d or dpad_x > 0.0 or sx > 0.5 or tpx > 0.0 or (stick_on and stx > 0.35)
		elif a == "up":
			d = d or dpad_y < 0.0 or sy < -0.55 or tpy < 0.0 or (stick_on and sty < -0.6)
		elif a == "down":
			d = d or dpad_y > 0.0 or sy > 0.55 or tpy > 0.0 or (stick_on and sty > 0.6)

		prev[a] = state[a]
		state[a] = d
		edge[a] = d and not prev[a] or bool(_touch_edges.get(a, false))
		for key in keys:
			if _key_edges.has(int(key)):
				edge[a] = true

	# Удержание атаки готовит тяжёлый удар; авто-повтора больше нет.

	for a in ["up", "down"]:
		if edge[a]:
			_repeat[a] = -0.38
		elif state[a]:
			_repeat[a] += dt
			if _repeat[a] >= 0.11:
				_repeat[a] = 0.0
				edge[a] = true
		else:
			_repeat[a] = -1.0

	_touch_edges.clear()
	_key_edges.clear()


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		# Godot marks touch-emulated mouse events with a negative device ID.
		# Track genuine buttons separately: polling Input merges both sources.
		if event.device >= 0:
			_mouse_buttons[event.button_index] = event.pressed
			if event.pressed:
				device = "keyboard"
				SND.unlock()
	elif event is InputEventKey:
		# Retain short press/release pairs between physics ticks. Both codes
		# keep bindings usable with Russian and English keyboard layouts.
		for code in [event.keycode, event.physical_keycode]:
			if code == 0:
				continue
			if event.pressed:
				_event_keys[code] = true
				if not event.echo:
					_key_edges[code] = true
			else:
				_event_keys.erase(code)
		if event.pressed and not event.echo:
			device = "keyboard"
			SND.unlock()
	elif event is InputEventJoypadButton and event.pressed:
		device = "gamepad"
		SND.unlock()
	elif event is InputEventScreenTouch and event.pressed:
		# Тач — только в Android-сборке (game.gd выставляет флаг).
		if not touch_enabled:
			return
		device = "touch"
		SND.unlock()


## Сброс при паузе, сворачивании и смене экрана: отпускание может не прийти.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		_event_keys.clear()
		_key_edges.clear()
		for action in ACTIONS:
			state[action] = false
			prev[action] = false
			edge[action] = false
		_prev_enter = false
		_edge_enter = false
		clear_touch()


func clear_touch() -> void:
	_mouse_buttons.clear()
	for a in _touch_refs:
		state[a] = false
		prev[a] = false
		edge[a] = false
	touch_down.clear()
	_touch_refs.clear()
	_touch_edges.clear()
	dash_hint = 0.0
	_pending_dash_hint = 0.0
	stick_end()
	move_x = 0.0
	move_y = 0.0


## Read only validated values. Preserve other settings sections on write.
func load_controls() -> void:
	var cfg := ConfigFile.new()
	if cfg.load("user://settings.cfg") != OK:
		return
	for action in ACTIONS:
		var keys = cfg.get_value("bindings", "key_" + action, keyboard[action])
		if keys is Array:
			var valid := []
			for code in keys:
				if (code is int or code is float) and (int(code) > 0 or int(code) in [-1, -2, -3, -8, -9]):
					if int(code) != KEY_ESCAPE or action in ["pause", "back"]:
						valid.append(int(code))
			if not valid.is_empty() or (action == "interact" and keys.is_empty()):
				keyboard[action] = valid
		var slots = cfg.get_value("bindings", "pad_" + action, pad_map[action])
		if slots is Array:
			var valid := []
			for slot in slots:
				if (slot is int or slot is float) and int(slot) >= 0 and int(slot) < 16:
					valid.append(int(slot))
			pad_map[action] = valid
	for action in ["pause", "back"]:
		if not keyboard[action].has(KEY_ESCAPE):
			keyboard[action].append(KEY_ESCAPE)
	if not pad_map.back.has(PAD_BACK_SLOT):
		pad_map.back.append(PAD_BACK_SLOT)
	if not cfg.has_section_key("bindings", "key_interact"):
		keyboard.interact = []
		for code in [KEY_E, KEY_G, KEY_T, KEY_Y, KEY_U, KEY_I, KEY_O, KEY_P, KEY_H]:
			if not _key_used(code, "interact"):
				keyboard.interact = [code]
				break
	if not cfg.has_section_key("bindings", "pad_interact"):
		pad_map.interact = []
		for slot in [11, 10, 6]:
			if not pad_map.values().any(func(slots): return slots.has(slot)):
				pad_map.interact = [slot]
				break
	pad_movement = str(cfg.get_value("controls", "pad_movement", "both"))
	if pad_movement not in ["both", "stick", "dpad"]:
		pad_movement = "both"
	pad_deadzone = clampf(float(cfg.get_value("controls", "deadzone", 0.32)), 0.1, 0.6)
	touch_style = str(cfg.get_value("controls", "touch_style", "floating"))
	if touch_style not in ["floating", "stick", "dpad"]:
		touch_style = "floating"
	touch_opacity = clampf(float(cfg.get_value("controls", "opacity", 0.8)), 0.25, 1.0)
	swipe_dash = bool(cfg.get_value("controls", "swipe_dash", true))
	slide_buttons = bool(cfg.get_value("controls", "slide_buttons", true))
	touch_haptics = bool(cfg.get_value("controls", "touch_haptics", true))
	hold_attack = bool(cfg.get_value("controls", "hold_attack", true))
	var layout = cfg.get_value("controls", "layout", {})
	touch_layout.clear()
	if layout is Dictionary:
		for action in ["move", "jump", "attack", "dash", "swap", "heal", "pause"]:
			var entry = layout.get(action, {})
			if entry is Dictionary and entry.get("center") is Vector2:
				var center: Vector2 = entry.center
				if is_finite(center.x) and is_finite(center.y):
					touch_layout[action] = {"center": center.clamp(Vector2.ZERO, Vector2.ONE), "scale": clampf(float(entry.get("scale", 1.0)), 0.65, 1.5)}
	touch_layout_legacy = not touch_layout.is_empty() and bool(cfg.get_value("controls", "layout_legacy", true))


func save_controls() -> Error:
	bindings_changed.emit()
	var cfg := ConfigFile.new()
	cfg.load("user://settings.cfg")
	for action in ACTIONS:
		cfg.set_value("bindings", "key_" + action, keyboard[action])
		cfg.set_value("bindings", "pad_" + action, pad_map[action])
	cfg.set_value("controls", "pad_movement", pad_movement)
	cfg.set_value("controls", "deadzone", pad_deadzone)
	cfg.set_value("controls", "touch_style", touch_style)
	cfg.set_value("controls", "opacity", touch_opacity)
	cfg.set_value("controls", "swipe_dash", swipe_dash)
	cfg.set_value("controls", "slide_buttons", slide_buttons)
	cfg.set_value("controls", "touch_haptics", touch_haptics)
	cfg.set_value("controls", "hold_attack", hold_attack)
	cfg.set_value("controls", "layout", touch_layout)
	cfg.set_value("controls", "layout_legacy", touch_layout_legacy)
	return cfg.save("user://settings.cfg")
