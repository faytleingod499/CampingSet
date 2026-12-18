# Rebuilds package/CampingSet/CampingSet.pck from source/ with the Godot 3.5 engine's own packer.
# Run from this folder with:  godot --no-window -s pack.gd
extends SceneTree

const FILES = ["main.gd", "tent.gd", "camp.gd", "log.gd", "spot.gd", "shapes.gd", "icons.gd", "tent.tres", "smores_table.tres", "log.tres", "tent_prop.tscn", "table_prop.tscn", "log_prop.tscn"]

func _init():
	var out = OS.get_environment("PCK_OUT")
	if out == "":
		out = "package/CampingSet/CampingSet.pck"
	var src = OS.get_environment("PCK_SRC_DIR")
	if src == "":
		src = "source/mods/CampingSet"
	var packer = PCKPacker.new()
	packer.pck_start(out, 32)
	for name in FILES:
		packer.add_file("res://mods/CampingSet/" + name, src.plus_file(name))
	print("pack result: ", packer.flush(true))
	quit()
