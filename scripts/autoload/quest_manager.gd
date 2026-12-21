## 任务与故事线状态机 autoload 单例
##
## 从 data/quests.json 加载多线故事任务，管理 LOCKED / AVAILABLE / ACTIVE / COMPLETED 状态、
## 跨年代条件推进与 HUD 追踪目标查询。
extends Node

const STATUS_LOCKED := "LOCKED"
const STATUS_AVAILABLE := "AVAILABLE"
const STATUS_ACTIVE := "ACTIVE"
const STATUS_COMPLETED := "COMPLETED"

signal quest_updated(quest_id: String)
signal tracked_quest_changed(quest_id: String)
signal quest_completed(quest_id: String)

var _quests_catalog: Dictionary = {}
var _quest_order: Array[String] = []


func _ready() -> void:
	reload_quests()
	if EraController != null:
		EraController.era_changed.connect(_on_era_changed)
	if GameState != null:
		GameState.state_changed.connect(_on_game_state_changed)


func reload_quests() -> void:
	_quests_catalog.clear()
	_quest_order.clear()
	var path := "res://data/quests.json"
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		GameLogger.warning("quests.json 不存在，任务目录为空")
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK or not (json.data is Dictionary):
		GameLogger.error("quests.json 解析失败: " + json.get_error_message())
		return
	var arr: Array = (json.data as Dictionary).get("quests", [])
	for q in arr:
		if q is Dictionary:
			var qid := str((q as Dictionary).get("id", ""))
			if not qid.is_empty():
				_quests_catalog[qid] = q
				_quest_order.append(qid)
	sync_from_game_state()
	GameLogger.info("quests.json 加载完成，共 %d 条任务线" % _quest_order.size())


func _raw_status(quest_id: String) -> String:
	var entry: Dictionary = GameState.quest_states.get(quest_id, {})
	return str(entry.get("status", STATUS_LOCKED))


## 将 GameState.quest_states 与目录对齐（仅补全尚未初始化的任务，不覆盖已保存进度）
func sync_from_game_state() -> void:
	if GameState == null:
		return
	for qid in _quest_order:
		if not GameState.quest_states.has(qid):
			var def: Dictionary = _quests_catalog.get(qid, {})
			GameState.quest_states[qid] = {
				"status": str(def.get("initial_status", STATUS_AVAILABLE)),
				"step_index": 0,
			}
	if GameState.active_quest_id.is_empty() or _raw_status(GameState.active_quest_id) != STATUS_ACTIVE:
		var first_active := ""
		for qid in _quest_order:
			if _raw_status(qid) == STATUS_ACTIVE:
				first_active = qid
				break
		if first_active.is_empty():
			for qid in _quest_order:
				if _raw_status(qid) == STATUS_AVAILABLE:
					first_active = qid
					break
		GameState.active_quest_id = first_active


func get_quest_def(quest_id: String) -> Dictionary:
	return _quests_catalog.get(quest_id, {})


func get_all_quest_ids() -> Array[String]:
	return _quest_order.duplicate()


func get_quest_status(quest_id: String) -> String:
	sync_from_game_state()
	var entry: Dictionary = GameState.quest_states.get(quest_id, {})
	return str(entry.get("status", STATUS_LOCKED))


func get_quest_step_index(quest_id: String) -> int:
	sync_from_game_state()
	var entry: Dictionary = GameState.quest_states.get(quest_id, {})
	return int(entry.get("step_index", 0))


func get_current_step(quest_id: String) -> Dictionary:
	var def := get_quest_def(quest_id)
	var steps: Array = def.get("steps", [])
	var idx := get_quest_step_index(quest_id)
	if idx >= 0 and idx < steps.size():
		return steps[idx]
	return {}


func unlock_quest(quest_id: String) -> bool:
	if not _quests_catalog.has(quest_id) or GameState.is_combat_session:
		return false
	if get_quest_status(quest_id) != STATUS_LOCKED:
		return false
	GameState.quest_states[quest_id] = {"status": STATUS_AVAILABLE, "step_index": 0}
	GameState.save_game()
	quest_updated.emit(quest_id)
	return true


func start_quest(quest_id: String) -> bool:
	if not _quests_catalog.has(quest_id) or GameState.is_combat_session:
		return false
	var st := get_quest_status(quest_id)
	if st == STATUS_ACTIVE or st == STATUS_COMPLETED:
		return false
	GameState.quest_states[quest_id] = {"status": STATUS_ACTIVE, "step_index": 0}
	set_tracked_quest(quest_id)
	GameState.save_game()
	quest_updated.emit(quest_id)
	GameLogger.info("接取故事线任务: %s" % quest_id)
	return true


func advance_quest(quest_id: String, to_step: int = -1) -> bool:
	if not _quests_catalog.has(quest_id) or GameState.is_combat_session:
		return false
	var st := get_quest_status(quest_id)
	if st == STATUS_LOCKED:
		return false
	if st == STATUS_AVAILABLE:
		start_quest(quest_id)
		if to_step <= 0:
			return true

	var def := get_quest_def(quest_id)
	var steps: Array = def.get("steps", [])
	var cur_idx := get_quest_step_index(quest_id)
	var next_idx := to_step if to_step >= 0 else (cur_idx + 1)

	if next_idx >= steps.size():
		return complete_quest(quest_id)

	GameState.quest_states[quest_id] = {"status": STATUS_ACTIVE, "step_index": next_idx}
	if GameState.active_quest_id.is_empty():
		set_tracked_quest(quest_id)
	GameState.save_game()
	quest_updated.emit(quest_id)
	GameLogger.info("推进任务 %s -> step %d" % [quest_id, next_idx])
	return true


func complete_quest(quest_id: String) -> bool:
	if not _quests_catalog.has(quest_id) or GameState.is_combat_session:
		return false
	if get_quest_status(quest_id) == STATUS_COMPLETED:
		return false
	var def := get_quest_def(quest_id)
	var steps: Array = def.get("steps", [])
	GameState.quest_states[quest_id] = {"status": STATUS_COMPLETED, "step_index": steps.size()}

	var reward_item := str(def.get("reward_item", ""))
	if not reward_item.is_empty():
		GameState.collect_item(reward_item, EraController.current_era)

	if GameState.active_quest_id == quest_id:
		GameState.active_quest_id = ""
		for qid in _quest_order:
			if get_quest_status(qid) == STATUS_ACTIVE:
				GameState.active_quest_id = qid
				break
		tracked_quest_changed.emit(GameState.active_quest_id)

	GameState.save_game()
	quest_updated.emit(quest_id)
	quest_completed.emit(quest_id)
	GameLogger.info("完成故事线任务: %s" % quest_id)
	return true


func set_tracked_quest(quest_id: String) -> void:
	if GameState.is_combat_session:
		return
	if GameState.active_quest_id == quest_id:
		return
	GameState.active_quest_id = quest_id
	tracked_quest_changed.emit(quest_id)


func get_tracked_quest_id() -> String:
	sync_from_game_state()
	return GameState.active_quest_id


## 获取当前追踪目标详情，供 HUD 任务栏与方向罗盘使用
func get_tracked_objective() -> Dictionary:
	var qid := get_tracked_quest_id()
	if qid.is_empty():
		return {}
	var def := get_quest_def(qid)
	if def.is_empty():
		return {}
	var st := get_quest_status(qid)
	if st == STATUS_COMPLETED:
		return {}
	if st == STATUS_AVAILABLE:
		var giver_pos: Dictionary = def.get("giver_pos", {})
		return {
			"quest_id": qid,
			"title": str(def.get("title", qid)),
			"status": st,
			"summary": str(def.get("available_hint", def.get("description", ""))),
			"required_era": str(def.get("giver_era", "")),
			"target_landmark": str(def.get("giver_landmark", "")),
			"target_pos": giver_pos,
			"step_index": -1,
			"total_steps": (def.get("steps", []) as Array).size(),
		}
	var step := get_current_step(qid)
	if step.is_empty():
		return {}
	return {
		"quest_id": qid,
		"title": str(def.get("title", qid)),
		"status": st,
		"summary": str(step.get("summary", "")),
		"required_era": str(step.get("required_era", "")),
		"target_landmark": str(step.get("target_landmark", "")),
		"target_pos": step.get("target_pos", {}),
		"step_index": get_quest_step_index(qid),
		"total_steps": (def.get("steps", []) as Array).size(),
	}


## 查询指定 NPC 在当前年代头顶应显示的任务标记（"!" 可接 / "?" 可交 / "" 无）
func get_npc_marker(npc_id: String, current_era: String) -> String:
	sync_from_game_state()
	for qid in _quest_order:
		var st := get_quest_status(qid)
		var def := get_quest_def(qid)
		if st == STATUS_ACTIVE:
			var step := get_current_step(qid)
			if str(step.get("turnin_npc", "")) == npc_id:
				var req_era := str(step.get("required_era", ""))
				if req_era.is_empty() or req_era == current_era:
					return "?"
	for qid in _quest_order:
		var st := get_quest_status(qid)
		var def := get_quest_def(qid)
		if st == STATUS_AVAILABLE and str(def.get("giver_npc", "")) == npc_id:
			var giver_era := str(def.get("giver_era", ""))
			if giver_era.is_empty() or giver_era == current_era:
				return "!"
	return ""


## 当玩家满足某些自动条件（如进入指定年代/收集到任务物品）时尝试推进步骤
func evaluate_auto_steps() -> void:
	if GameState == null or GameState.is_combat_session:
		return
	for qid in _quest_order:
		if get_quest_status(qid) != STATUS_ACTIVE:
			continue
		var step := get_current_step(qid)
		if step.is_empty():
			continue
		var req_era := str(step.get("required_era", ""))
		if not req_era.is_empty() and EraController.current_era != req_era:
			continue
		var trig_type := str(step.get("auto_trigger_type", ""))
		var trig_val := str(step.get("auto_trigger_value", ""))
		if trig_type == "era_reach":
			advance_quest(qid)
		elif trig_type == "has_item" and not trig_val.is_empty() and GameState.has_backpack_item(trig_val):
			advance_quest(qid)
		elif trig_type == "npc_flag" and not trig_val.is_empty() and bool(GameState.get_npc_flag(trig_val, false)):
			advance_quest(qid)


func _on_era_changed(_new_era: String) -> void:
	evaluate_auto_steps()
	for qid in _quest_order:
		quest_updated.emit(qid)


func _on_game_state_changed() -> void:
	evaluate_auto_steps()
