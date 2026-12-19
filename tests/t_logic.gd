# Logic checks with the real game's player scene and campfire. Run with tests/run.sh
extends SceneTree

var fails = 0
var passes = 0

func _init():
	call_deferred("run")

func check(cond, what):
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL: ", what)

func run():
	var rig = load(OS.get_environment("TESTS") + "/rig.gd")
	var r = rig.start(self)
	var main = r["main"]
	var camp = main.camp
	var tent = main.tent
	var me = rig.player(self, r["world"], 2, Vector3(0, 1.0, 0), r["hud"], true)
	yield(create_timer(0.6), "timeout")

	# ---- parsing what other players send ----
	check(camp.parse_hold("1;s;1;57;0") != null and camp.parse_hold("1;s;1;57;0")["toast"] == 57.0, "parse a good hold")
	check(camp.parse_hold("") == null, "empty hold")
	check(camp.parse_hold("2;s;1;57;0") == null, "wrong version")
	check(camp.parse_hold("1;x;1;57;0") == null, "bad kind")
	check(camp.parse_hold("1;s;a;57;0") == null, "bad number")
	check(camp.parse_hold("1;s;1;9999;9")["toast"] == 100.0, "toast clamped")
	check(camp.parse_hold("1;m;1;5;9")["bites"] == 3, "bites clamped")

	# ---- toast colors and words ----
	check(camp.toast_word(0) != camp.toast_word(50), "words change")
	check(camp.toast_color(0) != camp.toast_color(95), "colors change")

	# ---- the table and the station flow ----
	rig.prop(r["world"], "table", 601, 2, Vector3(0, 0, -1.9))
	yield(create_timer(0.4), "timeout")
	check(camp.tables.has(601), "table prop found and built")
	check(camp.tables[601]["node"].get_child_count() > 20, "table has its things on it")
	check(camp.do_station("graham") == true and camp.graham, "pocket graham")
	check(camp.do_station("choc") == true and camp.choc, "pocket chocolate")
	check(camp.do_station("mallows") == false, "no marshmallow without a stick")
	check(camp.do_station("plate") == false, "no s'more without a stick")
	check(camp.do_station("sticks") == true and camp.hold["kind"] == "stick", "take a stick")
	check(camp.do_station("plate") == false, "plate needs a marshmallow")
	check(camp.do_station("mallows") == true and camp.hold["mallow"], "marshmallow on")
	check(camp.do_station("plate") == false, "raw marshmallow is not enough")
	check(camp._hold_to_text() == "1;s;1;0;0", "hold text: " + camp._hold_to_text())
	check(main.remote(2, "campingset_hold") != "", "hold sent to the lobby")

	# ---- toasting: far from the fire nothing happens, at the fire it browns ----
	yield(create_timer(0.3), "timeout")
	camp._toast_step(me, 1.0)
	check(camp.hold["toast"] == 0.0, "no toast away from a fire")
	var fire = rig.campfire(r["world"], Vector3(0, 0, -1.0))
	yield(create_timer(0.2), "timeout")
	var tip = camp.stick_tip(me)
	check(tip != null, "stick tip known")
	# put the fire right under the tip
	fire.global_transform.origin = tip - Vector3.UP * camp.FLAME_UP
	check(camp.heat_at(tip, me.current_zone) == 1.0, "full heat at the flames")
	check(camp.heat_at(tip + Vector3(5, 0, 0), me.current_zone) == 0.0, "no heat far away")
	var mid = camp.heat_at(tip + Vector3(1.0, 0, 0), me.current_zone)
	check(mid > 0.0 and mid < 1.0, "partial heat in between: %s" % mid)
	check(camp.heat_at(tip, "other_zone") == 0.0, "other zone has no heat")
	camp.hold["toast"] = 0.0
	for i in range(14):
		camp._toast_step(me, 1.0)
	check(camp.hold["toast"] >= 99.0, "14 seconds at full heat is burnt: %s" % camp.hold["toast"])
	camp.hold["toast"] = 50.0
	check(camp.do_station("plate") == true and camp.hold["kind"] == "smore", "make a s'more at toast 50")
	check(not camp.graham and not camp.choc, "ingredients used up")
	check(camp.hold["toast"] == 50.0, "toast carried into the s'more")
	check(camp.busy_hands(), "hands busy")

	# ---- bites ----
	check(camp.bite() and camp.hold["bites"] == 1, "bite 1")
	check(camp.bite() and camp.hold["bites"] == 2, "bite 2")
	check(camp.bite() and camp.hold["bites"] == 3 and camp.hold["kind"] == "smore", "bite 3 stays in hand for a moment")
	check(not camp.bite(), "no 4th bite")
	yield(create_timer(1.4), "timeout")
	check(camp.hold["kind"] == "", "then the s'more is gone")
	check(not camp.bite(), "nothing left to bite")
	var snd = camp._make_crunch()
	check(snd.data.size() > 4000 and snd.data.size() < 20000, "a short crunch sound is made")

	# ---- the 15 point minimum ----
	camp.do_station("graham"); camp.do_station("choc"); camp.do_station("sticks"); camp.do_station("mallows")
	camp.hold["toast"] = 14.0
	check(not camp.do_station("plate"), "14 is too raw")
	camp.hold["toast"] = 15.0
	check(camp.do_station("plate"), "15 is enough")
	camp.put_away()
	check(camp.hold["kind"] == "" and not camp.graham and not camp.choc, "put away clears everything")

	# ---- a remote player's hold shows in their hand ----
	var other = rig.player(self, r["world"], 5, Vector3(6, 1.0, 6))
	main.fake[5] = {"campingset_hold": "1;s;1;60;0"}
	yield(create_timer(1.3), "timeout")
	check(camp.holds.has(5) and camp.shown.has(5), "remote stick shown")
	main.fake[5] = {"campingset_hold": "1;m;1;60;2"}
	yield(create_timer(1.3), "timeout")
	check(camp.shown.has(5) and camp.shown[5]["kind"] == "m", "remote s'more shown")
	main.fake[5] = {}
	yield(create_timer(1.3), "timeout")
	check(not camp.shown.has(5), "remote hold gone")

	# ---- tents ----
	camp.tables[601]["node"].queue_free()
	yield(create_timer(0.5), "timeout")
	check(not camp.tables.has(601), "table prop gone")
	var tent_prop = rig.prop(r["world"], "tent", 501, 2, Vector3(0, 0, -2.7))
	yield(create_timer(0.4), "timeout")
	check(tent.tents.has(501), "tent prop found and built")
	check(abs(abs(tent.tents[501]["yaw"]) - PI) < 0.01, "tent faces the way it was turned: %s" % tent.tents[501]["yaw"])
	tent.sleep(501, 0)
	yield(create_timer(0.4), "timeout")
	check(tent.slept_owner == 501 and me.locked, "I sleep and am locked")
	check(main.remote(2, "campingset_sleep") == "1;501;0", "sleep sent")
	check(tent.lying.has(2), "my body is laid down")
	var y0 = me.global_transform.origin.y
	tent._wake(false)
	check(tent.slept_owner == 0 and not me.locked, "wake unlocks")
	check(me.global_transform.origin.y > -0.5, "wake lands above the floor")
	check(main.remote(2, "campingset_sleep") == "", "sleep cleared")

	# two sleepers on one bag: the lower steam id keeps it
	main.fake[1] = {"campingset_sleep": "1;501;1"}
	other.owner_id = 1
	yield(create_timer(1.3), "timeout")
	tent.sleep(501, 1)
	yield(create_timer(1.3), "timeout")
	check(tent.slept_owner == 0, "lost the bag to the lower id")
	main.fake[1] = {}
	main.fake[9] = {"campingset_sleep": "1;501;0"}
	other.owner_id = 9
	yield(create_timer(1.3), "timeout")
	check(tent.beds.get("501:0", 0) == 9, "other player holds bag 0")
	tent.sleep(501, 1)
	yield(create_timer(0.4), "timeout")
	check(tent.slept_owner == 501 and tent.slept_bag == 1, "two in one tent")
	tent_prop.queue_free()
	yield(create_timer(1.3), "timeout")
	check(tent.slept_owner == 0 and not tent.tents.has(501), "tent gone wakes me")

	# can't sleep with a stick in hand
	rig.prop(r["world"], "tent", 502, 2, Vector3(0, 0, -2.7))
	rig.prop(r["world"], "table", 602, 2, Vector3(6, 0, -2.0))
	yield(create_timer(0.6), "timeout")
	camp.do_station("sticks")
	tent.sleep(502, 0)
	check(tent.slept_owner == 0, "no sleeping with hands full")
	# the table goes away while I hold a stick: the stick goes away too
	camp.main.clock = 10.0
	camp.tables[602]["node"].queue_free()
	yield(create_timer(3.2), "timeout")
	check(camp.hold["kind"] == "", "stick put away when no table is left")
	camp.put_away()

	# ---- the game's own [E] prompts ----
	var spot_tent = rig.prop(r["world"], "tent", 503, 2, Vector3(20, 0, -2.7))
	var spot_table = rig.prop(r["world"], "table", 603, 2, Vector3(30, 0, -1.9))
	var logp = rig.prop(r["world"], "log", 701, 2, Vector3(40, 0, -1.9), PI)
	yield(create_timer(0.6), "timeout")
	me.global_transform.origin = Vector3(20, 1.0, 0.0)
	yield(create_timer(0.5), "timeout")
	var tspot = tent.tents[503]["spot"]
	check(tspot.is_in_group("interactable") and tspot.visible and tspot.text == "SLEEP", "tent shows the game's SLEEP prompt at the door")
	me.global_transform.origin = Vector3(20, 1.0, 12.0)
	yield(create_timer(0.5), "timeout")
	check(not tspot.visible, "tent prompt off when far")
	me.global_transform.origin = Vector3(31, 1.0, -1.5)
	yield(create_timer(0.5), "timeout")
	var shown_spots = 0
	var one = null
	for s in camp.tables[603]["spots"]:
		if s.visible:
			shown_spots += 1
			one = s
	check(shown_spots == 1 and one.text == "TAKE STICK", "table shows one prompt: TAKE STICK")
	camp.spot_used("sticks")
	check(camp.hold["kind"] == "stick", "pressing E on the spot takes a stick")
	camp.put_away()
	# the log
	me.global_transform.origin = Vector3(40.6, 1.0, -1.0)
	yield(create_timer(0.5), "timeout")
	var lspot = main.logs.logs[701]["spot"]
	check(lspot.visible and lspot.text == "SIT", "log shows the game's SIT prompt")
	main.logs.clock += 1.0
	main.logs.spot_used("701")
	yield(create_timer(0.3), "timeout")
	check(main.logs.seat_owner == 701 and me.sitting, "I sit on the log")
	check(main.remote(2, "campingset_sit") == "1;701;%d" % main.logs.seat_slot, "seat sent: " + main.remote(2, "campingset_sit"))
	check(not lspot.visible, "no prompt while seated")
	var hip = me.global_transform.origin
	check(hip.y > 0.5 and hip.y < 1.6, "sitting at the log height: %s" % hip.y)
	# two to a log: another player takes the other seat, a third finds it full
	main.fake[9] = {"campingset_sit": "1;701;%d" % (1 - main.logs.seat_slot)}
	var o2 = rig.player(self, r["world"], 9, Vector3(45, 1, 5))
	yield(create_timer(1.3), "timeout")
	check(main.logs.seats.size() == 2, "both seats are taken: " + str(main.logs.seats.keys()))
	main.logs.clock += 1.0
	main.logs._stand(false)
	yield(create_timer(0.4), "timeout")
	check(main.logs.seat_owner == 0 and not me.sitting, "standing up")
	check(main.remote(2, "campingset_sit") == "", "seat cleared")
	check(me.global_transform.origin.y > -0.5, "stand lands above the floor")
	yield(create_timer(0.4), "timeout")
	check(lspot.visible and lspot.text == "SIT", "one seat is still free: SIT")
	main.fake[9] = {"campingset_sit": "1;701;0"}
	main.fake[8] = {"campingset_sit": "1;701;1"}
	var o3 = rig.player(self, r["world"], 8, Vector3(46, 1, 5))
	yield(create_timer(1.3), "timeout")
	check(lspot.visible and lspot.text == "LOG FULL", "full log says LOG FULL")
	main.fake.erase(9)
	main.fake.erase(8)

	# names over the table, the box above the hotbar, bags close together
	check(camp.name_labels.size() == 5, "a name label for each of the five things on the table")
	camp.graham = true
	camp.choc = true
	camp.hold = {"kind": "stick", "mallow": true, "toast": 10.0, "bites": 0}
	camp._update_hud(me)
	var hb = main._get_hud().hotbar
	check(hb != null and camp.hud_panel.visible, "box shows with a stick and things in my pocket")
	if hb != null and camp.hud_panel.visible:
		var bottom = camp.hud_panel.rect_position.y + camp.hud_panel.get_combined_minimum_size().y * camp.HUD_SCALE
		check(bottom <= hb.get_global_rect().position.y and bottom > hb.get_global_rect().position.y - 40, "box sits just above the hotbar: %s vs %s" % [bottom, hb.get_global_rect().position.y])
	camp.hold = {"kind": "", "mallow": false, "toast": 0.0, "bites": 0}
	camp.graham = false
	camp.choc = false
	camp._update_hud(me)
	check(not camp.hud_panel.visible, "box hidden with nothing to show")
	check(main.tent.BAG_X[1] - main.tent.BAG_X[0] < 1.0, "the two bags are close together")

	# the scene made in code (the fallback for Lure) is a real prop
	var made = main._actor_scene("tent").instance()
	check(made is KinematicBody and made.get("delete_on_owner_disconnect") == true and made.has_method("_deinstantiate"), "scene made in code is a prop actor")
	made.free()

	print("logic: %d passed, %d failed" % [passes, fails])
	quit(1 if fails > 0 else 0)
