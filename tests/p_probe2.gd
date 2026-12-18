extends SceneTree
func _init():
	call_deferred("run")
func run():
	var rig = load(OS.get_environment("TESTS") + "/rig.gd")
	var r = rig.start(self, false)
	var p = rig.player(self, r["world"], 2, Vector3(0, 1.0, 0), r["hud"], true)
	yield(create_timer(0.5), "timeout")
	var hb = p.hand_bone
	var b = hb.global_transform.basis
	print("HB x ", b.x, " y ", b.y, " z ", b.z, " scale ", b.get_scale())
	print("player fwd ", -p.global_transform.basis.z)
	var want = Vector3(0, -0.3, -1).normalized()
	print("want local ", b.orthonormalized().inverse().xform(want))
	print("up local ", b.orthonormalized().inverse().xform(Vector3.UP))
	print("anim items ", p.animation_data["arm_value"], " item_sprite ", p.item_sprite.visible, " scene ", p.item_scene)
	quit()
