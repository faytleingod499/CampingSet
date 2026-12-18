extends Node

# CampingSet: the tent
#
# Anyone with the mod can pitch a tent (CampingSet menu > Pitch a tent). It goes up a few steps in front
# of them with the door facing them. Walk up to it and press E to crawl in and lie down on one of the two
# sleeping bags; press E (or Space) to get up. Two people fit, so bring a friend.
#
# The one sleeping really lies there: the mod puts their own character on the bag every frame and the game
# sends that to everyone as usual. Everyone with the mod sees the tent, and sees the sleepers lying on their
# backs with little Zs floating up (the body is laid down with a pose on the pelvis, like the swing set and
# the hugs, so the game's own player, camera and collision are left alone). Players without the mod see the
# sleeper standing where the tent is.
#
# Lobby member data:
#   "campingset_tent":   1;<x>;<y>;<z>;<yaw>;<zone>;<zone owner>     my tent, where it stands
#   "campingset_sleep":  1;<owner's steam id>;<bag 0 or 1>            the bag I'm lying on

const Shapes = preload("res://mods/CampingSet/shapes.gd")

const TENT_KEY = "campingset_tent"
const SLEEP_KEY = "campingset_sleep"
const SKELETON_PATH = "body/player_body/Armature/Skeleton"

const HALF_W = 1.55          # the tent is this wide at the ground, each side of the middle
const HALF_L = 1.85          # and this long, each way from the middle
const HEIGHT = 2.15          # the ridge
const PLACE_AHEAD = 2.7      # the middle of a new tent, in front of me (the door is then a step away)
const BAG_X = [-0.62, 0.62]  # the two sleeping bags
const BAG_Z = 0.05
const BAG_TOP = 0.2          # the top of a bag above the ground
const LIE_UP = 0.24          # my hips above the bag (times my size)
const ENTER_SIDE = 0.8       # how far outside the tent walls the "E  Sleep" prompt shows
const ENTER_FRONT = 1.4      # and in front of the door

var main                     # the CampingSet main node
var clock = 0.0
var read_timer = 0.0
var next_check = 0.0
var tents = {}               # owner id -> {"pos", "yaw", "zone", "zone_owner", "text", "node", "light"}
var beds = {}                # "<owner>:<bag>" -> steam id lying there

var my_tent_text = ""
var slept_owner = 0          # whose tent I'm in (0 = none)
var slept_bag = -1
var bed_text = ""
var was_locked = false
var was_gravity = false
var woke_at = 0.0

var lying = {}               # steam id -> skeleton I'm laying down
var zzz = {}                 # steam id -> {"node", "sprites"}
var prompt
var prompt_label
var prompt_owner = 0
var prompt_bag = -1
var hud_panel
var hint_label
var materials = {}
var z_texture = null


func _ready():
	process_priority = 100   # after the players have moved, so the bed has the last word
	_make_materials()
	_build_ui()


func _exit_tree():
	for id in lying.keys():
		_unlie(lying[id])
	lying = {}
	if slept_owner != 0:
		_wake(false)
	for id in zzz.keys():
		if is_instance_valid(zzz[id]["node"]):
			zzz[id]["node"].queue_free()
	zzz = {}
	my_tent_text = ""
	bed_text = ""
	_write(TENT_KEY, "")
	_write(SLEEP_KEY, "")


# --- pitching and packing up ---

func has_tent():
	return my_tent_text != ""


func place_tent():
	var me = _my_player()
	if me == null:
		return
	if slept_owner != 0:
		return
	var size = main._player_size(me)
	var f = _facing(me)
	var feet = me.global_transform.origin - Vector3.UP * 1.0 * size
	var at = feet + f * PLACE_AHEAD * max(size, 0.8)
	at.y = _ground_y(at, feet.y)
	var yaw = atan2(f.x, f.z)   # the door (the -Z end) faces me
	my_tent_text = "1;%.2f;%.2f;%.2f;%.3f;%s;%d" % [at.x, at.y, at.z, yaw, str(me.get("current_zone")), int(me.get("current_zone_owner") if me.get("current_zone_owner") != null else -1)]
	_write(TENT_KEY, my_tent_text)
	main._show_toast("Tent up! Walk to the door and press E to sleep.")


func remove_tent():
	if slept_owner == _my_id() and slept_owner != 0:
		_wake(false)
	my_tent_text = ""
	_write(TENT_KEY, "")
	main._show_toast("Tent packed up.")


# down onto whatever is under that spot, so it doesn't float or sink on a slope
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
	# make sure what I said stuck (a write made while joining a lobby is lost)
	if clock >= next_check:
		next_check = clock + 3.0
		if _read_mine(TENT_KEY) != my_tent_text:
			_write(TENT_KEY, my_tent_text)
		if _read_mine(SLEEP_KEY) != bed_text:
			_write(SLEEP_KEY, bed_text)
	_update_prompt()
	_update_hud()


func _physics_process(delta):
	var me = _my_player()
	var now = {}
	for owner in tents.keys():
		_dress(owner, me, now)
	if slept_owner != 0:
		_rest(me)
	# whoever got up stands again
	for id in lying.keys():
		if not now.has(id):
			_unlie(lying[id])
	lying = now
	_update_zzz(me)


func _read():
	var lobby = _lobby()
	var wanted = {}
	var new_beds = {}
	var my_id = _my_id()
	if my_tent_text != "":
		wanted[my_id] = my_tent_text
	for player in get_tree().get_nodes_in_group("player"):
		var id = player.get("owner_id")
		if id == null or int(id) <= 0 or int(id) == my_id:
			continue
		var t = main.remote(int(id), TENT_KEY)
		if t.begins_with("1;"):
			wanted[int(id)] = t
		var s = main.remote(int(id), SLEEP_KEY).split(";")
		if s.size() >= 3 and s[0] == "1":
			var key = s[1] + ":" + s[2]
			# two on one bag: the lower steam id keeps it
			if not new_beds.has(key) or int(id) < new_beds[key]:
				new_beds[key] = int(id)
	if slept_owner != 0:
		var mine = str(slept_owner) + ":" + str(slept_bag)
		if new_beds.has(mine) and new_beds[mine] < my_id:
			main._show_toast("Someone else was already in that bed.")
			_wake(false)
		else:
			new_beds[mine] = my_id
	beds = new_beds

	for owner in tents.keys():
		if not wanted.has(owner) or wanted[owner] != tents[owner]["text"]:
			if is_instance_valid(tents[owner]["node"]):
				tents[owner]["node"].queue_free()
			tents.erase(owner)
	for owner in wanted.keys():
		if not tents.has(owner):
			var s = parse_tent(wanted[owner])
			if s != null:
				s["text"] = wanted[owner]
				_build_tent(owner, s)
				tents[owner] = s
	# the tent I'm in went away
	if slept_owner != 0 and not tents.has(slept_owner):
		_wake(false)


# what another player says about their tent is read with care: numbers must be real and not absurd
func parse_tent(text):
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


# --- the tent itself, made from simple shapes ---

func _make_materials():
	materials["canvas"] = Shapes.mat(Color(0.93, 0.50, 0.17))
	materials["canvas_in"] = Shapes.mat(Color(0.97, 0.88, 0.66))
	materials["flap"] = Shapes.mat(Color(0.80, 0.34, 0.12))
	materials["floor"] = Shapes.mat(Color(0.50, 0.40, 0.29))
	materials["pole"] = Shapes.mat(Color(0.55, 0.38, 0.22))
	materials["rope"] = Shapes.mat(Color(0.86, 0.82, 0.70))
	materials["peg"] = Shapes.mat(Color(0.35, 0.25, 0.16))
	materials["bag0"] = Shapes.mat(Color(0.22, 0.42, 0.80))
	materials["bag1"] = Shapes.mat(Color(0.22, 0.62, 0.42))
	materials["fold"] = Shapes.mat(Color(0.95, 0.93, 0.85))
	materials["pillow"] = Shapes.mat(Color(0.97, 0.95, 0.88))
	materials["z"] = _z_material()


func _z_material():
	z_texture = Shapes.glyph_texture([
		"xxxxxxx",
		".....xx",
		"....xx.",
		"...xx..",
		"..xx...",
		"xx.....",
		"xxxxxxx"], Color(1, 1, 1, 1))
	var m = SpatialMaterial.new()
	m.flags_unshaded = true
	m.flags_transparent = true
	m.params_billboard_mode = SpatialMaterial.BILLBOARD_ENABLED
	m.flags_do_not_receive_shadows = true
	m.albedo_texture = z_texture
	m.albedo_color = Color(0.85, 0.97, 1.0, 0.9)
	return m


func _build_tent(owner, s):
	var me = _my_player()
	var parent = me.get_parent() if me != null else get_tree().root
	var root = Spatial.new()
	root.name = "CampingTent"
	parent.add_child(root)
	root.global_transform = Transform(Basis(Vector3.UP, s["yaw"]), s["pos"])
	var W = HALF_W
	var L = HALF_L
	var H = HEIGHT
	var Lf = -L   # the door end
	var Lb = L

	# the two roof slopes and the closed back (one mesh, seen from outside orange, from inside cream)
	var canvas = []
	Shapes.quad(canvas, Vector3(-W, 0, Lf), Vector3(0, H, Lf), Vector3(0, H, Lb), Vector3(-W, 0, Lb))
	Shapes.quad(canvas, Vector3(W, 0, Lf), Vector3(W, 0, Lb), Vector3(0, H, Lb), Vector3(0, H, Lf))
	canvas.append_array([Vector3(-W, 0, Lb), Vector3(0, H, Lb), Vector3(W, 0, Lb)])
	_two_sided(root, canvas, materials["canvas"], materials["canvas_in"])

	# the door: the front triangle is open between two flaps that are tied back
	var flaps = []
	var open_w = 0.42
	var open_h = 0.84
	Shapes.quad(flaps, Vector3(-W, 0, Lf), Vector3(0, H, Lf), Vector3(0, H * open_h, Lf), Vector3(-W * open_w, 0, Lf))
	Shapes.quad(flaps, Vector3(W, 0, Lf), Vector3(W * open_w, 0, Lf), Vector3(0, H * open_h, Lf), Vector3(0, H, Lf))
	_two_sided(root, flaps, materials["flap"], materials["canvas_in"])

	# the groundsheet
	var floor_pts = []
	Shapes.quad(floor_pts, Vector3(-W, 0.03, Lf), Vector3(-W, 0.03, Lb), Vector3(W, 0.03, Lb), Vector3(W, 0.03, Lf))
	Shapes.tris(floor_pts, materials["floor"], root)

	# the ridge pole, the two front/back poles, and guy ropes with pegs
	Shapes.beam(root, Vector3(0, H + 0.04, Lf - 0.25), Vector3(0, H + 0.04, Lb + 0.25), 0.04, materials["pole"])
	for z in [Lf - 0.02, Lb + 0.02]:
		Shapes.beam(root, Vector3(0, 0, z), Vector3(0, H + 0.06, z), 0.045, materials["pole"])
	for end in [-1.0, 1.0]:
		var top = Vector3(0, H, (Lb + 0.1) if end > 0 else (Lf - 0.1))
		var peg = Vector3(0, 0.05, top.z + end * 1.2)
		Shapes.beam(root, top, peg, 0.012, materials["rope"], 5)
		Shapes.cyl(root, 0.0, 0.03, 0.16, peg + Vector3(0, 0.02, 0), materials["peg"], Vector3(end * 0.5, 0, 0), 6)
	for x in [-1.0, 1.0]:
		for z in [Lf, Lb]:
			Shapes.cyl(root, 0.0, 0.03, 0.14, Vector3(x * (W + 0.2), 0.05, z), materials["peg"], Vector3(0, 0, -x * 0.5), 6)
			Shapes.beam(root, Vector3(x * W * 0.5, H * 0.5, z), Vector3(x * (W + 0.2), 0.08, z), 0.01, materials["rope"], 5)

	# two sleeping bags with a pillow each, head at the back
	for slot in range(2):
		var x = BAG_X[slot]
		var bag = Shapes.cyl(root, 0.4, 0.4, 1.95, Vector3(x, 0.11, BAG_Z), materials["bag" + str(slot)], Vector3(PI / 2.0, 0, 0), 12)
		bag.scale = Vector3(1.0, 1.0, 0.42)   # squashed flat
		bag.name = "Bag" + str(slot)
		Shapes.box(root, Vector3(0.62, 0.05, 0.5), Vector3(x, 0.215, BAG_Z - 0.62), materials["fold"], Vector3(0.0, 0.0, 0.0))
		var pillow = Shapes.ball(root, 0.2, Vector3(x, 0.24, BAG_Z + 0.78), materials["pillow"], Vector3(1.0, 0.45, 0.8), 10)
		pillow.name = "Pillow" + str(slot)

	# a warm little light inside while somebody's in there
	var light = OmniLight.new()
	light.light_color = Color(1.0, 0.78, 0.5)
	light.light_energy = 0.0
	light.omni_range = 3.4
	light.translation = Vector3(0, 1.3, 0)
	light.shadow_enabled = false
	root.add_child(light)
	s["node"] = root
	s["light"] = light


# the same triangles drawn twice: the outside with one material, the inside with another
func _two_sided(parent, points, outer, inner):
	Shapes.tris(points, Shapes.outside_of(outer), parent)
	Shapes.tris(points, Shapes.inside_of(inner), parent)


# where the middle of a sleeping bag is in the world
func _bag_point(s, slot):
	return s["node"].global_transform.xform(Vector3(BAG_X[slot], BAG_TOP, BAG_Z))


# the pose of everyone lying in this tent, and its light
func _dress(owner, me, now):
	var s = tents[owner]
	if not is_instance_valid(s["node"]):
		return
	# only in the same place as me (the main island, the aquarium...)
	var here = true
	if me != null and me.get("current_zone") != null:
		here = str(me.get("current_zone")) == s["zone"]
	s["node"].visible = here
	var occupied = 0
	for slot in range(2):
		var key = str(owner) + ":" + str(slot)
		var rider_id = 0
		if slept_owner == owner and slept_bag == slot:
			rider_id = _my_id()
		elif beds.has(key):
			rider_id = beds[key]
		if rider_id == 0 or not here:
			continue
		occupied += 1
		var rider = me if rider_id == _my_id() else _player_of(rider_id)
		var sk = _lie(rider, s, slot, rider_id == _my_id())
		if sk != null:
			now[rider_id] = sk
	var want = 0.55 if (occupied > 0 and here) else 0.0
	s["light"].light_energy = lerp(s["light"].light_energy, want, 0.1)
	s["light"].visible = s["light"].light_energy > 0.02


# The body lies down on its back where the bag is. Done with a pose on the pelvis (like the swing and the hugs),
# so the game's player, camera and collision are left alone.
func _lie(rider, s, slot, mine):
	if rider == null or not is_instance_valid(rider):
		return null
	var sk = rider.get_node_or_null(SKELETON_PATH)
	if sk == null:
		return null
	var pelvis = sk.find_bone("pelvis")
	if pelvis < 0:
		return null
	var size = main._player_size(rider)
	var bob = sin(clock * 1.7 + slot) * 0.008
	var target = _bag_point(s, slot) + Vector3.UP * (LIE_UP * size + bob)
	var rest = sk.get_bone_global_pose_no_override(pelvis)
	var here = sk.global_transform.xform(rest.origin)
	if mine:
		rider.global_transform.origin += target - here
		here = target
	var axis = s["node"].global_transform.basis.x.normalized()
	var turn = Transform(Basis(), here) * Transform(Basis(axis, PI / 2.0), Vector3()) * Transform(Basis(), -here)
	var W = sk.global_transform
	var rebase = W.affine_inverse() * turn * W
	sk.set_bone_global_pose_override(pelvis, rebase * rest, 1.0, true)
	return sk


func _unlie(sk):
	if sk == null or not is_instance_valid(sk):
		return
	var pelvis = sk.find_bone("pelvis")
	if pelvis >= 0:
		sk.set_bone_global_pose_override(pelvis, Transform(), 0.0, false)


# --- crawling in, and getting up ---

func sleep(owner, slot):
	var me = _my_player()
	if me == null or not tents.has(owner) or slept_owner != 0:
		return
	if main.camp != null and main.camp.busy_hands():
		main._show_toast("Put down what you're holding first.")
		return
	slept_owner = owner
	slept_bag = slot
	was_locked = me.get("locked") == true
	was_gravity = me.get("gravity_disable") == true
	bed_text = "1;" + str(owner) + ";" + str(slot)
	_write(SLEEP_KEY, bed_text)
	_sfx("equip", 0.7)


func _rest(me):
	if me == null or not tents.has(slept_owner):
		return
	var s = tents[slept_owner]
	me.set("locked", true)
	me.set("gravity_disable", true)
	me.set("velocity", Vector3.ZERO)
	me.set("gravity_vec", Vector3.ZERO)
	# the head to the back of the tent, so I face the door the way I'd stand in it
	me.rotation.y = s["yaw"]


func _wake(stay):
	var me = _my_player()
	var owner = slept_owner
	var slot = slept_bag
	slept_owner = 0
	slept_bag = -1
	bed_text = ""
	woke_at = clock
	_write(SLEEP_KEY, "")
	if me == null or not is_instance_valid(me):
		return
	var sk = me.get_node_or_null(SKELETON_PATH)
	if sk != null:
		_unlie(sk)
		lying.erase(_my_id())
	me.set("locked", was_locked)
	me.set("gravity_disable", was_gravity)
	if not stay and tents.has(owner) and is_instance_valid(tents[owner]["node"]):
		# step out of the door, onto the ground
		var s = tents[owner]
		var size = main._player_size(me)
		var spot = s["node"].global_transform.xform(Vector3(BAG_X[slot] if slot >= 0 else 0.0, 0, -(HALF_L + 0.7)))
		spot.y = _ground_y(spot, s["pos"].y)
		me.global_transform.origin = spot + Vector3.UP * (1.0 * size + 0.1)
		me.set("gravity_vec", Vector3.ZERO)


func _input(event):
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if main._typing():
		return
	if event.scancode == KEY_E:
		if slept_owner != 0:
			_wake(false)
			get_tree().set_input_as_handled()
		elif prompt_owner != 0 and prompt.visible and clock - woke_at > 0.4:
			sleep(prompt_owner, prompt_bag)
			get_tree().set_input_as_handled()
	elif event.scancode == KEY_SPACE and slept_owner != 0:
		_wake(false)
		get_tree().set_input_as_handled()


func _sfx(id, pitch):
	var me = _my_player()
	if me != null and me.has_method("_sync_sfx"):
		me._sync_sfx(id, null, pitch)


# --- "E  Sleep" by the door, and the little help at the bottom ---

func _update_prompt():
	prompt_owner = 0
	prompt_bag = -1
	var me = _my_player()
	if me == null or slept_owner != 0 or not main._hud_free():
		prompt.visible = false
		return
	var size = main._player_size(me)
	var feet = me.global_transform.origin - Vector3.UP * 1.0 * size
	var best_at = Vector3()
	var best = 1.0e9
	var near_full = false
	for owner in tents.keys():
		var s = tents[owner]
		if not is_instance_valid(s["node"]) or not s["node"].visible:
			continue
		var local = s["node"].global_transform.affine_inverse().xform(feet)
		if abs(local.x) > HALF_W + ENTER_SIDE or local.z < -(HALF_L + ENTER_FRONT) or local.z > HALF_L + 0.3 or abs(local.y) > 1.6:
			continue
		var door = s["node"].global_transform.xform(Vector3(0, 1.5, -HALF_L))
		# the free bag nearest to me
		var any_free = false
		for slot in range(2):
			if beds.has(str(owner) + ":" + str(slot)):
				continue
			any_free = true
			var d = abs(local.x - BAG_X[slot])
			if d < best:
				best = d
				prompt_owner = owner
				prompt_bag = slot
				best_at = door
		if not any_free and prompt_owner == 0:
			near_full = true
			best_at = door
	if prompt_owner == 0 and not near_full:
		prompt.visible = false
		return
	prompt_label.text = "Sleep in the tent" if prompt_owner != 0 else "The tent is full"
	main._place_at(prompt, best_at)


func _update_hud():
	if slept_owner == 0 or not main._hud_free(true):
		hud_panel.visible = false
		return
	hud_panel.visible = true
	hint_label.text = "Zzz...   E: wake up"
	hud_panel.rect_size = Vector2()
	var size = hud_panel.get_viewport_rect().size
	var own = hud_panel.get_combined_minimum_size()
	hud_panel.rect_position = Vector2((size.x - own.x) / 2.0, size.y * 0.8)


func _build_ui():
	prompt = main._panel(0.55)
	prompt.visible = false
	prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row = HBoxContainer.new()
	row.add_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prompt.add_child(row)
	var key = Label.new()
	key.text = "E"
	key.add_color_override("font_color", Color(0.55, 1.0, 1.0))
	row.add_child(key)
	prompt_label = Label.new()
	prompt_label.text = "Sleep in the tent"
	prompt_label.add_color_override("font_color", Color(1, 1, 1, 0.9))
	row.add_child(prompt_label)
	prompt.rect_scale = Vector2(0.85, 0.85)

	hud_panel = main._panel(0.6)
	hud_panel.visible = false
	hud_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var col = main._column(hud_panel)
	hint_label = Label.new()
	hint_label.align = Label.ALIGN_CENTER
	hint_label.add_color_override("font_color", Color(1, 1, 1, 0.9))
	col.add_child(hint_label)
	main.themed.append(prompt)
	main.themed.append(hud_panel)


# --- the Zs over everyone asleep ---

func _update_zzz(me):
	var sleepers = {}
	for owner in tents.keys():
		var s = tents[owner]
		if not is_instance_valid(s["node"]) or not s["node"].visible:
			continue
		for slot in range(2):
			var key = str(owner) + ":" + str(slot)
			var id = 0
			if slept_owner == owner and slept_bag == slot:
				id = _my_id()
			elif beds.has(key):
				id = beds[key]
			if id != 0:
				sleepers[id] = _bag_point(s, slot) + s["node"].global_transform.basis.xform(Vector3(0, 0.35, 0.62))
	for id in zzz.keys():
		if not sleepers.has(id):
			if is_instance_valid(zzz[id]["node"]):
				zzz[id]["node"].queue_free()
			zzz.erase(id)
	for id in sleepers.keys():
		if not zzz.has(id):
			var holder = Spatial.new()
			holder.name = "CampingZzz"
			var parent = me.get_parent() if me != null else get_tree().root
			parent.add_child(holder)
			var sprites = []
			for i in range(3):
				var sp = Sprite3D.new()
				sp.texture = z_texture
				sp.pixel_size = 0.04
				sp.billboard = true
				sp.shaded = false
				sp.transparent = true
				sp.double_sided = true
				holder.add_child(sp)
				sprites.append(sp)
			zzz[id] = {"node": holder, "sprites": sprites}
		var z = zzz[id]
		z["node"].global_transform = Transform(Basis(), sleepers[id])
		for i in range(z["sprites"].size()):
			var t = fmod(clock * 0.35 + i / 3.0, 1.0)
			var sp = z["sprites"][i]
			sp.translation = Vector3(sin(t * 5.0 + i) * 0.12, t * 1.0, 0.0)
			var sc = 0.5 + t * 0.9
			sp.scale = Vector3(sc, sc, sc)
			sp.modulate = Color(0.85, 0.97, 1.0, clamp(sin(t * PI), 0.0, 1.0) * 0.95)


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


func _lobby():
	return main.lobby_id()


func _my_id():
	return main.my_id()


func _read_mine(key):
	return main.read_mine(key)


func _write(key, text):
	main.write(key, text)
