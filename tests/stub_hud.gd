# the HUD fields the mod reads, with a bar where the game's hotbar is (anchors 0.9 to 0.965 of the screen, 72 tall at least)
extends Control
var menu = 0
var hud_hidden = false
var using_chat = false
var popups = []
var hotbar


func _ready():
	set_anchors_and_margins_preset(Control.PRESET_WIDE)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	hotbar = HBoxContainer.new()
	hotbar.anchor_left = 0.25
	hotbar.anchor_right = 0.75
	hotbar.anchor_top = 0.9
	hotbar.anchor_bottom = 0.965
	hotbar.rect_min_size = Vector2(0, 72)
	hotbar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in range(9):
		var slot = ColorRect.new()
		slot.color = Color(0, 0, 0, 0.45)
		slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hotbar.add_child(slot)
	add_child(hotbar)
