extends SceneTree

# The equipment save field is optional and checked like the other profile sections: an old save has
# none, a bad shape is rejected, unknown ids are dropped, a new game starts bare, the real save file
# round-trips, and the F3 debug snapshot keeps worn gear safe.

var failures: Array[String] = []
var checks: int = 0
var test_path := ""


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await process_frame
	var pm = root.get_node("ProgressionManager")
	var inv = root.get_node("InventoryManager")
	var eq = root.get_node("EquipmentManager")
	var exp = root.get_node("ExpeditionManager")
	var balance = root.get_node("CombatBalance")
	var original_path: String = pm.save_path
	var original_test_mode: bool = pm._test_mode
	test_path = "user://equipment_compat_%d.json" % Time.get_ticks_usec()
	_remove_profile_family(test_path)
	pm.save_path = test_path
	pm._test_mode = true
	pm._profile_save_blocked_by_newer_version = false
	exp.run_active = false
	pm._load_profile_data({})
	inv.clear_all()
	var bare := {"claws": "", "collar": "", "charm": ""}

	# --- the profile carries the field --------------------------------------------------------
	var profile: Dictionary = pm._profile_data()
	_check(profile.has("equipment") and profile["equipment"] == bare, "a profile always carries the equipment field")
	inv.add_item("claw_sleeves", 1)
	inv.add_item("bounce_charm", 1)
	eq.equip("claw_sleeves")
	eq.equip("bounce_charm")
	profile = pm._profile_data()
	_check(profile["equipment"] == {"claws": "claw_sleeves", "collar": "", "charm": "bounce_charm"}, "worn gear is in the profile")
	_check(inv.get_item_count("claw_sleeves") == 0 and inv.get_item_count("bounce_charm") == 0, "...and not stored a second time in the backpack")

	# --- as JSON on disk, loaded back ---------------------------------------------------------
	var on_disk: Dictionary = JSON.parse_string(JSON.stringify(profile))
	eq.load_save_data({})
	_check(eq.get_save_data() == bare and balance.tuning.dash_max_charges == 2, "(taken off for the test)")
	pm._load_profile_data(on_disk)
	_check(eq.get_equipped("claws") == "claw_sleeves" and eq.get_equipped("charm") == "bounce_charm" and eq.get_equipped("collar") == "", "loading the profile puts the gear back on")
	_check(balance.tuning.dash_max_charges == 3, "...and the combat numbers follow")

	# --- the real save file -------------------------------------------------------------------
	pm._test_mode = false
	pm.save_now()
	_check(FileAccess.file_exists(ProjectSettings.globalize_path(test_path)), "saving writes the isolated profile file")
	eq.load_save_data({})
	pm._load_profile()
	_check(eq.get_equipped("claws") == "claw_sleeves" and eq.get_equipped("charm") == "bounce_charm", "the real save file brings the gear back")
	pm._test_mode = true

	# --- old and bad saves --------------------------------------------------------------------
	var old: Dictionary = on_disk.duplicate(true)
	old.erase("equipment")
	pm._load_profile_data(old)
	_check(eq.get_save_data() == bare, "an old profile without the field loads with nothing worn")
	_check(pm._is_valid_profile_fields(old, true), "...and is still a valid profile")
	_check(pm._is_valid_profile_fields(on_disk, true), "a profile with equipment is valid")
	var bad_type: Dictionary = on_disk.duplicate(true)
	bad_type["equipment"] = "claws"
	_check(not pm._is_valid_profile_fields(bad_type, true), "equipment that is not a dictionary is rejected")
	var bad_value: Dictionary = on_disk.duplicate(true)
	bad_value["equipment"] = {"claws": 5}
	_check(not pm._is_valid_profile_fields(bad_value, true), "a non-text entry is rejected")
	var future: Dictionary = on_disk.duplicate(true)
	future["equipment"] = {"claws": "from_a_newer_version", "collar": "bell_collar", "charm": "yarn"}
	pm._load_profile_data(future)
	_check(eq.get_save_data() == {"claws": "", "collar": "bell_collar", "charm": ""}, "unknown ids and non-gear are dropped, valid gear stays")
	future["equipment"] = {"claws": "bell_collar", "collar": "", "charm": ""}
	pm._load_profile_data(future)
	_check(eq.get_save_data() == bare, "gear in the wrong slot is dropped")

	# --- a new game ---------------------------------------------------------------------------
	eq.load_save_data({"claws": "claw_sleeves"})
	pm._load_profile_data({})
	_check(eq.get_save_data() == bare and balance.tuning.dash_max_charges == 2, "a new game starts with nothing worn")

	# --- the F3 debug session -----------------------------------------------------------------
	pm._load_profile_data(on_disk)
	pm.begin_debug_session()
	eq.unequip("claws")
	_check(eq.get_equipped("claws") == "", "(gear taken off during the debug session)")
	pm.restore_debug_session_snapshot()
	_check(eq.get_equipped("claws") == "claw_sleeves" and eq.get_equipped("charm") == "bounce_charm", "the debug snapshot brings the worn gear back")
	pm.debug_session = false
	pm._debug_snapshot.clear()

	eq.load_save_data({})
	inv.clear_all()
	pm._test_mode = original_test_mode
	pm.save_path = original_path
	_remove_profile_family(test_path)
	if failures.is_empty():
		print("EQUIPMENT_SAVE_COMPAT_PASSED: %d checks" % checks)
		quit(0)
	else:
		for failure in failures:
			printerr("FAIL: ", failure)
		printerr("EQUIPMENT_SAVE_COMPAT_FAILED: %d" % failures.size())
		quit(1)


func _remove_profile_family(path: String) -> void:
	var absolute := ProjectSettings.globalize_path(path)
	var directory := absolute.get_base_dir()
	var prefix := absolute.get_file()
	var dir := DirAccess.open(directory)
	if dir == null:
		return
	for file_name in dir.get_files():
		if file_name.begins_with(prefix):
			DirAccess.remove_absolute(directory.path_join(file_name))


func _check(condition: bool, description: String) -> void:
	checks += 1
	if condition:
		print("PASS: ", description)
	else:
		failures.append(description)
