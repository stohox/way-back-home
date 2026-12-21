## 分支对话管理器 autoload 单例
##
## 从 data/dialogues.json 加载 NPC 对话树，处理年代/任务/标记条件分支、
## 玩家选项选择、副作用执行及缺失 ID 安全兜底。
extends Node

signal dialogue_started(npc_id: String, dialogue_id: String)
signal node_changed(node_data: Dictionary)
signal dialogue_ended(npc_id: String, dialogue_id: String)

var is_active: bool = false
var current_dialogue_id: String = ""
var current_npc_id: String = ""
var current_node_id: String = ""

var _dialogues: Dictionary = {}
var _active_dialogue_data: Dictionary = {}
var _pending_era_travel: String = ""
var _stall_handler: Callable = Callable()


func _ready() -> void:
	reload_dialogues()


func reload_dialogues() -> void:
	_dialogues.clear()
	var path := "res://data/dialogues.json"
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		GameLogger.warning("dialogues.json 不存在，对话表为空")
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK or not (json.data is Dictionary):
		GameLogger.error("dialogues.json 解析失败: " + json.get_error_message())
		return
	var raw: Variant = (json.data as Dictionary).get("dialogues", {})
	if raw is Dictionary:
		_dialogues = raw as Dictionary
	GameLogger.info("dialogues.json 加载完成，共 %d 段对话" % _dialogues.size())


func register_stall_handler(cb: Callable) -> void:
	_stall_handler = cb


func start_dialogue(dialogue_id: String, npc_id: String = "", speaker_fallback: String = "镇民") -> bool:
	if is_active:
		return false
	if EraController != null and EraController.is_transitioning:
		return false

	_pending_era_travel = ""
	if not _dialogues.has(dialogue_id):
		GameLogger.error("对话 ID 不存在，启用兜底对话: " + dialogue_id)
		_start_fallback_dialogue(dialogue_id, npc_id, speaker_fallback)
		return true

	_active_dialogue_data = (_dialogues[dialogue_id] as Dictionary).duplicate(true)
	current_dialogue_id = dialogue_id
	current_npc_id = npc_id if not npc_id.is_empty() else str(_active_dialogue_data.get("npc_id", ""))
	is_active = true

	var start_node := _resolve_entry_node(_active_dialogue_data)
	dialogue_started.emit(current_npc_id, current_dialogue_id)
	_enter_node(start_node)
	return true


func _start_fallback_dialogue(dialogue_id: String, npc_id: String, speaker_fallback: String) -> void:
	_active_dialogue_data = {
		"npc_id": npc_id,
		"nodes": {
			"fallback": {
				"speaker": speaker_fallback,
				"text": "（对方朝你笑了笑，街上人声嘈杂，没听清你刚才的话。）",
				"choices": [
					{"label": "点点头离开", "next": "end"}
				]
			}
		}
	}
	current_dialogue_id = dialogue_id
	current_npc_id = npc_id
	is_active = true
	dialogue_started.emit(current_npc_id, current_dialogue_id)
	_enter_node("fallback")


func get_current_node() -> Dictionary:
	var nodes: Dictionary = _active_dialogue_data.get("nodes", {})
	return nodes.get(current_node_id, {})


func select_choice(choice_index: int) -> void:
	if not is_active:
		return
	var node := get_current_node()
	var choices := _get_visible_choices(node)
	if choice_index < 0 or choice_index >= choices.size():
		end_dialogue()
		return

	var choice: Dictionary = choices[choice_index]
	var actions: Array = choice.get("actions", [])
	for act in actions:
		if act is Dictionary:
			_execute_action(act as Dictionary)

	var next_id := str(choice.get("next", "end"))
	if next_id.is_empty() or next_id == "end":
		end_dialogue()
	else:
		_enter_node(next_id)


func advance_linear() -> void:
	if not is_active:
		return
	var node := get_current_node()
	var choices := _get_visible_choices(node)
	if choices.size() <= 1:
		select_choice(0)


func end_dialogue() -> void:
	if not is_active:
		return
	var ended_npc := current_npc_id
	var ended_dlg := current_dialogue_id
	is_active = false
	current_dialogue_id = ""
	current_npc_id = ""
	current_node_id = ""
	_active_dialogue_data = {}
	dialogue_ended.emit(ended_npc, ended_dlg)

	if not _pending_era_travel.is_empty() and EraController != null:
		var era_target := _pending_era_travel
		_pending_era_travel = ""
		EraController.travel_to(era_target)


func _enter_node(node_id: String) -> void:
	var nodes: Dictionary = _active_dialogue_data.get("nodes", {})
	if not nodes.has(node_id):
		GameLogger.error("对话节点不存在: %s -> %s" % [current_dialogue_id, node_id])
		end_dialogue()
		return

	current_node_id = node_id
	var raw_node: Dictionary = nodes[node_id]
	var enter_actions: Array = raw_node.get("on_enter", [])
	for act in enter_actions:
		if act is Dictionary:
			_execute_action(act as Dictionary)

	var payload := {
		"node_id": node_id,
		"speaker": str(raw_node.get("speaker", "")),
		"text": str(raw_node.get("text", "")),
		"choices": _get_visible_choices(raw_node),
	}
	node_changed.emit(payload)


func _resolve_entry_node(dlg_data: Dictionary) -> String:
	var rules: Array = dlg_data.get("entry_rules", [])
	for rule in rules:
		if rule is Dictionary:
			var cond: Variant = (rule as Dictionary).get("if", {})
			if cond is Dictionary and evaluate_conditions(cond as Dictionary):
				var target := str((rule as Dictionary).get("node", ""))
				if not target.is_empty():
					return target
	return str(dlg_data.get("start_node", "intro"))


func _get_visible_choices(node_data: Dictionary) -> Array:
	var result: Array = []
	var raw_choices: Array = node_data.get("choices", [])
	for ch in raw_choices:
		if ch is Dictionary:
			var cond: Variant = (ch as Dictionary).get("if", {})
			if cond is Dictionary and not (cond as Dictionary).is_empty():
				if not evaluate_conditions(cond as Dictionary):
					continue
			result.append(ch)
	if result.is_empty():
		result.append({"label": "继续", "next": str(node_data.get("next", "end"))})
	return result


## 条件求值（支持 era / quest_status / quest_step / flag / has_item）
func evaluate_conditions(cond: Dictionary) -> bool:
	if cond.has("era"):
		var cur_era := EraController.current_era if EraController != null else GameState.current_era
		if cur_era != str(cond["era"]):
			return false

	if cond.has("quest_status") and QuestManager != null:
		var spec := str(cond["quest_status"])
		var parts := spec.split(":")
		if parts.size() == 2:
			if QuestManager.get_quest_status(parts[0]) != parts[1]:
				return false

	if cond.has("quest_step") and QuestManager != null:
		var spec := str(cond["quest_step"])
		var parts := spec.split(":")
		if parts.size() == 2:
			if QuestManager.get_quest_status(parts[0]) != QuestManager.STATUS_ACTIVE:
				return false
			if QuestManager.get_quest_step_index(parts[0]) != int(parts[1]):
				return false

	if cond.has("flag") and GameState != null:
		var fspec := str(cond["flag"])
		if fspec.begins_with("!"):
			var key := fspec.substr(1)
			if bool(GameState.get_npc_flag(key, false)):
				return false
		else:
			if not bool(GameState.get_npc_flag(fspec, false)):
				return false

	if cond.has("has_item") and GameState != null:
		var item_spec := str(cond["has_item"])
		if item_spec.begins_with("!"):
			if GameState.has_backpack_item(item_spec.substr(1)):
				return false
		else:
			if not GameState.has_backpack_item(item_spec):
				return false

	return true


func _execute_action(act: Dictionary) -> void:
	var typ := str(act.get("type", ""))
	match typ:
		"start_quest":
			if QuestManager != null:
				QuestManager.start_quest(str(act.get("quest_id", "")))
		"advance_quest":
			if QuestManager != null:
				QuestManager.advance_quest(str(act.get("quest_id", "")), int(act.get("to_step", -1)))
		"complete_quest":
			if QuestManager != null:
				QuestManager.complete_quest(str(act.get("quest_id", "")))
		"give_item":
			if GameState != null:
				var era := EraController.current_era if EraController != null else "2008"
				GameState.collect_item(str(act.get("item_id", "")), era)
		"set_flag":
			if GameState != null:
				GameState.set_npc_flag(str(act.get("flag", "")), act.get("value", true))
		"trigger_stall":
			var stall_id := str(act.get("stall_id", ""))
			_dispatch_stall_trigger(stall_id, str(act.get("dish", "")))
		"travel_era":
			_pending_era_travel = str(act.get("era", ""))
		"unlock_landmark":
			if GameState != null:
				GameState.unlock_landmark(str(act.get("landmark_id", "")))
		_:
			GameLogger.warning("未知对话动作类型: " + typ)


func _dispatch_stall_trigger(stall_id: String, dish: String) -> void:
	if _stall_handler.is_valid():
		_stall_handler.call(stall_id, dish)
		return
	var tree := get_tree()
	if tree == null:
		return
	for node in tree.get_nodes_in_group("nightmarket_stalls"):
		if node.get("stall_id") == stall_id and node.has_method("serve_order"):
			node.call("serve_order", dish)
			return
