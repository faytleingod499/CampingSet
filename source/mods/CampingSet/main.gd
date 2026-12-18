extends Node

# CampingSet: a tent to sleep in (two people fit) and a s'mores table to toast marshmallows at your campfire.
# Both are props in the game's own props menu (they are added with LureRefreshed, so they sit with the campfire,
# the table and the chairs). Place them like any other prop. Everyone who has the mod sees them, the sleepers,
# the stick and the s'more; what a player does travels in the Steam lobby member data, so no server changes are needed.
#
#   main.gd   this file: adds the two props, the lobby, and helpers shared by the others
#   tent.gd   the tent and sleeping
#   log.gd    the log you can sit on
#   camp.gd   the s'mores table, the stick, the toasting and the s'more
#   shapes.gd the shapes everything is built from
#   icons.gd  the two prop icons

const VERSION = "1.1.3"
const ID = "CampingSet"
const SYNC_KEY = "campingset"
const SKELETON_PATH = "body/player_body/Armature/Skeleton"
const Icons = preload("res://mods/CampingSet/icons.gd")

var steam = null
var Lure = null
var clock = 0.0
var next_announce = 0.0
var fake = {}                # steam id -> {key: text}; only the tests fill this in
var fake_lobby = 0
var fake_me = 0

var tent                     # tent.gd
var camp                     # camp.gd
var logs                     # log.gd
var layer
var toast
var toast_until = 0.0
var themed = []              # boxes that get the game's font
var theme_applied = false
var registered = false


func _ready():
	if Engine.has_singleton("Steam"):
		steam = Engine.get_singleton("Steam")
	_build_ui()
	tent = load("res://mods/CampingSet/tent.gd").new()
	tent.name = "Tent"
	tent.main = self
	add_child(tent)
	camp = load("res://mods/CampingSet/camp.gd").new()
	camp.name = "Camp"
	camp.main = self
	add_child(camp)
	logs = load("res://mods/CampingSet/log.gd").new()
	logs.name = "Logs"
	logs.main = self
	add_child(logs)
	print("[CampingSet] version ", VERSION)
	_register()


# the two props: items of the game's "furniture" kind (what the props menu lists) and the scenes that are placed
func _register():
	var waited = 0
	while Lure == null and waited < 600:
		Lure = get_node_or_null("/root/SulayreLure")
		if Lure == null:
			yield(get_tree(), "idle_frame")
			waited += 1
	if Lure == null:
		print("[CampingSet] LureRefreshed was not found, so the tent, the table and the log were not added.")
		return
	var free = [Lure.FLAGS.FREE_UNLOCK]   # in everybody's props menu from the start
	Lure.add_content(ID, "tent", "mod://tent.tres", free)
	Lure.add_content(ID, "smores_table", "mod://smores_table.tres", free)
	Lure.add_content(ID, "log", "mod://log.tres", free)
	for name in ["tent", "smores_table", "log"]:
		var key = ID + "." + name
		var file = {"tent": "tent_prop", "smores_table": "table_prop", "log": "log_prop"}[name]
		# the item's prop code is the actor type the game asks for when the prop is placed. Lure fills it in from
		# the .tres (and may add the mod name in front), so set the final value here to be sure
		var item = Globals.item_data.get(key)
		if item != null and item.has("file"):
			print("[CampingSet] ", key, " prop code was '", item["file"].prop_code, "'")
			item["file"].prop_code = key
		else:
			print("[CampingSet] ", key, " is not in the game's item list")
		Lure.add_actor(ID, name, "mod://" + file + ".tscn", false, 1)
		if not Lure.modded_actors.has(key):
			# the scene file would not load: make the same scene from code instead
			print("[CampingSet] Lure did not take the scene file for ", key, ", using a scene made in code")
			Lure.modded_actors[key] = [_actor_scene(name), false, 1]
		var entry = Lure.modded_actors.get(key)
		print("[CampingSet] actor ", key, " registered: ", entry != null and entry[0] != null)
	var net = get_node_or_null("/root/Network")
	if net != null and net.has_signal("_instance_actor"):
		net.connect("_instance_actor", self, "_watch_instance")
	# the icons (64 x 64, drawn like the game's own)
	for pair in [["tent", Icons.TENT], ["smores_table", Icons.TABLE], ["log", Icons.LOG]]:
		var entry = Globals.item_data.get(ID + "." + pair[0])
		if entry != null and entry.has("file"):
			entry["file"].icon = Icons.texture(pair[1])
	registered = true
	print("[CampingSet] tent, s'mores table and log added to the props menu")


# the same empty prop the .tscn files describe, made in code
func _actor_scene(name):
	var node = KinematicBody.new()
	node.name = name
	node.set_script(load("res://Scenes/Entities/Props/prop.gd"))
	node.set("delete_on_owner_disconnect", true)
	var scene = PackedScene.new()
	scene.pack(node)
	node.free()
	return scene


# when one of my props is placed, check a second later that the game really made it, and say so in the log if not
func _watch_instance(dict, _sender = -1):
	if not (dict is Dictionary) or not str(dict.get("actor_type", "")).begins_with(ID + "."):
		return
	var type = dict["actor_type"]
	var id = dict["actor_id"]
	print("[CampingSet] asked to place ", type, " id ", id)
	yield(get_tree().create_timer(1.0), "timeout")
	for actor in get_tree().get_nodes_in_group("actor"):
		if actor.get("actor_id") == id:
			print("[CampingSet] ", type, " was placed")
			return
	print("[CampingSet] the game did NOT create ", type, ". Lure knows it: ", Lure != null and Lure.modded_actors.has(type), ", world: ", get_node_or_null("/root/world") != null)
	_show_toast("The prop did not appear. Please send the log.")


func _exit_tree():
	write(SYNC_KEY + "_v", "")


func _process(delta):
	clock += delta
	if clock >= next_announce:
		next_announce = clock + 3.0
		# tell the lobby I have the mod; a write made while still joining is lost, so check it stuck
		if read_mine(SYNC_KEY + "_v") != VERSION:
			write(SYNC_KEY + "_v", VERSION)
	_refresh_theme()
	toast.visible = clock < toast_until
	if toast.visible:
		toast.rect_size = Vector2()
		var size = toast.get_viewport_rect().size
		var own = toast.get_combined_minimum_size()
		toast.rect_scale = Vector2(0.8, 0.8)
		toast.rect_position = Vector2((size.x - own.x * 0.8) / 2.0, size.y * 0.74 - own.y * 0.8)   # above the hint box and the hotbar


# the game's own font, the same as the other mods
func _refresh_theme():
	if theme_applied:
		return
	var hud = _get_hud()
	if hud == null:
		return
	var main = hud.get_node_or_null("main")
	if main != null and main.theme != null:
		theme_applied = true
		toast.theme = main.theme
		for control in themed:
			if is_instance_valid(control):
				control.theme = main.theme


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




func _typing():
	var hud = _get_hud()
	return hud != null and hud.get("using_chat") == true


func _build_ui():
	layer = CanvasLayer.new()
	layer.layer = 3
	add_child(layer)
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


# nothing of the game's is open
func _hud_free(_allow_mine = false):
	var hud = _get_hud()
	if hud == null:
		return false
	if hud.get("menu") != 0 or hud.get("hud_hidden") == true or hud.get("using_chat") == true:
		return false
	var popups = hud.get("popups")
	if typeof(popups) == TYPE_ARRAY and not popups.empty():
		return false
	return true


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
