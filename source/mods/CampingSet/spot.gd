extends "res://interactable.gd"

# One "press E" spot on a prop. It is the game's own Interactable, so the game draws its usual [E] prompt, picks it up
# with the player's interact range and calls _activate when E is pressed. The owner script decides what a press does
# (owner.spot_used(key)) and keeps the spot's text and visibility up to date.

var owner_script = null
var key = ""


func _activate(actor):
	if owner_script != null and is_instance_valid(owner_script) and actor != null and actor.get("controlled") == true:
		owner_script.spot_used(key)


# a spot is a box on the prop; size is the box, at is its middle in the prop's own space
static func make(parent, owner_script, key, size, at, label = "INTERACT"):
	var spot = load("res://mods/CampingSet/spot.gd").new()
	spot.name = "CampingSpot_" + key
	spot.owner_script = owner_script
	spot.key = key
	spot.text = label
	var shape = CollisionShape.new()
	var box = BoxShape.new()
	box.extents = size / 2.0
	shape.shape = box
	spot.add_child(shape)
	spot.transform.origin = at
	spot.visible = false
	parent.add_child(spot)
	return spot
