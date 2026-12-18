extends Node

# CampingSet: the s'mores table, the stick, the toasting and the s'more
#
# Anyone with the mod can set up a s'mores table (CampingSet menu > Set up a s'mores table). It stands in front
# of them with sticks, marshmallows, graham crackers and chocolate on it. Walk up to it and press E:
#   1. take a stick,
#   2. put a marshmallow on it,
#   3. hold the marshmallow over a campfire (the game's own Campfire prop) until it's golden brown,
#   4. take a graham cracker and a piece of chocolate,
#   5. press E at the plate in the middle of the table to make a s'more, and E again to eat it.
# Wait too long over the flames and the marshmallow burns.
#
# What's in my hand is told to everybody with the mod, so they see the stick, the marshmallow turning gold,
# and the s'more. Players without the mod see nothing of it.
#
# Lobby member data:
#   "campingset_table":  1;<x>;<y>;<z>;<yaw>;<zone>;<zone owner>     my table, where it stands
#   "campingset_hold":   1;<s stick or m s'more>;<marshmallow 0/1>;<toast 0..100>;<bites 0..3>

const Shapes = preload("res://mods/CampingSet/shapes.gd")

const TABLE_KEY = "campingset_table"
const HOLD_KEY = "campingset_hold"

const PLACE_AHEAD = 1.9      # the middle of a new table, in front of me
const TABLE_LEN = 2.7
const TABLE_DEPTH = 0.95
const TABLE_TOP = 0.81       # the cloth, above the ground
const STATIONS = [
	{"id": "sticks", "x": -1.0},
	{"id": "mallows", "x": -0.5},
	{"id": "plate", "x": 0.0},
	{"id": "graham", "x": 0.5},
	{"id": "choc", "x": 1.0}]
const REACH = 0.95           # how near a station I need to stand (times my size, flat distance)

const STICK_LEN = 1.05       # how far the end of the stick is from my hand
const FLAME_UP = 0.75        # the middle of a campfire's flames above its origin
const FULL_HEAT = 0.7        # the end of the stick this close to the flames toasts at full speed
const HEAT_REACH = 1.4       # and this close at least gets a little
const TOAST_RATE = 100.0 / 14.0   # toast points a second at full heat
const MIN_TOAST = 15.0       # a s'more needs at least a lightly toasted marshmallow
const GOLD = 40.0            # golden starts here
const DARK = 70.0            # too dark from here
const BURNT = 90.0           # and on fire from here

var main                     # the CampingSet main node
var clock = 0.0
var read_timer = 0.0
var next_check = 0.0
var tables = {}              # owner id -> {"pos", "yaw", "zone", "zone_owner", "text", "node", "stations"}
var holds = {}               # steam id -> what they hold (parsed), others only
var my_table_text = ""

# what I hold
var hold = {"kind": "", "mallow": false, "toast": 0.0, "bites": 0}
var graham = false           # in my pocket
var choc = false
var hold_text = ""
var last_sent = -100.0
var last_toast_sent = -100.0
var heat = 0.0               # how hot the end of my stick is now, 0..1

var shown = {}               # steam id -> {"node", "kind", "mallow", "bites", "mat", "flames", "sprite", "scene"}
var materials = {}
var prompt
var prompt_key
var prompt_label
var prompt_station = ""
var prompt_owner = 0
var hud_panel
var hint_label
var carry_label
var meter


func _ready():
	process_priority = 90
	_make_materials()
	_build_ui()


func _exit_tree():
	for id in shown.keys():
		_unshow(id)
	shown = {}
	my_table_text = ""
	hold_text = ""
	_write(TABLE_KEY, "")
	_write(HOLD_KEY, "")


func busy_hands():
	return hold["kind"] != ""


# --- setting up and clearing the table ---

func has_table():
	return my_table_text != ""


func place_table():
	var me = _my_player()
	if me == null:
		return
	var size = main._player_size(me)
	var f = _facing(me)
	var feet = me.global_transform.origin - Vector3.UP * 1.0 * size
	var at = feet + f * PLACE_AHEAD * max(size, 0.8)
	at.y = _ground_y(at, feet.y)
	var yaw = atan2(f.x, f.z)   # the table's front (the -Z side) faces me
	my_table_text = "1;%.2f;%.2f;%.2f;%.3f;%s;%d" % [at.x, at.y, at.z, yaw, str(me.get("current_zone")), int(me.get("current_zone_owner") if me.get("current_zone_owner") != null else -1)]
	_write(TABLE_KEY, my_table_text)
	main._show_toast("S'mores table set up! Press E by the sticks to start.")


func remove_table():
	my_table_text = ""
	_write(TABLE_KEY, "")
	main._show_toast("Table cleared away.")


func _ground_y(at, fallback):
	var world = get_tree().root.get_world()
	var space = world.direct_space_state if world != null else null
	if space == null:
		return fallback
	var hit = space.intersect_ray(at + Vector3.UP * 3.0, at + Vector3.DOWN * 6.0, [], 1)
	return hit["position"].y if hit.has("position") else fallback


# --- every frame ---

func _process(delta):
	clock += delta
	read_timer += delta
	if read_timer >= 0.2:
		read_timer = 0.0
		_read()
	if clock >= next_check:
		next_check = clock + 3.0
		if _read_mine(TABLE_KEY) != my_table_text:
			_write(TABLE_KEY, my_table_text)
		if _read_mine(HOLD_KEY) != hold_text:
			_write(HOLD_KEY, hold_text)
	var me = _my_player()
	_toast_step(me, delta)
	_update_holds(me, delta)
	_update_prompt(me)
	_update_hud(me)


func _read():
	var wanted = {}
	var my_id = _my_id()
	var new_holds = {}
	if my_table_text != "":
		wanted[my_id] = my_table_text
	for player in get_tree().get_nodes_in_group("player"):
		var id = player.get("owner_id")
		if id == null or int(id) <= 0 or int(id) == my_id:
			continue
		var t = main.remote(int(id), TABLE_KEY)
		if t.begins_with("1;"):
			wanted[int(id)] = t
		var h = parse_hold(main.remote(int(id), HOLD_KEY))
		if h != null:
			new_holds[int(id)] = h
	holds = new_holds
	for owner in tables.keys():
		if not wanted.has(owner) or wanted[owner] != tables[owner]["text"]:
			if is_instance_valid(tables[owner]["node"]):
				tables[owner]["node"].queue_free()
			tables.erase(owner)
	for owner in wanted.keys():
		if not tables.has(owner):
			var s = parse_table(wanted[owner])
			if s != null:
				s["text"] = wanted[owner]
				_build_table(owner, s)
				tables[owner] = s


func parse_table(text):
	var b = text.split(";")
	if b.size() < 7:
		return null
	var nums = []
	for i in range(1, 5):
		if not b[i].is_valid_float():
			return null
		var v = float(b[i])
		if is_nan(v) or is_inf(v) or abs(v) > 5000.0:
			return null
		nums.append(v)
	if not main.safe_zone(b[5]):
		return null
	return {"pos": Vector3(nums[0], nums[1], nums[2]), "yaw": nums[3], "zone": b[5], "zone_owner": int(b[6])}


# what somebody else says they hold: "1;s;1;57;0"
func parse_hold(text):
	if text == "":
		return null
	var b = text.split(";")
	if b.size() < 5 or b[0] != "1":
		return null
	if not (b[1] == "s" or b[1] == "m"):
		return null
	if not (b[2].is_valid_integer() and b[3].is_valid_integer() and b[4].is_valid_integer()):
		return null
	return {"kind": b[1], "mallow": int(b[2]) == 1, "toast": clamp(float(int(b[3])), 0.0, 100.0), "bites": int(clamp(int(b[4]), 0, 3))}


func _hold_to_text():
	if hold["kind"] == "":
		return ""
	return "1;%s;%d;%d;%d" % ["s" if hold["kind"] == "stick" else "m", 1 if hold["mallow"] else 0, int(round(hold["toast"])), hold["bites"]]


# say what I hold when it changes (the toast creeps up, so that is only said every so often)
func _publish(force = false):
	var text = _hold_to_text()
	if text == hold_text:
		return
	if not force and clock - last_sent < 0.45:
		return
	hold_text = text
	last_sent = clock
	_write(HOLD_KEY, hold_text)


# --- the table, made from simple shapes ---

func _make_materials():
	materials["wood"] = Shapes.mat(Color(0.56, 0.38, 0.22))
	materials["dark_wood"] = Shapes.mat(Color(0.40, 0.27, 0.16))
	materials["stick"] = Shapes.mat(Color(0.50, 0.34, 0.20))
	materials["bin"] = Shapes.mat(Color(0.62, 0.45, 0.28))
	materials["bowl"] = Shapes.mat(Color(0.35, 0.60, 0.85))
	materials["plate"] = Shapes.mat(Color(0.94, 0.93, 0.90))
	materials["graham"] = Shapes.mat(Color(0.86, 0.66, 0.38))
	materials["graham_dot"] = Shapes.mat(Color(0.66, 0.46, 0.24))
	materials["choc"] = Shapes.mat(Color(0.30, 0.15, 0.09))
	materials["foil"] = Shapes.mat(Color(0.80, 0.82, 0.86))
	materials["mallow"] = Shapes.mat(Color(0.98, 0.96, 0.90))
	materials["flame"] = Shapes.mat(Color(1.0, 0.55, 0.12), true)
	materials["flame2"] = Shapes.mat(Color(1.0, 0.85, 0.30), true)
	var cloth = Shapes.glyph_texture([
		"xxxxxxxx........",
		"xxxxxxxx........",
		"xxxxxxxx........",
		"xxxxxxxx........",
		"xxxxxxxx........",
		"xxxxxxxx........",
		"xxxxxxxx........",
		"xxxxxxxx........",
		"........xxxxxxxx",
		"........xxxxxxxx",
		"........xxxxxxxx",
		"........xxxxxxxx",
		"........xxxxxxxx",
		"........xxxxxxxx",
		"........xxxxxxxx",
		"........xxxxxxxx"], Color(0.84, 0.18, 0.18), Color(0.97, 0.95, 0.92))
	var m = SpatialMaterial.new()
	m.albedo_texture = cloth
	m.roughness = 1.0
	m.uv1_scale = Vector3(5.0, 2.0, 1.0)
	m.params_cull_mode = SpatialMaterial.CULL_DISABLED
	materials["cloth"] = m


func _build_table(owner, s):
	var me = _my_player()
	var parent = me.get_parent() if me != null else get_tree().root
	var root = Spatial.new()
	root.name = "CampingTable"
	parent.add_child(root)
	root.global_transform = Transform(Basis(Vector3.UP, s["yaw"]), s["pos"])
	var half = TABLE_LEN / 2.0
	var dep = TABLE_DEPTH / 2.0
	# top, legs, and a cross brace
	Shapes.box(root, Vector3(TABLE_LEN, 0.07, TABLE_DEPTH), Vector3(0, TABLE_TOP - 0.047, 0), materials["wood"])
	for x in [-half + 0.14, half - 0.14]:
		for z in [-dep + 0.1, dep - 0.1]:
			Shapes.box(root, Vector3(0.09, TABLE_TOP - 0.09, 0.09), Vector3(x, (TABLE_TOP - 0.09) / 2.0, z), materials["dark_wood"])
	Shapes.box(root, Vector3(TABLE_LEN - 0.4, 0.05, 0.05), Vector3(0, 0.3, 0), materials["dark_wood"])
	# a checkered cloth over the top
	var cl = _textured_quad(root, Vector3(-half, TABLE_TOP - 0.002, -dep), Vector3(-half, TABLE_TOP - 0.002, dep), Vector3(half, TABLE_TOP - 0.002, dep), Vector3(half, TABLE_TOP - 0.002, -dep), materials["cloth"])
	cl.name = "Cloth"
	var rng = RandomNumberGenerator.new()
	rng.seed = 7
	var y = TABLE_TOP
	# 1. a bucket of sticks
	var x0 = STATIONS[0]["x"]
	Shapes.cyl(root, 0.15, 0.12, 0.24, Vector3(x0, y + 0.12, 0), materials["bin"], Vector3(), 12)
	for i in range(8):
		var a = TAU * i / 8.0 + rng.randf() * 0.3
		var lean = 0.12 + rng.randf() * 0.14
		var h = 0.45 + rng.randf() * 0.2
		var base = Vector3(x0 + cos(a) * 0.05, y + 0.2, sin(a) * 0.05)
		Shapes.beam(root, base, base + Vector3(cos(a) * lean, h, sin(a) * lean), 0.016, materials["stick"], 5)
	# 2. a bowl of marshmallows
	var x1 = STATIONS[1]["x"]
	Shapes.cyl(root, 0.21, 0.13, 0.12, Vector3(x1, y + 0.06, 0), materials["bowl"], Vector3(), 14)
	for i in range(11):
		var a = TAU * i / 7.0
		var r = 0.0 if i == 0 else (0.07 if i < 7 else 0.03)
		var lift = 0.13 + (0.045 if i >= 7 else 0.0)
		var puff = Shapes.pill(root, 0.034, 0.03, Vector3(x1 + cos(a) * r, y + lift, sin(a) * r), materials["mallow"], Vector3(rng.randf() * 1.6, rng.randf() * 3.0, rng.randf() * 1.6))
		puff.name = "Mallow" + str(i)
	# 3. a plate (a wooden board) for putting the s'more together
	var x2 = STATIONS[2]["x"]
	Shapes.box(root, Vector3(0.44, 0.03, 0.34), Vector3(x2, y + 0.015, 0), materials["wood"])
	Shapes.cyl(root, 0.15, 0.15, 0.015, Vector3(x2, y + 0.04, 0), materials["plate"], Vector3(), 16)
	# 4. a stack of graham crackers
	var x3 = STATIONS[3]["x"]
	for i in range(5):
		var cr = Shapes.box(root, Vector3(0.2, 0.016, 0.2), Vector3(x3 + (rng.randf() - 0.5) * 0.03, y + 0.01 + i * 0.017, (rng.randf() - 0.5) * 0.03), materials["graham"], Vector3(0, (rng.randf() - 0.5) * 0.3, 0))
		cr.name = "Graham" + str(i)
	for dx in [-0.05, 0.05]:
		for dz in [-0.05, 0.05]:
			Shapes.box(root, Vector3(0.02, 0.004, 0.02), Vector3(x3 + dx, y + 0.01 + 5 * 0.017 - 0.006, dz), materials["graham_dot"])
	# 5. chocolate bars
	var x4 = STATIONS[4]["x"]
	for i in range(3):
		var bar = Shapes.box(root, Vector3(0.34, 0.028, 0.17), Vector3(x4, y + 0.016 + i * 0.03, 0), materials["choc"], Vector3(0, (i - 1) * 0.35, 0))
		bar.name = "Chocolate" + str(i)
	Shapes.box(root, Vector3(0.1, 0.03, 0.18), Vector3(x4 + 0.0, y + 0.017, -0.17), materials["foil"], Vector3(0, 0.4, 0))
	s["node"] = root


func _textured_quad(parent, a, b, c, d, material):
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts = [a, b, c, a, c, d]
	var uvs = [Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(1, 0)]
	st.add_smooth_group(false)
	for i in range(6):
		st.add_uv(uvs[i])
		st.add_normal(Vector3.UP)
		st.add_vertex(pts[i])
	var mi = MeshInstance.new()
	mi.mesh = st.commit()
	mi.material_override = material
	parent.add_child(mi)
	return mi


func station_point(table, i):
	return table["node"].global_transform.xform(Vector3(STATIONS[i]["x"], TABLE_TOP + 0.05, 0))


# --- what I'm holding, over the fire ---

# the end of my stick, if I hold one
func stick_tip(player):
	var rec = shown.get(_id_of(player))
	if rec == null or rec["kind"] != "s" or rec["node"] == null or not is_instance_valid(rec["node"]):
		return null
	return rec["node"].global_transform.xform(Vector3(0, 0, -STICK_LEN))


func campfires(zone):
	var out = []
	for actor in get_tree().get_nodes_in_group("actor"):
		if not is_instance_valid(actor) or actor.get("actor_type") != "campfire":
			continue
		if zone != null and str(actor.get("current_zone")) != str(zone):
			continue
		out.append(actor.global_transform.origin + Vector3.UP * FLAME_UP * actor.global_transform.basis.get_scale().y)
	return out


# how hot a spot is (0..1): the nearest campfire's flames
func heat_at(point, zone):
	var best = 0.0
	for fire in campfires(zone):
		var d = point.distance_to(fire)
		if d <= FULL_HEAT:
			best = 1.0
		elif d < HEAT_REACH:
			best = max(best, 1.0 - (d - FULL_HEAT) / (HEAT_REACH - FULL_HEAT))
	return best


func _toast_step(me, delta):
	heat = 0.0
	if me == null or hold["kind"] != "stick" or not hold["mallow"]:
		return
	var tip = stick_tip(me)
	if tip == null:
		return
	heat = heat_at(tip, me.get("current_zone"))
	if heat > 0.0 and hold["toast"] < 100.0:
		hold["toast"] = min(100.0, hold["toast"] + TOAST_RATE * heat * delta)
		_publish()


# --- every player's hand ---

func _update_holds(me, delta):
	var want = {}
	if hold["kind"] != "" and me != null:
		want[_my_id()] = hold
	for id in holds.keys():
		var p = _player_of(id)
		if p != null:
			want[id] = holds[id]
	for id in shown.keys():
		if not want.has(id) or _player_of(id) == null:
			_unshow(id)
	for id in want.keys():
		var p = me if id == _my_id() else _player_of(id)
		if p == null:
			continue
		_show(id, p, want[id], delta)


func _id_of(player):
	var id = player.get("owner_id")
	return int(id) if id != null else 0


func _show(id, player, h, delta):
	var hand = player.get("hand_bone")
	if hand == null or not is_instance_valid(hand):
		return
	var kind = "s" if (h["kind"] == "stick" or h["kind"] == "s") else "m"
	var rec = shown.get(id)
	if rec != null and (rec["kind"] != kind or rec["mallow"] != h["mallow"] or not is_instance_valid(rec["node"]) or rec["hand"] != hand):
		_unshow(id)
		rec = null
	if rec == null:
		rec = _make_hold(kind, h["mallow"])
		rec["hand"] = hand
		hand.add_child(rec["node"])
		# the game's own held thing (a rod, a fish) makes way
		rec["hidden"] = []
		for key in ["item_sprite", "item_scene"]:
			var n = player.get(key)
			if n != null and is_instance_valid(n) and n is Spatial and n.visible:
				n.visible = false
				rec["hidden"].append(n)
		shown[id] = rec
	# the game can bring its item back (swapping rods): keep it out of the way
	for n in rec["hidden"]:
		if is_instance_valid(n):
			n.visible = false
	var toast = h["toast"]
	if rec["mat"] != null:
		rec["mat"].albedo_color = toast_color(toast)
		rec["mat"].emission_enabled = toast >= BURNT
		rec["mat"].emission = Color(1.0, 0.3, 0.05)
		rec["mat"].emission_energy = 1.2 + sin(clock * 11.0) * 0.4
	if rec["flames"] != null:
		var on = toast >= BURNT
		rec["flames"].visible = on
		if on:
			var i = 0
			for f in rec["flames"].get_children():
				var s = 0.8 + 0.5 * abs(sin(clock * (9.0 + i * 2.3) + i * 1.7))
				f.scale = Vector3(s, s * (1.0 + 0.5 * abs(sin(clock * (7.0 + i)))), s)
				i += 1
	if kind == "m":
		var node = rec["node"]
		var left = 1.0 - 0.3 * h["bites"]
		rec["body"].scale = Vector3(left, 1.0, 1.0)
		rec["body"].translation = Vector3((1.0 - left) * 0.06, 0, 0)
	rec["bites"] = h["bites"]


func _unshow(id):
	var rec = shown.get(id)
	if rec == null:
		return
	if rec["node"] != null and is_instance_valid(rec["node"]):
		rec["node"].queue_free()
	for n in rec["hidden"]:
		if is_instance_valid(n):
			n.visible = true
	shown.erase(id)


# the stick (with its marshmallow), or the s'more, in a Spatial that goes on the hand bone.
# The stick points along the hand bone's -Z, like the game's own rods.
func _make_hold(kind, mallow):
	var root = Spatial.new()
	root.name = "CampingHold"
	var rec = {"node": root, "kind": kind, "mallow": mallow, "mat": null, "flames": null, "body": null, "hidden": [], "hand": null}
	root.transform = hold_transform(kind)
	if kind == "s":
		Shapes.beam(root, Vector3(0, 0, 0.25), Vector3(0, 0, -STICK_LEN + 0.02), 0.014, materials["stick"], 6)
		# a little side twig
		Shapes.beam(root, Vector3(0, 0, -0.55), Vector3(0.07, 0.05, -0.68), 0.008, materials["stick"], 4)
		if mallow:
			var m = SpatialMaterial.new()
			m.roughness = 1.0
			m.albedo_color = toast_color(0.0)
			var puff = Shapes.pill(root, 0.05, 0.07, Vector3(0, 0, -STICK_LEN + 0.07), m, Vector3(PI / 2.0, 0, 0))
			puff.name = "Marshmallow"
			rec["mat"] = m
			var flames = Spatial.new()
			flames.visible = false
			flames.translation = Vector3(0, 0.05, -STICK_LEN + 0.07)
			for i in range(3):
				var f = Shapes.cyl(root, 0.0, 0.03, 0.12, Vector3((i - 1) * 0.03, 0.03 + (i % 2) * 0.03, (i - 1) * 0.015), materials["flame" if i != 1 else "flame2"], Vector3(), 5)
				root.remove_child(f)
				flames.add_child(f)
			root.add_child(flames)
			rec["flames"] = flames
	else:
		# a s'more: cracker, chocolate, marshmallow, cracker
		var body = Spatial.new()
		body.name = "Smore"
		root.add_child(body)
		var m = SpatialMaterial.new()
		m.roughness = 1.0
		m.albedo_color = toast_color(40.0)
		Shapes.box(body, Vector3(0.15, 0.016, 0.15), Vector3(0, -0.04, 0), materials["graham"])
		Shapes.box(body, Vector3(0.13, 0.014, 0.13), Vector3(0, -0.024, 0), materials["choc"])
		var puff = Shapes.box(body, Vector3(0.135, 0.05, 0.135), Vector3(0, 0.007, 0), m)
		puff.name = "SmoreMallow"
		Shapes.box(body, Vector3(0.15, 0.016, 0.15), Vector3(0, 0.044, 0), materials["graham"], Vector3(0, 0.15, 0))
		rec["mat"] = m
		rec["body"] = body
	return rec


# where the held thing sits on the hand bone (found from the real player: the hand bone's own Z points
# forward, so the stick is turned to point forward, a little to the middle and a little down)
const HOLD_BASIS = [Vector3(0.8655, 0.4525, 0.2147), Vector3(0.4337, -0.8915, 0.1308), Vector3(0.2506, -0.0201, -0.9679)]

func hold_transform(kind):
	var basis = Basis(HOLD_BASIS[0], HOLD_BASIS[1], HOLD_BASIS[2])
	if kind == "s":
		return Transform(basis, Vector3(0, 0, 0))
	return Transform(basis, basis.xform(Vector3(0, 0.02, -0.16)))


# the colour of a marshmallow at this much toasting (0 raw .. 100 black)
static func toast_color(t):
	var stops = [[0.0, Color(0.98, 0.96, 0.90)], [GOLD * 0.5, Color(0.96, 0.84, 0.58)], [GOLD, Color(0.90, 0.66, 0.28)], [DARK, Color(0.52, 0.27, 0.10)], [BURNT, Color(0.13, 0.07, 0.04)], [100.0, Color(0.04, 0.03, 0.03)]]
	t = clamp(t, 0.0, 100.0)
	for i in range(1, stops.size()):
		if t <= stops[i][0]:
			var a = stops[i - 1]
			var b = stops[i]
			return a[1].linear_interpolate(b[1], (t - a[0]) / max(0.001, b[0] - a[0]))
	return stops[stops.size() - 1][1]


static func toast_word(t):
	if t < MIN_TOAST:
		return "raw"
	if t < GOLD:
		return "lightly toasted"
	if t < DARK:
		return "golden brown"
	if t < BURNT:
		return "very dark"
	return "burnt"


# --- "E  Take a stick" at the table ---

func _station_action(id):
	var k = hold["kind"]
	match id:
		"sticks":
			if k == "":
				return ["Take a stick", true]
			if k == "stick":
				return ["Put the stick back", true]
		"mallows":
			if k == "stick" and not hold["mallow"]:
				return ["Put a marshmallow on your stick", true]
		"plate":
			if k == "stick" and hold["mallow"]:
				if hold["toast"] >= MIN_TOAST and graham and choc:
					return ["Make a s'more", true]
				return ["Needs a toasted marshmallow, a graham cracker and chocolate", false]
		"graham":
			if k != "smore" and not graham:
				return ["Take a graham cracker", true]
		"choc":
			if k != "smore" and not choc:
				return ["Take some chocolate", true]
	return null


func do_station(id):
	var action = _station_action(id)
	if action == null or not action[1]:
		return false
	match id:
		"sticks":
			if hold["kind"] == "":
				hold = {"kind": "stick", "mallow": false, "toast": 0.0, "bites": 0}
				main._show_toast("Got a stick. Next: a marshmallow.")
			else:
				hold = {"kind": "", "mallow": false, "toast": 0.0, "bites": 0}
			_sfx("equip", 0.9)
		"mallows":
			hold["mallow"] = true
			hold["toast"] = 0.0
			main._show_toast("Marshmallow on! Now hold it over a campfire.")
			_sfx("equip", 1.3)
		"graham":
			graham = true
			_sfx("equip", 1.1)
		"choc":
			choc = true
			_sfx("equip", 0.8)
		"plate":
			var t = hold["toast"]
			hold = {"kind": "smore", "mallow": true, "toast": t, "bites": 0}
			graham = false
			choc = false
			main._show_toast("A " + toast_word(t) + " s'more! E to take a bite.")
			_sfx("equip", 1.5)
	_publish(true)
	return true


func bite():
	if hold["kind"] != "smore":
		return false
	hold["bites"] += 1
	_sfx("jump", 1.7)
	if hold["bites"] >= 3:
		hold = {"kind": "", "mallow": false, "toast": 0.0, "bites": 0}
		main._show_toast("Yum! That's a good s'more.")
	_publish(true)
	return true


func put_away():
	hold = {"kind": "", "mallow": false, "toast": 0.0, "bites": 0}
	graham = false
	choc = false
	_publish(true)


func _input(event):
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if main._typing() or event.scancode != KEY_E:
		return
	if main.tent != null and main.tent.slept_owner != 0:
		return
	if prompt_station != "" and prompt.visible and prompt_key.visible:
		if do_station(prompt_station):
			get_tree().set_input_as_handled()
	elif hold["kind"] == "smore" and main._hud_free(true):
		bite()
		get_tree().set_input_as_handled()


func _sfx(id, pitch):
	var me = _my_player()
	if me != null and me.has_method("_sync_sfx"):
		me._sync_sfx(id, null, pitch)


func _update_prompt(me):
	prompt_station = ""
	prompt_owner = 0
	if me == null or not main._hud_free() or (main.tent != null and main.tent.slept_owner != 0):
		prompt.visible = false
		return
	var size = main._player_size(me)
	var feet = me.global_transform.origin - Vector3.UP * 1.0 * size
	var best = REACH * max(size, 0.8)
	var best_at = Vector3()
	var best_action = null
	for owner in tables.keys():
		var t = tables[owner]
		if not is_instance_valid(t["node"]) or not t["node"].visible:
			continue
		for i in range(STATIONS.size()):
			var action = _station_action(STATIONS[i]["id"])
			if action == null:
				continue
			var at = station_point(t, i)
			var d = Vector2(at.x - feet.x, at.z - feet.z).length()
			if d < best and abs(at.y - feet.y) < 1.6:
				best = d
				prompt_station = STATIONS[i]["id"]
				prompt_owner = owner
				best_at = at + Vector3.UP * 0.45
				best_action = action
	if best_action == null:
		prompt.visible = false
		return
	prompt_key.visible = best_action[1]
	prompt_label.text = best_action[0]
	main._place_at(prompt, best_at)


func _update_hud(me):
	var k = hold["kind"]
	var carrying = []
	if graham:
		carrying.append("graham cracker")
	if choc:
		carrying.append("chocolate")
	if (k == "" and carrying.empty()) or not main._hud_free(true) or (main.tent != null and main.tent.slept_owner != 0):
		hud_panel.visible = false
		return
	hud_panel.visible = true
	var line = ""
	if k == "stick":
		if not hold["mallow"]:
			line = "Take a marshmallow from the table for your stick."
		elif hold["toast"] >= BURNT:
			line = "Oh no, it's on fire! Take a new stick, or make a charcoal s'more."
		elif hold["toast"] >= MIN_TOAST and not (graham and choc):
			line = "Nice! Now get a graham cracker and some chocolate, then go to the plate."
		elif hold["toast"] >= MIN_TOAST:
			line = "Go to the plate in the middle of the table and press E."
		elif campfires(me.get("current_zone") if me != null else null).empty():
			line = "Put down a campfire, then hold your marshmallow over it."
		else:
			line = "Hold your marshmallow over the flames."
	elif k == "smore":
		line = "E: take a bite"
	else:
		line = "Take a stick from the table to start."
	hint_label.text = line
	carry_label.text = ("In your pocket: " + PoolStringArray(carrying).join(" and ")) if not carrying.empty() else ""
	carry_label.visible = not carrying.empty()
	meter.visible = k == "stick" and hold["mallow"]
	if meter.visible:
		meter.update()
	hud_panel.rect_size = Vector2()
	var size = hud_panel.get_viewport_rect().size
	var own = hud_panel.get_combined_minimum_size()
	hud_panel.rect_position = Vector2((size.x - own.x) / 2.0, size.y * 0.8)


# the marshmallow's toasting as a bar: white to gold to brown to black, with a mark where it's best
func _draw_meter():
	var box = meter.rect_size
	var x0 = 6.0
	var x1 = box.x - 6.0
	var y = box.y * 0.5
	var steps = 40
	for i in range(steps):
		var a = x0 + (x1 - x0) * i / steps
		var b = x0 + (x1 - x0) * (i + 1) / steps
		meter.draw_rect(Rect2(a, y - 6, b - a + 0.5, 12), toast_color(100.0 * (i + 0.5) / steps))
	# the golden brown stretch is marked
	var g0 = x0 + (x1 - x0) * GOLD / 100.0
	var g1 = x0 + (x1 - x0) * DARK / 100.0
	meter.draw_rect(Rect2(g0, y - 9, g1 - g0, 2), Color(1.0, 0.9, 0.5, 0.95))
	meter.draw_rect(Rect2(x0 - 1, y - 7, x1 - x0 + 2, 14), Color(1, 1, 1, 0.5), false)
	var at = x0 + (x1 - x0) * clamp(hold["toast"] / 100.0, 0.0, 1.0)
	meter.draw_rect(Rect2(at - 1.5, y - 11, 3, 22), Color(1, 1, 1, 0.95))
	if heat > 0.0:
		meter.draw_rect(Rect2(x0, y + 10, (x1 - x0) * heat, 3), Color(1.0, 0.55, 0.2, 0.9))


func _build_ui():
	prompt = main._panel(0.55)
	prompt.visible = false
	prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row = HBoxContainer.new()
	row.add_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prompt.add_child(row)
	prompt_key = Label.new()
	prompt_key.text = "E"
	prompt_key.add_color_override("font_color", Color(0.55, 1.0, 1.0))
	row.add_child(prompt_key)
	prompt_label = Label.new()
	prompt_label.add_color_override("font_color", Color(1, 1, 1, 0.9))
	row.add_child(prompt_label)
	prompt.rect_scale = Vector2(0.85, 0.85)

	hud_panel = main._panel(0.6)
	hud_panel.visible = false
	hud_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var col = main._column(hud_panel)
	meter = Control.new()
	meter.rect_min_size = Vector2(300, 28)
	meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	meter.connect("draw", self, "_draw_meter")
	col.add_child(meter)
	hint_label = Label.new()
	hint_label.align = Label.ALIGN_CENTER
	hint_label.add_color_override("font_color", Color(1, 1, 1, 0.9))
	col.add_child(hint_label)
	carry_label = Label.new()
	carry_label.align = Label.ALIGN_CENTER
	carry_label.add_color_override("font_color", Color(1.0, 0.9, 0.6, 0.9))
	col.add_child(carry_label)
	main.themed.append(prompt)
	main.themed.append(hud_panel)


# --- helpers ---

func _my_player():
	var list = get_tree().get_nodes_in_group("controlled_player")
	return list[0] if not list.empty() and is_instance_valid(list[0]) else null


func _player_of(id):
	for player in get_tree().get_nodes_in_group("player"):
		if is_instance_valid(player) and player.get("owner_id") != null and int(player.get("owner_id")) == int(id):
			return player
	return null


func _facing(node):
	var f = -node.global_transform.basis.z
	f.y = 0
	return f.normalized() if f.length() > 0.001 else Vector3(0, 0, -1)


func _my_id():
	return main.my_id()


func _read_mine(key):
	return main.read_mine(key)


func _write(key, text):
	main.write(key, text)
