extends SceneTree

# The worn gear becomes the combat numbers: CombatBalance.tuning is a COPY of the default with the
# gear's effects added. The shared default is never touched, only the gear's own numbers move, and
# a cat that spawns afterwards really uses them.

const GearEffects := preload("res://scripts/gear_effects.gd")
const GEAR_IDS := ["claw_sleeves", "bell_collar", "bounce_charm"]

var failures: Array[String] = []
var checks: int = 0


func _initialize() -> void:
	call_deferred("_run")


## Every number declared in the tuning script (not the Resource's own bookkeeping properties).
func _numbers(tuning) -> Dictionary:
	var values := {}
	for prop in tuning.get_property_list():
		if (int(prop["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0:
			values[str(prop["name"])] = tuning.get(str(prop["name"]))
	return values


func _run() -> void:
	var pm = root.get_node("ProgressionManager")
	pm._test_mode = true
	pm._load_profile_data({})
	var inv = root.get_node("InventoryManager")
	var eq = root.get_node("EquipmentManager")
	var balance = root.get_node("CombatBalance")
	root.get_node("ExpeditionManager").run_active = false
	inv.clear_all()
	eq.load_save_data({})
	var base = balance.DEFAULT_TUNING
	var defaults := _numbers(base)

	_check(base.dash_max_charges == 2 and is_equal_approx(base.backstab_crit_chance, 0.5) and is_equal_approx(base.perfect_guard_window, 0.25), "the default numbers are the ones the design starts from")
	_check(_numbers(balance.tuning) == defaults, "nothing worn: the game uses the default numbers")
	_check(balance.tuning != base, "...as a copy, so the shared resource stays out of reach")

	# --- each piece does what it says ---------------------------------------------------------
	for id in GEAR_IDS:
		inv.add_item(id, 1)
	_check(bool(eq.equip("claw_sleeves")["success"]), "claw sleeves go on")
	_check(is_equal_approx(balance.tuning.backstab_crit_chance, 0.65), "claw sleeves: backstab crit chance 50% -> 65%")
	_check(balance.tuning.dash_max_charges == 2 and is_equal_approx(balance.tuning.perfect_guard_window, 0.25), "...and nothing else changes yet")
	eq.equip("bell_collar")
	_check(is_equal_approx(balance.tuning.perfect_guard_window, 0.30) and is_equal_approx(balance.tuning.backstab_crit_chance, 0.65), "bell collar: perfect guard window 0.25 -> 0.30 s, the claws still count")
	eq.equip("bounce_charm")
	var worn = balance.tuning
	_check(worn.dash_max_charges == 3, "bounce charm: one more dash charge (2 -> 3)")
	_check(_numbers(base) == defaults, "the shared default resource has never been changed")
	var changed: Array = []
	var now := _numbers(worn)
	for key in defaults:
		if now[key] != defaults[key]:
			changed.append(key)
	changed.sort()
	_check(changed == ["backstab_crit_chance", "dash_max_charges", "perfect_guard_window"], "exactly the three gear effects moved the numbers: %s" % str(changed))
	_check(worn.player_base_health == 5 and worn.slime_base_health == 5 and worn.slime_attack_damage == 1, "the player's health and the enemies' numbers are untouched")

	# --- the cat uses them --------------------------------------------------------------------
	var cat_scene: PackedScene = load("res://scenes/player/cat.tscn")
	var geared: Node2D = cat_scene.instantiate()
	root.add_child(geared)
	await process_frame
	_check(geared.dash_max_charges == 3 and is_equal_approx(geared.perfect_guard_window, 0.30), "a cat spawned with charm and collar: 3 dash charges, perfect guard 0.30 s")
	_check(geared.max_health == 5, "...and still 5 health")
	geared.queue_free()
	await process_frame

	# --- taking it all off --------------------------------------------------------------------
	for slot in ["claws", "collar", "charm"]:
		eq.unequip(slot)
	_check(_numbers(balance.tuning) == defaults, "everything taken off: back to the default numbers")
	var plain: Node2D = cat_scene.instantiate()
	root.add_child(plain)
	await process_frame
	_check(plain.dash_max_charges == 2 and is_equal_approx(plain.perfect_guard_window, 0.25), "a cat without gear: 2 dash charges, perfect guard 0.25 s")
	plain.queue_free()
	await process_frame

	# --- limits -------------------------------------------------------------------------------
	var copy = base.duplicate()
	GearEffects.apply(copy, {"dash_max_charges": 50, "backstab_crit_chance": 5.0, "dodge_cooldown": -100.0, "perfect_guard_window": -1.0})
	_check(copy.dash_max_charges == 6 and copy.backstab_crit_chance == 1.0 and copy.dodge_cooldown == 1.0 and is_equal_approx(copy.perfect_guard_window, 0.05), "extreme amounts are clamped to sane limits")
	GearEffects.apply(copy, {"player_base_health": 10, "no_such_field": 1})
	_check(copy.player_base_health == 5, "fields that are not allowed are ignored")
	_check(base.dash_max_charges == 2 and is_equal_approx(base.perfect_guard_window, 0.25), "...and the default stays put")

	inv.clear_all()
	eq.load_save_data({})
	if failures.is_empty():
		print("EQUIPMENT_TUNING_PASSED: %d checks" % checks)
		quit(0)
	else:
		for failure in failures:
			printerr("FAIL: ", failure)
		printerr("EQUIPMENT_TUNING_FAILED: %d" % failures.size())
		quit(1)


func _check(condition: bool, description: String) -> void:
	checks += 1
	if condition:
		print("PASS: ", description)
	else:
		failures.append(description)
