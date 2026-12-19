## MemoryObject——可触发穿越的物件
##
## 玩家靠近并按 E 拾起后，触发穿越到另一时点 + 播放旁白。[br]
## 设计理由：物件既是穿越媒介，也是记忆载体，与怀旧主题深度绑定。[br]
## [br]
## 三种 presence mode：[br]
##   - both_present（A）：2008 和 2026 都有可见物件[br]
##   - single_vanish（B）：只在一个时点有可见物件，另一时点用幽灵触发器[br]
##   - single_new（C）：2026 才出现，2008 用幽灵触发器[br]
## [br]
## 幽灵触发器：B/C 模式下缺失物件的时点，放不可见 Area3D，[br]
## 玩家进入范围时显示"曾经这里有 [物件名]……（按 E 回忆）"，[br]
## 触发后穿越回有可见物件的时点。
extends Area3D

## 物件 ID（从 objects.json 加载或 @export 设置）
@export var object_id: String = ""

## 物件显示名称
@export var object_name: String = ""

## presence mode：both_present / single_vanish / single_new
@export var presence_mode: String = "both_present"

## 可见时点列表（如 ["2008"] 或 ["2008", "2026"]）
@export var visible_in_eras: Array[String] = ["2008", "2026"]

## 幽灵触发器提示文本（B/C 模式另一时点用）
@export var ghost_text: String = ""

## 交互范围（米）
@export var interaction_range: float = 2.5

## 触发穿越时播放的旁白 ID 映射（按时点）
@export var narration_on_trigger: Dictionary = {}

## 是否为幽灵触发器（B/C 模式缺失时点的不可见触发器）
@export var is_ghost: bool = false

## 触发信号——玩家拾起物件时发射
signal triggered(object_id: String, from_era: String)

## 物件配置数据（从 objects.json 加载的完整条目）
var _config: Dictionary = {}

## 是否已加载配置
var _configured: bool = false


func _ready() -> void:
	# 如果未设置 object_id，尝试从 objects.json 加载
	if object_id.is_empty():
		GameLogger.warning("MemoryObject 未设置 object_id: " + name)
		return

	# 从 objects.json 加载配置（如果未通过 @export 手动配置）
	if not _configured:
		_load_config_from_json()

	# 根据当前时点更新可见性
	update_visibility_for_era(EraController.current_era)

	# 监听时点切换信号
	EraController.era_changed.connect(_on_era_changed)

	# 设置碰撞层：MemoryObject 用独立物理层（第 2 层，bit 1）
	# RayCast 的 collision_mask 设为 2 可只检测 MemoryObject
	collision_layer = 2
	collision_mask = 0


## 从 objects.json 加载配置
## 设计理由：数据驱动内容，修改物件配置不需要改代码
func _load_config_from_json() -> void:
	var path := "res://data/objects.json"
	if not ResourceLoader.exists(path):
		GameLogger.error("objects.json 不存在: " + path)
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		GameLogger.error("无法打开 objects.json")
		return
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		GameLogger.error("objects.json 解析失败: " + json.get_error_message())
		return

	var data: Dictionary = json.data
	var objects: Array = data.get("objects", [])
	for obj in objects:
		if obj.get("id", "") == object_id:
			_config = obj
			object_name = obj.get("name", object_name)
			presence_mode = obj.get("presence_mode", presence_mode)
			var eras: Array = obj.get("visible_in_eras", [])
			visible_in_eras.clear()
			for era in eras:
				visible_in_eras.append(era)
			ghost_text = obj.get("ghost_text", ghost_text)
			interaction_range = float(obj.get("interaction_range", interaction_range))
			narration_on_trigger = obj.get("narration_on_trigger", {})
			_configured = true
			GameLogger.debug("物件 %s 配置已从 objects.json 加载" % object_id)
			return

	GameLogger.error("objects.json 中未找到物件 ID: " + object_id)


## 玩家拾起物件时调用
## 触发穿越 + 旁白 + 记录到 GameState
func on_pickup() -> void:
	if EraController.is_transitioning:
		GameLogger.warning("穿越进行中，忽略拾起")
		return
	if EraController.is_object_in_cooldown(object_id):
		GameLogger.debug("物件 %s 冷却期内" % object_id)
		return
	if NarrationSystem.is_playing:
		GameLogger.debug("旁白播放中，忽略拾起")
		return

	var from_era := EraController.current_era
	var to_era := "2026" if from_era == "2008" else "2008"

	GameLogger.info("拾起物件: %s（从 %s 穿越到 %s）" % [object_id, from_era, to_era])
	AudioBus.play_sfx("pickup", -2.0)
	triggered.emit(object_id, from_era)

	# 记录到 GameState
	GameState.mark_object_triggered(object_id)

	# 触发穿越
	EraController.travel_to(to_era, object_id)

	# 播放旁白（穿越过渡结束后）
	var narration_id: String = narration_on_trigger.get(to_era, "")
	if not narration_id.is_empty():
		await EraController.transition_ended
		NarrationSystem.play(narration_id)
	else:
		GameLogger.warning("物件 %s 在时点 %s 无旁白 ID" % [object_id, to_era])


## 幽灵触发器回调——玩家在缺失物件时点按 E 回忆
## 触发穿越回有可见物件的时点
func on_ghost_trigger() -> void:
	if EraController.is_transitioning:
		return
	if EraController.is_object_in_cooldown(object_id):
		return

	# 找到有可见物件的时点
	var target_era := "2008"
	if "2008" in visible_in_eras:
		target_era = "2008"
	elif "2026" in visible_in_eras:
		target_era = "2026"

	GameLogger.info("幽灵触发器: %s（穿越回 %s 回忆）" % [object_id, target_era])
	AudioBus.play_sfx("pickup", -3.0, 0.92)
	triggered.emit(object_id, EraController.current_era)

	# 记录到 GameState（幽灵触发也算触发）
	GameState.mark_object_triggered(object_id)

	# 触发穿越
	EraController.travel_to(target_era, object_id)

	# 播放旁白
	var narration_id: String = narration_on_trigger.get(target_era, "")
	if not narration_id.is_empty():
		await EraController.transition_ended
		NarrationSystem.play(narration_id)


## 根据当前时点更新可见性
## [param era] 当前时点
func update_visibility_for_era(era: String) -> void:
	if is_ghost:
		# 幽灵触发器：在缺失物件的时点激活
		visible = era not in visible_in_eras
		# 幽灵触发器不可见但可交互（Area3D 仍生效）
		# 用 process_mode 控制是否处理输入
		process_mode = Node.PROCESS_MODE_INHERIT if visible else Node.PROCESS_MODE_DISABLED
		# 实际渲染不可见，但 Area3D 仍检测
		visible = false
		if era not in visible_in_eras:
			# 激活 Area3D 碰撞
			monitorable = true
			monitoring = true
		else:
			monitorable = false
			monitoring = false
	elif presence_mode == "both_present":
		visible = true
		monitorable = true
		monitoring = true
	elif presence_mode == "single_vanish" or presence_mode == "single_new":
		visible = era in visible_in_eras
		monitorable = visible
		monitoring = visible
	GameLogger.debug("物件 %s 在时点 %s 可见性: %s" % [object_id, era, str(visible)])


## 时点切换信号回调
## [param new_era] 新时点
func _on_era_changed(new_era: String) -> void:
	update_visibility_for_era(new_era)


## 获取幽灵触发器提示文本
## [return] 提示文本
func get_ghost_text() -> String:
	return ghost_text


## 是否为幽灵触发器且当前激活
## [return] 是否为激活的幽灵触发器
func is_active_ghost() -> bool:
	return is_ghost and EraController.current_era not in visible_in_eras
