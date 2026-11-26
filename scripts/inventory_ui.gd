extends CanvasLayer

const SLOT_SCENE: PackedScene = preload("res://scenes/ui/inventory_slot.tscn")
const COLUMN_COUNT := 6

@onready var root_control: Control = $Root
@onready var main_vbox: VBoxContainer = $Root/Center/Panel/Margin/VBox
@onready var slot_grid: GridContainer = $Root/Center/Panel/Margin/VBox/Body/GridPanel/Grid
@onready var detail_icon: TextureRect = $Root/Center/Panel/Margin/VBox/Body/DetailPanel/Detail/Header/DetailIcon
@onready var detail_name: Label = $Root/Center/Panel/Margin/VBox/Body/DetailPanel/Detail/Header/Titles/DetailName
@onready var detail_type: Label = $Root/Center/Panel/Margin/VBox/Body/DetailPanel/Detail/Header/Titles/DetailType
@onready var detail_quantity: Label = $Root/Center/Panel/Margin/VBox/Body/DetailPanel/Detail/Header/Titles/DetailQuantity
@onready var detail_description: Label = $Root/Center/Panel/Margin/VBox/Body/DetailPanel/Detail/DetailDescription
@onready var empty_hint: Label = $Root/Center/Panel/Margin/VBox/Body/DetailPanel/Detail/EmptyHint
@onready var bind_button: Button = $Root/Center/Panel/Margin/VBox/Body/DetailPanel/Detail/BindQuickbarButton
@onready var craft_button: Button = $Root/Center/Panel/Margin/VBox/Body/DetailPanel/Detail/CraftButton
@onready var use_button: Button = $Root/Center/Panel/Margin/VBox/Body/DetailPanel/Detail/UseItemButton

var is_open: bool = false
var inventory_slots: Array[Node] = []
var selected_slot_index: int = -1
var selected_item_id: String = ""
var bind_popup: PopupMenu
## The three gear slots above the grid: slot name -> slot widget; and which one is selected.
var equipment_slots: Dictionary = {}
var equipment_hint: Label
var selected_equipment_slot: String = ""


func _ready() -> void:
	add_to_group("inventory_ui")
	root_control.visible = false
	slot_grid.columns = COLUMN_COUNT
	_create_slots()
	_create_equipment_strip()
	_create_bind_popup()
	bind_button.pressed.connect(_on_bind_button_pressed)
	craft_button.pressed.connect(_on_craft_button_pressed)
	use_button.pressed.connect(_on_use_button_pressed)
	if not InventoryManager.inventory_changed.is_connected(refresh_inventory):
		InventoryManager.inventory_changed.connect(refresh_inventory)
	EquipmentManager.equipment_changed.connect(_refresh_equipment)
	if not QuickbarManager.quickbar_changed.is_connected(_on_quickbar_changed):
		QuickbarManager.quickbar_changed.connect(_on_quickbar_changed)
	InventoryManager.set_ui_open(false)
	refresh_inventory()


func _exit_tree() -> void:
	if is_open:
		is_open = false
		InventoryManager.set_ui_open(false)


func _create_slots() -> void:
	for child in slot_grid.get_children():
		slot_grid.remove_child(child)
		child.queue_free()
	inventory_slots.clear()
	for index in range(InventoryManager.SLOT_COUNT):
		var slot: Node = SLOT_SCENE.instantiate()
		slot_grid.add_child(slot)
		slot.set_slot_index(index)
		slot.slot_clicked.connect(_on_slot_clicked)
		inventory_slots.append(slot)


## Three gear slots in a row under the title: claws, collar, charm. Click a worn piece to select it
## (the button then takes it off); to put gear on, select it in the grid.
func _create_equipment_strip() -> void:
	var strip := PanelContainer.new()
	strip.name = "EquipmentStrip"
	strip.theme_type_variation = &"InsetPanel"
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	strip.add_child(row)
	var caption := Label.new()
	caption.text = "装备 ♡"
	caption.theme_type_variation = &"HeadingLabel"
	row.add_child(caption)
	for slot_name in EquipmentManager.SLOTS:
		var widget: Node = SLOT_SCENE.instantiate()
		row.add_child(widget)
		widget.slot_clicked.connect(_on_equipment_slot_clicked.bind(slot_name))
		equipment_slots[slot_name] = widget
	equipment_hint = Label.new()
	equipment_hint.theme_type_variation = &"SoftLabel"
	equipment_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	equipment_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(equipment_hint)
	main_vbox.add_child(strip)
	main_vbox.move_child(strip, main_vbox.get_node("Title").get_index() + 1)


func _create_bind_popup() -> void:
	bind_popup = PopupMenu.new()
	bind_popup.name = "BindQuickbarPopup"
	for index in range(QuickbarManager.SLOT_COUNT):
		bind_popup.add_item("绑定到快捷栏 %d" % (index + 1), index)
	bind_popup.add_separator()
	bind_popup.add_item("清除所选物品的快捷栏绑定", 4)
	add_child(bind_popup)
	bind_popup.id_pressed.connect(_on_bind_popup_id_pressed)


func refresh_inventory() -> void:
	if not is_node_ready():
		return
	for index in range(inventory_slots.size()):
		var slot: Node = inventory_slots[index]
		var data: Dictionary = InventoryManager.get_slot(index)
		var item_id := str(data.get("item_id", ""))
		var quantity := int(data.get("quantity", 0))
		var item = InventoryManager.get_item_data(item_id)
		if item == null or quantity <= 0:
			slot.clear_slot()
		else:
			slot.set_item(item, quantity)
	if selected_slot_index >= 0:
		var selected_data: Dictionary = InventoryManager.get_slot(selected_slot_index)
		if selected_data.is_empty() or int(selected_data.get("quantity", 0)) <= 0:
			select_slot(-1)
		else:
			_update_detail(selected_slot_index)
	_refresh_equipment()
	var inventory_empty := InventoryManager.get_empty_slot_count() == InventoryManager.SLOT_COUNT
	var nothing_selected := selected_slot_index < 0 and selected_equipment_slot.is_empty()
	empty_hint.visible = inventory_empty and nothing_selected
	if inventory_empty and nothing_selected:
		_show_empty_detail()


func toggle_inventory() -> void:
	if is_open:
		close_inventory()
	else:
		open_inventory()


func open_inventory() -> void:
	if is_open:
		return
	is_open = true
	root_control.visible = true
	InventoryManager.set_ui_open(true)
	refresh_inventory()
	if selected_slot_index < 0:
		_show_empty_detail()


func close_inventory() -> void:
	if not is_open:
		return
	is_open = false
	root_control.visible = false
	InventoryManager.set_ui_open(false)
	select_slot(-1)


func _refresh_equipment() -> void:
	if not is_node_ready() or equipment_slots.is_empty():
		return
	for slot_name in EquipmentManager.SLOTS:
		var widget: Node = equipment_slots[slot_name]
		var item = EquipmentManager.get_equipped_item(slot_name)
		if item == null:
			widget.set_placeholder(EquipmentManager.SLOT_NAMES[slot_name])
		else:
			widget.set_item(item, 1)
		widget.set_selected(slot_name == selected_equipment_slot)
	if EquipmentManager.can_change():
		equipment_hint.text = "点背包里的装备穿上，点这里的装备卸下"
	else:
		equipment_hint.text = "探险中不能换装备，回家再换"


func select_slot(index: int) -> void:
	selected_equipment_slot = ""
	_refresh_equipment()
	if index < 0 or index >= InventoryManager.SLOT_COUNT:
		selected_slot_index = -1
		selected_item_id = ""
		for slot in inventory_slots:
			slot.set_selected(false)
		_show_empty_detail()
		return
	selected_slot_index = index
	for slot_index in range(inventory_slots.size()):
		inventory_slots[slot_index].set_selected(slot_index == index)
	_update_detail(index)


func _on_slot_clicked(index: int) -> void:
	select_slot(index)


func _update_detail(index: int) -> void:
	var data: Dictionary = InventoryManager.get_slot(index)
	var item = InventoryManager.get_item_data(str(data.get("item_id", "")))
	if item == null:
		_show_empty_detail()
		return
	selected_item_id = item.item_id
	detail_icon.texture = item.icon
	detail_icon.visible = item.icon != null
	detail_name.text = item.display_name
	detail_type.text = item.category_name()
	detail_quantity.text = "数量：%d / %d" % [int(data.get("quantity", 0)), int(item.max_stack)]
	detail_description.text = item.description
	empty_hint.visible = false
	var can_bind := bool(item.usable)
	bind_button.disabled = not can_bind
	if item.is_gear():
		use_button.disabled = not EquipmentManager.can_change()
		use_button.text = ("装备 " + item.display_name) if EquipmentManager.can_change() else "回家再换装备"
	else:
		use_button.disabled = not can_bind
		use_button.text = "使用 " + item.display_name
	bind_button.text = "设置快捷栏" if can_bind else "该物品不可绑定"


func _on_equipment_slot_clicked(_slot_index: int, slot_name: String) -> void:
	select_slot(-1)
	selected_equipment_slot = slot_name
	_refresh_equipment()
	_update_equipment_detail(slot_name)


## The detail pane for a gear slot: the worn piece, with a button that takes it off.
func _update_equipment_detail(slot_name: String) -> void:
	var item = EquipmentManager.get_equipped_item(slot_name)
	var slot_label: String = EquipmentManager.SLOT_NAMES[slot_name]
	selected_item_id = ""
	empty_hint.visible = false
	bind_button.disabled = true
	bind_button.text = "该物品不可绑定"
	if item == null:
		detail_icon.texture = null
		detail_icon.visible = false
		detail_name.text = "%s槽（空）" % slot_label
		detail_type.text = "装备"
		detail_quantity.text = ""
		detail_description.text = "这里还没有装备。在工作台做出装备后，选中背包里的装备就能穿上。"
		use_button.disabled = true
		use_button.text = "卸下"
		return
	detail_icon.texture = item.icon
	detail_icon.visible = item.icon != null
	detail_name.text = item.display_name
	detail_type.text = "装备 · %s槽（已穿上）" % slot_label
	detail_quantity.text = ""
	detail_description.text = item.description
	use_button.disabled = not EquipmentManager.can_change()
	use_button.text = ("卸下 " + item.display_name) if EquipmentManager.can_change() else "回家再换装备"


func _show_empty_detail() -> void:
	var inventory_empty := InventoryManager.get_empty_slot_count() == InventoryManager.SLOT_COUNT
	detail_icon.texture = null
	detail_icon.visible = false
	detail_name.text = "我的背包 ♡"
	detail_type.text = ""
	detail_quantity.text = ""
	if inventory_empty:
		detail_description.text = "背包是空的。以后获得的材料与道具会出现在这里。"
	else:
		detail_description.text = "选择一个物品查看描述。"
	empty_hint.text = "I 键打开 / 关闭背包"
	empty_hint.visible = true
	bind_button.disabled = true
	bind_button.text = "设置快捷栏"
	use_button.disabled = true
	use_button.text = "使用物品"


func _on_bind_button_pressed() -> void:
	if selected_item_id.is_empty():
		return
	var item = InventoryManager.get_item_data(selected_item_id)
	if item == null:
		_show_empty_detail()
		return
	if not bool(item.usable):
		detail_description.text = "该物品暂不可使用，无法绑定快捷栏。"
		return
	bind_popup.position = Vector2i(get_viewport().get_mouse_position())
	bind_popup.popup()


func _on_bind_popup_id_pressed(id: int) -> void:
	if id == 4:
		for index in range(QuickbarManager.SLOT_COUNT):
			if QuickbarManager.get_bound_item_id(index) == selected_item_id:
				QuickbarManager.clear_slot(index)
		detail_description.text = "已清除该物品的快捷栏绑定。"
		return
	if id < 0 or id >= QuickbarManager.SLOT_COUNT or selected_item_id.is_empty():
		return
	if QuickbarManager.bind_item(id, selected_item_id):
		detail_description.text = "已绑定到快捷栏 %d。" % (id + 1)
	else:
		detail_description.text = "绑定失败：该物品没有明确的可使用规则。"


func _on_quickbar_changed() -> void:
	if selected_slot_index >= 0:
		_update_detail(selected_slot_index)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_inventory") and not event.is_echo():
		toggle_inventory()
		get_viewport().set_input_as_handled()
		return
	if is_open and event.is_action_pressed("ui_cancel"):
		close_inventory()
		get_viewport().set_input_as_handled()


func _on_craft_button_pressed() -> void:
	var crafting = get_tree().get_first_node_in_group("crafting_ui")
	if crafting == null:
		push_warning("CraftingUI is not in the current scene")
		return
	close_inventory()
	crafting.open_crafting(false, true)



func _on_use_button_pressed() -> void:
	if not selected_equipment_slot.is_empty():
		_unequip_selected()
		return
	if selected_item_id.is_empty():
		return
	var chosen = InventoryManager.get_item_data(selected_item_id)
	if chosen != null and chosen.is_gear():
		_equip_selected(chosen)
		return
	var result: Dictionary = QuickbarManager.use_item(selected_item_id)
	var reason := str(result.get("reason", ""))
	match reason:
		"used_cat_teaser":
			detail_description.text = "小猫玩得很开心！心情 +20 ♡"
		"used_herb_pack":
			detail_description.text = "用了一个草药包，生命 +%d ♡" % int(round(float(result.get("healed", 0.0))))
		"health_full":
			detail_description.text = "生命是满的，草药包没有消耗。"
		"mood_full":
			detail_description.text = "小猫已经很开心了，逗猫棒没有消耗。"
		"item_use_not_implemented":
			detail_description.text = "这件物品目前还不能使用。"
		_:
			detail_description.text = "这次没有使用成功：" + reason


## Put the selected piece of gear on; the piece it replaces goes back to the backpack.
func _equip_selected(item) -> void:
	var result: Dictionary = EquipmentManager.equip(item.item_id)
	if not bool(result.get("success", false)):
		detail_description.text = _equip_failure_text(str(result.get("reason", "")))
		return
	# The piece left the backpack: show it in its slot instead.
	var slot_name: String = str(result["slot"])
	selected_equipment_slot = slot_name
	_refresh_equipment()
	_update_equipment_detail(slot_name)
	detail_description.text = "已装备 ♡\n" + item.description


## Take the selected worn piece off and show it in the backpack again.
func _unequip_selected() -> void:
	var slot_name := selected_equipment_slot
	var item = EquipmentManager.get_equipped_item(slot_name)
	if item == null:
		return
	var result: Dictionary = EquipmentManager.unequip(slot_name)
	if not bool(result.get("success", false)):
		detail_description.text = _equip_failure_text(str(result.get("reason", "")))
		return
	selected_equipment_slot = ""
	for index in range(InventoryManager.SLOT_COUNT):
		if str(InventoryManager.get_slot(index).get("item_id", "")) == item.item_id:
			select_slot(index)
			break
	detail_description.text = "已卸下 %s，放回背包了。" % item.display_name


func _equip_failure_text(reason: String) -> String:
	match reason:
		"expedition_active":
			return "探险中不能换装备，回家再换吧。"
		"inventory_full":
			return "背包满了，先腾出一个格子。"
		"not_in_backpack":
			return "背包里没有这件装备。"
	return "这次没有成功：" + reason
