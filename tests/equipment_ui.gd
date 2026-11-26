extends SceneTree

# Equipment work, phase 4: the gear slots on the backpack screen. Select a piece of gear in the grid
# and the button puts it on; select a worn piece and the button takes it off; during an expedition
# the button is off and says why.

var failures: Array[String] = []
var checks: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _grid_index(inv, item_id: String) -> int:
	for index in range(inv.SLOT_COUNT):
		if str(inv.get_slot(index).get("item_id", "")) == item_id:
			return index
	return -1


func _run() -> void:
	var pm = root.get_node("ProgressionManager")
	pm._test_mode = true
	pm._load_profile_data({})
	var inv = root.get_node("InventoryManager")
	var eq = root.get_node("EquipmentManager")
	var exp = root.get_node("ExpeditionManager")
	exp.run_active = false
	inv.clear_all()
	eq.load_save_data({})
	var scene = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	var ui = scene.get_node("InventoryUI")
	ui.open_inventory()
	await process_frame

	# --- the strip ----------------------------------------------------------------------------
	var strip: Node = ui.main_vbox.get_node_or_null("EquipmentStrip")
	_check(strip != null, "the backpack screen has an equipment strip")
	if strip == null:
		quit(1)
		return
	_check(strip.get_index() == ui.main_vbox.get_node("Title").get_index() + 1, "...right under the title")
	_check(ui.equipment_slots.keys() == ["claws", "collar", "charm"], "with the three gear slots in order")
	for slot_name in eq.SLOTS:
		var widget: Node = ui.equipment_slots[slot_name]
		_check(widget.name_label.visible and widget.name_label.text == eq.SLOT_NAMES[slot_name], "an empty %s slot says what belongs there" % slot_name)
	_check(ui.equipment_hint.text.contains("点背包里的装备穿上"), "the hint tells how to put gear on")

	# --- putting gear on ----------------------------------------------------------------------
	inv.add_item("claw_sleeves", 1)
	inv.add_item("bounce_charm", 1)
	await process_frame
	ui.select_slot(_grid_index(inv, "claw_sleeves"))
	_check(ui.detail_name.text == "毛线爪套" and ui.detail_type.text == "装备", "selecting gear shows it as gear")
	_check(ui.use_button.text == "装备 毛线爪套" and not ui.use_button.disabled, "the button offers to put it on")
	_check(ui.bind_button.disabled, "gear cannot be bound to the quick bar")
	ui._on_use_button_pressed()
	await process_frame
	_check(eq.get_equipped("claws") == "claw_sleeves" and inv.get_item_count("claw_sleeves") == 0, "pressing it puts the sleeves on")
	_check(ui.equipment_slots["claws"].get_item_id() == "claw_sleeves" and not ui.equipment_slots["claws"].name_label.visible, "the strip shows them")
	_check(ui.selected_equipment_slot == "claws" and ui.detail_name.text == "毛线爪套" and ui.detail_description.text.begins_with("已装备"), "the detail pane now shows the worn piece and says so")
	_check(ui.use_button.text == "卸下 毛线爪套" and not ui.use_button.disabled, "the button now offers to take it off")

	# --- taking it off ------------------------------------------------------------------------
	ui._on_use_button_pressed()
	await process_frame
	_check(eq.get_equipped("claws") == "" and inv.get_item_count("claw_sleeves") == 1, "pressing it again takes the sleeves off")
	_check(ui.selected_equipment_slot == "" and ui.selected_item_id == "claw_sleeves" and ui.detail_description.text.begins_with("已卸下"), "...and the piece is selected in the backpack again")
	_check(ui.equipment_slots["claws"].name_label.visible, "the slot shows its name again")

	# --- clicking the slots -------------------------------------------------------------------
	eq.equip("bounce_charm")
	await process_frame
	ui.equipment_slots["charm"].slot_clicked.emit(0)
	_check(ui.selected_equipment_slot == "charm" and ui.detail_name.text == "弹跳护符" and ui.selected_slot_index == -1, "clicking a worn slot selects the worn piece")
	ui.equipment_slots["collar"].slot_clicked.emit(0)
	_check(ui.detail_name.text == "项圈槽（空）" and ui.use_button.disabled, "clicking an empty slot says it is empty and offers nothing")
	ui.select_slot(_grid_index(inv, "claw_sleeves"))
	_check(ui.selected_equipment_slot == "", "selecting something in the grid lets go of the slot")

	# --- a full backpack ----------------------------------------------------------------------
	inv.clear_all()
	for i in range(inv.SLOT_COUNT):
		inv.slots[i] = {"item_id": "stone", "quantity": 99}
	ui.refresh_inventory()
	ui.equipment_slots["charm"].slot_clicked.emit(0)
	ui._on_use_button_pressed()
	_check(eq.get_equipped("charm") == "bounce_charm" and ui.detail_description.text.begins_with("背包满了"), "no room in the backpack: it stays on and the screen says why")

	# --- during an expedition -----------------------------------------------------------------
	inv.clear_all()
	inv.add_item("claw_sleeves", 1)
	exp.run_active = true
	ui.refresh_inventory()
	_check(ui.equipment_hint.text.contains("探险中不能换装备"), "during an expedition the hint says gear cannot be changed")
	ui.select_slot(_grid_index(inv, "claw_sleeves"))
	_check(ui.use_button.disabled and ui.use_button.text == "回家再换装备", "gear in the backpack cannot be put on: 'come home first'")
	ui.equipment_slots["charm"].slot_clicked.emit(0)
	_check(ui.use_button.disabled and ui.use_button.text == "回家再换装备", "worn gear cannot be taken off either")
	exp.run_active = false
	ui.refresh_inventory()
	_check(ui.equipment_hint.text.contains("点背包里的装备穿上"), "back home the hint is normal again")

	ui.close_inventory()
	_check(ui.selected_equipment_slot == "", "closing the screen lets go of the selection")
	scene.queue_free()
	await process_frame
	eq.load_save_data({})
	inv.clear_all()
	if failures.is_empty():
		print("EQUIPMENT_UI_PASSED: %d checks" % checks)
		quit(0)
	else:
		for failure in failures:
			printerr("FAIL: ", failure)
		printerr("EQUIPMENT_UI_FAILED: %d" % failures.size())
		quit(1)


func _check(condition: bool, description: String) -> void:
	checks += 1
	if condition:
		print("PASS: ", description)
	else:
		failures.append(description)
