extends SceneTree

# Equipment work, phase 2: the three gear slots. Gear is crafted into the backpack and put on at
# home (it then leaves the backpack); a swap is all or nothing; gear is never lost in a fall; and it
# may only change an allowed set of player-side combat numbers (never the player's health).

const GearEffects := preload("res://scripts/gear_effects.gd")
const ItemDataScript := preload("res://resources/items/item_data.gd")
const GEAR := {"claw_sleeves": "claws", "bell_collar": "collar", "bounce_charm": "charm"}

var failures: Array[String] = []
var checks: int = 0
var change_count: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _on_changed() -> void:
	change_count += 1


func _make_claws(id: String) -> Resource:
	var item = ItemDataScript.new()
	item.item_id = id
	item.display_name = "测试爪套"
	item.category = ItemDataScript.Category.GEAR
	item.gear_slot = "claws"
	item.max_stack = 1
	item.keep_on_death = true
	item.effects = {"backstab_crit_chance": 0.05}
	return item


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
	eq.equipment_changed.connect(_on_changed)

	# --- the three pieces ---------------------------------------------------------------------
	_check(eq.SLOTS == ["claws", "collar", "charm"], "three slots: claws, collar, charm")
	for id in GEAR:
		var item = inv.get_item_data(id)
		_check(item != null, "%s is a registered item" % id)
		if item == null:
			continue
		_check(int(item.category) == int(ItemDataScript.Category.GEAR) and item.category_name() == "装备" and item.is_gear(), "%s is gear" % id)
		_check(item.gear_slot == GEAR[id], "%s is worn in the %s slot" % [id, GEAR[id]])
		_check(item.max_stack == 1 and item.keep_on_death and not item.usable, "%s: one at a time, never lost, not usable" % id)
		_check(item.is_valid_item() and GearEffects.is_valid_effects(item.effects), "%s is valid and its effects are allowed" % id)
		_check(item.icon != null and item.icon.get_size() == Vector2(64, 64), "%s has a 64x64 icon" % id)

	# --- what gear may change -----------------------------------------------------------------
	_check(not GearEffects.is_valid_effects({}), "gear without any effect is not valid")
	_check(not GearEffects.is_valid_effects({"player_base_health": 1}), "gear cannot change the player's health")
	_check(not GearEffects.is_valid_effects({"slime_base_health": 1}), "...nor an enemy's numbers")
	_check(not GearEffects.is_valid_effects({"dash_max_charges": "one"}), "...and amounts must be numbers")
	_check(not GearEffects.is_valid_effects("nope"), "...in a dictionary")
	_check(GearEffects.is_valid_effects({"dash_max_charges": 1, "backstab_crit_chance": 0.1}), "allowed fields are fine")
	var bad = _make_claws("bad")
	bad.gear_slot = "hat"
	_check(not bad.is_valid_item(), "gear needs a real slot")
	bad = _make_claws("bad")
	bad.max_stack = 5
	_check(not bad.is_valid_item(), "gear is one piece per stack")
	bad = _make_claws("bad")
	bad.keep_on_death = false
	_check(not bad.is_valid_item(), "gear must be protected from a fall")
	bad = _make_claws("bad")
	bad.usable = true
	_check(not bad.is_valid_item(), "gear is worn, not used")
	bad = _make_claws("bad")
	bad.effects = {"player_base_health": 1}
	_check(not bad.is_valid_item(), "gear that tries to add health is invalid")
	_check(_make_claws("fine").is_valid_item(), "a well-formed piece is valid")

	# --- putting gear on ----------------------------------------------------------------------
	inv.add_item("claw_sleeves", 1)
	inv.add_item("yarn", 5)
	change_count = 0
	var result: Dictionary = eq.equip("claw_sleeves")
	_check(bool(result["success"]) and result["slot"] == "claws" and result["previous"] == "", "the claw sleeves go on the claws slot")
	_check(eq.get_equipped("claws") == "claw_sleeves" and eq.get_equipped_item("claws").display_name == "毛线爪套", "...and are worn")
	_check(inv.get_item_count("claw_sleeves") == 0, "worn gear leaves the backpack")
	_check(inv.get_item_count("yarn") == 5, "nothing else in the backpack changes")
	_check(change_count == 1, "one change signal per change")
	_check(eq.equip("claw_sleeves")["reason"] == "not_in_backpack", "gear that is not in the backpack cannot be put on")
	_check(eq.equip("yarn")["reason"] == "not_gear", "a material is not gear")
	_check(eq.equip("no_such_item")["reason"] == "not_gear", "an unknown item is not gear")
	_check(change_count == 1 and eq.get_equipped("claws") == "claw_sleeves", "refusals change nothing and send no signal")

	# --- swapping -----------------------------------------------------------------------------
	inv.item_database["test_claws_2"] = _make_claws("test_claws_2")
	inv.add_item("test_claws_2", 1)
	change_count = 0
	var swap: Dictionary = eq.equip("test_claws_2")
	_check(bool(swap["success"]) and swap["previous"] == "claw_sleeves", "swapping reports the piece it replaced")
	_check(eq.get_equipped("claws") == "test_claws_2" and inv.get_item_count("claw_sleeves") == 1 and inv.get_item_count("test_claws_2") == 0, "the old piece is back in the backpack, the new one is worn")
	_check(change_count == 1, "a swap is one change")
	# even in a completely full backpack: the new piece frees the very place the old one needs
	inv.clear_all()
	eq.load_save_data({"claws": "claw_sleeves"})
	inv.add_item("test_claws_2", 1)
	for i in range(1, inv.SLOT_COUNT):
		inv.slots[i] = {"item_id": "stone", "quantity": 99}
	_check(inv.get_empty_slot_count() == 0, "the backpack is completely full")
	var full_swap: Dictionary = eq.equip("test_claws_2")
	_check(bool(full_swap["success"]) and eq.get_equipped("claws") == "test_claws_2" and inv.get_item_count("claw_sleeves") == 1, "a swap works even in a full backpack")

	# --- taking gear off ----------------------------------------------------------------------
	_check(eq.unequip("charm")["reason"] == "empty_slot", "an empty slot has nothing to take off")
	_check(eq.unequip("hat")["reason"] == "unknown_slot", "there is no hat slot")
	var blocked: Dictionary = eq.unequip("claws")
	_check(not bool(blocked["success"]) and blocked["reason"] == "inventory_full" and eq.get_equipped("claws") == "test_claws_2", "no room in a full backpack: it stays on and nothing changes")
	inv.slots[5] = {"item_id": "", "quantity": 0}
	var off: Dictionary = eq.unequip("claws")
	_check(bool(off["success"]) and eq.get_equipped("claws") == "" and inv.get_item_count("test_claws_2") == 1, "with a free place it comes off into the backpack")

	# --- only at home -------------------------------------------------------------------------
	inv.clear_all()
	inv.add_item("bell_collar", 1)
	exp.run_active = false
	exp.begin_run("forest_grove")
	_check(not eq.can_change(), "gear cannot be changed during an expedition")
	_check(eq.equip("bell_collar")["reason"] == "expedition_active" and inv.get_item_count("bell_collar") == 1 and eq.get_equipped("collar") == "", "putting gear on during an expedition is refused and changes nothing")
	eq.load_save_data({"collar": "bell_collar"})
	_check(eq.unequip("collar")["reason"] == "expedition_active" and eq.get_equipped("collar") == "bell_collar", "taking gear off during an expedition is refused too")
	exp.run_active = false
	exp.load_save_data({})
	_check(eq.can_change(), "back home, gear can be changed again")

	# --- a fall -------------------------------------------------------------------------------
	inv.clear_all()
	eq.load_save_data({})
	for id in GEAR:
		inv.add_item(id, 1)
	inv.add_item("yarn", 20)
	eq.equip("claw_sleeves")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var loss: Dictionary = inv.apply_death_loss(rng)
	_check(inv.get_item_count("bell_collar") == 1 and inv.get_item_count("bounce_charm") == 1, "gear carried in the backpack is never lost")
	_check(eq.get_equipped("claws") == "claw_sleeves", "worn gear is untouched by a fall")
	_check(int(loss["lost_total"]) == 10 and inv.get_item_count("yarn") == 10, "only the 20 yarn counts: half of it is lost, the gear is not counted")
	_check(loss["kept"].has("bell_collar") and loss["kept"].has("bounce_charm"), "the settlement lists the gear as kept")

	# --- the save state -----------------------------------------------------------------------
	var all_three := {"claws": "claw_sleeves", "collar": "bell_collar", "charm": "bounce_charm"}
	eq.load_save_data(all_three)
	_check(eq.get_save_data() == all_three, "a full set of gear round-trips through the save data")
	eq.load_save_data({"claws": "bell_collar"})
	_check(eq.get_equipped("claws") == "", "gear in the wrong slot is dropped when loading")
	eq.load_save_data({"claws": "from_a_newer_version", "charm": "yarn"})
	_check(eq.get_save_data() == {"claws": "", "collar": "", "charm": ""}, "unknown ids and non-gear are dropped when loading")
	eq.load_save_data("garbage")
	_check(eq.get_save_data() == {"claws": "", "collar": "", "charm": ""}, "garbage loads as nothing worn")
	eq.load_save_data(null)
	_check(eq.get_equipped("collar") == "", "null loads as nothing worn")

	inv.item_database.erase("test_claws_2")
	eq.load_save_data({})
	inv.clear_all()
	exp.run_active = false
	if failures.is_empty():
		print("EQUIPMENT_MANAGER_PASSED: %d checks" % checks)
		quit(0)
	else:
		for failure in failures:
			printerr("FAIL: ", failure)
		printerr("EQUIPMENT_MANAGER_FAILED: %d" % failures.size())
		quit(1)


func _check(condition: bool, description: String) -> void:
	checks += 1
	if condition:
		print("PASS: ", description)
	else:
		failures.append(description)
