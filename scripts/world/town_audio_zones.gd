## 小镇分区空间环境音与材质脚步调度器
##
## 从 data/town_audio_zones.json 读取区域配置：
##   - 懒加载创建/合成各区域播放器，避免进城瞬间一次性卡顿
##   - 根据当前激活相机（步行 / 驾车 / 飞行 / 鸟瞰）或玩家坐标，平滑混音各区域环境音
##   - 支持飞行/鸟瞰高度衰减（地面嘈杂随高度退去，高空保留柔和微风）
##   - 支持 2008 / 2026 年代差异、时段衰减（如夜市炭火夜晚全开、白天极轻）与周期性电铃事件
##   - 根据脚下区域自动返回对应脚步材质（step_water / step_wood / step_grass / step_dirt / step_concrete）
class_name TownAudioZones
extends Node

const DEFAULT_CONFIG_PATH := "res://data/town_audio_zones.json"
const SILENT_DB := -48.0

var _zones: Array[Dictionary] = []
var _surfaces: Array[Dictionary] = []
var _players: Dictionary = {}
var _current_weights: Dictionary = {}
var _last_applied_db: Dictionary = {}
var _periodic_timers: Dictionary = {}
var _global_rural_scale: float = 1.0
var _rng := RandomNumberGenerator.new()
var _config_loaded: bool = false


func _ready() -> void:
	_rng.randomize()
	add_to_group("town_audio_zones")
	if not _config_loaded:
		load_config(DEFAULT_CONFIG_PATH)
	for z in _zones:
		var zid: String = str(z.get("id", ""))
		_current_weights[zid] = 0.0
		var p_cfg: Variant = z.get("periodic_sfx_2008", null)
		if p_cfg is Dictionary:
			var d := p_cfg as Dictionary
			_periodic_timers[zid] = _rng.randf_range(float(d.get("min_interval", 45.0)), float(d.get("max_interval", 80.0)))
	if EraController != null and not EraController.era_changed.is_connected(_on_era_changed):
		EraController.era_changed.connect(_on_era_changed)


func _exit_tree() -> void:
	if AudioBus != null and AudioBus.has_method("set_global_ambience_scale"):
		AudioBus.call("set_global_ambience_scale", 1.0)


func load_config(path: String = DEFAULT_CONFIG_PATH) -> bool:
	_zones.clear()
	_surfaces.clear()
	if not FileAccess.file_exists(path):
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var json := JSON.new()
	var err := json.parse(f.get_as_text())
	f.close()
	if err != OK or not (json.data is Dictionary):
		return false
	var root := json.data as Dictionary
	var raw_zones: Array = root.get("zones", [])
	for z_var in raw_zones:
		if z_var is Dictionary:
			_zones.append(z_var as Dictionary)
	var raw_surfaces: Array = root.get("surfaces", [])
	for s_var in raw_surfaces:
		if s_var is Dictionary:
			_surfaces.append(s_var as Dictionary)
	_surfaces.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("priority", 0)) > int(b.get("priority", 0))
	)
	_config_loaded = true
	return true


## 懒加载创建单个区域播放器（仅在玩家首次进入衰减范围时才触发合成/加载）
func _ensure_zone_player(z: Dictionary) -> AudioStreamPlayer:
	var zid: String = str(z.get("id", ""))
	if _players.has(zid):
		var existing := _players[zid] as AudioStreamPlayer
		if is_instance_valid(existing):
			return existing
	if AudioBus == null or not AudioBus.has_method("get_loop_stream"):
		return null
	var audio_id: String = str(z.get("audio_id", ""))
	if zid.is_empty() or audio_id.is_empty():
		return null
	var stream := AudioBus.call("get_loop_stream", audio_id) as AudioStream
	if stream == null:
		return null
	var p := AudioStreamPlayer.new()
	p.name = "Zone_" + zid
	p.stream = stream
	p.bus = AudioBus.BUS_AMBIENCE
	p.volume_db = SILENT_DB
	add_child(p)
	_players[zid] = p
	_last_applied_db[zid] = SILENT_DB
	return p


func _process(delta: float) -> void:
	if not _config_loaded:
		return
	var listener_pos := _get_listener_position()
	var era: String = EraController.current_era if EraController != null else "2008"
	var hour: float = float(TimeWeatherManager.time_of_day) if TimeWeatherManager != null else 15.5
	var weights := get_zone_weights_at(listener_pos, era, hour)

	for z in _zones:
		var zid: String = str(z.get("id", ""))
		var target_w: float = float(weights.get(zid, 0.0))
		var cur_w: float = float(_current_weights.get(zid, 0.0))
		cur_w = move_toward(cur_w, target_w, delta * 0.65)
		_current_weights[zid] = cur_w

		if cur_w <= 0.015:
			if _players.has(zid):
				var p_off := _players[zid] as AudioStreamPlayer
				if is_instance_valid(p_off) and p_off.playing:
					p_off.volume_db = SILENT_DB
					p_off.stop()
					_last_applied_db[zid] = SILENT_DB
			continue

		var p := _ensure_zone_player(z)
		if p == null or not is_instance_valid(p):
			continue
		if not p.playing:
			p.play()
		var target_peak_db: float = float(z.get("volume_db_2008" if era == "2008" else "volume_db_2026", -9.0))
		var db := lerpf(SILENT_DB, target_peak_db, pow(cur_w, 0.65))
		var prev_db: float = float(_last_applied_db.get(zid, SILENT_DB - 1.0))
		if absf(db - prev_db) > 0.08:
			p.volume_db = db
			_last_applied_db[zid] = db

		_tick_periodic_event(z, zid, cur_w, era, delta)

	# 进入桥东市场 / 烧烤夜市 / 中心小学 / 河岸时，平滑压低全局乡村蝉鸣与麦浪底噪
	var urban_w := maxf(float(_current_weights.get("qiaodong_market", 0.0)), maxf(float(_current_weights.get("nightmarket_bbq", 0.0)), float(_current_weights.get("central_school", 0.0))))
	var river_w := float(_current_weights.get("qishui_river", 0.0))
	var alt_fade := clampf((listener_pos.y - 18.0) / 48.0, 0.0, 1.0)
	var target_rural := clampf((1.0 - urban_w * 1.0 - river_w * 0.80) * (1.0 - alt_fade * 0.85), 0.0, 1.0)
	_global_rural_scale = move_toward(_global_rural_scale, target_rural, delta * 0.85)
	if AudioBus != null and AudioBus.has_method("set_global_ambience_scale"):
		AudioBus.call("set_global_ambience_scale", _global_rural_scale)


func _tick_periodic_event(z: Dictionary, zid: String, weight: float, era: String, delta: float) -> void:
	var key := "periodic_sfx_" + era
	if not z.has(key) or not (z[key] is Dictionary):
		return
	var cfg := z[key] as Dictionary
	var min_w: float = float(cfg.get("min_weight", 0.35))
	if weight < min_w:
		return
	var t_left: float = float(_periodic_timers.get(zid, 45.0)) - delta
	if t_left <= 0.0:
		var sfx_id: String = str(cfg.get("sfx_id", ""))
		var base_db: float = float(cfg.get("volume_db", -12.0))
		if not sfx_id.is_empty() and AudioBus != null:
			AudioBus.play_sfx(sfx_id, base_db + lerpf(-8.0, 0.0, weight), _rng.randf_range(0.98, 1.02))
		t_left = _rng.randf_range(float(cfg.get("min_interval", 48.0)), float(cfg.get("max_interval", 82.0)))
	_periodic_timers[zid] = t_left


## 计算某坐标在指定年代与时间下各环境音区域权重（0.0 ~ 1.0）
func get_zone_weights_at(pos: Vector3, era: String, hour: float = -1.0) -> Dictionary:
	var result: Dictionary = {}
	var xz := Vector2(pos.x, pos.z)
	var use_hour: float = hour
	if use_hour < 0.0:
		use_hour = float(TimeWeatherManager.time_of_day) if TimeWeatherManager != null else 15.5

	for z in _zones:
		var zid: String = str(z.get("id", ""))
		var eras: Array = z.get("eras", ["2008", "2026"])
		if not (era in eras):
			result[zid] = 0.0
			continue
		var best := 0.0
		var pts: Array = z.get("points", [])
		for pt_var in pts:
			if not (pt_var is Dictionary):
				continue
			var pt := pt_var as Dictionary
			var center := Vector2(float(pt.get("x", 0.0)), float(pt.get("z", 0.0)))
			var inner_r: float = float(pt.get("inner_radius", 20.0))
			var outer_r: float = maxf(inner_r + 1.0, float(pt.get("outer_radius", 60.0)))
			var dist := xz.distance_to(center)
			var w := 0.0
			if dist <= inner_r:
				w = 1.0
			elif dist < outer_r:
				var t := 1.0 - (dist - inner_r) / (outer_r - inner_r)
				w = t * t * (3.0 - 2.0 * t)
			if w > best:
				best = w

		# 高度衰减：飞行 / 鸟瞰视角时地面嘈杂音自然退去
		if z.has("altitude_fade_start"):
			var alt_start: float = float(z.get("altitude_fade_start", 14.0))
			var alt_end: float = maxf(alt_start + 1.0, float(z.get("altitude_fade_end", 64.0)))
			if pos.y > alt_start:
				var at := clampf(1.0 - (pos.y - alt_start) / (alt_end - alt_start), 0.0, 1.0)
				best *= at * at * (3.0 - 2.0 * at)

		# 高空微风底噪（例如稻田风声在高空飞翔/鸟瞰时保持轻柔风感）
		if z.has("high_altitude_breeze_floor") and pos.y > 16.0:
			var floor_max: float = float(z.get("high_altitude_breeze_floor", 0.35))
			var alt_t := clampf((pos.y - 16.0) / 40.0, 0.0, 1.0)
			best = maxf(best, floor_max * alt_t)

		# 时段门控（如 2026 桥东夜市炭火声：夜晚全量，白天极轻）
		if z.has("active_start_hour") and z.has("active_end_hour"):
			var h_start: float = float(z.get("active_start_hour", 17.0))
			var h_end: float = float(z.get("active_end_hour", 4.5))
			var in_window := _is_hour_in_window(use_hour, h_start, h_end)
			if not in_window:
				best *= float(z.get("inactive_scale", 0.15))

		result[zid] = clampf(best, 0.0, 1.0)
	# 在地面集市/夜市/校园区内，自动抑制稻田风声避免“逛市场还听见麦浪”
	if pos.y <= 18.0 and result.has("paddy_wind"):
		var urban_mask := clampf(maxf(float(result.get("qiaodong_market", 0.0)), maxf(float(result.get("nightmarket_bbq", 0.0)), float(result.get("central_school", 0.0)))), 0.0, 1.0)
		result["paddy_wind"] = float(result["paddy_wind"]) * (1.0 - urban_mask)
	return result


func _is_hour_in_window(hour: float, start_h: float, end_h: float) -> bool:
	var h := fposmod(hour, 24.0)
	if start_h <= end_h:
		return h >= start_h and h <= end_h
	return h >= start_h or h <= end_h


## 根据坐标与年代返回最贴合的脚步音效 ID（无命中区域则按年代兜底）
func get_surface_step_sfx_at(pos: Vector3, era: String) -> String:
	var xz := Vector2(pos.x, pos.z)
	for s in _surfaces:
		var eras: Array = s.get("eras", ["2008", "2026"])
		if not (era in eras):
			continue
		var regions: Array = s.get("regions", [])
		for r_var in regions:
			if not (r_var is Dictionary):
				continue
			var r := r_var as Dictionary
			var center := Vector2(float(r.get("x", 0.0)), float(r.get("z", 0.0)))
			var rad: float = float(r.get("radius", 12.0))
			if xz.distance_to(center) <= rad:
				return str(s.get("sfx", "step_concrete"))
	return "step_dirt" if era == "2008" else "step_concrete"


func get_zone_ids() -> Array[String]:
	var out: Array[String] = []
	for z in _zones:
		out.append(str(z.get("id", "")))
	return out


func get_loaded_player_count() -> int:
	return _players.size()


func _get_listener_position() -> Vector3:
	var vp := get_viewport()
	if vp != null:
		var cam := vp.get_camera_3d()
		if cam != null and is_instance_valid(cam):
			return cam.global_position
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player != null and is_instance_valid(player):
		return player.global_position
	return Vector3.ZERO


func _on_era_changed(_new_era: String) -> void:
	for z in _zones:
		var zid: String = str(z.get("id", ""))
		var key := "periodic_sfx_" + _new_era
		if z.has(key) and z[key] is Dictionary:
			var d := z[key] as Dictionary
			_periodic_timers[zid] = _rng.randf_range(8.0, float(d.get("min_interval", 45.0)) * 0.45)
