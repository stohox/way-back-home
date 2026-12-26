## 桥西 & 张塝大河完整玩法插件入口（RiverActivitiesPlugin）
##
## 插件化规范：
##   - 非 Autoload；通过 FeatureFlags.is_enabled("river_activities") 条件挂载到 TownWorld
##   - 调用 setup(player_ref) 一次性挂载打水漂、钓鱼、涉水区、Story D 触发器与极简 HUD
##   - 全部持久化数据严格隔离于 GameState.modules["river_activities"]
##     （keys: best_skips, total_skips, fish_caught, fish_dex, story_d_stage, marble_collected, story_d_completed）
class_name RiverActivitiesPlugin
extends Node3D

const FEATURE_ID := "river_activities"
const MODULE_KEY := "river_activities"
const CONFIG_PATH := "res://data/river_activities.json"

signal story_d_stage_changed(stage: int, completed: bool)
signal story_d_card_opened(stage: int, speaker: String, era: String)
signal marble_collected_changed(collected: bool)

var skipping_game: StoneSkippingGame = null
var fishing_game: RiverFishingGame = null
var wading_area: RiverWadingArea = null
var swim_controller: RiverSwimController = null
var hud: RiverActivitiesHud = null

var skipping_trigger: StoryDRiverTrigger = null
var fishing_trigger: StoryDRiverTrigger = null
var story_2008_trigger: StoryDRiverTrigger = null
var story_2026_trigger: StoryDRiverTrigger = null

var current_era: String = "2008"

var _config: Dictionary = {}
var _story_cfg: Dictionary = {}
var _player_ref: CharacterBody3D = null
var _is_setup: bool = false
var _custom_era_override: bool = false
var _open_story_era: String = ""


func _ready() -> void:
	if _config.is_empty():
		load_config()
	if not _custom_era_override and EraController != null:
		current_era = EraController.current_era
		if not EraController.era_changed.is_connected(_on_era_changed):
			EraController.era_changed.connect(_on_era_changed)


func load_config(path: String = CONFIG_PATH) -> bool:
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		return false
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return false
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK or not (json.data is Dictionary):
		return false
	_config = json.data as Dictionary
	var raw_story: Variant = _config.get("story_d", {})
	_story_cfg = (raw_story as Dictionary).duplicate(true) if raw_story is Dictionary else {}
	return true


func setup(player_ref: CharacterBody3D = null) -> void:
	if _is_setup:
		if player_ref != null:
			_bind_player(player_ref)
		return
	if _config.is_empty():
		load_config()

	var resolved_player: CharacterBody3D = player_ref
	if resolved_player == null and is_inside_tree():
		var found: Node = get_tree().get_first_node_in_group("player")
		if found is CharacterBody3D:
			resolved_player = found as CharacterBody3D
	_player_ref = resolved_player

	if not _custom_era_override and EraController != null:
		current_era = EraController.current_era

	var locs: Dictionary = _config.get("locations", {}) as Dictionary
	var skip_pos: Vector3 = _vec3_from_cfg(locs, "skipping_spot", Vector3(-52.5, 0.12, -28.0))
	var fish_pos: Vector3 = _vec3_from_cfg(locs, "fishing_spot", Vector3(-55.2, 0.12, -29.8))
	var wading_pos: Vector3 = _vec3_from_cfg(locs, "wading_center", Vector3(-52.0, 0.02, -31.8))
	var s2008_pos: Vector3 = _vec3_from_cfg(locs, "story_2008_spot", Vector3(-50.2, 0.12, -26.4))
	var s2026_pos: Vector3 = _vec3_from_cfg(locs, "story_2026_spot", Vector3(-16.0, 1.85, -14.5))

	var skip_cfg: Dictionary = _config.get("stone_skipping", {}) as Dictionary
	var fish_cfg: Dictionary = _config.get("fishing", {}) as Dictionary
	var wade_cfg: Dictionary = _config.get("wading", {}) as Dictionary

	skipping_game = StoneSkippingGame.new()
	skipping_game.name = "StoneSkippingGame"
	skipping_game.configure(skip_cfg, skip_pos)
	skipping_game.bind_player(_player_ref)
	add_child(skipping_game)

	fishing_game = RiverFishingGame.new()
	fishing_game.name = "RiverFishingGame"
	fishing_game.configure(fish_cfg, fish_pos)
	fishing_game.bind_player(_player_ref)
	add_child(fishing_game)

	wading_area = RiverWadingArea.new()
	wading_area.name = "RiverWadingArea"
	wading_area.configure(wade_cfg, wading_pos)
	add_child(wading_area)

	var swim_cfg: Dictionary = _config.get("swimming", {}) as Dictionary
	swim_controller = RiverSwimController.new()
	swim_controller.name = "RiverSwimController"
	swim_controller.configure(swim_cfg, _player_ref)
	add_child(swim_controller)

	hud = RiverActivitiesHud.new()
	hud.name = "RiverActivitiesHud"
	add_child(hud)

	skipping_trigger = StoryDRiverTrigger.new()
	skipping_trigger.name = "SkippingTrigger"
	skipping_trigger.setup(
		"qiaoxi_skipping",
		"skipping",
		skip_pos,
		str(skip_cfg.get("prompt", "按 E 在大河边打水漂")),
		str(skip_cfg.get("title", "桥西打水漂")),
		"",
		Color(0.32, 0.72, 0.96),
		func() -> void: start_stone_skipping()
	)
	add_child(skipping_trigger)

	fishing_trigger = StoryDRiverTrigger.new()
	fishing_trigger.name = "FishingTrigger"
	fishing_trigger.setup(
		"qiaoxi_fishing",
		"fishing",
		fish_pos,
		str(fish_cfg.get("prompt", "按 E 甩竿钓鱼")),
		str(fish_cfg.get("title", "大河垂钓")),
		"",
		Color(0.34, 0.82, 0.56),
		func() -> void: start_fishing()
	)
	add_child(fishing_trigger)

	story_2008_trigger = StoryDRiverTrigger.new()
	story_2008_trigger.name = "StoryDXiaoyu2008Trigger"
	story_2008_trigger.setup(
		"story_d_2008",
		"story_2008",
		s2008_pos,
		str(_story_cfg.get("prompt_2008", "按 E 找小宇聊聊大河")),
		str(_story_cfg.get("speaker_2008", "玩伴小宇")),
		"2008",
		Color(0.96, 0.76, 0.30),
		func() -> void: interact_story_2008()
	)
	add_child(story_2008_trigger)

	story_2026_trigger = StoryDRiverTrigger.new()
	story_2026_trigger.name = "StoryDZhou2026Trigger"
	story_2026_trigger.setup(
		"story_d_2026",
		"story_2026",
		s2026_pos,
		str(_story_cfg.get("prompt_2026", "按 E 听周大爷讲往事")),
		str(_story_cfg.get("speaker_2026", "钓鱼周大爷")),
		"2026",
		Color(0.86, 0.58, 0.34),
		func() -> void: interact_story_2026()
	)
	add_child(story_2026_trigger)

	_connect_signals()
	_sync_triggers_era(current_era)
	_is_setup = true


func _bind_player(player_ref: CharacterBody3D) -> void:
	_player_ref = player_ref
	if skipping_game != null:
		skipping_game.bind_player(player_ref)
	if fishing_game != null:
		fishing_game.bind_player(player_ref)
	if swim_controller != null:
		swim_controller._player = player_ref


## 动态调整张塝大河最大水深（单位：米，范围 0.4 ~ 6.0）
func set_river_max_depth(new_depth: float) -> bool:
	if swim_controller == null:
		return false
	return swim_controller.apply_river_depth(new_depth)


func _connect_signals() -> void:
	if skipping_game != null:
		skipping_game.game_started.connect(_on_skipping_started)
		skipping_game.game_ended.connect(_on_skipping_ended)
		skipping_game.charge_changed.connect(_on_skipping_charge_changed)
		skipping_game.stone_skipped.connect(_on_stone_skipped)

	if fishing_game != null:
		fishing_game.game_started.connect(_on_fishing_started)
		fishing_game.game_ended.connect(_on_fishing_ended)
		fishing_game.state_changed.connect(_on_fishing_state_changed)
		fishing_game.bite_started.connect(_on_fishing_bite_started)
		fishing_game.bite_missed.connect(_on_fishing_bite_missed)
		fishing_game.fish_caught.connect(_on_fish_caught)

	if hud != null:
		hud.close_requested.connect(_on_hud_close_requested)
		if hud.has_signal("skip_charge_requested"):
			hud.skip_charge_requested.connect(_on_hud_skip_charge_requested)
		hud.skip_release_requested.connect(_on_hud_skip_release_requested)
		hud.fishing_action_requested.connect(_on_hud_fishing_action_requested)
		hud.story_advance_requested.connect(advance_story_d)
		hud.story_close_requested.connect(close_story_d)


func set_era(era: String) -> void:
	_custom_era_override = true
	_on_era_changed(era)


func _on_era_changed(new_era: String) -> void:
	current_era = new_era
	_sync_triggers_era(new_era)
	close_story_d()


func _sync_triggers_era(era: String) -> void:
	if skipping_trigger != null:
		skipping_trigger.set_era(era)
	if fishing_trigger != null:
		fishing_trigger.set_era(era)
	if story_2008_trigger != null:
		story_2008_trigger.set_era(era)
	if story_2026_trigger != null:
		story_2026_trigger.set_era(era)


func start_stone_skipping() -> void:
	if fishing_game != null and fishing_game.is_active():
		fishing_game.cancel_fishing()
	close_story_d()
	if skipping_game != null:
		skipping_game.start_game()


func start_fishing() -> void:
	if skipping_game != null and skipping_game.is_active():
		skipping_game.end_game()
	close_story_d()
	if fishing_game != null:
		fishing_game.start_game()


## Story D 2008 阶段：桥西与玩伴小宇对话
func interact_story_2008() -> Dictionary:
	if skipping_game != null and skipping_game.is_active():
		skipping_game.end_game()
	if fishing_game != null and fishing_game.is_active():
		fishing_game.cancel_fishing()

	var stage: int = get_story_d_stage()
	var title: String = str(_story_cfg.get("title", "大河边的夏天"))
	var speaker: String = str(_story_cfg.get("speaker_2008", "玩伴小宇"))
	var body: String = str(_story_cfg.get("dialogue_2008_intro", "")) if stage <= 0 else str(_story_cfg.get("dialogue_2008_repeat", ""))
	var can_advance: bool = stage == 0
	_open_story_era = "2008"

	if hud != null:
		hud.show_story_card(title, speaker, "2008 夏", body, can_advance, is_marble_collected())
	story_d_card_opened.emit(stage, speaker, "2008")
	return {
		"title": title,
		"speaker": speaker,
		"era": "2008",
		"body": body,
		"stage": stage,
		"can_advance": can_advance,
	}


## Story D 2026 阶段：张塝大桥眺望台与钓鱼周大爷对话
func interact_story_2026() -> Dictionary:
	if skipping_game != null and skipping_game.is_active():
		skipping_game.end_game()
	if fishing_game != null and fishing_game.is_active():
		fishing_game.cancel_fishing()

	var stage: int = get_story_d_stage()
	var title: String = str(_story_cfg.get("title", "大河边的夏天"))
	var speaker: String = str(_story_cfg.get("speaker_2026", "钓鱼周大爷"))
	var marble: bool = is_marble_collected()
	var body: String = ""
	var can_advance: bool = false

	if stage <= 0:
		body = str(_story_cfg.get("dialogue_2026_locked", ""))
	elif stage == 1:
		body = str(_story_cfg.get("dialogue_2026_intro", ""))
		if marble:
			body += str(_story_cfg.get("dialogue_2026_marble_bonus", ""))
		can_advance = true
	else:
		body = str(_story_cfg.get("dialogue_2026_epilogue", ""))
		if marble:
			body += str(_story_cfg.get("dialogue_2026_marble_bonus", ""))

	_open_story_era = "2026"
	if hud != null:
		hud.show_story_card(title, speaker, "2026 暮", body, can_advance, marble)
	story_d_card_opened.emit(stage, speaker, "2026")
	return {
		"title": title,
		"speaker": speaker,
		"era": "2026",
		"body": body,
		"stage": stage,
		"can_advance": can_advance,
	}


## 推进 Story D 阶段（0 -> 1 在 2008，1 -> 2 并在 2026 标记完成）
func advance_story_d() -> int:
	var stage: int = get_story_d_stage()
	if _open_story_era == "2008" and stage == 0:
		_patch_stat("story_d_stage", 1)
		story_d_stage_changed.emit(1, false)
		if hud != null:
			hud.show_toast("已记住与小宇的约定：切到 2026 年去张塝大桥找周大爷。", 3.2)
		close_story_d()
		return 1
	if _open_story_era == "2026" and stage == 1:
		_patch_stat("story_d_stage", 2)
		_patch_stat("story_d_completed", true)
		story_d_stage_changed.emit(2, true)
		if hud != null:
			hud.show_toast("《大河边的夏天》已完成。", 3.2)
		close_story_d()
		return 2
	close_story_d()
	return stage


func close_story_d() -> void:
	_open_story_era = ""
	if hud != null:
		hud.hide_story_card()


func mark_marble_collected() -> void:
	var already: bool = is_marble_collected()
	_patch_stat("marble_collected", true)
	if not already:
		marble_collected_changed.emit(true)


func get_best_skips() -> int:
	return int(_get_stat("best_skips", 0))


func get_total_skips() -> int:
	return int(_get_stat("total_skips", 0))


func get_fish_caught() -> int:
	return int(_get_stat("fish_caught", 0))


func get_fish_dex() -> Array[String]:
	var out: Array[String] = []
	var raw: Variant = _get_stat("fish_dex", [])
	if raw is Array:
		for item in (raw as Array):
			var id_str: String = str(item)
			if not id_str.is_empty() and id_str not in out:
				out.append(id_str)
	return out


func get_story_d_stage() -> int:
	return int(_get_stat("story_d_stage", 0))


func is_marble_collected() -> bool:
	return bool(_get_stat("marble_collected", false))


func is_story_d_completed() -> bool:
	return bool(_get_stat("story_d_completed", false))


func get_module_snapshot() -> Dictionary:
	if GameState == null or not GameState.has_method("get_module"):
		return {}
	return GameState.get_module(MODULE_KEY)


func get_config() -> Dictionary:
	return _config.duplicate(true)


func _on_skipping_started() -> void:
	if hud != null:
		hud.show_skipping(get_best_skips(), get_total_skips())


func _on_skipping_ended() -> void:
	if hud != null:
		hud.hide_skipping()


func _on_skipping_charge_changed(power_01: float, charging: bool) -> void:
	if hud != null and skipping_game != null:
		hud.update_skipping_charge(
			power_01,
			charging,
			skipping_game.get_last_skips(),
			get_best_skips(),
			get_total_skips()
		)


func _on_stone_skipped(skip_count: int, best_skips: int, is_new_record: bool) -> void:
	if hud == null:
		return
	var msg: String = "打出了 %d 漂！" % skip_count
	if is_new_record and skip_count > 0:
		msg += " 新纪录（最佳 %d 漂）！" % best_skips
	elif skip_count <= 0:
		msg = "石头噗通沉下去了，再试试 74% 左右力度。"
	hud.show_toast(msg, 2.6)


func _on_fishing_started() -> void:
	if hud != null and fishing_game != null:
		var total_types: int = fishing_game.get_fish_table().size()
		hud.show_fishing(PlatformProfile.format_hint("按 空格 或点击按钮甩竿", "点击下方按钮甩竿"), get_fish_dex().size(), total_types, false, "甩竿")


func _on_fishing_ended() -> void:
	if hud != null:
		hud.hide_fishing()


func _on_fishing_state_changed(new_state: String) -> void:
	if hud == null or fishing_game == null:
		return
	var total_types: int = fishing_game.get_fish_table().size()
	var dex_count: int = get_fish_dex().size()
	if new_state == RiverFishingGame.STATE_WAITING:
		hud.update_fishing_state("浮漂随波轻晃，等鱼咬钩……", dex_count, total_types, false, "收线")
	elif new_state == RiverFishingGame.STATE_BITE:
		hud.update_fishing_state("咬钩了！快收竿！", dex_count, total_types, true, "提竿！")
	else:
		hud.update_fishing_state(PlatformProfile.format_hint("按 空格 或点击按钮甩竿", "点击下方按钮甩竿"), dex_count, total_types, false, "甩竿")


func _on_fishing_bite_started(_window_sec: float) -> void:
	if hud != null:
		hud.show_toast("浮漂沉下去了！快提竿！", 1.8)


func _on_fishing_bite_missed() -> void:
	if hud != null:
		hud.show_toast("晚了一拍，鱼把饵叼跑了……", 2.2)


func _on_fish_caught(entry: Dictionary, is_new_species: bool) -> void:
	var fish_name: String = str(entry.get("name", "河鱼"))
	var note: String = str(entry.get("note", ""))
	var is_marble: bool = bool(entry.get("is_marble", false)) or str(entry.get("id", "")) == "glass_marble_2008"
	if is_marble:
		marble_collected_changed.emit(true)
	if hud != null:
		var prefix: String = "【新图鉴】" if is_new_species else ""
		hud.show_toast("%s钓到：%s！%s" % [prefix, fish_name, note], 3.4)


func _on_hud_close_requested() -> void:
	if skipping_game != null and skipping_game.is_active():
		skipping_game.end_game()
	if fishing_game != null and fishing_game.is_active():
		fishing_game.cancel_fishing()


func _on_hud_skip_charge_requested() -> void:
	if skipping_game != null and skipping_game.is_active():
		skipping_game.begin_charge()


func _on_hud_skip_release_requested() -> void:
	if skipping_game != null and skipping_game.is_active():
		var p: float = skipping_game.get_current_power()
		if p <= 0.01:
			p = 0.74
		skipping_game.release_throw(p)


func _on_hud_fishing_action_requested() -> void:
	if fishing_game == null or not fishing_game.is_active():
		return
	if fishing_game.get_state() == RiverFishingGame.STATE_IDLE:
		fishing_game.cast_line()
	else:
		fishing_game.reel_in()


func _vec3_from_cfg(dict: Dictionary, key: String, fallback: Vector3) -> Vector3:
	var raw: Variant = dict.get(key, [])
	if raw is Array:
		var arr: Array = raw as Array
		if arr.size() >= 3:
			return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
	return fallback


func _get_stat(key: String, default_val: Variant) -> Variant:
	if GameState == null or not GameState.has_method("get_module_value"):
		return default_val
	return GameState.get_module_value(MODULE_KEY, key, default_val)


func _patch_stat(key: String, value: Variant) -> void:
	if GameState == null or not GameState.has_method("patch_module"):
		return
	GameState.patch_module(MODULE_KEY, key, value, true)
