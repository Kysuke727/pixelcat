extends Resource

## Item definition loaded from resources/items/*.tres. It intentionally has no
## global class_name so headless test runs do not depend on the editor class
## cache; InventoryManager treats definitions through their exported fields.

const GearEffects := preload("res://scripts/gear_effects.gd")
## The cat's gear slots (see EquipmentManager).
const GEAR_SLOTS := ["claws", "collar", "charm"]

enum Category {
	FOOD,
	MATERIAL,
	TOOL,
	QUEST,
	GEAR,  # added at the end: saved .tres files store the category as a number
}

@export var item_id: String = ""
@export var display_name: String = ""
@export_multiline var description: String = ""
@export var category: Category = Category.MATERIAL
@export var icon: Texture2D
@export_range(1, 999, 1) var max_stack: int = 99
@export var usable: bool = false
@export var discardable: bool = true
## true = this item is never lost when the cat dies (key items, crafted gear, ...).
@export var keep_on_death: bool = false
## Gear only: the slot it is worn in ("claws", "collar" or "charm") and what it changes, as
## {combat tuning field: amount added}. See GearEffects for the fields that are allowed.
@export var gear_slot: String = ""
@export var effects: Dictionary = {}


func is_valid_item() -> bool:
	if item_id.strip_edges().is_empty() or display_name.strip_edges().is_empty() or max_stack < 1:
		return false
	if category != Category.GEAR:
		return true
	# Gear: one piece at a time, never lost in a fall, worn rather than used, with allowed effects.
	return (
		GEAR_SLOTS.has(gear_slot)
		and max_stack == 1
		and keep_on_death
		and not usable
		and GearEffects.is_valid_effects(effects)
	)


func is_gear() -> bool:
	return category == Category.GEAR


func category_name() -> String:
	match category:
		Category.FOOD:
			return "食物"
		Category.MATERIAL:
			return "材料"
		Category.TOOL:
			return "工具"
		Category.QUEST:
			return "任务"
		Category.GEAR:
			return "装备"
	return "材料"
