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

const ACTOR_TYPE = "CampingSet.smores_table"
const HOLD_KEY = "campingset_hold"

const PLACE_AHEAD = 1.9      # the middle of a new table, in front of me
const TABLE_LEN = 2.7
const TABLE_DEPTH = 0.95
const TABLE_TOP = 0.81       # the cloth, above the ground
const Spot = preload("res://mods/CampingSet/spot.gd")
# "tip" is how far above the cloth its label points; "stem" is the length of the arrow, so neighbors don't overlap
const STATIONS = [
	{"id": "sticks", "x": -1.0, "name": "STICKS", "tip": 0.7, "stem": 30},
	{"id": "mallows", "x": -0.5, "name": "MARSHMALLOWS", "tip": 0.2, "stem": 80},
	{"id": "plate", "x": 0.0, "name": "PLATE", "tip": 0.1, "stem": 30},
	{"id": "graham", "x": 0.5, "name": "GRAHAM CRACKERS", "tip": 0.2, "stem": 80},
	{"id": "choc", "x": 1.0, "name": "CHOCOLATE", "tip": 0.15, "stem": 30}]
const HUD_SCALE = 0.8        # the box with the toast slider and the pocket list
const HUD_GAP = 10.0         # pixels between that box and the top of the hotbar
const LABEL_SCALE = 0.6
const LABEL_RANGE = 9.0      # the names show when a table is this near
const EAT_TIME = 0.85        # how long one bite takes: the hand comes up to the mouth and back
const LAST_BITE_HOLD = 1.0   # the last bite stays in my hand this long before it's gone, so everyone sees it
const CRUNCH_AT = 0.28        # when in a bite the two crunches sound (seconds), and how far apart
const CRUNCH_GAP = 0.22
const SKELETON_PATH = "body/player_body/Armature/Skeleton"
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
var tables = {}              # actor id -> {"owner", "pos", "yaw", "zone", "node" (the table prop itself)}
var holds = {}               # steam id -> what they hold (parsed), others only
var no_table_for = 0.0       # how long I have held table things with no table anywhere

# what I hold
var hold = {"kind": "", "mallow": false, "toast": 0.0, "bites": 0}
var graham = false           # in my pocket
var choc = false
var hold_text = ""
var last_sent = -100.0
var last_toast_sent = -100.0
var heat = 0.0               # how hot the end of my stick is now, 0..1

var eating = {}              # steam id -> the clock time a bite started
var finish_at = 0.0          # when the last bite is done and the s'more is gone
var crunch_sounds = []
var shown = {}               # steam id -> {"node", "kind", "mallow", "bites", "mat", "flames", "sprite", "scene"}
var materials = {}
var prompt_station = ""
var prompt_owner = 0
var name_labels = []
var outlined = []           # the name labels that still need the game's font with a black outline
var hud_panel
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
	hold_text = ""
	_write(HOLD_KEY, "")


func busy_hands():
	return hold["kind"] != ""


# --- every frame ---

# a stick or a pocketful from a table that is gone has nowhere to go back to: put it away after a moment
func _check_table_left(delta):
	var carrying = hold["kind"] == "stick" or graham or choc
	if carrying and tables.empty() and clock > 3.0:
		no_table_for += delta
		if no_table_for > 2.0:
			put_away()
	else:
		no_table_for = 0.0


func _process(delta):
	clock += delta
	read_timer += delta
	if read_timer >= 0.2:
		read_timer = 0.0
		_read()
	if clock >= next_check:
		next_check = clock + 3.0
		if _read_mine(HOLD_KEY) != hold_text:
			_write(HOLD_KEY, hold_text)
	var me = _my_player()
	_check_table_left(delta)
	_toast_step(me, delta)
	if finish_at > 0.0 and clock >= finish_at:
		finish_at = 0.0
		hold = {"kind": "", "mallow": false, "toast": 0.0, "bites": 0}
		_publish(true)
	_update_holds(me, delta)
	_update_prompt(me)
	_update_labels(me)
	_update_hud(me)


func _read():
	var wanted = {}
	var my_id = _my_id()
	var new_holds = {}
	# the tables are props of the game: every table actor that is alive
	for actor in get_tree().get_nodes_in_group("actor"):
		if not is_instance_valid(actor) or actor.get("actor_type") != ACTOR_TYPE or actor.is_queued_for_deletion():
			continue
		var aid = actor.get("actor_id")
		if aid == null or int(aid) == 0:
			continue
		wanted[int(aid)] = actor
	for player in get_tree().get_nodes_in_group("player"):
		var id = player.get("owner_id")
		if id == null or int(id) <= 0 or int(id) == my_id:
			continue
		var h = parse_hold(main.remote(int(id), HOLD_KEY))
		if h != null:
			new_holds[int(id)] = h
	holds = new_holds
	for aid in tables.keys():
		if not wanted.has(aid) or wanted[aid] != tables[aid]["node"]:
			tables.erase(aid)
	for aid in wanted.keys():
		if not tables.has(aid):
			var actor = wanted[aid]
			var s = {"owner": int(actor.get("owner_id")), "node": actor}
			_build_table(actor, s)
			tables[aid] = s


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


func _build_table(actor, s):
	var root = actor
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
		rec["bites"] = h["bites"]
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
	if kind == "m" and h["bites"] > rec["bites"]:
		eating[id] = clock
		_crunch_at(player)
	if kind == "m":
		_eat_pose(id, player, rec)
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
	if eating.has(id):
		eating.erase(id)
		_arm_clear(_player_of(id) if id != _my_id() else _my_player())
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
	rec["base"] = root.transform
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
				return ["Take a stick", true, "TAKE STICK"]
			if k == "stick":
				return ["Put the stick back", true, "PUT STICK BACK"]
		"mallows":
			if k == "stick" and not hold["mallow"]:
				return ["Put a marshmallow on your stick", true, "ADD MARSHMALLOW"]
		"plate":
			if k == "stick" and hold["mallow"]:
				if hold["toast"] >= MIN_TOAST and graham and choc:
					return ["Make a s'more", true, "MAKE S'MORE"]
				return ["Needs a toasted marshmallow, a graham cracker and chocolate", false, "MAKE S'MORE"]
		"graham":
			if k != "smore" and not graham:
				return ["Take a graham cracker", true, "TAKE GRAHAM CRACKER"]
		"choc":
			if k != "smore" and not choc:
				return ["Take some chocolate", true, "TAKE CHOCOLATE"]
	return null


func do_station(id):
	var action = _station_action(id)
	if action == null or not action[1]:
		return false
	match id:
		"sticks":
			if hold["kind"] == "":
				hold = {"kind": "stick", "mallow": false, "toast": 0.0, "bites": 0}
			else:
				hold = {"kind": "", "mallow": false, "toast": 0.0, "bites": 0}
			_sfx("equip", 0.9)
		"mallows":
			hold["mallow"] = true
			hold["toast"] = 0.0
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
			_sfx("equip", 1.5)
	_publish(true)
	return true


func bite():
	if hold["kind"] != "smore":
		return false
	if hold["bites"] >= 3 or (eating.has(_my_id()) and clock - eating[_my_id()] < EAT_TIME * 0.6):
		return false
	hold["bites"] += 1
	if hold["bites"] >= 3:
		finish_at = clock + LAST_BITE_HOLD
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
	if hold["kind"] == "smore" and main._hud_free(true):
		bite()
		get_tree().set_input_as_handled()


# --- eating: the hand comes up to the mouth with a soft crunch ---

func _arm_bone(player):
	var sk = player.get_node_or_null(SKELETON_PATH)
	if sk == null:
		return null
	var hb = player.get("hand_bone")
	var left = hb != null and str(hb.get("bone_name")).ends_with(".l")
	return [sk, sk.find_bone("arm.l" if left else "arm.r"), sk.find_bone("hand.l" if left else "hand.r"), sk.find_bone("head")]


func _arm_clear(player):
	if player == null or not is_instance_valid(player):
		return
	var b = _arm_bone(player)
	if b != null and b[1] >= 0:
		b[0].set_bone_global_pose_override(b[1], Transform(), 0.0, false)


# swing the arm so the hand reaches the mouth, then back down
func _eat_pose(id, player, rec):
	if not eating.has(id):
		return
	var t = (clock - eating[id]) / EAT_TIME
	if t >= 1.0:
		eating.erase(id)
		_arm_clear(player)
		rec["node"].transform = rec["base"]
		return
	var b = _arm_bone(player)
	if b == null or b[1] < 0 or b[2] < 0 or b[3] < 0:
		return
	var sk = b[0]
	var size = main._player_size(player)
	var amt = sin(clamp(t, 0.0, 1.0) * PI)
	amt = clamp(amt * 1.6, 0.0, 1.0)   # up fast, held there, then down
	var arm = sk.get_bone_global_pose_no_override(b[1])
	var hand = sk.get_bone_global_pose_no_override(b[2]).origin
	var head = sk.global_transform.xform(sk.get_bone_global_pose_no_override(b[3]).origin)
	var fwd = -player.global_transform.basis.z.normalized()
	var mouth = sk.global_transform.affine_inverse().xform(head + fwd * 0.5 * size + Vector3.UP * 0.0 * size)
	# the arm can't reach the face of that big head, so the food itself goes the rest of the way to the mouth
	var mouth_world = sk.global_transform.xform(mouth)
	var rest_world = rec["node"].get_parent().global_transform.xform(rec["base"].origin)
	rec["node"].global_transform.origin = rest_world.linear_interpolate(mouth_world, smoothstep(0.0, 1.0, amt))
	var v1 = (hand - arm.origin).normalized()
	var v2 = (mouth - arm.origin).normalized()
	# first the arm swings up and forward, then in toward the middle (that way it goes round the front of the body,
	# not through it): the pitch makes it as high as the mouth, the turn lines it up with the mouth
	var r = Vector2(v1.y, v1.z).length()
	if r < 0.001:
		return
	var phi = atan2(v1.z, v1.y)
	var pitch = acos(clamp(v2.y / r, -1.0, 1.0)) - phi
	var up = Basis(Vector3(1, 0, 0), pitch)
	var v1b = up.xform(v1)
	var turn = atan2(v2.x, v2.z) - atan2(v1b.x, v1b.z)
	turn = fposmod(turn + PI, TAU) - PI
	pitch = fposmod(pitch + PI, TAU) - PI
	var rot = Transform(Basis(Vector3(0, 1, 0), turn * amt) * Basis(Vector3(1, 0, 0), pitch * amt), Vector3())
	var pose = Transform(Basis(), arm.origin) * rot * Transform(Basis(), -arm.origin) * arm
	sk.set_bone_global_pose_override(b[1], pose, 1.0, true)


# One crunch, made from scratch to match a crunchy-bite recording: about 30 tiny cracks over 0.15 s (each a 1-2 ms
# snap of noise), every crack ringing three "shell" tones that die away quickly, the low one (1.25 kHz) longest.
const CRUNCH_TONES = [[1250.0, 0.009, 1.0], [1500.0, 0.005, 0.25]]   # pitch, ring time, loudness
const CRUNCH_SNAP = 0.24      # how loud the bright snap of each crack is, next to the ring

func _make_crunch(seed_value = 7):
	var rate = 22050
	var n = int(rate * 0.22)
	var rng = RandomNumberGenerator.new()
	rng.seed = seed_value
	# when each crack happens and how hard
	var cracks = []
	var time = 0.0
	var big = rng.randi_range(8, 18)
	var group = 1.0
	for k in range(30):
		# the cracks come in little clusters, like the shell giving way in pieces
		if rng.randf() < 0.18:
			time += rng.randf_range(0.008, 0.016)
			group = rng.randf_range(0.5, 1.0)
		else:
			time += rng.randf_range(0.0015, 0.005)
		var amp = rng.randf_range(0.4, 1.0) * group
		if k == big:
			amp = 1.0
		amp *= 1.0 if time < 0.11 else exp(-(time - 0.11) * 25.0)
		cracks.append([int(time * rate), amp])
	# the snap that starts each crack
	var push = []
	push.resize(n)
	for i in range(n):
		push[i] = 0.0
	for c in cracks:
		var len_c = int(rate * rng.randf_range(0.001, 0.003))
		for j in range(len_c):
			if c[0] + j < n:
				push[c[0] + j] += c[1] * rng.randf_range(-1.0, 1.0) * exp(-float(j) / (len_c * 0.4))
	# ring the tones
	var out = []
	out.resize(n)
	# the snap: the crack noise with its rumble taken out
	var lowp = 0.0
	for i in range(n):
		lowp += (push[i] - lowp) * 0.45
		out[i] = (push[i] - lowp) * CRUNCH_SNAP
	for tone in CRUNCH_TONES:
		var rr = exp(-1.0 / (tone[1] * rate))
		var coef = 2.0 * rr * cos(TAU * tone[0] / rate)
		var gain = tone[2] * (1.0 - rr) * 2.0
		var y1 = 0.0
		var y2 = 0.0
		for i in range(n):
			var y = coef * y1 - rr * rr * y2 + push[i]
			y2 = y1
			y1 = y
			out[i] += y * gain
	var peak = 0.0001
	for v in out:
		peak = max(peak, abs(v))
	var data = PoolByteArray()
	for v in out:
		var s = int(clamp(v / peak * 0.7, -1.0, 1.0) * 32000.0)
		if s < 0:
			s += 65536
		data.append(s & 255)
		data.append(s >> 8)
	var snd = AudioStreamSample.new()
	snd.format = AudioStreamSample.FORMAT_16_BITS
	snd.mix_rate = rate
	snd.stereo = false
	snd.data = data
	return snd


# two crunches for each bite, one after the other (with a different sound each)
func _crunch_at(player):
	if crunch_sounds.empty():
		crunch_sounds = [_make_crunch(7), _make_crunch(19)]
	for k in range(2):
		_one_crunch(player, k, CRUNCH_AT + k * CRUNCH_GAP)


func _one_crunch(player, k, delay):
	yield(get_tree().create_timer(delay), "timeout")
	if player == null or not is_instance_valid(player):
		return
	var p = AudioStreamPlayer3D.new()
	p.stream = crunch_sounds[k]
	p.unit_db = -5.0
	p.unit_size = 5.0
	p.pitch_scale = rand_range(0.96, 1.04)
	player.add_child(p)
	p.translation = Vector3(0, 1.0, 0)
	p.connect("finished", p, "queue_free")
	p.play()


func _sfx(id, pitch):
	var me = _my_player()
	if me != null and me.has_method("_sync_sfx"):
		me._sync_sfx(id, null, pitch)


func _update_prompt(me):
	prompt_station = ""
	prompt_owner = 0
	var show = me != null and main._hud_free() and (main.tent == null or main.tent.slept_owner == 0)
	var size = main._player_size(me) if me != null else 1.0
	var feet = me.global_transform.origin - Vector3.UP * 1.0 * size if me != null else Vector3()
	var best = REACH * max(size, 0.8)
	var best_action = null
	var best_spot = null
	for owner in tables.keys():
		var t = tables[owner]
		if not is_instance_valid(t["node"]):
			continue
		if not t.has("spots") or not is_instance_valid(t["spots"][0]):
			t["spots"] = []
			for i in range(STATIONS.size()):
				t["spots"].append(Spot.make(t["node"], self, STATIONS[i]["id"], Vector3(0.6, 1.4, 1.7), Vector3(STATIONS[i]["x"], TABLE_TOP + 0.4, 0), "INTERACT"))
		for spot in t["spots"]:
			spot.visible = false
		if not show or not t["node"].visible:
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
				best_action = action
				best_spot = t["spots"][i]
	# only the nearest station is on, so the game's prompt always names the right one
	if best_spot != null:
		best_spot.text = best_action[2]
		best_spot.visible = true


# called by a station's spot when E is pressed on it
func spot_used(key):
	if main.tent != null and main.tent.slept_owner != 0:
		return
	var action = _station_action(key)
	if action == null:
		return
	if not action[1]:
		return
	do_station(key)


func _update_hud(me):
	var k = hold["kind"]
	var carrying = []
	if graham:
		carrying.append("graham cracker")
	if choc:
		carrying.append("chocolate")
	var meter_on = k == "stick" and hold["mallow"]
	var calm = main._hud_free(true) and (main.tent == null or main.tent.slept_owner == 0)
	if not calm or (carrying.empty() and not meter_on):
		hud_panel.visible = false
		return
	hud_panel.visible = true
	carry_label.text = "In your pocket: " + PoolStringArray(carrying).join(" and ")
	carry_label.visible = not carrying.empty()
	meter.visible = meter_on
	if meter_on:
		meter.update()
	_place_hud(hud_panel)


# a box just above the game's hotbar, in the middle
func _place_hud(panel):
	panel.rect_size = Vector2()
	var size = panel.get_viewport_rect().size
	var own = panel.get_combined_minimum_size()
	panel.rect_scale = Vector2(HUD_SCALE, HUD_SCALE)
	panel.rect_position = Vector2((size.x - own.x * HUD_SCALE) / 2.0, main.hud_top() - HUD_GAP - own.y * HUD_SCALE)


# --- the names over the table, each with an arrow pointing down at its things ---

func _update_labels(me):
	_outline_fonts()
	var near = null
	if me != null and main._hud_free() and (main.tent == null or main.tent.slept_owner == 0):
		var best = LABEL_RANGE
		for owner in tables.keys():
			var t = tables[owner]
			if not is_instance_valid(t["node"]) or not t["node"].visible:
				continue
			var d = (t["node"].global_transform.origin - me.global_transform.origin).length()
			if d < best:
				best = d
				near = t
	for i in range(STATIONS.size()):
		var label = name_labels[i]
		if near == null:
			label.visible = false
			continue
		var at = near["node"].global_transform.xform(Vector3(STATIONS[i]["x"], TABLE_TOP + STATIONS[i]["tip"], 0))
		main._place_at(label, at)


func _outline_fonts():
	if outlined.empty() or main.theme_applied != true:
		return
	var hud = main._get_hud()
	var root = hud.get_node_or_null("main") if hud != null else null
	var font = root.theme.get_default_font() if root != null and root.theme != null else null
	if font == null:
		font = outlined[0].get_font("font")
	if font is DynamicFont:
		font = font.duplicate()
		font.outline_size = 3
		font.outline_color = Color(0, 0, 0)
	for l in outlined:
		l.add_font_override("font", font)
	outlined = []


class Arrow extends Control:
	var shade = Color(1, 1, 1)
	func _draw():
		var w = rect_size.x
		var h = rect_size.y
		var edge = Color(0, 0, 0)
		draw_line(Vector2(w / 2.0, 0), Vector2(w / 2.0, h - 7), edge, 5.0)
		draw_colored_polygon(PoolVector2Array([Vector2(w / 2.0 - 9, h - 10), Vector2(w / 2.0 + 9, h - 10), Vector2(w / 2.0, h + 1)]), edge)
		draw_line(Vector2(w / 2.0, 0), Vector2(w / 2.0, h - 7), shade, 2.0)
		draw_colored_polygon(PoolVector2Array([Vector2(w / 2.0 - 6, h - 9), Vector2(w / 2.0 + 6, h - 9), Vector2(w / 2.0, h)]), shade)


func _build_labels():
	for i in range(STATIONS.size()):
		var box = VBoxContainer.new()
		box.add_constant_override("separation", 0)
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.visible = false
		var l = Label.new()
		l.text = STATIONS[i]["name"]
		l.align = Label.ALIGN_CENTER
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.add_color_override("font_color", Color(1, 1, 1))
		l.add_color_override("font_outline_modulate", Color(0, 0, 0))
		box.add_child(l)
		outlined.append(l)
		var arrow = Arrow.new()
		arrow.rect_min_size = Vector2(20, STATIONS[i]["stem"])
		arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(arrow)
		box.rect_scale = Vector2(LABEL_SCALE, LABEL_SCALE)
		main.layer.add_child(box)
		main.themed.append(box)
		name_labels.append(box)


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
	hud_panel = main._panel(0.6)
	hud_panel.visible = false
	hud_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var col = main._column(hud_panel)
	meter = Control.new()
	meter.rect_min_size = Vector2(300, 28)
	meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	meter.connect("draw", self, "_draw_meter")
	col.add_child(meter)
	carry_label = Label.new()
	carry_label.align = Label.ALIGN_CENTER
	carry_label.add_color_override("font_color", Color(1.0, 0.9, 0.6, 0.9))
	col.add_child(carry_label)
	main.themed.append(hud_panel)
	_build_labels()


# --- helpers ---

func _my_player():
	var list = get_tree().get_nodes_in_group("controlled_player")
	return list[0] if not list.empty() and is_instance_valid(list[0]) else null


func _player_of(id):
	for player in get_tree().get_nodes_in_group("player"):
		if is_instance_valid(player) and player.get("owner_id") != null and int(player.get("owner_id")) == int(id):
			return player
	return null


func _my_id():
	return main.my_id()


func _read_mine(key):
	return main.read_mine(key)


func _write(key, text):
	main.write(key, text)
