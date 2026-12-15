extends Node

## Контракт меню: подписи переведены и помещаются в кнопки, выход по умолчанию
## остаётся в игре, переключатели работают, подсказки соответствуют устройству,
## а вкладка настроек совпадает с устройством.

const Menu := preload("res://scripts/ui/ink_menu.gd")
const FONT_BOLD := preload("res://assets/fonts/PTSerif-Bold.ttf")

var flow
var checks := 0
var failures := 0

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print(("OK " if ok else "FAIL ") + label)

func frames(count := 3) -> void:
	for i in count:
		await get_tree().physics_frame

## Подпись укладывается в ширину и не опускается до минимального размера шрифта.
func fits(label: String, width: float, start: int, floor_size: int) -> bool:
	var size := Menu.fit_size(label, width, start, floor_size)
	return size > floor_size and FONT_BOLD.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x <= width

## Все пункты переведены и написаны заглавными буквами (ключ не остался вместо текста).
func all_caps(labels: Array) -> bool:
	for value in labels:
		var label := str(value)
		if label.is_empty() or label.begins_with("ui.") or label != label.to_upper():
			return false
	return true

func rows_fit(overlay) -> bool:
	var width: float = overlay.item_rect(0).size.x - 60.0
	for label in overlay.labels:
		if not fits(label, width, 20, 16):
			return false
	return true

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var original_lang := L10N.lang
	var original_touch := CTL.touch_enabled
	var original_device := CTL.device
	var was_muted := SND.muted
	SaveGame.erase_slot(SaveGame.AUTOSAVE)
	CTL.touch_enabled = false
	CTL.device = "keyboard"
	flow = preload("res://scenes/flow/game_flow.tscn").instantiate()
	add_child(flow)
	await frames()
	var title = flow.title_screen
	var settings = flow.settings
	var overlay = flow.overlay

	var missing: Dictionary = L10N.audit()
	check(missing.is_empty(), "every language has every base key %s" % str(missing))

	title.input_guard = 0.0
	title.reset_menu()
	check(str(title.actions) == str(["play", "slots", "settings", "quit"]), "title root offers play, saves, settings, quit")
	title.activate(title.actions.find("play"))
	check(str(title.actions) == str(["normal", "custom", "guide", "back"]), "play submenu offers new game, custom maps, tutorial, back")
	title.handle_back()

	for code in ["ru", "en"]:
		L10N.set_lang(code)
		title.input_guard = 0.0
		title.reset_menu()
		check(all_caps(title.items), "%s title rows are translated and capitalised" % code)
		title.activate(title.actions.find("play"))
		var play_fits := true
		for label in title.items:
			play_fits = play_fits and fits(label, title.item_rect(0).size.x - 60.0, 27, 14)
		check(all_caps(title.items) and play_fits, "%s play submenu rows are translated and fit" % code)
		title.handle_back()

		overlay.open(overlay.Mode.PAUSE)
		check(all_caps(overlay.labels) and rows_fit(overlay), "%s pause rows are translated and fit" % code)
		overlay.request_restart()
		check(all_caps(overlay.labels) and rows_fit(overlay), "%s restart confirmation rows are translated and fit" % code)
		overlay.close()
		overlay.open(overlay.Mode.DEAD)
		check(all_caps(overlay.labels), "%s death rows are translated" % code)
		overlay.open(overlay.Mode.CLEARED)
		check(all_caps(overlay.labels), "%s cleared rows are translated" % code)
		overlay.close()
		check(all_caps([L10N.t("ui.chapter.next"), L10N.t("editor.return"), L10N.t("editor.route_leave")]), "%s chapter and editor rows are capitalised" % code)
	flow.hud.debug_on = true
	overlay.open(overlay.Mode.PAUSE)
	check(overlay.labels.has(L10N.t("ui.pause.debug")) and all_caps(overlay.labels), "developer row in pause is capitalised when the debug HUD is on")
	flow.hud.debug_on = false
	overlay.close()
	L10N.set_lang(original_lang)

	CTL.touch_enabled = true
	CTL.device = "touch"
	for code in ["ru", "en"]:
		L10N.set_lang(code)
		title.input_guard = 0.0
		title.reset_menu()
		title.activate(title.actions.find("play"))
		var phone_title := true
		for i in title.items.size():
			phone_title = phone_title and fits(title.items[i], title.item_rect(i).size.x - 60.0, 32, 22)
		check(phone_title, "%s phone play rows fit at phone type sizes" % code)
		title.handle_back()
		overlay.open(overlay.Mode.PAUSE)
		var phone_pause := true
		for i in overlay.labels.size():
			phone_pause = phone_pause and fits(overlay.labels[i], overlay.item_rect(i).size.x - 60.0, 28, 22)
		check(phone_pause, "%s phone pause rows fit at phone type sizes" % code)
		overlay.close()
	L10N.set_lang(original_lang)
	CTL.touch_enabled = false
	CTL.device = "keyboard"

	title.input_guard = 0.0
	title.reset_menu()
	title.activate(title.actions.find("quit"))
	check(title._confirm_quit and title._quit_choice == 0, "quit asks first and defaults to staying in the game")
	var quit_texts: Array[String] = title._quit_texts()
	check(quit_texts[0] != L10N.t("ui.new_game.warning"), "quit copy is its own text, not the new game warning")
	var quit_fits := true
	for i in 2:
		quit_fits = quit_fits and fits(quit_texts[i + 1], title._quit_choice_rect(i).size.x - 24.0, 22, 16)
	check(quit_fits, "quit buttons fit their labels")
	title._confirm_quit = false
	title.reset_menu()

	CTL.device = "keyboard"
	settings._device_page_seen = -1
	settings.open()
	settings.pages.current_tab = 3
	await frames()
	var general: Node = settings.pages.get_child(3)
	var toggles: Array = general.find_children("*", "Button", true, false).filter(func(b): return b.button_group != null)
	var paired := toggles.size() >= 8
	for b in toggles:
		paired = paired and b.button_group.get_pressed_button() != null
	check(paired, "general toggles are on/off pairs with one choice pressed")
	var headings: Array = []
	for node in general.find_children("*", "Label", true, false):
		headings.append(node.text)
	var sections := true
	for key in ["section_difficulty", "section_sound", "section_feedback", "section_language"]:
		sections = sections and headings.has(settings.trc(key))
	check(sections, "general page has its four section headings")
	# The first pair is the sound switch: OFF mutes and ON unmutes.
	toggles[1].button_pressed = true
	check(SND.muted, "sound OFF mutes the game")
	toggles[0].button_pressed = true
	check(not SND.muted, "sound ON unmutes the game")
	settings.go_back()

	CTL.touch_enabled = false
	CTL.device = "keyboard"
	check(Menu.hint_text().contains(CTL.key_label(KEY_ENTER)) and Menu.hint_text().contains(CTL.label_key("back")), "keyboard hint names the Enter and back keys")
	CTL.device = "gamepad"
	check(Menu.hint_text().contains("D-pad"), "gamepad hint names the D-pad")
	CTL.device = "keyboard"
	CTL.touch_enabled = true
	check(Menu.hint_text() == "", "touch screens show no key hint")

	CTL.device = "touch"
	settings._device_page_seen = -1
	settings.open()
	check(settings.pages.current_tab == 2, "touch device opens the touch settings page")
	settings.go_back()
	CTL.touch_enabled = false
	CTL.device = "gamepad"
	settings._device_page_seen = -1
	settings.open()
	check(settings.pages.current_tab == 1, "gamepad opens the controller page")
	settings.pages.current_tab = 3
	settings.go_back()
	settings.open()
	check(settings.pages.current_tab == 3, "reopening on the same device keeps the last page")
	settings.go_back()
	CTL.device = "keyboard"
	settings._device_page_seen = -1
	settings.open()
	check(settings.pages.current_tab == 0, "keyboard opens the keyboard page")
	settings.go_back()

	CTL.touch_enabled = original_touch
	CTL.device = original_device
	SND.set_muted(was_muted)
	flow.save_preferences()
	print("MENU_CONTRACT_RESULT=%s (%d checks)" % ["OK" if failures == 0 else "FAIL", checks])
	get_tree().quit(0 if failures == 0 else 1)
