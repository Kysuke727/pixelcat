extends Node
## The cat's three gear slots: claws, collar and charm. Gear is crafted at the workbench and sits in
## the backpack until it is put on at home. Worn gear is NOT in the backpack, so a fall can never
## take it. What it does: its `effects` are added to a copy of the combat tuning, and that copy is
## CombatBalance.tuning, the one place the cat and the combat code read their numbers from. So the
## combat scripts need no gear code at all.
## Design: docs/equipment-design.md.

signal equipment_changed

const ItemData := preload("res://resources/items/item_data.gd")
const GearEffects := preload("res://scripts/gear_effects.gd")
const SLOTS := ["claws", "collar", "charm"]
const SLOT_NAMES := {"claws": "爪套", "collar": "项圈", "charm": "护符"}

## slot -> item id ("" = nothing worn)
var equipped: Dictionary = {"claws": "", "collar": "", "charm": ""}


func _ready() -> void:
	# The save may have been read before the other autoloads existed; settle the numbers now.
	call_deferred("refresh_combat_tuning")


func get_equipped(slot: String) -> String:
	return str(equipped.get(slot, ""))


func get_equipped_item(slot: String):
	var item_id := get_equipped(slot)
	if item_id.is_empty():
		return null
	return InventoryManager.get_item_data(item_id)


## Gear is only changed at home: the cat copies its numbers when it enters a night map, so a
## change in the middle of an expedition would not take effect anyway.
func can_change() -> bool:
	return not ExpeditionManager.run_active


## Put on a piece of gear from the backpack; whatever was in that slot goes back to the backpack.
## All or nothing. Returns {"success", "reason", "slot", "previous"}.
func equip(item_id: String) -> Dictionary:
	var item = InventoryManager.get_item_data(item_id)
	if item == null or int(item.category) != int(ItemData.Category.GEAR) or not SLOTS.has(str(item.gear_slot)):
		return _failure("not_gear")
	if not can_change():
		return _failure("expedition_active")
	if InventoryManager.get_item_count(item_id) < 1:
		return _failure("not_in_backpack")
	var slot: String = item.gear_slot
	var previous := get_equipped(slot)
	equipped[slot] = item_id
	var moved: Dictionary
	if previous.is_empty():
		moved = InventoryManager.remove_item(item_id, 1, false)
	else:
		# One transaction: the new piece leaves the backpack, the old one comes back.
		moved = InventoryManager.craft_items({item_id: 1}, previous, 1, false)
	if not bool(moved.get("success", false)):
		equipped[slot] = previous
		return _failure(str(moved.get("reason", "inventory_full")))
	_commit_change()
	return {"success": true, "reason": "", "slot": slot, "previous": previous}


## Take the gear off a slot and put it in the backpack (it needs a free place there).
func unequip(slot: String) -> Dictionary:
	if not SLOTS.has(slot):
		return _failure("unknown_slot")
	var item_id := get_equipped(slot)
	if item_id.is_empty():
		return _failure("empty_slot")
	if not can_change():
		return _failure("expedition_active")
	if not InventoryManager.can_add_item(item_id, 1):
		return _failure("inventory_full")
	equipped[slot] = ""
	var added: Dictionary = InventoryManager.add_item(item_id, 1, false)
	if not bool(added.get("success", false)):
		equipped[slot] = item_id
		return _failure("inventory_full")
	_commit_change()
	return {"success": true, "reason": "", "slot": slot, "previous": item_id}


## The combat numbers with everything worn added in. Always a COPY: the default resource is
## shared by the whole game and must never be changed.
func build_tuning(base):
	var result = base.duplicate()
	for slot in SLOTS:
		var item = get_equipped_item(slot)
		if item != null:
			GearEffects.apply(result, item.effects)
	return result


## Make the worn gear count: the cat reads CombatBalance.tuning when it enters a map.
func refresh_combat_tuning() -> void:
	var balance: Node = get_node_or_null("/root/CombatBalance")
	if balance == null:
		return
	balance.tuning = build_tuning(balance.DEFAULT_TUNING)


func get_save_data() -> Dictionary:
	return equipped.duplicate()


## Ids this build does not know (a save from a newer version), or gear in the wrong slot, are dropped.
func load_save_data(data: Variant) -> void:
	for slot in SLOTS:
		equipped[slot] = ""
	if data is Dictionary:
		for slot in SLOTS:
			var item_id := str(data.get(slot, ""))
			var item = InventoryManager.get_item_data(item_id) if not item_id.is_empty() else null
			if item != null and int(item.category) == int(ItemData.Category.GEAR) and str(item.gear_slot) == slot:
				equipped[slot] = item_id
	refresh_combat_tuning()
	equipment_changed.emit()


func _commit_change() -> void:
	refresh_combat_tuning()
	equipment_changed.emit()
	ProgressionManager.save_now()


func _failure(reason: String) -> Dictionary:
	return {"success": false, "reason": reason, "slot": "", "previous": ""}
