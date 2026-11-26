extends CharacterBody2D

signal health_changed(current_health: float, max_health: float)
signal died(enemy: Node)

enum SlimeState {
	IDLE,
	WANDER,
	CHASE,
	WINDUP,
	LUNGE,
	RECOVER,
	HURT,
	STUNNED,
	DEAD
}

const JellyMotion := preload("res://scripts/enemies/slime_jelly_motion.gd")
const FRONT_TEXTURE := preload("res://assets/characters/slime/slime_front.png")
const BACK_TEXTURE := preload("res://assets/characters/slime/slime_back.png")
const LEFT_TEXTURE := preload("res://assets/characters/slime/slime_left.png")
const RIGHT_TEXTURE := preload("res://assets/characters/slime/slime_right.png")
const FISH_PICKUP_SCENE := preload("res://scenes/pickups/dried_fish_pickup.tscn")
const MATERIAL_PICKUP_SCENE := preload("res://scenes/pickups/material_drop_pickup.tscn")
const NavGrid := preload("res://scripts/nav_grid.gd")
const PATH_REPLAN_INTERVAL := 0.4
const MaterialLoot := preload("res://scripts/material_loot.gd")
static var _next_attack_id: int = 1
const HIT_FLASH_DURATION := 0.14

@export_category("Identity")
@export var display_name: String = "史莱姆"
@export var tuning_override: CombatV3Tuning

@export_category("Stats")
@export var max_health: int = 5
@export var move_speed: float = 35.0
@export var chase_range: float = 250.0
@export var disengage_range: float = 300.0
@export var attack_range: float = 135.0
@export var attack_damage: int = 1
@export var attack_cooldown: float = 1.5
@export var experience_reward: int = 10
## false = an optional enemy: it does not count toward opening the exit (see ExpeditionManager).
@export var counts_toward_objective: bool = true
var hit_flash_time_left: float = 0.0

@export_category("Lunge")
@export var windup_duration: float = 0.4
@export var lunge_duration: float = 0.45
@export var lunge_speed: float = 285.0
@export var recover_duration: float = 0.5
@export var attack_knockback: float = 135.0
@export var shield_durability_cost: float = 25.0
@export var perfect_guard_hit_radius: float = 23.0

@export_category("Collision Stun")
@export var collision_stun_duration: float = 1.0
@export var collision_stun_cooldown: float = 0.8
@export var collision_speed_threshold: float = 75.0
@export var wall_impact_speed_threshold: float = 90.0
@export var wall_impact_stun_duration: float = 0.20
@export var wall_impact_cooldown: float = 0.8

@export_category("Wander")
@export var wander_radius: float = 72.0
@export var idle_duration_min: float = 0.7
@export var idle_duration_max: float = 1.5
@export var wander_duration_min: float = 0.8
@export var wander_duration_max: float = 1.8

@export_category("Damage Response")
@export var hurt_duration: float = 0.20
@export var hurt_knockback_decay: float = 650.0
@export var fish_drop_min: int = 1
@export var fish_drop_max: int = 3
## Loot beyond the common yarn / stone / wood roll: this enemy kind's signature material, dropped
## with this chance (1.0 = every time). A slime's own is jelly; the guards override both
## (a bell, every time). The defaults live here, not in the scene, because a scene only saves
## an override that differs from the script default.
@export var signature_material: String = "jelly"
@export_range(0.0, 1.0) var signature_chance: float = 0.35

var state: int = SlimeState.IDLE
var current_health: float
var state_time_left: float = 0.0
var cooldown_left: float = 0.0
var stun_time_left: float = 0.0
var stun_immunity_left: float = 0.0
var bind_resistance_left: float = 0.0
var control_immunity_duration: float = 1.0
var pending_combo_wall_attack_id: int = 0
var pending_combo_wall_time_left: float = 0.0
var pending_combo_wall_stun_duration: float = 1.0
var pending_combo_wall_immunity_duration: float = 1.0
var handled_combo_attack_ids: Dictionary = {}
var collision_stun_cooldown_left: float = 0.0
var wall_impact_cooldown_left: float = 0.0
var slow_time_left: float = 0.0
var slow_multiplier: float = 1.0
var bind_time_left: float = 0.0
var spawn_position: Vector2
var wander_direction: Vector2 = Vector2.ZERO
var locked_target_position: Vector2
var lunge_direction: Vector2 = Vector2.DOWN
var attack_state_elapsed: float = 0.0
var hurt_velocity: Vector2 = Vector2.ZERO
# Walking around trees: when the cat is behind a wall, follow a grid path instead of
# pushing into the wall.
var chase_path: PackedVector2Array = PackedVector2Array()
var chase_path_index: int = 0
var path_replan_left: float = 0.0
var chase_give_up_left: float = 0.0
var _progress_anchor: Vector2 = Vector2.INF
var _progress_timer: float = 0.0
var attacked_targets: Dictionary = {}
var target: Node2D
var animation_time: float = 0.0

@export_category("Jelly Animation")
@export_range(0.2, 1.0, 0.01) var wander_hop_period: float = 0.43
@export_range(0.2, 1.0, 0.01) var chase_hop_period: float = 0.32
@export_range(0.5, 2.0, 0.05) var chase_hop_amplitude: float = 1.12
@export_range(5.0, 40.0, 1.0) var visual_smoothing: float = 24.0

var hop_elapsed: float = 0.0
var jelly_visual_scale: Vector2 = Vector2.ONE
var jelly_visual_offset: float = 0.0
var jelly_visual_airborne: float = 0.0
var jelly_base_position: Vector2 = Vector2.ZERO
var jelly_hopping: bool = false
var facing: Vector2 = Vector2.DOWN
var current_attack_id: int = 0
var current_attack_parried: bool = false
var combat_paused: bool = false

@onready var sprite: Sprite2D = $Sprite2D
@onready var shadow: Node2D = $JellyShadow
@onready var body_collision: CollisionShape2D = $CollisionShape2D
@onready var attack_area: Area2D = $AttackArea
@onready var attack_sound: AudioStreamPlayer2D = $AttackSound
@onready var hit_sound: AudioStreamPlayer2D = $HitSound
@onready var death_sound: AudioStreamPlayer2D = $DeathSound
@onready var status_feedback: Label = $StatusFeedback


func _ready() -> void:
	jelly_base_position = sprite.position
	_apply_combat_tuning()
	current_health = max_health
	spawn_position = global_position
	add_to_group("enemies")
	add_to_group("damageable")
	attack_area.set_deferred("monitoring", false)
	attack_area.body_entered.connect(_on_attack_area_body_entered)
	_choose_idle_duration()
	_find_player()
	if is_instance_valid(CombatTimeController) and CombatTimeController.is_enemy_side_paused():
		combat_paused = true
	health_changed.emit(current_health, max_health)


func _physics_process(delta: float) -> void:
	if state == SlimeState.DEAD or combat_paused:
		return
	if state == SlimeState.WINDUP or state == SlimeState.LUNGE:
		attack_state_elapsed += delta
	cooldown_left = maxf(cooldown_left - delta, 0.0)
	if state != SlimeState.STUNNED:
		stun_immunity_left = maxf(stun_immunity_left - delta, 0.0)
	collision_stun_cooldown_left = maxf(collision_stun_cooldown_left - delta, 0.0)
	chase_give_up_left = maxf(chase_give_up_left - delta, 0.0)
	wall_impact_cooldown_left = maxf(wall_impact_cooldown_left - delta, 0.0)
	slow_time_left = maxf(slow_time_left - delta, 0.0)
	if slow_time_left <= 0.0:
		slow_multiplier = 1.0
	var was_bound := bind_time_left > 0.0
	bind_time_left = maxf(bind_time_left - delta, 0.0)
	if was_bound and bind_time_left <= 0.0:
		bind_resistance_left = control_immunity_duration
	elif not was_bound:
		bind_resistance_left = maxf(bind_resistance_left - delta, 0.0)
	pending_combo_wall_time_left = maxf(pending_combo_wall_time_left - delta, 0.0)
	if pending_combo_wall_time_left <= 0.0:
		pending_combo_wall_attack_id = 0
	stun_time_left = maxf(stun_time_left - delta, 0.0)
	animation_time += delta
	if not is_instance_valid(target):
		_find_player()
	if bind_time_left > 0.0 and state != SlimeState.HURT and state != SlimeState.STUNNED:
		velocity = Vector2.ZERO
		_move_and_check_impacts()
		_update_sprite(delta)
		return
	state_time_left = maxf(state_time_left - delta, 0.0)

	match state:
		SlimeState.IDLE:
			_process_idle()
		SlimeState.WANDER:
			_process_wander()
		SlimeState.CHASE:
			_process_chase()
		SlimeState.WINDUP:
			_process_windup()
		SlimeState.LUNGE:
			_process_lunge()
		SlimeState.RECOVER:
			_process_recover()
		SlimeState.HURT:
			_process_hurt(delta)
		SlimeState.STUNNED:
			_process_stunned()

	_update_sprite(delta)


func _find_player() -> void:
	target = get_tree().get_first_node_in_group("player") as Node2D


func _target_distance() -> float:
	if not is_instance_valid(target):
		return INF
	return global_position.distance_to(target.global_position)


func _process_idle() -> void:
	velocity = Vector2.ZERO
	if _target_distance() <= chase_range and chase_give_up_left <= 0.0:
		_change_state(SlimeState.CHASE)
	elif state_time_left <= 0.0:
		_begin_wander()


func _process_wander() -> void:
	if _target_distance() <= chase_range and chase_give_up_left <= 0.0:
		_change_state(SlimeState.CHASE)
		return
	if global_position.distance_to(spawn_position) > wander_radius:
		wander_direction = global_position.direction_to(spawn_position)
	velocity = wander_direction * move_speed * slow_multiplier * 0.55
	_update_facing(velocity)
	_move_and_check_impacts()
	if state != SlimeState.WANDER:
		return
	if get_slide_collision_count() > 0:
		wander_direction = wander_direction.rotated(randf_range(1.7, 3.8))
	if state_time_left <= 0.0:
		_change_state(SlimeState.IDLE)
		_choose_idle_duration()


func _process_chase() -> void:
	var distance := _target_distance()
	if distance > disengage_range:
		_change_state(SlimeState.WANDER)
		wander_direction = global_position.direction_to(spawn_position)
		state_time_left = randf_range(wander_duration_min, wander_duration_max)
		return
	if distance <= attack_range and cooldown_left <= 0.0 and _clear_line_to(target.global_position):
		locked_target_position = target.global_position
		velocity = Vector2.ZERO
		attacked_targets.clear()
		current_attack_id = _next_attack_id
		_next_attack_id += 1
		current_attack_parried = false
		_change_state(SlimeState.WINDUP)
		attack_state_elapsed = 0.0
		state_time_left = windup_duration
		return
	if is_instance_valid(target):
		var aim := _chase_aim_point()
		if aim == Vector2.INF:
			# no way around the wall: stop chasing for a while and drift back home
			chase_give_up_left = 2.0
			_change_state(SlimeState.WANDER)
			wander_direction = global_position.direction_to(spawn_position)
			state_time_left = randf_range(wander_duration_min, wander_duration_max)
			return
		velocity = global_position.direction_to(aim) * move_speed * slow_multiplier
		_update_facing(velocity)
		_move_and_check_impacts()
		_check_chase_progress()


## Safety net for anything the path grid does not know about (another slime in a narrow
## spot...): a slime that has not got anywhere for a while gives up instead of pushing forever.
func _check_chase_progress() -> void:
	if state != SlimeState.CHASE or slow_multiplier < 0.99:
		_progress_anchor = Vector2.INF
		return
	if _progress_anchor == Vector2.INF or global_position.distance_to(_progress_anchor) > 16.0:
		_progress_anchor = global_position
		_progress_timer = 0.0
		return
	_progress_timer += get_physics_process_delta_time()
	if _progress_timer >= 1.0:
		_progress_anchor = Vector2.INF
		chase_give_up_left = 1.5
		chase_path = PackedVector2Array()
		_change_state(SlimeState.WANDER)
		wander_direction = global_position.direction_to(spawn_position)
		state_time_left = randf_range(wander_duration_min, wander_duration_max)


## Where to walk this frame: straight at the cat when nothing is in between, otherwise the next
## point of a grid path around the trees. Vector2.INF = unreachable within a sensible detour.
func _chase_aim_point() -> Vector2:
	var goal := target.global_position
	if _clear_line_to(goal):
		chase_path = PackedVector2Array()
		return goal
	path_replan_left -= get_physics_process_delta_time()
	if chase_path.is_empty() or path_replan_left <= 0.0:
		path_replan_left = PATH_REPLAN_INTERVAL
		var grid: AStarGrid2D = NavGrid.for_scene(get_tree().current_scene)
		if grid == null:
			return goal
		var from := NavGrid.cell_of(grid, global_position)
		var to := NavGrid.cell_of(grid, goal)
		if not grid.is_in_boundsv(from) or not grid.is_in_boundsv(to) or grid.is_point_solid(to):
			return goal
		chase_path = grid.get_point_path(from, to, true)
		chase_path_index = 1
		var length := 0.0
		for i in range(1, chase_path.size()):
			length += chase_path[i].distance_to(chase_path[i - 1])
		if chase_path.size() < 2 or length > disengage_range * 1.6:
			chase_path = PackedVector2Array()
			return Vector2.INF
	while chase_path_index < chase_path.size() - 1 and global_position.distance_to(chase_path[chase_path_index]) < 10.0:
		chase_path_index += 1
	# skip ahead when a later waypoint is already in plain view (smoother corners)
	if chase_path_index + 1 < chase_path.size() and _clear_line_to(chase_path[chase_path_index + 1]):
		chase_path_index += 1
	return chase_path[mini(chase_path_index, chase_path.size() - 1)]


func _clear_line_to(point: Vector2) -> bool:
	var space := get_world_2d().direct_space_state
	# two parallel rays about a body-width apart so the slime does not clip tree corners
	var side := global_position.direction_to(point).orthogonal() * 7.0
	for offset in [side, -side]:
		var query := PhysicsRayQueryParameters2D.create(global_position + offset, point + offset, 1)
		if is_instance_valid(target) and target is CollisionObject2D:
			query.exclude = [target.get_rid()]
		if not space.intersect_ray(query).is_empty():
			return false
	return true


func _process_windup() -> void:
	velocity = Vector2.ZERO
	if state_time_left <= 0.0:
		lunge_direction = global_position.direction_to(locked_target_position)
		if lunge_direction == Vector2.ZERO:
			lunge_direction = facing
		_update_facing(lunge_direction)
		attack_area.monitoring = true
		if attack_sound.stream != null:
			attack_sound.play()
		_change_state(SlimeState.LUNGE)
		attack_state_elapsed = 0.0
		state_time_left = lunge_duration


func _process_lunge() -> void:
	velocity = lunge_direction * lunge_speed * slow_multiplier
	_move_and_check_impacts()
	if state != SlimeState.LUNGE:
		return
	if state_time_left <= 0.0:
		attack_area.monitoring = false
		cooldown_left = attack_cooldown
		_change_state(SlimeState.RECOVER)
		state_time_left = recover_duration


func _process_recover() -> void:
	velocity = Vector2.ZERO
	if state_time_left <= 0.0:
		_change_state(SlimeState.CHASE if _target_distance() <= disengage_range else SlimeState.WANDER)


func _process_hurt(delta: float) -> void:
	velocity = hurt_velocity
	hurt_velocity = hurt_velocity.move_toward(Vector2.ZERO, hurt_knockback_decay * delta)
	_move_and_check_impacts()
	if state != SlimeState.HURT:
		return
	if state_time_left <= 0.0:
		_change_state(SlimeState.CHASE if _target_distance() <= disengage_range else SlimeState.WANDER)


func _process_stunned() -> void:
	velocity = Vector2.ZERO
	_move_and_check_impacts()
	if state != SlimeState.STUNNED:
		return
	if stun_time_left <= 0.0:
		stun_immunity_left = control_immunity_duration
		_change_state(SlimeState.CHASE if _target_distance() <= disengage_range else SlimeState.WANDER)
		_choose_idle_duration()


func apply_stun(duration: float, immunity_duration: float) -> bool:
	if (
		state == SlimeState.DEAD
		or state == SlimeState.STUNNED
		or duration <= 0.0
		or stun_immunity_left > 0.0
	):
		return false
	stun_time_left = duration
	control_immunity_duration = maxf(immunity_duration, 0.0)
	velocity = Vector2.ZERO
	attack_area.set_deferred("monitoring", false)
	_change_state(SlimeState.STUNNED)
	_play_hit_flash()
	return true


func _move_and_check_impacts() -> void:
	var incoming_velocity := velocity
	move_and_slide()
	for index in range(get_slide_collision_count()):
		var collision := get_slide_collision(index)
		var collider := collision.get_collider()
		if not collider is Node:
			continue
		var relative_velocity := incoming_velocity - collision.get_collider_velocity()
		var approach_speed := maxf(0.0, -relative_velocity.dot(collision.get_normal()))
		if collider.is_in_group("player"):
			if state == SlimeState.LUNGE:
				_try_lunge_hit(collider)
			continue
		if collider.is_in_group("enemies") and collider.has_method("receive_collision_impact"):
			if approach_speed >= collision_speed_threshold:
				receive_collision_impact(collider, approach_speed)
			continue
		if approach_speed >= wall_impact_speed_threshold and wall_impact_cooldown_left <= 0.0:
			wall_impact_cooldown_left = wall_impact_cooldown
			if pending_combo_wall_attack_id > 0 and state == SlimeState.HURT:
				pending_combo_wall_attack_id = 0
				pending_combo_wall_time_left = 0.0
				apply_stun(pending_combo_wall_stun_duration, pending_combo_wall_immunity_duration)
				if state == SlimeState.STUNNED:
					continue
			hurt_velocity = incoming_velocity.bounce(collision.get_normal()) * 0.25
			velocity = hurt_velocity
			_change_state(SlimeState.HURT)
			state_time_left = wall_impact_stun_duration


func _try_lunge_hit(body: Node) -> void:
	if combat_paused or state != SlimeState.LUNGE or current_attack_parried:
		return
	var body_id := body.get_instance_id()
	if current_attack_parried or attacked_targets.has(body_id):
		return
	attacked_targets[body_id] = true
	if body.has_method("receive_attack_damage"):
		body.receive_attack_damage(
			current_attack_id,
			attack_damage,
			global_position,
			attack_knockback,
			shield_durability_cost
		)
	elif body.has_method("receive_damage"):
		body.receive_damage(attack_damage, global_position, attack_knockback)


func _on_attack_area_body_entered(body: Node2D) -> void:
	if state == SlimeState.LUNGE and not combat_paused:
		_try_lunge_hit(body)


func get_attack_eta_for(candidate: Node2D, max_window: float = 0.7) -> float:
	if (
		state == SlimeState.DEAD
		or combat_paused
		or current_attack_parried
		or current_attack_id <= 0
		or (state != SlimeState.WINDUP and state != SlimeState.LUNGE)
		or not is_instance_valid(candidate)
	):
		return -1.0
	var direction := lunge_direction
	var windup_left := 0.0
	if state == SlimeState.WINDUP:
		direction = global_position.direction_to(locked_target_position)
		windup_left = state_time_left
	if direction == Vector2.ZERO:
		direction = facing
	var offset := candidate.global_position - global_position
	var distance_along := offset.dot(direction)
	var lateral_distance := absf(offset.cross(direction))
	if distance_along < 0.0 or lateral_distance > perfect_guard_hit_radius:
		return -1.0
	var speed := maxf(lunge_speed * slow_multiplier, 1.0)
	var travel_distance := maxf(distance_along - perfect_guard_hit_radius, 0.0)
	var travel_time := travel_distance / speed
	if travel_time > lunge_duration:
		return -1.0
	if not _has_clear_attack_line(candidate, direction, distance_along):
		return -1.0
	var eta := windup_left + travel_time
	return eta if eta <= max_window else -1.0


func _has_clear_attack_line(candidate: Node2D, direction: Vector2, distance_along: float) -> bool:
	var end_position := global_position + direction * distance_along
	var query := PhysicsRayQueryParameters2D.create(global_position, end_position)
	query.collision_mask = 1
	var exclusions: Array[RID] = [get_rid()]
	if candidate is CollisionObject2D:
		exclusions.append((candidate as CollisionObject2D).get_rid())
	query.exclude = exclusions
	return get_world_2d().direct_space_state.intersect_ray(query).is_empty()


func parry_attack(attack_id: int) -> bool:
	if (
		attack_id != current_attack_id
		or current_attack_parried
		or (state != SlimeState.WINDUP and state != SlimeState.LUNGE)
	):
		return false
	current_attack_parried = true
	attack_area.set_deferred("monitoring", false)
	_change_state(SlimeState.RECOVER)
	state_time_left = recover_duration
	velocity = Vector2.ZERO
	_play_hit_flash()
	return true


func set_combat_paused(paused: bool) -> void:
	combat_paused = paused
	attack_area.set_deferred("monitoring", not paused and state == SlimeState.LUNGE and not current_attack_parried)
	if not paused and state == SlimeState.LUNGE and not current_attack_parried:
		call_deferred("_recheck_lunge_overlap")


func _recheck_lunge_overlap() -> void:
	await get_tree().physics_frame
	if combat_paused or state != SlimeState.LUNGE or current_attack_parried or not attack_area.monitoring:
		return
	for body in attack_area.get_overlapping_bodies():
		if is_instance_valid(body):
			_try_lunge_hit(body)


func receive_collision_impact(other: Node, approach_speed: float) -> bool:
	if (
		state == SlimeState.DEAD
		or not is_instance_valid(other)
		or not other.is_in_group("enemies")
		or not other.has_method("apply_collision_stun")
		or approach_speed < collision_speed_threshold
		or collision_stun_cooldown_left > 0.0
		or float(other.get("collision_stun_cooldown_left")) > 0.0
	):
		return false
	collision_stun_cooldown_left = collision_stun_cooldown
	other.set("collision_stun_cooldown_left", collision_stun_cooldown)
	apply_collision_stun(collision_stun_duration)
	other.call("apply_collision_stun", float(other.get("collision_stun_duration")))
	return true


func apply_collision_stun(duration: float) -> void:
	if state == SlimeState.DEAD or not apply_stun(duration, control_immunity_duration):
		return
	_play_hit_flash()


func apply_yarn_slow(duration: float, multiplier: float) -> void:
	if state == SlimeState.DEAD or duration <= 0.0:
		return
	slow_time_left = maxf(slow_time_left, duration)
	slow_multiplier = minf(slow_multiplier, clampf(multiplier, 0.0, 1.0))


func apply_yarn_bind(duration: float) -> bool:
	if (
		state == SlimeState.DEAD
		or duration <= 0.0
		or bind_time_left > 0.0
		or bind_resistance_left > 0.0
	):
		return false
	bind_time_left = duration
	attack_area.set_deferred("monitoring", false)
	if state == SlimeState.WINDUP or state == SlimeState.LUNGE:
		_change_state(SlimeState.RECOVER)
		state_time_left = recover_duration
	return true


func register_combo_finisher(
	attack_id: int,
	stun_roll_succeeded: bool,
	duration: float,
	immunity_duration: float
) -> void:
	if (
		state == SlimeState.DEAD
		or attack_id <= 0
		or handled_combo_attack_ids.has(attack_id)
	):
		return
	handled_combo_attack_ids[attack_id] = true
	if handled_combo_attack_ids.size() > 64:
		handled_combo_attack_ids.clear()
		handled_combo_attack_ids[attack_id] = true
	if stun_roll_succeeded:
		apply_stun(duration, immunity_duration)
	else:
		pending_combo_wall_attack_id = attack_id
		pending_combo_wall_time_left = maxf(hurt_duration + 0.35, 0.0)
		pending_combo_wall_stun_duration = duration
		pending_combo_wall_immunity_duration = immunity_duration


func _apply_combat_tuning() -> void:
	var tuning := tuning_override if tuning_override != null else CombatBalance.tuning
	max_health = tuning.slime_base_health
	attack_damage = tuning.slime_attack_damage
	windup_duration = tuning.slime_windup_duration
	recover_duration = tuning.slime_recover_duration
	collision_stun_duration = tuning.slime_collision_stun_duration
	collision_stun_cooldown = tuning.slime_collision_stun_cooldown
	shield_durability_cost = tuning.slime_lunge_shield_cost
	control_immunity_duration = tuning.control_immunity_duration


## Can touching this slime make the cat slip or stick? Not when it is dead, stunned or bound.
func is_contact_harmful() -> bool:
	return state != SlimeState.DEAD and state != SlimeState.STUNNED and bind_time_left <= 0.0


func is_alive() -> bool:
	return state != SlimeState.DEAD


func can_perform_attack() -> bool:
	return (
		state != SlimeState.DEAD
		and state != SlimeState.HURT
		and state != SlimeState.STUNNED
		and bind_time_left <= 0.0
		and not combat_paused
	)


func get_control_status() -> Dictionary:
	return {
		"dead": state == SlimeState.DEAD,
		"stunned": state == SlimeState.STUNNED or stun_time_left > 0.0,
		"bound": bind_time_left > 0.0,
		"slowed": slow_time_left > 0.0,
		"knocked_back": state == SlimeState.HURT and hurt_velocity.length_squared() > 0.0,
		"time_paused": combat_paused,
		"can_attack": can_perform_attack(),
	}


func receive_damage(amount: float, source_position: Vector2, knockback_force: float = 130.0) -> bool:
	if state == SlimeState.DEAD or amount <= 0:
		return false
	if ProgressionManager.debug_session:
		_play_hit_flash()
		return true
	current_health = maxf(current_health - amount, 0.0)
	health_changed.emit(current_health, max_health)
	_show_in_battle_ui()
	if current_health <= 0:
		_die()
		return true
	if state == SlimeState.STUNNED:
		_play_hit_flash()
		return true

	attack_area.set_deferred("monitoring", false)
	var knockback_direction := (global_position - source_position).normalized()
	if knockback_direction == Vector2.ZERO:
		knockback_direction = -facing
	hurt_velocity = knockback_direction * knockback_force
	_change_state(SlimeState.HURT)
	state_time_left = hurt_duration
	if hit_sound.stream != null:
		hit_sound.play()
	_play_hit_flash()
	return true


func _die() -> void:
	if state == SlimeState.DEAD:
		return
	_change_state(SlimeState.DEAD)
	velocity = Vector2.ZERO
	attack_area.set_deferred("monitoring", false)
	body_collision.set_deferred("disabled", true)
	var drops := _prepare_fish_drop_records()
	var materials := _prepare_material_drop_records()
	if ExpeditionManager.run_active:
		ExpeditionManager.complete_enemy_with_drops(String(name), experience_reward, drops, materials)
	call_deferred("_drop_fish", drops)
	if not materials.is_empty():
		call_deferred("_drop_materials", materials)
	if death_sound.stream != null:
		death_sound.play()
	HitFeel.enemy_died(global_position)
	# Flatten once. The existing death tween owns scale and alpha afterwards;
	# _physics_process deliberately stops updating the sprite in DEAD state.
	sprite.scale = Vector2(1.28, 0.62)
	sprite.position = jelly_base_position + Vector2(0.0, 4.0)
	shadow.set_airborne(0.0)
	died.emit(self)
	for ui in get_tree().get_nodes_in_group("battle_ui"):
		if ui.has_method("hide_enemy"):
			ui.hide_enemy(self)
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(sprite, "scale", Vector2.ZERO, 0.28)
	tween.tween_property(sprite, "modulate:a", 0.0, 0.28)
	await tween.finished
	queue_free()


func _prepare_fish_drop_records() -> Array[Dictionary]:
	var records: Array[Dictionary] = []
	var drop_count := randi_range(fish_drop_min, fish_drop_max)
	for index in range(drop_count):
		var angle := TAU * float(index) / float(maxi(drop_count, 1)) + randf_range(-0.25, 0.25)
		var drop_position := _reachable_drop_position(global_position + Vector2.from_angle(angle) * randf_range(8.0, 16.0))
		records.append({"id": "%s:fish:%d" % [String(name), index], "position": [drop_position.x, drop_position.y], "amount": 1})
	return records


## A drop must never land inside a tree or bush (the cat could not pick it up): if a wall is
## between the slime and the wanted spot, the drop goes just in front of the wall instead.
func _reachable_drop_position(wanted: Vector2) -> Vector2:
	if not is_inside_tree():
		return wanted
	var query := PhysicsRayQueryParameters2D.create(global_position, wanted, 1)
	query.hit_from_inside = false
	if is_instance_valid(target) and target is CollisionObject2D:
		query.exclude = [target.get_rid()]
	var hit := get_world_2d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return wanted
	var back: Vector2 = (global_position - hit["position"]).normalized()
	return hit["position"] + back * 12.0


## Roll once for the number of loot entities, independently once per entity for
## the material type. IDs are saved before spawning, so reloading cannot reroll.
func _prepare_material_drop_records() -> Array[Dictionary]:
	var records: Array[Dictionary] = []
	if not ExpeditionManager.run_active:
		return records
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var ids: Array[String] = MaterialLoot.roll_material_ids(rng)
	ids.append_array(MaterialLoot.roll_signature(signature_material, signature_chance, rng))
	for index in range(ids.size()):
		var angle: float = TAU * float(index) / float(maxi(ids.size(), 1)) + rng.randf_range(-0.18, 0.18)
		var position: Vector2 = _reachable_drop_position(global_position + Vector2.from_angle(angle) * rng.randf_range(22.0, 34.0))
		records.append({
			"id": "%s:material:%d" % [String(name), index],
			"item_id": ids[index],
			"position": [position.x, position.y],
			"amount": 1,
		})
	return records


func _drop_materials(records: Array[Dictionary]) -> void:
	if ProgressionManager.debug_session or not ExpeditionManager.run_active:
		return
	for record in records:
		if not ExpeditionManager.material_drops.has(str(record.get("id", ""))):
			continue
		var pickup: Area2D = MATERIAL_PICKUP_SCENE.instantiate()
		pickup.setup_saved_drop(str(record["id"]), str(record["item_id"]), 1)
		get_parent().add_child(pickup)
		var position_data: Array = record.get("position", [global_position.x, global_position.y])
		pickup.global_position = Vector2(float(position_data[0]), float(position_data[1]))


func _drop_fish(records: Array[Dictionary]) -> void:
	if ProgressionManager.debug_session:
		return
	for record in records:
		var pickup: Area2D = FISH_PICKUP_SCENE.instantiate()
		if pickup.has_method("setup_saved_drop"):
			pickup.setup_saved_drop(str(record.get("id", "")), int(record.get("amount", 1)))
		get_parent().add_child(pickup)
		var position_data: Array = record.get("position", [global_position.x, global_position.y])
		pickup.global_position = Vector2(float(position_data[0]), float(position_data[1]))


func _show_in_battle_ui() -> void:
	for ui in get_tree().get_nodes_in_group("battle_ui"):
		if ui.has_method("show_enemy"):
			ui.show_enemy(self, display_name, current_health, max_health)


func _play_hit_flash() -> void:
	hit_flash_time_left = HIT_FLASH_DURATION


func _change_state(new_state: int) -> void:
	state = new_state


func _choose_idle_duration() -> void:
	state_time_left = randf_range(idle_duration_min, idle_duration_max)


func _begin_wander() -> void:
	wander_direction = Vector2.from_angle(randf_range(0.0, TAU))
	_change_state(SlimeState.WANDER)
	state_time_left = randf_range(wander_duration_min, wander_duration_max)


func _update_facing(movement: Vector2) -> void:
	if movement == Vector2.ZERO:
		return
	if absf(movement.x) > absf(movement.y):
		facing = Vector2.RIGHT if movement.x > 0.0 else Vector2.LEFT
	else:
		facing = Vector2.DOWN if movement.y > 0.0 else Vector2.UP


func _update_sprite(delta: float) -> void:
	if facing == Vector2.UP:
		sprite.texture = BACK_TEXTURE
	elif facing == Vector2.LEFT:
		sprite.texture = LEFT_TEXTURE
	elif facing == Vector2.RIGHT:
		sprite.texture = RIGHT_TEXTURE
	else:
		sprite.texture = FRONT_TEXTURE
	# Only the Sprite2D and its floor shadow animate; the CharacterBody2D,
	# collision shape, hit areas and movement speed are never modified.
	var state_color := Color.WHITE
	var target_scale := Vector2.ONE
	var target_offset := 0.0
	var target_airborne := 0.0
	var moving := bind_time_left <= 0.0 and (state == SlimeState.WANDER or state == SlimeState.CHASE) and velocity.length_squared() > 1.0
	if moving and not jelly_hopping:
		hop_elapsed = 0.0
	jelly_hopping = moving
	if moving:
		var period := wander_hop_period if state == SlimeState.WANDER else chase_hop_period
		var amplitude := 0.80 if state == SlimeState.WANDER else chase_hop_amplitude
		var motion: Dictionary = JellyMotion.sample(fposmod(hop_elapsed / period, 1.0), amplitude)
		target_scale = motion["scale"]
		target_offset = float(motion["offset"])
		target_airborne = float(motion["airborne"])
		hop_elapsed += delta
	elif bind_time_left > 0.0:
		target_scale = Vector2(1.11, 0.88)
		target_offset = 1.0 + sin(animation_time * 7.0) * 0.45
	elif state == SlimeState.WINDUP:
		# Clearly telegraphed charge-up: hold still and gradually squash lower.
		# Orange flashes toward the end, giving the cat time to dodge/parry.
		var charge := clampf(attack_state_elapsed / maxf(windup_duration, 0.01), 0.0, 1.0)
		var pulse := 0.02 * sin(charge * PI * 12.0) * charge
		state_color = Color(1.0, 0.76 - 0.20 * charge, 0.64 - 0.23 * charge, 1.0)
		target_scale = Vector2(1.07 + charge * 0.23 + pulse, 0.94 - charge * 0.22)
		target_offset = 1.0 + charge * 3.0
	elif state == SlimeState.LUNGE:
		# Real CharacterBody movement is driven by _process_lunge.
		# The body artwork traces a dramatic airborne arc on top of that move.
		var flight := clampf(attack_state_elapsed / maxf(lunge_duration, 0.01), 0.0, 1.0)
		var lift := sin(flight * PI)
		state_color = Color(1.0, 0.82, 0.68, 1.0)
		target_scale = Vector2(0.87 + 0.28 * flight, 1.18 - 0.34 * flight)
		target_offset = -19.0 * lift + 1.5 * flight
		target_airborne = lift
	elif state == SlimeState.HURT:
		var hit_wave := clampf(state_time_left / maxf(hurt_duration, 0.01), 0.0, 1.0)
		target_scale = Vector2(1.0 + 0.19 * hit_wave, 1.0 - 0.22 * hit_wave)
		target_offset = 1.5 * hit_wave
	elif state == SlimeState.STUNNED:
		target_scale = Vector2(1.06, 0.92)
		target_offset = 1.0
	elif state == SlimeState.RECOVER:
		target_scale = Vector2(1.09, 0.91)
		target_offset = 1.0
	else:
		# Subtle idle breathing; not a hovering jump.
		var breath := sin(animation_time * TAU / 1.2)
		target_scale = Vector2(1.0 + 0.025 * breath, 1.0 - 0.025 * breath)
		target_offset = -0.55 * maxf(breath, 0.0)
	var alpha := clampf(delta * visual_smoothing, 0.0, 1.0)
	jelly_visual_scale = jelly_visual_scale.lerp(target_scale, alpha)
	jelly_visual_offset = lerpf(jelly_visual_offset, target_offset, alpha)
	jelly_visual_airborne = lerpf(jelly_visual_airborne, target_airborne, alpha)
	sprite.scale = jelly_visual_scale
	sprite.position = jelly_base_position + Vector2(0.0, jelly_visual_offset)
	shadow.set_airborne(jelly_visual_airborne)
	var flash_strength := clampf(hit_flash_time_left / HIT_FLASH_DURATION, 0.0, 1.0)
	sprite.modulate = state_color.lerp(Color(3.0, 3.0, 3.0, 1.0), flash_strength)
	hit_flash_time_left = maxf(hit_flash_time_left - delta, 0.0)
	if state == SlimeState.DEAD:
		status_feedback.visible = false
	elif state == SlimeState.STUNNED:
		status_feedback.text = "✦  ✦  ✦"
		status_feedback.add_theme_color_override("font_color", Color(1.0, 0.88, 0.42))
		status_feedback.visible = true
	elif bind_time_left > 0.0:
		status_feedback.text = "束缚"
		status_feedback.add_theme_color_override("font_color", Color(0.45, 0.88, 1.0))
		status_feedback.visible = true
	elif state == SlimeState.HURT:
		status_feedback.text = "受击"
		status_feedback.add_theme_color_override("font_color", Color(1.0, 0.55, 0.5))
		status_feedback.visible = true
	elif slow_time_left > 0.0:
		status_feedback.text = "减速"
		status_feedback.add_theme_color_override("font_color", Color(0.55, 0.85, 1.0))
		status_feedback.visible = true
	else:
		status_feedback.visible = false
