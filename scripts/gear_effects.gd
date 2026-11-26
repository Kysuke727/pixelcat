extends RefCounted
## What a piece of gear may change. An effect is "this combat number, plus that much", applied to
## a COPY of the combat tuning (EquipmentManager.build_tuning). Only player-side numbers are on the
## list, so gear can never touch an enemy; and the player's health is deliberately not on it: the
## 5-health tone of the game stays (docs/equipment-design.md, decision 2).
## No autoload names in here: tests preload this script before the autoloads exist.

## combat tuning field -> limits. Every result is clamped to [min, max]; "int" fields stay whole.
const ALLOWED := {
	"backstab_crit_chance": {"min": 0.0, "max": 1.0},
	"second_claw_stun_chance": {"min": 0.0, "max": 1.0},
	"third_claw_hitbox_scale": {"min": 0.5, "max": 3.0},
	"combo_reward_fish": {"min": 0, "max": 10, "int": true},
	"combo_reward_mood": {"min": 0.0, "max": 30.0},
	"perfect_guard_window": {"min": 0.05, "max": 0.6},
	"shield_max_durability": {"min": 20.0, "max": 400.0},
	"shield_regen_per_second": {"min": 0.0, "max": 100.0},
	"player_invulnerability_duration": {"min": 0.2, "max": 3.0},
	"dash_max_charges": {"min": 1, "max": 6, "int": true},
	"dash_recharge_time": {"min": 0.3, "max": 5.0},
	"dodge_cooldown": {"min": 1.0, "max": 30.0},
	"yarn_cooldown": {"min": 0.5, "max": 10.0},
}


## A gear item needs at least one effect, every name must be on the list, every amount a number.
static func is_valid_effects(effects: Variant) -> bool:
	if not effects is Dictionary or effects.is_empty():
		return false
	for key in effects:
		if not (key is String or key is StringName) or not ALLOWED.has(str(key)):
			return false
		if typeof(effects[key]) != TYPE_INT and typeof(effects[key]) != TYPE_FLOAT:
			return false
	return true


## Add the effects to `tuning` (a CombatV3Tuning). Pass a COPY, never the shared default resource.
static func apply(tuning, effects: Dictionary) -> void:
	for key in effects:
		var field := str(key)
		if not ALLOWED.has(field):
			continue
		var current: Variant = tuning.get(field)
		if current == null:
			continue
		var limits: Dictionary = ALLOWED[field]
		var value := clampf(float(current) + float(effects[key]), float(limits["min"]), float(limits["max"]))
		if bool(limits.get("int", false)):
			tuning.set(field, int(roundf(value)))
		else:
			tuning.set(field, value)
