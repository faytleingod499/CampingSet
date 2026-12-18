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
	check(camp.parse_table("1;1;2;3;0.5;main_zone;-1") != null, "good table")
	check(camp.parse_table("1;nan;2;3;0.5;main_zone;-1") == null, "nan table")
	check(camp.parse_table("1;99999;2;3;0.5;main_zone;-1") == null, "far table")
	check(camp.parse_table("1;1;2;3") == null, "short table")
	check(tent.parse_tent("1;1;2;3;0.5;main_zone;-1") != null, "good tent")
	check(tent.parse_tent("1;inf;2;3;0.5;main_zone;-1") == null, "inf tent")
	check(tent.parse_tent("1;1;2;3;0.5;../x;-1") == null, "bad zone tent")

	# ---- toast colors and words ----
	check(camp.toast_word(0) != camp.toast_word(50), "words change")
	check(camp.toast_color(0) != camp.toast_color(95), "colors change")

	# ---- the table and the station flow ----
	camp.place_table()
	yield(create_timer(0.3), "timeout")
	check(camp.tables.has(2), "table built")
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
	check(camp.bite() and camp.hold["kind"] == "", "bite 3 finishes it")
	check(not camp.bite(), "nothing left to bite")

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
	camp.remove_table()
	tent.place_tent()
	yield(create_timer(0.3), "timeout")
	check(tent.tents.has(2), "tent built")
	tent.sleep(2, 0)
	yield(create_timer(0.4), "timeout")
	check(tent.slept_owner == 2 and me.locked, "I sleep and am locked")
	check(main.remote(2, "campingset_sleep") == "1;2;0", "sleep sent")
	check(tent.lying.has(2), "my body is laid down")
	var y0 = me.global_transform.origin.y
	tent._wake(false)
	check(tent.slept_owner == 0 and not me.locked, "wake unlocks")
	check(me.global_transform.origin.y > -0.5, "wake lands above the floor")
	check(main.remote(2, "campingset_sleep") == "", "sleep cleared")

	# two sleepers on one bag: the lower steam id keeps it
	main.fake[1] = {"campingset_sleep": "1;2;1"}
	other.owner_id = 1
	yield(create_timer(1.3), "timeout")
	tent.sleep(2, 1)
	yield(create_timer(1.3), "timeout")
	check(tent.slept_owner == 0, "lost the bag to the lower id")
	main.fake[1] = {}
	main.fake[9] = {"campingset_sleep": "1;2;0"}
	other.owner_id = 9
	yield(create_timer(1.3), "timeout")
	check(tent.beds.get("2:0", 0) == 9, "other player holds bag 0")
	tent.sleep(2, 1)
	yield(create_timer(0.4), "timeout")
	check(tent.slept_owner == 2 and tent.slept_bag == 1, "two in one tent")
	tent.remove_tent()
	yield(create_timer(1.3), "timeout")
	check(tent.slept_owner == 0 and not tent.tents.has(2), "tent gone wakes me")

	# can't sleep with a stick in hand
	tent.place_tent()
	yield(create_timer(0.3), "timeout")
	camp.do_station("sticks")
	tent.sleep(2, 0)
	check(tent.slept_owner == 0, "no sleeping with hands full")
	camp.put_away()

	print("logic: %d passed, %d failed" % [passes, fails])
	quit(1 if fails > 0 else 0)
