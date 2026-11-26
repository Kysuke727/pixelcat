extends RefCounted
## Pure deterministic-on-seed loot rules. One roll per enemy death.
## Common roll: count 50% -> 1; 30% -> 2; 10% -> 3; 10% -> 4.
## Each item independently chooses yarn, stone or wood with probability 1/3.
## On top of that an enemy kind can have a signature material (roll_signature): the jelly of a
## slime, the horn of a charger, the wing of a flyer, the bell of a guard.
const MATERIAL_IDS: Array[String] = ["yarn", "stone", "wood"]
## No global class_name on item definitions (headless tests do not rely on the class cache).
const ItemData := preload("res://resources/items/item_data.gd")


static func count_from_roll(value: float) -> int:
	if value < 0.0 or value >= 1.0:
		return 0
	if value < 0.5:
		return 1
	if value < 0.8:
		return 2
	if value < 0.9:
		return 3
	return 4


static func roll_material_ids(rng: RandomNumberGenerator) -> Array[String]:
	var result: Array[String] = []
	var count: int = count_from_roll(rng.randf())
	for _i in range(count):
		result.append(MATERIAL_IDS[rng.randi_range(0, MATERIAL_IDS.size() - 1)])
	return result


## The extra drop an enemy kind is known for. `chance` 1.0 always gives it, 0.0 never.
static func roll_signature(material_id: String, chance: float, rng: RandomNumberGenerator) -> Array[String]:
	var result: Array[String] = []
	if material_id.is_empty() or chance <= 0.0:
		return result
	if chance >= 1.0 or rng.randf() < chance:
		result.append(material_id)
	return result


## Anything a drop record or a saved expedition may name: an item that exists and is a crafting
## material. The common roll and every signature material qualify, so a new material only needs
## an item resource. (The save check and the pickup used to hard-code yarn / stone / wood.)
## `inventory` is the InventoryManager, passed in so that this script never names an autoload:
## tests preload it before the autoloads exist, and that would not compile.
static func is_material(item_id: String, inventory) -> bool:
	if item_id.is_empty() or inventory == null:
		return false
	var item = inventory.get_item_data(item_id)
	return item != null and int(item.category) == int(ItemData.Category.MATERIAL)
