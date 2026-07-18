## MemoryObject——可触发穿越的物件
##
## 玩家靠近并按 E 拾起后，触发穿越到另一时点 + 播放旁白。[br]
## 设计理由：物件既是穿越媒介，也是记忆载体，与怀旧主题深度绑定。[br]
## 三种 presence mode：[br]
##   - both_present（A）：2008 和 2026 都有可见物件[br]
##   - single_vanish（B）：只在一个时点有可见物件，另一时点用幽灵触发器[br]
##   - single_new（C）：2026 才出现，2008 用幽灵触发器
extends Area3D

## 物件 ID（从 objects.json 加载）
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

## 触发信号——玩家拾起物件时发射
signal triggered(object_id: String, from_era: String)

## 是否已加载配置
var _configured: bool = false


func _ready() -> void:
	# TODO: 阶段 3 从 objects.json 加载配置
	# 当前先用 @export 配置
	_configured = true


## 玩家拾起物件时调用
## 触发穿越 + 旁白 + 记录到 GameState
func on_pickup() -> void:
	if EraController.is_transitioning:
		GameLogger.warning("穿越进行中，忽略拾起")
		return
	if EraController.is_object_in_cooldown(object_id):
		GameLogger.debug("物件 %s 冷却期内" % object_id)
		return

	var from_era := EraController.current_era
	var to_era := "2026" if from_era == "2008" else "2008"

	GameLogger.info("拾起物件: %s（从 %s 穿越到 %s）" % [object_id, from_era, to_era])
	triggered.emit(object_id, from_era)

	# 记录到 GameState
	GameState.mark_object_triggered(object_id)

	# 触发穿越
	EraController.travel_to(to_era, object_id)

	# 播放旁白
	var narration_id: String = narration_on_trigger.get(to_era, "")
	if not narration_id.is_empty():
		# 穿越过渡结束后播放旁白
		await EraController.transition_ended
		NarrationSystem.play(narration_id)


## 根据当前时点更新可见性
## [param era] 当前时点
func update_visibility_for_era(era: String) -> void:
	if presence_mode == "both_present":
		visible = true
	elif presence_mode == "single_vanish" or presence_mode == "single_new":
		visible = era in visible_in_eras
	GameLogger.debug("物件 %s 在时点 %s 可见性: %s" % [object_id, era, str(visible)])
