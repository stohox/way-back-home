## 2008 熊孩子版「大人警觉星级」插件核心控制器（WantedStarsSystem）
##
## 插件化规范示范：
##   - 非 Autoload；仅在 FeatureFlags.is_enabled("wanted_stars_2008") 时挂载
##   - 严格年代隔离：仅在 2008 年生效；切回 2026 年自动挂起追逐与 HUD
##   - 零修改核心存档字段：统计数据统一读写 GameState.modules["wanted_stars"]
##   - 非致命乡土调性：被抓只触发喜剧挨训与零花钱扣除，无流血无死亡
class_name WantedStarsSystem
extends Node

const CONFIG_PATH := "res://data/wanted_stars.json"
const MODULE_KEY := "wanted_stars"
const FEATURE_ID := "wanted_stars_2008"

const STATE_CALM := "CALM"
const STATE_ALERTED := "ALERTED"
const STATE_HIDING := "HIDING"
const STATE_SUSPENDED := "SUSPENDED"

signal stars_changed(new_stars: int, heat: float, max_stars: int)
signal state_changed(new_state: String)
signal mischief_reported(action_id: String, heat_added: float, bark: String)
signal safe_zone_changed(zone_id: String, label: String, bark: String)
signal player_caught(role: String, message: String, penalty_coins: int)
signal escaped(previous_stars: int)
signal custom_notice(text: String)

var heat: float = 0.0
var stars: int = 0
var current_state: String = STATE_CALM
var current_safe_zone: String = ""
var current_era: String = "2008"
var is_player_crouching: bool = false

var _config: Dictionary = {}
var _star_levels: Array = []
var _mischief_actions: Dictionary = {}
var _safe_zones: Dictionary = {}
var _caught_lines: Dictionary = {}
var _chasers: Dictionary = {}
var _melon_heist: Dictionary = {}

var _max_stars: int = 5
var _max_heat: float = 100.0
var _decay_delay_sec: float = 6.0
var _base_decay_per_sec: float = 2.4
var _hidden_decay_multiplier: float = 3.5
var _crouch_decay_multiplier: float = 1.6

var _time_since_last_mischief: float = 0.0
var _cooldowns: Dictionary = {}
var _is_suspended: bool = false
var _player_ref: Node = null
var _custom_era_override: bool = false


func _ready() -> void:
	load_config()
	if not _custom_era_override and EraController != null:
		current_era = EraController.current_era
		if not EraController.era_changed.is_connected(_on_era_changed):
			EraController.era_changed.connect(_on_era_changed)
	_sync_suspended_state()


func load_config(path: String = CONFIG_PATH) -> bool:
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		return false
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return false
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK or not (json.data is Dictionary):
		return false
	_config = json.data as Dictionary
	_max_stars = int(_config.get("max_stars", 5))
	_max_heat = float(_config.get("max_heat", 100.0))
	_decay_delay_sec = float(_config.get("decay_delay_sec", 6.0))
	_base_decay_per_sec = float(_config.get("base_decay_per_sec", 2.4))
	_hidden_decay_multiplier = float(_config.get("hidden_decay_multiplier", 3.5))
	_crouch_decay_multiplier = float(_config.get("crouch_decay_multiplier", 1.6))
	_star_levels = _config.get("star_levels", [])
	_mischief_actions = _config.get("mischief_actions", {})
	_safe_zones = _config.get("safe_zones", {})
	_caught_lines = _config.get("caught_lines", {})
	_chasers = _config.get("chasers", {})
	_melon_heist = _config.get("melon_heist", {})
	return true


func bind_player(player_node: Node) -> void:
	_player_ref = player_node


func set_era(era: String) -> void:
	_custom_era_override = true
	_on_era_changed(era)


func _on_era_changed(new_era: String) -> void:
	current_era = new_era
	_sync_suspended_state()


func _sync_suspended_state() -> void:
	var should_suspend := not FeatureFlags.is_enabled(FEATURE_ID, current_era)
	if should_suspend == _is_suspended:
		return
	_is_suspended = should_suspend
	if _is_suspended:
		_set_state(STATE_SUSPENDED)
	else:
		if stars > 0:
			_set_state(STATE_HIDING if not current_safe_zone.is_empty() else STATE_ALERTED)
		else:
			_set_state(STATE_CALM)


func _process(delta: float) -> void:
	tick(delta)


## 可直接被单元测试确定性驱动的时间步进
func tick(delta: float) -> void:
	if delta <= 0.0:
		return
	for key in _cooldowns.keys():
		var left := float(_cooldowns[key]) - delta
		if left <= 0.0:
			_cooldowns.erase(key)
		else:
			_cooldowns[key] = left

	if _is_suspended or heat <= 0.0:
		return

	if _player_ref != null and "is_crouching" in _player_ref:
		is_player_crouching = bool(_player_ref.get("is_crouching"))

	_time_since_last_mischief += delta
	var in_safe_zone := not current_safe_zone.is_empty()
	if not in_safe_zone and _time_since_last_mischief < _decay_delay_sec:
		return

	var rate := _base_decay_per_sec
	if in_safe_zone:
		var zdef: Dictionary = _safe_zones.get(current_safe_zone, {})
		rate *= float(zdef.get("decay_multiplier", _hidden_decay_multiplier))
	elif is_player_crouching:
		rate *= _crouch_decay_multiplier

	var prev_stars := stars
	heat = maxf(0.0, heat - rate * delta)
	var new_stars := _compute_stars_for_heat(heat)
	if new_stars != prev_stars or heat <= 0.0:
		stars = new_stars
		stars_changed.emit(stars, heat, _max_stars)

	if heat <= 0.0:
		heat = 0.0
		stars = 0
		_set_state(STATE_CALM)
		if prev_stars > 0:
			_record_escape()
			escaped.emit(prev_stars)


## 上报一次胡闹行为（返回实际增加的热度，0 表示被年代/开关/冷却拦截）
func report_mischief(action_id: String, custom_heat: float = -1.0) -> float:
	if _is_suspended:
		return 0.0
	if _cooldowns.has(action_id):
		return 0.0

	var adef: Dictionary = _mischief_actions.get(action_id, {})
	var added := custom_heat if custom_heat >= 0.0 else float(adef.get("heat", 12.0))
	if added <= 0.0:
		return 0.0

	var cd := float(adef.get("cooldown_sec", 0.0))
	if cd > 0.0:
		_cooldowns[action_id] = cd

	var bark := str(adef.get("bark", "糟了，好像被大人看见了！"))
	heat = clampf(heat + added, 0.0, _max_heat)
	_time_since_last_mischief = 0.0
	current_safe_zone = ""

	var new_stars := _compute_stars_for_heat(heat)
	var prev_max := int(_get_stat("max_stars_reached", 0))
	if new_stars > prev_max:
		_patch_stat("max_stars_reached", new_stars)

	stars = new_stars
	_set_state(STATE_ALERTED if stars > 0 else STATE_CALM)
	stars_changed.emit(stars, heat, _max_stars)
	mischief_reported.emit(action_id, added, bark)
	return added


## 进入安全屋 / 躲藏点（奶奶家直接护短瞬清星级）
func enter_safe_zone(zone_id: String) -> void:
	if _is_suspended:
		return
	var zdef: Dictionary = _safe_zones.get(zone_id, {})
	var label := str(zdef.get("label", zone_id))
	var bark := str(zdef.get("bark", "暂时躲起来了……"))
	var instant := bool(zdef.get("instant_clear", false))

	if instant and (heat > 0.0 or stars > 0):
		var prev_stars := stars
		heat = 0.0
		stars = 0
		current_safe_zone = zone_id
		_set_state(STATE_CALM)
		_record_escape()
		stars_changed.emit(0, 0.0, _max_stars)
		escaped.emit(prev_stars)
		safe_zone_changed.emit(zone_id, label, bark)
		return

	current_safe_zone = zone_id
	if stars > 0:
		_set_state(STATE_HIDING)
	safe_zone_changed.emit(zone_id, label, bark)


func exit_safe_zone(zone_id: String = "") -> void:
	if not zone_id.is_empty() and current_safe_zone != zone_id:
		return
	current_safe_zone = ""
	if _is_suspended:
		return
	if stars > 0:
		_set_state(STATE_ALERTED)
	else:
		_set_state(STATE_CALM)


## 触发非致命“被大人抓到挨训”结算
func trigger_caught(role_override: String = "") -> Dictionary:
	if _is_suspended:
		return {}
	var level := get_current_level_info()
	var role := role_override if not role_override.is_empty() else str(level.get("role", "neighbor"))
	var penalty_coins := int(level.get("penalty_coins", 1))
	var line := str(_caught_lines.get(role, "被大人抓住了，挨了一顿念叨！"))

	heat = 0.0
	stars = 0
	current_safe_zone = ""
	_time_since_last_mischief = 0.0
	_set_state(STATE_CALM)

	_patch_stat("total_caught", int(_get_stat("total_caught", 0)) + 1)
	if penalty_coins > 0:
		_patch_stat("pocket_coins_lost", int(_get_stat("pocket_coins_lost", 0)) + penalty_coins)

	stars_changed.emit(0, 0.0, _max_stars)
	player_caught.emit(role, line, penalty_coins)
	return {"role": role, "message": line, "penalty_coins": penalty_coins}


func get_current_level_info() -> Dictionary:
	if stars <= 0:
		return {}
	var best: Dictionary = {}
	for entry in _star_levels:
		if entry is Dictionary and int((entry as Dictionary).get("stars", 0)) <= stars:
			best = entry as Dictionary
	return best.duplicate(true)


func get_max_stars() -> int:
	return _max_stars


func get_action_label(action_id: String) -> String:
	var adef: Dictionary = _mischief_actions.get(action_id, {})
	return str(adef.get("label", action_id))


func get_safe_zone_label(zone_id: String) -> String:
	var zdef: Dictionary = _safe_zones.get(zone_id, {})
	return str(zdef.get("label", zone_id))


func get_chaser_config(role: String) -> Dictionary:
	var raw: Variant = _chasers.get(role, {})
	if raw is Dictionary:
		return (raw as Dictionary).duplicate(true)
	return {}


func get_melon_heist_config() -> Dictionary:
	return _melon_heist.duplicate(true)


func emit_custom_notice(text: String) -> void:
	if not text.is_empty():
		custom_notice.emit(text)


func _compute_stars_for_heat(value: float) -> int:
	var result := 0
	for entry in _star_levels:
		if entry is Dictionary:
			var ed := entry as Dictionary
			if value >= float(ed.get("min_heat", 999.0)):
				result = maxi(result, int(ed.get("stars", 0)))
	return clampi(result, 0, _max_stars)


func _set_state(next_state: String) -> void:
	if current_state == next_state:
		return
	current_state = next_state
	state_changed.emit(current_state)


func _record_escape() -> void:
	_patch_stat("total_escapes", int(_get_stat("total_escapes", 0)) + 1)


func _get_stat(key: String, default_val: Variant) -> Variant:
	if GameState == null or not GameState.has_method("get_module_value"):
		return default_val
	return GameState.get_module_value(MODULE_KEY, key, default_val)


func _patch_stat(key: String, value: Variant) -> void:
	if GameState == null or not GameState.has_method("patch_module"):
		return
	GameState.patch_module(MODULE_KEY, key, value, true)
