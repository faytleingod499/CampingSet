extends SceneTree
func _init():
	call_deferred("run")
func run():
	var rig = load(OS.get_environment("TESTS") + "/rig.gd")
	var r = rig.start(self, false)
	var p = rig.player(self, r["world"], 2, Vector3(0, 1.0, 0), r["hud"], true)
	yield(create_timer(0.5), "timeout")
	var B = p.hand_bone.global_transform.basis.orthonormalized()
	for want in [Vector3(-0.22, -0.1, -1), Vector3(-0.15, 0.05, -1), Vector3(0, -0.25, -1)]:
		var w = want.normalized()
		var local = B.inverse().xform(w)
		var up = B.inverse().xform(Vector3.UP)
		var t = Transform().looking_at(local, up)
		print("LOOK ", want, " -> basis x ", t.basis.x, " y ", t.basis.y, " z ", t.basis.z)
		# the same as a euler for a quick sanity
		print("   check forward after: ", B.xform(t.basis.xform(Vector3(0, 0, -1))))
	quit()
