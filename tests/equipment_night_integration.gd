extends SceneTree

# Equipment work, phase 5: gear goes out with the cat. The worn gear's numbers are in the cat that
# spawns on the night map (and add no health), they do not stack when rebuilt, gear cannot be changed
# during the expedition, a fall takes neither the worn nor the carried gear, and back home gear can
# be changed again.

var failures: Array[String] = []
var checks: int = 0
var reports: Array = []


func _initialize() -> void:
	call_deferred("_run")


func _on_settlement(report: Dictionary) -> void:
	reports.append(report)


func _run() -> void:
	var progression := root.get_node("ProgressionManager")
	var expedition := root.get_node("ExpeditionManager")
	var day_manager := root.get_node("DayManager")
	var inv := root.get_node("InventoryManager")
	var eq := root.get_node("EquipmentManager")
	var balance := root.get_node("CombatBalance")
	var settlement := root.get_node("SettlementScreen")
	progression._test_mode = true
	progression.debug_session = false
	progression._load_profile_data({})
	expedition.load_save_data({})
	day_manager.current_state = day_manager.TimeState.DAY
	day_manager.clear_night_snapshot()
	inv.clear_all()
	eq.load_save_data({})
	settlement.show_delay = 0.0
	expedition.run_settlement.connect(_on_settlement)

	var day_scene: Node = load("res://scenes/main.tscn").instantiate()
	var day_bgm := day_scene.get_node_or_null("BGMPlayer")
	if day_bgm != null:
		day_bgm.autoplay = false
		day_bgm.stream = null
	root.add_child(day_scene)
	current_scene = day_scene
	await physics_frame
	var day_stats := day_scene.get_node("Cat/Stats")
	day_stats.hunger = 80.0
	day_stats.mood = 50.0
	day_stats.energy = 50.0  # no night health bonus: any extra health could only come from gear

	# --- put the gear on at home --------------------------------------------------------------
	inv.add_item("claw_sleeves", 2)  # one to wear, one carried as a spare
	inv.add_item("bell_collar", 1)
	inv.add_item("bounce_charm", 1)
	inv.add_item("yarn", 20)
	for id in ["claw_sleeves", "bell_collar", "bounce_charm"]:
		_check(bool(eq.equip(id)["success"]), "%s goes on at home" % id)

	# --- out into the night -------------------------------------------------------------------
	await day_manager.switch_to_night()
	await physics_frame
	_check(day_manager.current_state == day_manager.TimeState.NIGHT, "the cat is out in the night")
	var night_scene := current_scene
	var night_music := night_scene.get_node_or_null("NightMusic")
	if night_music != null:
		night_music.stop()
		night_music.stream = null
	var night_player := get_first_node_in_group("player")
	night_player.set_physics_process(false)
	night_player.set_process(false)
	_check(night_player.dash_max_charges == 3 and is_equal_approx(night_player.perfect_guard_window, 0.30), "the night cat has the worn gear's numbers: 3 dash charges, perfect guard 0.30 s")
	_check(is_equal_approx(balance.tuning.backstab_crit_chance, 0.65), "...and the combat numbers carry the claw sleeves too")
	_check(night_player.max_health == 5, "gear adds no health: still 5")

	# --- no changes on the expedition ---------------------------------------------------------
	_check(not eq.can_change(), "gear cannot be changed during the expedition")
	_check(eq.equip("claw_sleeves")["reason"] == "expedition_active", "putting gear on is refused out there")
	_check(eq.unequip("charm")["reason"] == "expedition_active", "...and so is taking it off")
	for _i in range(3):
		eq.refresh_combat_tuning()
	night_player._apply_combat_tuning()
	_check(night_player.dash_max_charges == 3 and balance.tuning.dash_max_charges == 3, "rebuilding the numbers again does not stack them")

	# --- a fall -------------------------------------------------------------------------------
	expedition.on_player_died(night_player)
	await process_frame
	_check(reports.size() == 1 and str(reports[0]["reason"]) == "death", "the cat falls and the settlement is reported")
	_check(eq.get_equipped("claws") == "claw_sleeves" and eq.get_equipped("collar") == "bell_collar" and eq.get_equipped("charm") == "bounce_charm", "after the fall the worn gear is still on")
	_check(inv.get_item_count("claw_sleeves") == 1, "...and the spare piece in the backpack is still there")
	var loss: Dictionary = reports[0]["items"]
	_check(int(loss["lost_total"]) == 10 and inv.get_item_count("yarn") == 10, "only the 20 yarn counted: half of it was lost")
	_check(loss["kept"].has("claw_sleeves"), "the settlement lists the carried gear as kept")

	# --- home again ---------------------------------------------------------------------------
	_check(settlement.is_open(), "the settlement screen is up")
	settlement.confirm()
	await scene_changed
	await physics_frame
	var returned_bgm = current_scene.get_node_or_null("BGMPlayer")
	if returned_bgm != null:
		returned_bgm.stop()
		returned_bgm.stream = null
	_check(day_manager.current_state == day_manager.TimeState.DAY and not expedition.run_active, "back home")
	_check(eq.can_change(), "at home gear can be changed again")
	_check(bool(eq.unequip("charm")["success"]) and balance.tuning.dash_max_charges == 2, "taking the charm off brings the dash back to 2 charges")
	var home_player := get_first_node_in_group("player")
	_check(home_player.max_health == 5, "the cat at home has 5 health")
	for _frame in range(10):
		await process_frame

	eq.load_save_data({})
	inv.clear_all()
	if failures.is_empty():
		print("EQUIPMENT_NIGHT_INTEGRATION_PASSED: %d checks" % checks)
		quit(0)
	else:
		for failure in failures:
			printerr("FAIL: ", failure)
		printerr("EQUIPMENT_NIGHT_INTEGRATION_FAILED: %d" % failures.size())
		quit(1)


func _check(condition: bool, description: String) -> void:
	checks += 1
	if condition:
		print("PASS: ", description)
	else:
		failures.append(description)
