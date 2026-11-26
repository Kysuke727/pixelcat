extends SceneTree

# Equipment work, phase 3: crafting gear. The three recipes need the workbench, one material that
# only a particular enemy or place gives, and fish. The fish is part of the same all-or-nothing step
# as the materials: a craft that cannot be paid for, or does not fit in the backpack, takes nothing.

const RecipeScript := preload("res://resources/crafting/crafting_recipe.gd")
const GEAR_RECIPES := {
	"craft_claw_sleeves": "claw_sleeves",
	"craft_bell_collar": "bell_collar",
	"craft_bounce_charm": "bounce_charm",
}
const COMMON := ["yarn", "stone", "wood"]

var failures: Array[String] = []
var checks: int = 0
var crafted_events: Array = []


func _initialize() -> void:
	call_deferred("_run")


## The small status tag at the right of a recipe in the list.
func _list_tag(ui, recipe_name: String) -> String:
	for button in ui.recipe_list.get_children():
		if button is Button and button.text == recipe_name and button.get_child_count() > 0:
			return str(button.get_child(0).text)
	return ""


func _on_crafted(recipe_id: String, _item_id: String, _quantity: int) -> void:
	crafted_events.append(recipe_id)


func _stock(inv, recipe, times: int) -> void:
	for id in recipe.ingredients:
		inv.add_item(str(id), int(recipe.ingredients[id]) * times)


func _run() -> void:
	var pm = root.get_node("ProgressionManager")
	pm._test_mode = true
	pm._load_profile_data({})
	var inv = root.get_node("InventoryManager")
	var crafting = root.get_node("CraftingManager")
	var currency = root.get_node("CurrencyManager")
	var eq = root.get_node("EquipmentManager")
	var balance = root.get_node("CombatBalance")
	var exp = root.get_node("ExpeditionManager")
	exp.run_active = false
	inv.clear_all()
	eq.load_save_data({})
	currency.load_save_data({"fish_count": 0})
	crafting.crafted.connect(_on_crafted)

	# --- the recipes --------------------------------------------------------------------------
	var order: Array = []
	for recipe in crafting.get_recipes():
		order.append(str(recipe.recipe_id))
	_check(order.slice(0, 2) == ["craft_yarn_ball", "craft_cat_teaser"] and order.slice(2) == GEAR_RECIPES.keys(), "the gear recipes come after the two old ones: %s" % str(order))
	for id in ["craft_yarn_ball", "craft_cat_teaser"]:
		_check(crafting.get_recipe(id).fish_cost == 0, "the old recipe %s costs no fish" % id)
	for id in GEAR_RECIPES:
		var recipe = crafting.get_recipe(id)
		_check(recipe != null and recipe.is_valid_recipe(), "%s is a valid recipe" % id)
		if recipe == null:
			continue
		_check(recipe.requires_workbench and recipe.fish_cost > 0, "%s needs the workbench and some fish" % id)
		_check(recipe.result_item_id == GEAR_RECIPES[id] and inv.get_item_data(recipe.result_item_id).is_gear(), "%s makes the piece of gear" % id)
		var special := 0
		for ingredient in recipe.ingredients:
			_check(inv.get_item_data(str(ingredient)) != null, "%s: ingredient %s exists" % [id, ingredient])
			special += 0 if COMMON.has(str(ingredient)) else 1
		_check(special >= 1, "%s needs a material that is not one of the common three" % id)
	var bad = RecipeScript.new()
	bad.recipe_id = "x"
	bad.display_name = "x"
	bad.ingredients = {"wood": 1}
	bad.result_item_id = "yarn_ball"
	_check(bad.is_valid_recipe(), "(a minimal recipe is valid)")
	bad.fish_cost = -1
	_check(not bad.is_valid_recipe(), "a negative fish cost is invalid")

	# --- what stops a craft -------------------------------------------------------------------
	var sleeves = crafting.get_recipe("craft_claw_sleeves")
	var cost: int = sleeves.fish_cost
	_check(crafting.check_craft("craft_claw_sleeves", true)["reason"] == "insufficient_materials", "nothing in the backpack: not enough materials")
	_stock(inv, sleeves, 1)
	currency.load_save_data({"fish_count": cost})
	_check(crafting.check_craft("craft_claw_sleeves", false)["reason"] == "workbench_required", "not at the workbench: refused")
	currency.load_save_data({"fish_count": cost - 1})
	_check(crafting.check_craft("craft_claw_sleeves", true)["reason"] == "not_enough_fish", "materials but one fish short: not enough fish")
	_check(crafting.get_max_craftable("craft_claw_sleeves", true) == 0, "...so none can be made")
	currency.load_save_data({"fish_count": cost})
	_check(bool(crafting.check_craft("craft_claw_sleeves", true)["success"]), "materials and exactly enough fish: it can be made")

	# --- paying: materials and fish go together -----------------------------------------------
	currency.load_save_data({"fish_count": cost - 1})
	var snapshot: Array = inv.get_save_data()
	var refused: Dictionary = crafting.craft("craft_claw_sleeves", true)
	_check(not bool(refused["success"]) and refused["reason"] == "not_enough_fish", "a craft that cannot be paid is refused")
	_check(inv.get_save_data() == snapshot and currency.fish_count == cost - 1, "...and nothing was taken: materials and fish are as they were")
	_check(crafted_events.is_empty(), "...and no crafted signal was sent")
	currency.load_save_data({"fish_count": cost + 5})
	var made: Dictionary = crafting.craft("craft_claw_sleeves", true)
	_check(bool(made["success"]), "with the fish it is crafted")
	_check(inv.get_item_count("claw_sleeves") == 1, "the claw sleeves are in the backpack")
	for id in sleeves.ingredients:
		_check(inv.get_item_count(str(id)) == 0, "all of the %s was used" % id)
	_check(currency.fish_count == 5, "exactly %d fish was paid (%d left)" % [cost, currency.fish_count])
	_check(crafted_events == ["craft_claw_sleeves"], "one crafted signal")

	# --- a full backpack takes nothing either -------------------------------------------------
	inv.clear_all()
	var collar = crafting.get_recipe("craft_bell_collar")
	var ids: Array = collar.ingredients.keys()
	for i in range(ids.size()):
		inv.slots[i] = {"item_id": str(ids[i]), "quantity": 99}  # a big stack: using some frees no place
	for i in range(ids.size(), inv.SLOT_COUNT):
		inv.slots[i] = {"item_id": "stone", "quantity": 99}
	currency.load_save_data({"fish_count": 100})
	snapshot = inv.get_save_data()
	var full: Dictionary = crafting.craft("craft_bell_collar", true)
	_check(not bool(full["success"]) and full["reason"] == "inventory_full", "no place for the collar: refused")
	_check(inv.get_save_data() == snapshot and currency.fish_count == 100, "...and neither materials nor fish were taken")

	# --- several at once ----------------------------------------------------------------------
	inv.clear_all()
	var charm = crafting.get_recipe("craft_bounce_charm")
	_stock(inv, charm, 3)
	currency.load_save_data({"fish_count": charm.fish_cost})
	_check(crafting.get_max_craftable("craft_bounce_charm", true) == 1, "materials for 3 but fish for 1: at most 1")
	currency.load_save_data({"fish_count": charm.fish_cost * 5})
	inv.remove_item("wing", int(charm.ingredients["wing"]))
	_check(crafting.get_max_craftable("craft_bounce_charm", true) == 2, "fish for 5 but wings for 2: at most 2")
	var two: Dictionary = crafting.craft("craft_bounce_charm", true, 2)
	_check(bool(two["success"]) and inv.get_item_count("bounce_charm") == 2, "two charms at once")
	_check(currency.fish_count == charm.fish_cost * 3, "...and the fish for two was paid")

	# --- the whole loop: craft, wear, feel it -------------------------------------------------
	inv.clear_all()
	for id in GEAR_RECIPES:
		_stock(inv, crafting.get_recipe(id), 1)
	currency.load_save_data({"fish_count": 120})
	for id in GEAR_RECIPES:
		_check(bool(crafting.craft(id, true)["success"]), "%s can be crafted" % id)
	_check(currency.fish_count == 0, "three pieces cost the 120 fish")
	for gear in GEAR_RECIPES.values():
		_check(bool(eq.equip(gear)["success"]), "%s can be put on" % gear)
	_check(balance.tuning.dash_max_charges == 3 and is_equal_approx(balance.tuning.perfect_guard_window, 0.30) and is_equal_approx(balance.tuning.backstab_crit_chance, 0.65), "all three worn: the combat numbers changed")

	# --- the crafting screen shows the fish and says when it is short -------------------------
	var scene = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	var ui = scene.get_node("CraftingUI")
	eq.load_save_data({})
	inv.clear_all()
	_stock(inv, sleeves, 1)
	currency.load_save_data({"fish_count": 0})
	ui.open_crafting(true, false)
	ui._select_recipe("craft_claw_sleeves")
	await process_frame
	_check(ui.detail_materials.get_child_count() == sleeves.ingredients.size() + 1, "the detail pane lists the materials and one more row for the fish")
	_check(ui.craft_button.disabled and ui.craft_button.text == "小鱼干不足", "without fish the button says so: '%s'" % ui.craft_button.text)
	currency.load_save_data({"fish_count": cost})
	ui._refresh()
	await process_frame
	_check(not ui.craft_button.disabled and ui.craft_button.text.begins_with("制作"), "with the fish the button is ready: '%s'" % ui.craft_button.text)
	ui.close_crafting()
	ui.open_crafting(true, false)
	currency.load_save_data({"fish_count": 0})
	ui._refresh()
	await process_frame
	_check(_list_tag(ui, "毛线爪套") == "小鱼干不足", "everything but the fish is there: the list says so (%s)" % _list_tag(ui, "毛线爪套"))
	_check(_list_tag(ui, "铃铛项圈") == "材料不足", "no materials at all: the list says not enough materials (%s)" % _list_tag(ui, "铃铛项圈"))
	currency.load_save_data({"fish_count": cost})
	ui._refresh()
	await process_frame
	_check(_list_tag(ui, "毛线爪套") == "可制作", "with the fish too: craftable (%s)" % _list_tag(ui, "毛线爪套"))
	ui._craft_selected()
	_check(inv.get_item_count("claw_sleeves") == 1 and currency.fish_count == 0, "pressing it crafts the sleeves and pays the fish")
	_check(ui.status_label.text.contains("制作成功"), "...and says so")
	ui.close_crafting()
	# --- the F3 debug panel hands out everything the recipes need, and it all goes back ---
	pm.begin_debug_session()
	var fish_before: int = currency.fish_count
	scene.get_node("DebugPanel")._give_crafting_supplies()
	_check(inv.get_item_count("horn") >= 3 and inv.get_item_count("bell") >= 1 and currency.fish_count == fish_before + 200, "the debug panel hands out the materials and 200 fish")
	for id in GEAR_RECIPES:
		_check(bool(crafting.check_craft(id, true)["success"]), "...which is enough for %s" % id)
	pm.restore_debug_session_snapshot()
	_check(inv.get_item_count("horn") == 0 and currency.fish_count == fish_before, "closing the debug session takes it all back")
	pm.debug_session = false
	pm._debug_snapshot.clear()
	scene.queue_free()
	await process_frame

	eq.load_save_data({})
	inv.clear_all()
	currency.load_save_data({"fish_count": 0})
	if failures.is_empty():
		print("EQUIPMENT_CRAFTING_PASSED: %d checks" % checks)
		quit(0)
	else:
		for failure in failures:
			printerr("FAIL: ", failure)
		printerr("EQUIPMENT_CRAFTING_FAILED: %d" % failures.size())
		quit(1)


func _check(condition: bool, description: String) -> void:
	checks += 1
	if condition:
		print("PASS: ", description)
	else:
		failures.append(description)
