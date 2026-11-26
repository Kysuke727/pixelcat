extends SceneTree

# Equipment work, phase 1: more materials. Any item whose category is "material" may drop or be
# saved in an expedition (no hard-coded yarn / stone / wood list); every enemy kind has a
# signature drop on top of the common roll (jelly, horn, wing); the three guards give a bell;
# the shed stash holds cloth.

const Loot := preload("res://scripts/material_loot.gd")
const NEW_MATERIALS := ["jelly", "horn", "wing", "cloth", "bell"]

var failures: Array[String] = []
var checks: int = 0
var scene: Node2D


func _initialize() -> void:
	call_deferred("_run")


func _frames(n: int) -> void:
	for _i in range(n):
		await physics_frame


func _ids(records: Array[Dictionary]) -> Array:
	var ids: Array = []
	for record in records:
		ids.append(str(record["item_id"]))
	return ids


func _run() -> void:
	var pm = root.get_node("ProgressionManager")
	pm._test_mode = true
	pm._load_profile_data({})
	var inv = root.get_node("InventoryManager")
	var exp = root.get_node("ExpeditionManager")
	inv.clear_all()

	# --- the items ----------------------------------------------------------------------------
	for id in ["yarn", "stone", "wood"] + NEW_MATERIALS:
		var item = inv.get_item_data(id)
		_check(item != null, "%s is a registered item" % id)
		if item == null:
			continue
		_check(Loot.is_material(id, inv), "%s counts as a material" % id)
		_check(item.icon != null and item.icon.get_size() == Vector2(64, 64), "%s has a 64x64 icon" % id)
		_check(item.max_stack == 99 and not item.usable and not item.description.is_empty(), "%s stacks to 99 and has a description" % id)
	for id in ["herb_pack", "cat_teaser", "test_potion", "no_such_item", ""]:
		_check(not Loot.is_material(id, inv), "'%s' is not a material" % id)

	# --- the signature roll -------------------------------------------------------------------
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261127
	_check(Loot.roll_signature("", 1.0, rng).is_empty(), "no signature material -> nothing extra")
	_check(Loot.roll_signature("horn", 0.0, rng).is_empty(), "chance 0 never drops")
	var always := true
	for _i in range(500):
		var one: Array[String] = Loot.roll_signature("horn", 1.0, rng)
		always = always and one.size() == 1 and one[0] == "horn"
	_check(always, "chance 1 always drops exactly one")
	var hits := 0
	for _i in range(20000):
		hits += Loot.roll_signature("jelly", 0.35, rng).size()
	_check(absf(float(hits) / 20000.0 - 0.35) < 0.02, "chance 0.35 drops about 35 percent of the time (%d / 20000)" % hits)

	# --- what each enemy kind drops (the real forest scene) -----------------------------------
	exp.begin_run("forest_grove")
	root.get_node("DayManager").current_state = root.get_node("DayManager").TimeState.NIGHT
	scene = load("res://scenes/worlds/forest_grove.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(2)
	for enemy in get_nodes_in_group("enemies"):
		enemy.set_physics_process(false)
	var charger: Node = scene.get_node("Charger1")
	var flyer: Node = scene.get_node("Flyer1")
	var slime: Node = scene.get_node("Slime1")
	_check(charger.signature_material == "horn" and charger.signature_chance == 1.0, "a charger is set to drop a horn every time")
	_check(flyer.signature_material == "wing" and flyer.signature_chance == 1.0, "a flyer is set to drop a wing every time")
	_check(slime.signature_material == "jelly" and is_equal_approx(slime.signature_chance, 0.35), "a slime is set to drop jelly 35 percent of the time")
	var horns := 0
	var wings := 0
	for _i in range(40):
		horns += 1 if _ids(charger._prepare_material_drops()).has("horn") else 0
		wings += 1 if _ids(flyer._prepare_material_drops()).has("wing") else 0
	_check(horns == 40, "every charger death rolls a horn (%d / 40)" % horns)
	_check(wings == 40, "every flyer death rolls a wing (%d / 40)" % wings)
	for guard_name in ["SecretGuard", "NookGuard", "StashGuard"]:
		var guard: Node = scene.get_node(guard_name)
		_check(guard.signature_material == "bell" and guard.signature_chance == 1.0, "%s is set to drop a bell every time" % guard_name)
		var bells := 0
		for _i in range(40):
			bells += 1 if _ids(guard._prepare_material_drop_records()).has("bell") else 0
		_check(bells == 40, "every %s death rolls a bell (%d / 40)" % [guard_name, bells])
	var jelly := 0
	var most := 0
	for _i in range(2000):
		var ids := _ids(slime._prepare_material_drop_records())
		jelly += 1 if ids.has("jelly") else 0
		most = maxi(most, ids.size())
	_check(absf(float(jelly) / 2000.0 - 0.35) < 0.05, "a normal slime rolls jelly about 35 percent of the time (%d / 2000)" % jelly)
	_check(most <= 5, "never more than 4 common materials plus one signature (%d)" % most)
	var plain := 0
	for _i in range(200):
		var common_only := _ids(charger._prepare_material_drops())
		common_only.erase("horn")
		plain += 1 if common_only.size() >= 1 and common_only.size() <= 4 else 0
	_check(plain == 200, "the common 1-4 material roll is still there on top of the horn")

	# --- a killed charger: drop registered, save valid, pickup works --------------------------
	charger.global_position = Vector2(2600, 1150)
	charger.receive_damage(999.0, charger.global_position + Vector2(0, 40), 0.0)
	await _frames(2)
	var horn_drop := ""
	for drop_id in exp.material_drops:
		if str(exp.material_drops[drop_id]["item_id"]) == "horn":
			horn_drop = str(drop_id)
	_check(not horn_drop.is_empty(), "killing a charger registers its horn drop")
	var saved: Dictionary = exp.get_save_data().duplicate(true)
	_check(pm._is_valid_expedition_data(saved), "an expedition save that holds a horn drop is valid")
	exp.load_save_data(saved)
	_check(exp.material_drops.has(horn_drop), "...and the horn drop survives loading")
	inv.clear_all()
	_check(exp.collect_saved_material_drop(horn_drop), "the horn can be picked up")
	_check(inv.get_item_count("horn") == 1, "...and lands in the backpack")

	# --- things that are not materials are still refused --------------------------------------
	var bogus: Array[Dictionary] = [{"id": "X:material:0", "item_id": "herb_pack", "position": [0.0, 0.0], "amount": 1}]
	var no_fish: Array[Dictionary] = []
	exp.complete_enemy_with_drops("BogusEnemy", 0, no_fish, bogus)
	_check(not exp.material_drops.has("X:material:0"), "a non-material item is not recorded as a drop")
	exp.material_drops["X:material:1"] = {"id": "X:material:1", "item_id": "herb_pack", "position": [0.0, 0.0], "amount": 1}
	_check(not exp.collect_saved_material_drop("X:material:1") and inv.get_item_count("herb_pack") == 0, "a forged drop of a non-material cannot be picked up")
	_check(not pm._is_valid_expedition_data(exp.get_save_data().duplicate(true)), "a save naming a non-material drop is rejected")
	exp.material_drops.erase("X:material:1")

	# --- the shed stash and the level data ----------------------------------------------------
	var stash: Node = scene.get_node("Loot_stash")
	_check(int(stash.items.get("cloth", 0)) == 3 and int(stash.items.get("wood", 0)) == 4 and int(stash.items.get("stone", 0)) == 3, "the shed stash holds 4 wood, 3 stone and 3 cloth")
	var level = JSON.parse_string(FileAccess.get_file_as_string("res://tools/data/forest_grove_level.json"))
	for loot in level["loot"]:
		if str(loot["id"]) == "stash":
			_check(int(loot["items"].get("cloth", 0)) == 3, "the level data agrees: the stash has 3 cloth")
	var bell_guards := 0
	for enemy in level["enemies"]:
		if bool(enemy["optional"]):
			bell_guards += 1 if str(enemy.get("drop", "")) == "bell" else 0
	_check(bell_guards == 3, "the level data gives all three guards a bell")
	inv.clear_all()
	_check(stash.collect() and inv.get_item_count("cloth") == 3 and inv.get_item_count("wood") == 4, "stepping into the stash gives the cloth along with the rest")

	exp.load_save_data({})
	inv.clear_all()
	if failures.is_empty():
		print("MATERIAL_DROPS_PASSED: %d checks" % checks)
		quit(0)
	else:
		for failure in failures:
			printerr("FAIL: ", failure)
		printerr("MATERIAL_DROPS_FAILED: %d" % failures.size())
		quit(1)


func _check(condition: bool, description: String) -> void:
	checks += 1
	if condition:
		print("PASS: ", description)
	else:
		failures.append(description)
