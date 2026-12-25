## 桥西大河垂钓小游戏（RiverFishingGame）
##
## 甩竿 -> 等鱼 -> 咬钩窗口 -> 收竿结算：
##   - 鱼获表从 data/river_activities.json 加载（鲫鱼/草鱼/白条/老胶鞋/2008玻璃弹珠）
##   - 统一读写 GameState.modules["river_activities"]（fish_caught / fish_dex / marble_collected）
##   - 提供 trigger_bite_for_test() 与 reel_in(forced_fish_id) 便于确定性单元测试
class_name RiverFishingGame
extends Node3D

const MODULE_KEY := "river_activities"

const STATE_IDLE := "IDLE"
const STATE_WAITING := "WAITING"
const STATE_BITE := "BITE"

signal game_started()
signal game_ended()
signal state_changed(new_state: String)
signal bite_started(window_sec: float)
signal bite_missed()
signal fish_caught(entry: Dictionary, is_new_species: bool)

var _active: bool = false
var _state: String = STATE_IDLE
var _wait_timer: float = 0.0
var _bite_timer: float = 0.0
var _wait_min_sec: float = 1.8
var _wait_max_sec: float = 4.2
var _bite_window_sec: float = 2.4
var _water_y: float = 0.02
var _fish_table: Array = []

var _spot_pos: Vector3 = Vector3(-55.2, 0.12, -29.8)
var _player_ref: CharacterBody3D = null
var _prev_input_locked: bool = false
var _bobber: MeshInstance3D = null
var _rng := RandomNumberGenerator.new()


func configure(cfg: Dictionary, spot_pos: Vector3) -> void:
	_spot_pos = spot_pos
	position = spot_pos
	_water_y = float(cfg.get("water_y", 0.02))
	_wait_min_sec = maxf(0.2, float(cfg.get("wait_min_sec", 1.8)))
	_wait_max_sec = maxf(_wait_min_sec, float(cfg.get("wait_max_sec", 4.2)))
	_bite_window_sec = maxf(0.5, float(cfg.get("bite_window_sec", 2.4)))
	var raw_table: Variant = cfg.get("fish_table", [])
	if raw_table is Array:
		_fish_table = (raw_table as Array).duplicate(true)


func bind_player(player_ref: CharacterBody3D) -> void:
	_player_ref = player_ref


func _ready() -> void:
	_rng.randomize()
	_ensure_bobber()


func _ensure_bobber() -> void:
	if _bobber != null and is_instance_valid(_bobber):
		return
	_bobber = MeshInstance3D.new()
	_bobber.name = "FishingBobber"
	var sphere := SphereMesh.new()
	sphere.radius = 0.09
	sphere.height = 0.18
	_bobber.mesh = sphere
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.95, 0.24, 0.18, 1.0)
	mat.roughness = 0.45
	_bobber.material_override = mat
	_bobber.position = Vector3(0.0, _water_y - _spot_pos.y + 0.04, -3.2)
	_bobber.visible = false
	add_child(_bobber)


func start_game() -> void:
	if _active:
		return
	_active = true
	if _player_ref != null and "input_locked" in _player_ref:
		_prev_input_locked = bool(_player_ref.get("input_locked"))
		_player_ref.set("input_locked", true)
	_set_state(STATE_IDLE)
	game_started.emit()


func cast_line(custom_wait_sec: float = -1.0) -> bool:
	if not _active:
		start_game()
	if _state == STATE_WAITING or _state == STATE_BITE:
		return false
	_wait_timer = custom_wait_sec if custom_wait_sec >= 0.0 else _rng.randf_range(_wait_min_sec, _wait_max_sec)
	_bite_timer = 0.0
	_set_state(STATE_WAITING)
	_update_bobber_visual()
	_play_sfx("step_water", -6.0, 0.92)
	return true


func trigger_bite_for_test() -> bool:
	if not _active:
		start_game()
	if _state != STATE_WAITING:
		return false
	_enter_bite()
	return true


func reel_in(forced_fish_id: String = "") -> Dictionary:
	if not _active:
		return {}
	if _state == STATE_WAITING:
		_wait_timer = 0.0
		_set_state(STATE_IDLE)
		_update_bobber_visual()
		return {}
	if _state != STATE_BITE:
		return {}

	var entry: Dictionary = _pick_fish(forced_fish_id)
	_bite_timer = 0.0
	_set_state(STATE_IDLE)
	_update_bobber_visual()

	if entry.is_empty():
		return {}

	var fish_id: String = str(entry.get("id", ""))
	var dex: Array[String] = get_fish_dex()
	var is_new: bool = false
	if not fish_id.is_empty() and fish_id not in dex:
		dex.append(fish_id)
		is_new = true
		_patch_stat("fish_dex", dex)

	var new_total: int = get_total_caught() + 1
	_patch_stat("fish_caught", new_total)

	if bool(entry.get("is_marble", false)) or fish_id == "glass_marble_2008":
		_patch_stat("marble_collected", true)

	_play_sfx("pickup", -4.0, 1.05)
	fish_caught.emit(entry.duplicate(true), is_new)
	return entry.duplicate(true)


func cancel_fishing() -> void:
	_wait_timer = 0.0
	_bite_timer = 0.0
	var was_active: bool = _active
	_active = false
	_set_state(STATE_IDLE)
	_update_bobber_visual()
	if was_active:
		if _player_ref != null and "input_locked" in _player_ref:
			_player_ref.set("input_locked", _prev_input_locked)
		game_ended.emit()


func _process(delta: float) -> void:
	tick(delta)


func tick(delta: float) -> void:
	if delta <= 0.0 or not _active:
		return
	if _state == STATE_WAITING:
		_wait_timer -= delta
		if _wait_timer <= 0.0:
			_enter_bite()
	elif _state == STATE_BITE:
		_bite_timer -= delta
		if _bobber != null and is_instance_valid(_bobber):
			var base_y: float = _water_y - _spot_pos.y + 0.02
			_bobber.position.y = base_y - 0.14 + sin(_bite_timer * 24.0) * 0.06
		if _bite_timer <= 0.0:
			_bite_timer = 0.0
			_set_state(STATE_IDLE)
			_update_bobber_visual()
			bite_missed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not _active:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		cancel_fishing()
		return
	if event is InputEventKey:
		var key_ev: InputEventKey = event as InputEventKey
		if key_ev.pressed and not key_ev.echo and key_ev.keycode == KEY_SPACE:
			get_viewport().set_input_as_handled()
			if _state == STATE_IDLE:
				cast_line()
			else:
				reel_in()


func _enter_bite() -> void:
	_wait_timer = 0.0
	_bite_timer = _bite_window_sec
	_set_state(STATE_BITE)
	_update_bobber_visual()
	_play_sfx("step_water", -2.5, 1.25)
	bite_started.emit(_bite_window_sec)


func _pick_fish(forced_fish_id: String) -> Dictionary:
	if _fish_table.is_empty():
		return {}
	if not forced_fish_id.is_empty():
		for raw in _fish_table:
			if raw is Dictionary:
				var d: Dictionary = raw as Dictionary
				if str(d.get("id", "")) == forced_fish_id:
					return d
		return {}

	var total_weight: int = 0
	for raw in _fish_table:
		if raw is Dictionary:
			total_weight += maxi(1, int((raw as Dictionary).get("weight", 1)))
	if total_weight <= 0:
		return (_fish_table[0] as Dictionary) if (_fish_table[0] is Dictionary) else {}

	var roll: int = _rng.randi_range(1, total_weight)
	var acc: int = 0
	for raw in _fish_table:
		if raw is Dictionary:
			var d: Dictionary = raw as Dictionary
			acc += maxi(1, int(d.get("weight", 1)))
			if roll <= acc:
				return d
	return (_fish_table[0] as Dictionary) if (_fish_table[0] is Dictionary) else {}


func _set_state(next_state: String) -> void:
	if _state == next_state:
		return
	_state = next_state
	state_changed.emit(_state)


func _update_bobber_visual() -> void:
	if _bobber == null or not is_instance_valid(_bobber):
		return
	_bobber.visible = _active and (_state == STATE_WAITING or _state == STATE_BITE)
	var base_y: float = _water_y - _spot_pos.y + 0.04
	if _state == STATE_BITE:
		_bobber.position = Vector3(0.0, base_y - 0.14, -3.2)
	else:
		_bobber.position = Vector3(0.0, base_y, -3.2)


func _play_sfx(sfx_name: String, volume_db: float, pitch: float) -> void:
	if not is_inside_tree():
		return
	var ab: Node = get_node_or_null("/root/AudioBus")
	if ab != null and ab.has_method("play_sfx"):
		ab.call("play_sfx", sfx_name, volume_db, pitch)


func get_state() -> String:
	return _state


func get_fish_table() -> Array:
	return _fish_table.duplicate(true)


func get_fish_dex() -> Array[String]:
	var out: Array[String] = []
	var raw: Variant = _get_stat("fish_dex", [])
	if raw is Array:
		for item in (raw as Array):
			var id_str: String = str(item)
			if not id_str.is_empty() and id_str not in out:
				out.append(id_str)
	return out


func get_total_caught() -> int:
	return int(_get_stat("fish_caught", 0))


func is_active() -> bool:
	return _active


func _get_stat(key: String, default_val: Variant) -> Variant:
	if GameState == null or not GameState.has_method("get_module_value"):
		return default_val
	return GameState.get_module_value(MODULE_KEY, key, default_val)


func _patch_stat(key: String, value: Variant) -> void:
	if GameState == null or not GameState.has_method("patch_module"):
		return
	GameState.patch_module(MODULE_KEY, key, value, true)
