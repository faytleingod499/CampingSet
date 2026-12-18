extends Node

# CampingSet: a tent to sleep in (two people fit) and a s'mores table to toast marshmallows at your campfire.
# Pure GDScript, on any server. Everyone who has the mod sees the tent, the table, the stick and the s'more;
# it all travels in the Steam lobby member data, so no server changes are needed.
#
#   main.gd   this file: the little tent button and its menu, the lobby, and helpers shared by the others
#   tent.gd   the tent and sleeping
#   camp.gd   the s'mores table, the stick, the toasting and the s'more
#   shapes.gd the shapes everything is built from

const VERSION = "1.0.0"
const SYNC_KEY = "campingset"
const SKELETON_PATH = "body/player_body/Armature/Skeleton"
const POPUP_ID = "CAMPINGSET"
const MENU_KEY = KEY_T
const CONFIG_PATH = "user://campingset.json"
const DEFAULT_BUTTON_POS = Vector2(14, 330)

var steam = null
var clock = 0.0
var next_announce = 0.0
var read_timer = 0.0
var fake = {}                # steam id -> {key: text}; only the tests fill this in
var fake_lobby = 0
var fake_me = 0

var tent                     # tent.gd
var camp                     # camp.gd
var layer
var button
var menu
var menu_status
var menu_count
var menu_tent
var menu_table
var menu_away
var menu_help
var toast
var toast_until = 0.0
var themed = []
var theme_applied = false
var locked_hud = null
var hover = false
var pressed = false
var dragging = false
var press_pos = Vector2()
var drag_offset = Vector2()


func _ready():
	if Engine.has_singleton("Steam"):
		steam = Engine.get_singleton("Steam")
	_build_ui()
	_load_config()
	tent = load("res://mods/CampingSet/tent.gd").new()
	tent.name = "Tent"
	tent.main = self
	add_child(tent)
	camp = load("res://mods/CampingSet/camp.gd").new()
	camp.name = "Camp"
	camp.main = self
	add_child(camp)
	print("[CampingSet] version ", VERSION)


func _exit_tree():
	_close_menu()
	write(SYNC_KEY + "_v", "")


func _process(delta):
	clock += delta
	if clock >= next_announce:
		next_announce = clock + 3.0
		# tell the lobby I have the mod; a write made while still joining is lost, so check it stuck
		if read_mine(SYNC_KEY + "_v") != VERSION:
			write(SYNC_KEY + "_v", VERSION)
	_update_menu()
	_refresh_button()
	toast.visible = clock < toast_until
	if toast.visible:
		toast.rect_size = Vector2()
		var size = toast.get_viewport_rect().size
		var own = toast.get_combined_minimum_size()
		toast.rect_position = Vector2((size.x - own.x) / 2.0, size.y * 0.7)


# --- talking through the lobby ---

func lobby_id():
	if fake_lobby != 0:
		return fake_lobby
	var net = get_node_or_null("/root/Network")
	if net != null and not net.PLAYING_OFFLINE and net.STEAM_LOBBY_ID > 0:
		return net.STEAM_LOBBY_ID
	return 0


func my_id():
	if fake_me != 0:
		return fake_me
	var net = get_node_or_null("/root/Network")
	return int(net.STEAM_ID) if net != null else 0


# what somebody (not me) says under a key; "" when nothing
func remote(id, key):
	if fake.has(id):
		return str(fake[id].get(key, ""))
	var lobby = lobby_id()
	if lobby <= 0 or steam == null or not steam.has_method("getLobbyMemberData"):
		return ""
	return str(steam.getLobbyMemberData(lobby, int(id), key))


func read_mine(key):
	if fake_me != 0:
		return str(fake.get(fake_me, {}).get(key, ""))
	var lobby = lobby_id()
	if lobby <= 0 or steam == null or not steam.has_method("getLobbyMemberData"):
		return ""
	return str(steam.getLobbyMemberData(lobby, my_id(), key))


func write(key, text):
	if fake_me != 0:
		if not fake.has(fake_me):
			fake[fake_me] = {}
		fake[fake_me][key] = text
		return
	var lobby = lobby_id()
	if lobby <= 0 or steam == null or not steam.has_method("setLobbyMemberData"):
		return
	steam.setLobbyMemberData(lobby, key, text)


# a zone name from someone else's data: plain lower case letters, digits and underscores
func safe_zone(zone):
	if zone.length() == 0 or zone.length() > 40:
		return false
	for i in range(zone.length()):
		var c = zone.ord_at(i)
		if not ((c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c == 95):
			return false
	return true


# everyone else in the lobby whose game says it has CampingSet
func _others_with_mod():
	var n = 0
	var me = my_id()
	for player in get_tree().get_nodes_in_group("player"):
		var id = player.get("owner_id")
		if id == null or int(id) <= 0 or int(id) == me:
			continue
		if remote(int(id), SYNC_KEY + "_v") != "":
			n += 1
	return n


# --- the menu ---

func _input(event):
	# dragging the button is followed here, so it keeps going when the mouse leaves it
	if pressed:
		if event is InputEventMouseMotion:
			var mouse = event.position
			if not dragging and mouse.distance_to(press_pos) > 4.0:
				dragging = true
			if dragging:
				var area = get_viewport().get_visible_rect().size
				var pos = mouse + drag_offset
				pos.x = clamp(pos.x, 0, max(0, area.x - button.rect_size.x))
				pos.y = clamp(pos.y, 0, max(0, area.y - button.rect_size.y))
				button.rect_position = pos
				_place_menu()
		elif event is InputEventMouseButton and event.button_index == BUTTON_LEFT and not event.pressed:
			pressed = false
			if dragging:
				dragging = false
				_save_config()
			elif menu.visible:
				_close_menu()
			else:
				_open_menu()
		return
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if _typing():
		return
	if event.scancode == MENU_KEY:
		if menu.visible:
			_close_menu()
			get_tree().set_input_as_handled()
		elif _hud_free() and button.visible:
			_open_menu()
			get_tree().set_input_as_handled()
	elif event.scancode == KEY_ESCAPE and menu.visible:
		_close_menu()
		get_tree().set_input_as_handled()


func _open_menu():
	menu.visible = true
	_lock_hud()
	_update_menu()
	button.update()


func _close_menu():
	if menu != null:
		menu.visible = false
	_unlock_hud()
	if button != null:
		button.update()


func _update_menu():
	if not menu.visible:
		return
	menu_tent.text = "Pack up your tent" if tent.has_tent() else "Pitch a tent"
	menu_table.text = "Clear your s'mores table" if camp.has_table() else "Set up a s'mores table"
	menu_away.visible = camp.busy_hands() or camp.graham or camp.choc
	var n = _others_with_mod()
	menu_count.text = "" if n == 0 else ("1 other here has it" if n == 1 else str(n) + " others here have it")
	menu_status.text = "Asleep in a tent." if tent.slept_owner != 0 else ""
	menu_status.visible = menu_status.text != ""
	_place_menu()


func _place_menu():
	menu.rect_size = Vector2()
	var area = menu.get_viewport_rect().size
	var own = menu.get_combined_minimum_size()
	var pos = button.rect_position + Vector2(button.rect_size.x + 8, 0)
	if pos.x + own.x > area.x:
		pos.x = button.rect_position.x - own.x - 8
	pos.y = clamp(pos.y, 0, max(0, area.y - own.y))
	menu.rect_position = pos


func _on_tent_pressed():
	if tent.has_tent():
		tent.remove_tent()
	else:
		tent.place_tent()
	_close_menu()


func _on_table_pressed():
	if camp.has_table():
		camp.remove_table()
	else:
		camp.place_table()
	_close_menu()


func _on_away_pressed():
	camp.put_away()
	_show_toast("Hands empty.")
	_close_menu()


# --- the button ---

func _draw_button():
	var box = button.rect_size
	var fill = Color(0.3, 1.0, 1.0, 0.30 if hover else 0.16)
	if menu.visible:
		fill = Color(0.3, 1.0, 1.0, 0.45)
	button.draw_style_box(_glass(fill, Color(0.55, 1.0, 1.0, 0.8 if hover else 0.5), 8, 0), Rect2(Vector2(), box))
	# a little tent: the A, the door, a peg line
	var mid = box / 2.0 + Vector2(0, 2)
	var tri = PoolVector2Array([mid + Vector2(0, -11), mid + Vector2(-12, 9), mid + Vector2(12, 9)])
	button.draw_colored_polygon(tri, Color(1, 1, 1, 0.95))
	var door = PoolVector2Array([mid + Vector2(0, -2), mid + Vector2(-4.5, 9), mid + Vector2(4.5, 9)])
	button.draw_colored_polygon(door, Color(0.1, 0.25, 0.3, 0.9))
	button.draw_line(mid + Vector2(-14, 9.5), mid + Vector2(14, 9.5), Color(1, 1, 1, 0.95), 1.5)


func _on_button_hover(inside):
	hover = inside
	button.update()


func _on_button_input(event):
	if event is InputEventMouseButton and event.button_index == BUTTON_LEFT and event.pressed:
		pressed = true
		dragging = false
		press_pos = event.global_position
		drag_offset = button.rect_position - press_pos
		button.accept_event()


# like the game's own hotbar: only there while none of the game's menus are open
func _refresh_button():
	var hud = _get_hud()
	var show = hud != null
	if show:
		if hud.get("menu") != 0 or hud.get("hud_hidden") == true:
			show = false
		var popups = hud.get("popups")
		if typeof(popups) == TYPE_ARRAY:
			for entry in popups:
				if entry != POPUP_ID:
					show = false
		var options = get_node_or_null("/root/OptionsMenu")
		if options != null and options.get("open") == true:
			show = false
	# everything in the game's own font, the same as the other mods
	if show and not theme_applied:
		theme_applied = true
		var main = hud.get_node_or_null("main")
		if main != null and main.theme != null:
			for control in [button, menu, toast] + themed:
				control.theme = main.theme
	if not show and menu.visible:
		_close_menu()
	if not show:
		pressed = false
		dragging = false
	button.visible = show


func _typing():
	var hud = _get_hud()
	if hud != null and hud.get("using_chat") == true:
		return true
	var focus = button.get_focus_owner() if button != null else null
	return focus != null and focus is LineEdit


func _load_config():
	var file = File.new()
	if not file.file_exists(CONFIG_PATH) or file.open(CONFIG_PATH, File.READ) != OK:
		return
	var data = parse_json(file.get_as_text())
	file.close()
	if typeof(data) == TYPE_DICTIONARY and data.has("x") and data.has("y"):
		button.rect_position = Vector2(float(data["x"]), float(data["y"]))


func _save_config():
	var file = File.new()
	if file.open(CONFIG_PATH, File.WRITE) != OK:
		return
	file.store_string(to_json({"x": button.rect_position.x, "y": button.rect_position.y}))
	file.close()


func _add_tooltip(control, header, body):
	var scene = load("res://Scenes/Singletons/Tooltips/tooltip_node.tscn") if ResourceLoader.exists("res://Scenes/Singletons/Tooltips/tooltip_node.tscn") else null
	if scene == null or get_node_or_null("/root/Tooltip") == null:
		control.hint_tooltip = header
		return
	var tip = scene.instance()
	tip.header = "[color=#6a4420]" + header + "[/color]"
	tip.body = body
	tip.mouse_filter = Control.MOUSE_FILTER_PASS
	control.add_child(tip)


func _build_ui():
	layer = CanvasLayer.new()
	layer.layer = 3
	add_child(layer)

	button = Control.new()
	button.rect_size = Vector2(34, 34)
	button.rect_min_size = Vector2(34, 34)
	button.rect_position = DEFAULT_BUTTON_POS
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.visible = false
	button.connect("draw", self, "_draw_button")
	button.connect("gui_input", self, "_on_button_input")
	button.connect("mouse_entered", self, "_on_button_hover", [true])
	button.connect("mouse_exited", self, "_on_button_hover", [false])
	layer.add_child(button)
	_add_tooltip(button, "CampingSet", "Click for the tent and the s'mores table (or press T), drag to move this button")

	menu = _panel(0.75)
	menu.visible = false
	menu.mouse_filter = Control.MOUSE_FILTER_STOP
	var column = _column(menu)
	var head = HBoxContainer.new()
	head.add_constant_override("separation", 8)
	column.add_child(head)
	var title = Label.new()
	title.text = "CampingSet"
	title.add_color_override("font_color", Color(0.75, 0.95, 1.0))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	menu_count = Label.new()
	menu_count.add_color_override("font_color", Color(1, 1, 1, 0.7))
	head.add_child(menu_count)
	head.add_child(_button("x", "_close_menu"))
	menu_status = Label.new()
	menu_status.add_color_override("font_color", Color(1, 1, 1, 0.8))
	column.add_child(menu_status)
	menu_tent = _button("Pitch a tent", "_on_tent_pressed")
	column.add_child(menu_tent)
	menu_table = _button("Set up a s'mores table", "_on_table_pressed")
	column.add_child(menu_table)
	menu_away = _button("Put away what I'm holding", "_on_away_pressed")
	column.add_child(menu_away)
	menu_help = Label.new()
	menu_help.text = "Tent: stand at the door, press E.\nS'mores: press E at the table, toast over a campfire."
	menu_help.add_color_override("font_color", Color(1, 1, 1, 0.6))
	column.add_child(menu_help)

	toast = _panel(0.65)
	toast.visible = false
	toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var toast_label = Label.new()
	toast_label.name = "Text"
	toast_label.add_color_override("font_color", Color(1, 1, 1))
	toast_label.align = Label.ALIGN_CENTER
	_margin(toast).add_child(toast_label)


# --- helpers shared with the tent and the table ---

func _show_toast(text):
	toast.get_node("MarginContainer/Text").text = text
	toast_until = clock + 3.5
	toast.visible = true


func _panel(alpha):
	var p = PanelContainer.new()
	p.add_stylebox_override("panel", _glass(Color(0.06, 0.12, 0.18, alpha), Color(0.55, 1.0, 1.0, 0.45), 10, 6))
	layer.add_child(p)
	return p


func _margin(panel):
	var m = MarginContainer.new()
	m.name = "MarginContainer"
	for side in ["left", "right", "top", "bottom"]:
		m.add_constant_override("margin_" + side, 8)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(m)
	return m


func _column(panel):
	var c = VBoxContainer.new()
	c.add_constant_override("separation", 6)
	_margin(panel).add_child(c)
	return c


func _button(text, method):
	var b = Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.connect("pressed", self, method)
	_glass_button(b)
	return b


# a box on screen just above a point in the world
func _place_at(control, world_pos):
	var me = _my_player()
	var view = me.get_viewport() if me != null else null
	var camera = view.get_camera() if view != null else null
	if camera == null or camera.is_position_behind(world_pos):
		control.visible = false
		return
	var at = camera.unproject_position(world_pos)
	var holder = view.get_parent()
	if holder is ViewportContainer and view.size.x > 0 and view.size.y > 0:
		var box = holder.get_global_rect()
		at = box.position + at * (box.size / view.size)
	control.visible = true
	control.rect_size = Vector2()
	var size = control.get_combined_minimum_size() * control.rect_scale
	control.rect_position = Vector2(at.x - size.x / 2.0, at.y - size.y)


func _my_player():
	var list = get_tree().get_nodes_in_group("controlled_player")
	return list[0] if not list.empty() and is_instance_valid(list[0]) else null


func _player_size(player):
	var sk = player.get_node_or_null(SKELETON_PATH)
	if sk != null:
		return sk.global_transform.basis.get_scale().y
	return player.global_transform.basis.get_scale().y


func _get_hud():
	var players = get_tree().get_nodes_in_group("controlled_player")
	if players.empty():
		return null
	var hud = players[0].get("hud")
	if hud == null or not is_instance_valid(hud):
		return null
	return hud


# nothing of the game's is open (my own menu can be, when asked)
func _hud_free(allow_mine = false):
	var hud = _get_hud()
	if hud == null:
		return false
	if hud.get("menu") != 0 or hud.get("hud_hidden") == true or hud.get("using_chat") == true:
		return false
	var popups = hud.get("popups")
	if typeof(popups) == TYPE_ARRAY:
		for entry in popups:
			if not (allow_mine and entry == POPUP_ID):
				return false
	return true


# while the menu is open the game ignores its keys
func _lock_hud():
	var hud = _get_hud()
	if hud == null:
		return
	var popups = hud.get("popups")
	if typeof(popups) == TYPE_ARRAY and not popups.has(POPUP_ID):
		popups.append(POPUP_ID)
	locked_hud = hud


func _unlock_hud():
	if locked_hud != null and is_instance_valid(locked_hud):
		var popups = locked_hud.get("popups")
		if typeof(popups) == TYPE_ARRAY:
			popups.erase(POPUP_ID)
	locked_hud = null


# the Wolfpark HUD's look: a see-through, softly outlined box, and its glassy buttons
func _glass(fill, edge, radius, shadow):
	var box = StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = edge
	box.set_border_width_all(1)
	box.set_corner_radius_all(radius)
	box.shadow_color = Color(0, 0, 0, 0.3)
	box.shadow_size = shadow
	box.content_margin_left = 8
	box.content_margin_right = 8
	box.content_margin_top = 3
	box.content_margin_bottom = 3
	return box


func _glass_button(b):
	var edge = Color(0.55, 1.0, 1.0, 0.5)
	b.add_stylebox_override("normal", _glass(Color(0.2, 0.9, 0.95, 0.16), edge, 8, 0))
	b.add_stylebox_override("hover", _glass(Color(0.3, 1.0, 1.0, 0.30), Color(0.8, 1.0, 1.0, 0.8), 8, 0))
	b.add_stylebox_override("pressed", _glass(Color(0.3, 1.0, 1.0, 0.45), Color(0.8, 1.0, 1.0, 0.9), 8, 0))
	b.add_stylebox_override("disabled", _glass(Color(0.5, 0.5, 0.5, 0.12), Color(0.7, 0.7, 0.7, 0.25), 8, 0))
	b.add_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_color_override("font_color", Color(1, 1, 1))
	b.add_color_override("font_color_hover", Color(1, 1, 1))
	b.add_color_override("font_color_pressed", Color(1, 1, 1))
	b.add_color_override("font_color_disabled", Color(1, 1, 1, 0.4))
