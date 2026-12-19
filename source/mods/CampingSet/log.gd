extends Node

# The log: a fallen log you can sit on, two people to a log. It is a prop of the game (placed from the props menu).
# Sitting uses the game's own "sitting" pose, which the game already sends to everybody, so other players see you sit
# (with or without this mod). What this file does: put me on the log, hold me there, and keep two to a log.
# Who sits where travels in the lobby member data (key campingset_sit = "1;<log actor id>;<seat 0 or 1>").

const Shapes = preload("res://mods/CampingSet/shapes.gd")

const Spot = preload("res://mods/CampingSet/spot.gd")
const ACTOR_TYPE = "CampingSet.log"
const SIT_KEY = "campingset_sit"
const HALF_LEN = 1.3          # the log is 2.6 long, along its X axis
const RADIUS = 0.3
const LOG_TOP = 0.56          # the top of the log above the ground
const NOTCH_DEPTH = 0.08      # each seat is a flat notch cut this deep into the top of the log
const NOTCH_HALF = 0.22       # half the width of a notch, along the log
const SEAT_TOP = LOG_TOP - NOTCH_DEPTH   # the flat seat in the notch
const SEAT_X = [-0.6, 0.6]
const SIT_UP = 1.0            # my origin above the seat (times my size): the game puts the feet 1.0 x size below the
                              # player's origin, and its sit pose rests the hips at the feet
const REACH_SIDE = 1.0        # how far from the log's side the "E  Sit" prompt shows
const REACH_END = 0.5

var main
var clock = 0.0
var read_timer = 0.0
var next_check = 0.0
var logs = {}                 # actor id -> {"owner", "node"}
var seats = {}                # "<actor id>:<seat>" -> steam id sitting there
var seat_owner = 0            # the actor id of the log I sit on (0 = none)
var seat_slot = -1
var seat_side = 1.0           # which side of the log I face: +1 is its +Z side, -1 its -Z side
var seat_text = ""
var was_gravity = false
var woke_at = 0.0
var sat_at = 0.0
var materials = {}
var prompt_owner = 0
var prompt_slot = -1
var prompt_side = 1.0


func _ready():
	process_priority = 100   # after the players have moved, so the seat has the last word
	_make_materials()


func _exit_tree():
	if seat_owner != 0:
		_stand(true)
	seat_text = ""
	_write(SIT_KEY, "")


func _process(delta):
	clock += delta
	read_timer += delta
	if read_timer >= 0.2:
		read_timer = 0.0
		_read()
	if clock >= next_check:
		next_check = clock + 3.0
		if _read_mine(SIT_KEY) != seat_text:
			_write(SIT_KEY, seat_text)
	_update_prompt()


func _physics_process(_delta):
	if seat_owner == 0:
		return
	var me = _my_player()
	if me == null or not logs.has(seat_owner) or not is_instance_valid(logs[seat_owner]["node"]):
		_stand(false)
		return
	# the game got me up (jump, or the sit emote)
	if me.get("sitting") != true:
		_stand(false)
		return
	_hold(me)


func _read():
	var wanted = {}
	var new_seats = {}
	var my_id = _my_id()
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
		var s = main.remote(int(id), SIT_KEY).split(";")
		if s.size() >= 3 and s[0] == "1":
			var key = s[1] + ":" + s[2]
			# two on one seat: the lower steam id keeps it
			if not new_seats.has(key) or int(id) < new_seats[key]:
				new_seats[key] = int(id)
	if seat_owner != 0:
		var mine = str(seat_owner) + ":" + str(seat_slot)
		if new_seats.has(mine) and new_seats[mine] < my_id:
			_stand(false)
		else:
			new_seats[mine] = my_id
	seats = new_seats
	for aid in logs.keys():
		if not wanted.has(aid) or wanted[aid] != logs[aid]["node"]:
			logs.erase(aid)
	for aid in wanted.keys():
		if not logs.has(aid):
			var actor = wanted[aid]
			_build_log(actor)
			logs[aid] = {"owner": int(actor.get("owner_id")), "node": actor}


# --- the log itself, made from simple shapes ---

func _make_materials():
	materials["bark"] = Shapes.mat(Color(0.42, 0.29, 0.18))
	materials["bark_dark"] = Shapes.mat(Color(0.30, 0.20, 0.12))
	materials["wood"] = Shapes.mat(Color(0.86, 0.68, 0.45))
	materials["ring"] = Shapes.mat(Color(0.68, 0.48, 0.28))
	materials["moss"] = Shapes.mat(Color(0.35, 0.55, 0.25))


func _build_log(root):
	var y = RADIUS - 0.02
	var cut = LOG_TOP - NOTCH_DEPTH - y      # the seat's height above the log's middle
	# the trunk, lying along X: whole pieces between and outside the seats, and a notched piece at each seat
	var edges = [-HALF_LEN]
	for sx in SEAT_X:
		edges.append(sx - NOTCH_HALF)
		edges.append(sx + NOTCH_HALF)
	edges.append(HALF_LEN)
	for k in range(0, edges.size(), 2):
		var x0 = edges[k]
		var x1 = edges[k + 1]
		Shapes.cyl(root, RADIUS, RADIUS, x1 - x0, Vector3((x0 + x1) / 2.0, y, 0), materials["bark"], Vector3(0, 0, PI / 2.0), 14)
	for sx in SEAT_X:
		_notched(root, sx - NOTCH_HALF, sx + NOTCH_HALF, y, cut)
	# the cut ends, with a ring in them
	for end in [-1.0, 1.0]:
		Shapes.cyl(root, RADIUS * 0.93, RADIUS * 0.93, 0.02, Vector3(end * (HALF_LEN + 0.005), y, 0), materials["wood"], Vector3(0, 0, PI / 2.0), 14)
		Shapes.cyl(root, RADIUS * 0.55, RADIUS * 0.55, 0.024, Vector3(end * (HALF_LEN + 0.008), y, 0), materials["ring"], Vector3(0, 0, PI / 2.0), 12)
		Shapes.cyl(root, RADIUS * 0.58, RADIUS * 0.58, 0.026, Vector3(end * (HALF_LEN + 0.011), y, 0), materials["wood"], Vector3(0, 0, PI / 2.0), 12)
		Shapes.cyl(root, RADIUS * 0.2, RADIUS * 0.2, 0.028, Vector3(end * (HALF_LEN + 0.014), y, 0), materials["ring"], Vector3(0, 0, PI / 2.0), 8)
	# bark ridges along it (broken where they'd cross a notch), a stub of a branch and a bit of moss
	for i in range(5):
		var a = TAU * i / 5.0 + 0.3
		var h = sin(a) * RADIUS * 1.0
		var z = cos(a) * RADIUS * 1.0
		var runs = [[-HALF_LEN + 0.1, HALF_LEN - 0.1]]
		if h > cut - 0.02:
			runs = [[-HALF_LEN + 0.1, edges[1]], [edges[2], edges[3]], [edges[4], HALF_LEN - 0.1]]
		for r in runs:
			Shapes.beam(root, Vector3(r[0], y + h, z), Vector3(r[1], y + h, z), 0.03, materials["bark_dark"], 5)
	Shapes.cyl(root, 0.05, 0.08, 0.2, Vector3(-0.2, y + RADIUS * 0.8, RADIUS * 0.7), materials["bark_dark"], Vector3(0.9, 0, 0), 7)
	Shapes.ball(root, 0.16, Vector3(0.95, LOG_TOP - 0.01, -0.1), materials["moss"], Vector3(1.4, 0.25, 0.9), 8)


# A piece of the log from x0 to x1 with its top sliced off flat at height cut (above the middle at height y):
# bark round the sides and bottom, bare wood on the flat seat and on the two walls of the notch.
func _notched(root, x0, x1, y, cut):
	var sides = 28
	var start = asin(clamp(cut / RADIUS, -1.0, 1.0))     # where the cut meets the round side
	var arc = []
	for i in range(sides + 1):
		var a = PI - start + (TAU - (PI - 2.0 * start)) * i / float(sides)   # round the bottom, from one cut edge to the other
		arc.append(Vector2(cos(a) * RADIUS, sin(a) * RADIUS))
	var bark = []
	for i in range(sides):
		var p = arc[i]
		var q = arc[i + 1]
		_both(bark, Vector3(x0, y + p.y, p.x), Vector3(x1, y + p.y, p.x), Vector3(x1, y + q.y, q.x), Vector3(x0, y + q.y, q.x))
	Shapes.tris(bark, materials["bark"], root)
	var wood = []
	var l = arc[0]
	var r = arc[sides]
	_both(wood, Vector3(x0, y + cut, l.x), Vector3(x1, y + cut, l.x), Vector3(x1, y + cut, r.x), Vector3(x0, y + cut, r.x))
	# the walls: the part of the round end above the seat
	for x in [x0 + 0.002, x1 - 0.002]:
		var wall = []
		for i in range(12):
			var a0 = start + (PI - 2.0 * start) * i / 12.0
			var a1 = start + (PI - 2.0 * start) * (i + 1) / 12.0
			var c = Vector3(x, y + cut, 0)
			var p0 = Vector3(x, y + sin(a0) * RADIUS * 1.01, cos(a0) * RADIUS * 1.01)
			var p1 = Vector3(x, y + sin(a1) * RADIUS * 1.01, cos(a1) * RADIUS * 1.01)
			wood.append_array([c, p0, p1, c, p1, p0])
		wood.append_array(wall)
	Shapes.tris(wood, materials["wood"], root)


# both faces of a quad, so it shows from either side
func _both(out, a, b, c, d):
	out.append_array([a, b, c, a, c, d, a, c, b, a, d, c])


# --- sitting down and getting up ---

# where a sitter's hips are, in the world
func _seat_point(node, slot, side):
	return node.global_transform.xform(Vector3(SEAT_X[slot], SEAT_TOP, side * 0.04))


func sit(actor_id, slot, side):
	var me = _my_player()
	if me == null or not logs.has(actor_id) or seat_owner != 0:
		return
	if main.tent != null and main.tent.slept_owner != 0:
		return
	seat_owner = actor_id
	sat_at = clock
	seat_slot = slot
	seat_side = side
	was_gravity = me.get("gravity_disable") == true
	seat_text = "1;" + str(actor_id) + ";" + str(slot)
	_write(SIT_KEY, seat_text)
	me.set("sitting", true)
	_sfx("equip", 0.8)
	_hold(me)


func _hold(me):
	var s = logs[seat_owner]
	var node = s["node"]
	var size = main._player_size(me)
	var basis = node.global_transform.basis.orthonormalized()
	var out = basis.xform(Vector3(0, 0, seat_side))
	me.set("gravity_disable", true)
	me.set("velocity", Vector3.ZERO)
	me.set("gravity_vec", Vector3.ZERO)
	me.global_transform.origin = _seat_point(node, seat_slot, seat_side) + Vector3.UP * SIT_UP * size
	# facing outward (the player looks along its -Z)
	me.rotation.y = atan2(-out.x, -out.z)


func _stand(quiet):
	var me = _my_player()
	var aid = seat_owner
	var slot = seat_slot
	var side = seat_side
	seat_owner = 0
	seat_slot = -1
	seat_text = ""
	woke_at = clock
	_write(SIT_KEY, "")
	if me == null or not is_instance_valid(me):
		return
	me.set("sitting", false)
	me.set("gravity_disable", was_gravity)
	if not quiet and logs.has(aid) and is_instance_valid(logs[aid]["node"]):
		var size = main._player_size(me)
		var spot = logs[aid]["node"].global_transform.xform(Vector3(SEAT_X[slot] if slot >= 0 else 0.0, 0, side * (RADIUS + 0.6)))
		spot.y = _ground_y(spot, logs[aid]["node"].global_transform.origin.y)
		me.global_transform.origin = spot + Vector3.UP * (1.0 * size + 0.1)
		me.set("gravity_vec", Vector3.ZERO)


func _input(event):
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if event.scancode != KEY_E or main._typing():
		return
	if seat_owner != 0:
		# a s'more in hand: E takes a bite (the table's script), so stand with the jump key instead
		if main.camp != null and main.camp.hold["kind"] == "smore":
			return
		if clock - sat_at > 0.4:
			_stand(false)
			get_tree().set_input_as_handled()


func _sfx(id, pitch):
	var me = _my_player()
	if me != null and me.has_method("_sync_sfx"):
		me._sync_sfx(id, null, pitch)


func _ground_y(at, fallback):
	var world = get_tree().root.get_world()
	var space = world.direct_space_state if world != null else null
	if space == null:
		return fallback
	var hit = space.intersect_ray(at + Vector3.UP * 3.0, at + Vector3.DOWN * 6.0, [], 1)
	return hit["position"].y if hit.has("position") else fallback


# --- the game's own [E] prompt by the log ---

func _update_prompt():
	prompt_owner = 0
	prompt_slot = -1
	var me = _my_player()
	var show = me != null and seat_owner == 0 and main._hud_free() and (main.tent == null or main.tent.slept_owner == 0)
	var size = main._player_size(me) if me != null else 1.0
	var feet = me.global_transform.origin - Vector3.UP * 1.0 * size if me != null else Vector3()
	for aid in logs.keys():
		var node = logs[aid]["node"]
		if not is_instance_valid(node):
			continue
		var s = logs[aid]
		if not s.has("spot") or not is_instance_valid(s["spot"]):
			s["spot"] = Spot.make(node, self, str(aid), Vector3(2.0 * (HALF_LEN + REACH_END), 2.0, 2.0 * (RADIUS + REACH_SIDE)), Vector3(0, 1.0, 0), "SIT")
		var spot = s["spot"]
		spot.visible = false
		if not show or not node.visible:
			continue
		var local = node.global_transform.affine_inverse().xform(feet)
		if abs(local.x) > HALF_LEN + REACH_END or abs(local.z) > RADIUS + REACH_SIDE or abs(local.y) > 1.4:
			continue
		var side = 1.0 if local.z >= 0.0 else -1.0
		var best = 1.0e9
		var slot_here = -1
		for slot in range(2):
			if seats.has(str(aid) + ":" + str(slot)):
				continue
			var d = abs(local.x - SEAT_X[slot])
			if d < best:
				best = d
				slot_here = slot
		spot.text = "SIT" if slot_here >= 0 else "LOG FULL"
		spot.visible = true
		if slot_here >= 0 and prompt_owner == 0:
			prompt_owner = aid
			prompt_slot = slot_here
			prompt_side = side


# called by the spot when E is pressed on it
func spot_used(_key):
	if prompt_owner != 0 and clock - woke_at > 0.4:
		sit(prompt_owner, prompt_slot, prompt_side)


# --- helpers ---

func _my_player():
	var list = get_tree().get_nodes_in_group("controlled_player")
	return list[0] if not list.empty() and is_instance_valid(list[0]) else null


func _my_id():
	return main.my_id()


func _read_mine(key):
	return main.read_mine(key)


func _write(key, text):
	main.write(key, text)
