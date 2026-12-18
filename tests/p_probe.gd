extends SceneTree
func _init():
	call_deferred("run")
func run():
	var rig = load(OS.get_environment("TESTS") + "/rig.gd")
	var r = rig.start(self, false)
	var p = rig.player(self, r["world"], 2, Vector3(0, 1.0, 0), r["hud"], true)
	var f = rig.campfire(r["world"], Vector3(0, 0, -2))
	yield(create_timer(0.5), "timeout")
	var sk = p.get_node("body/player_body/Armature/Skeleton")
	print("player origin ", p.global_transform.origin, " scale ", p.global_transform.basis.get_scale())
	for b in range(sk.get_bone_count()):
		var t = sk.get_bone_global_pose(b)
		print(b, " ", sk.get_bone_name(b), " ", sk.global_transform.xform(t.origin))
	var hb = p.hand_bone
	print("hand_bone ", hb.global_transform.origin, " -z ", -hb.global_transform.basis.z, " y ", hb.global_transform.basis.y)
	print("fires ", f.get_groups(), f.actor_type, f.global_transform.origin)
	quit()
