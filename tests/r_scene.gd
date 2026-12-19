extends SceneTree

# Renders pieces of the mod with the game's real player under xvfb.
# env: SCENE=stick|tent|table|sleep|smore  CAM="x,y,z" LOOK="x,y,z" OUT=path  TOAST=0..100 FOV=40
var frames = 0
var out = ""
var r
var main
var player
var other

func vec(name, fallback):
	var t = OS.get_environment(name)
	if t == "":
		return fallback
	var a = t.split(",")
	return Vector3(float(a[0]), float(a[1]), float(a[2]))

func _init():
	call_deferred("run")

func run():
	var rig = load(OS.get_environment("TESTS") + "/rig.gd")
	r = rig.start(self, true)
	var env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.62, 0.78, 0.9)
	env.ambient_light_color = Color(0.75, 0.75, 0.8)
	env.ambient_light_energy = 0.9
	var we = WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
	var light = DirectionalLight.new()
	light.rotation_degrees = Vector3(-50, -30, 0)
	root.add_child(light)
	var fm = MeshInstance.new()
	var plane = PlaneMesh.new()
	plane.size = Vector2(60, 60)
	fm.mesh = plane
	var mat = SpatialMaterial.new()
	mat.albedo_color = Color(0.45, 0.6, 0.35)
	fm.material_override = mat
	r["world"].add_child(fm)
	main = r["main"]
	player = rig.player(self, r["world"], 2, Vector3(0, 1.0, 0), r["hud"], true)
	var scene = OS.get_environment("SCENE")
	yield(create_timer(0.6), "timeout")
	var cam = Camera.new()
	cam.fov = float(OS.get_environment("FOV")) if OS.get_environment("FOV") != "" else 40.0
	cam.current = true
	root.add_child(cam)
	var toast = float(OS.get_environment("TOAST")) if OS.get_environment("TOAST") != "" else 0.0
	match scene:
		"stick":
			main.camp.hold = {"kind": "stick", "mallow": true, "toast": toast, "bites": 0}
			if OS.get_environment("CARRY") != "":
				main.camp.graham = true
				main.camp.choc = true
			rig.campfire(r["world"], Vector3(0.3, 0, -1.7))
		"smore":
			main.camp.hold = {"kind": "smore", "mallow": true, "toast": toast, "bites": int(OS.get_environment("BITES")) if OS.get_environment("BITES") != "" else 0}
		"tent":
			rig.prop(r["world"], "tent", 501, 2, Vector3(0, 0, -2.7))
		"table":
			rig.prop(r["world"], "table", 601, 2, Vector3(0, 0, -1.9))
		"log":
			rig.prop(r["world"], "log", 701, 2, Vector3(0, 0, -1.9))
		"sit":
			rig.prop(r["world"], "log", 701, 2, Vector3(0, 0, -1.9))
			player.global_transform.origin = Vector3(-0.6, 1.0, -1.0)
		"sleep":
			rig.prop(r["world"], "tent", 501, 2, Vector3(0, 0, -2.7))
			other = rig.player(self, r["world"], 3, Vector3(0, 1.0, 0), r["hud"], false)
	yield(create_timer(0.8), "timeout")
	if scene == "sleep":
		main.tent._read()
		main.tent.sleep(501, 0)
		yield(create_timer(0.3), "timeout")
	if OS.get_environment("EAT") != "":
		main.camp.eating[main.camp._my_id()] = main.camp.clock + 1.7 - main.camp.EAT_TIME * float(OS.get_environment("EAT"))
	if scene == "sit":
		main.logs._read()
		main.logs.sit(701, 0, 1.0)
		yield(create_timer(0.4), "timeout")
	if OS.get_environment("HIDE") != "" and main.tent.tents.has(501):
		var kids = main.tent.tents[501]["node"].get_children()
		for i in range(4):
			kids[i].visible = false
	cam.global_transform.origin = vec("CAM", Vector3(0, 1.5, 4))
	cam.look_at(vec("LOOK", Vector3(0, 0.8, 0)), Vector3.UP)
	out = OS.get_environment("OUT")
	yield(create_timer(float(OS.get_environment("WAIT")) if OS.get_environment("WAIT") != "" else 1.2), "timeout")
	OS.window_size = Vector2(1280, 720)
	yield(create_timer(0.5), "timeout")
	var img = root.get_texture().get_data()
	img.flip_y()
	img.save_png(out)
	print("saved ", out, " ", img.get_size())
	quit()
