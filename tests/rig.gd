# Test rig: a flat world with the game's real player scene (not controlled), campfires, and the mod.
extends Reference

static func start(tree, with_mod = true):
	var root = tree.root
	var net = root.get_node("Network")
	net.STEAM_LOBBY_ID = 0
	net.PLAYING_OFFLINE = true
	net.OWNED_ACTORS = []
	net.STEAM_ID = 1
	var r = {}
	var world = Spatial.new()
	world.name = "world"
	root.add_child(world)
	var floor_body = StaticBody.new()
	floor_body.collision_layer = 1
	var cs = CollisionShape.new()
	var box = BoxShape.new()
	box.extents = Vector3(80, 1, 80)
	cs.shape = box
	floor_body.add_child(cs)
	floor_body.translation = Vector3(0, -1, 0)
	world.add_child(floor_body)
	r["world"] = world
	r["hud"] = load(OS.get_environment("TESTS") + "/stub_hud.gd").new()
	root.add_child(r["hud"])
	if with_mod:
		var m = load("res://mods/CampingSet/main.gd").new()
		m.fake_me = 2
		m.fake_lobby = 99
		root.add_child(m)
		r["main"] = m
	return r

static func player(tree, world, id, at, hud = null, mine = false):
	var p = load("res://Scenes/Entities/Player/player.tscn").instance()
	p.owner_id = id
	world.add_child(p)
	p.global_transform.origin = at
	p.current_zone = "main_zone"
	p.current_zone_owner = -1
	if mine:
		p.add_to_group("controlled_player")
		p.hud = hud
	return p

static func campfire(world, at):
	var f = load("res://Scenes/Entities/Props/prop_campfire.tscn").instance()
	f.owner_id = 77
	f.actor_type = "campfire"
	world.add_child(f)
	f.global_transform.origin = at
	f.current_zone = "main_zone"
	return f
