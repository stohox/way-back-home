## 场景出口触发器——玩家靠近并按 E 切换到另一地点
##
## 复用玩家现有的 InteractionRayCast（collision_mask=2）交互链路：
## 节点放在第 2 物理层，提供 on_pickup() 与 get_interaction_prompt()。
extends Area3D

## 目标场景 ID（对应 data/scenes.json 中的 id）
@export var target_scene_id: String = ""

## 目标场景中的命名出生点 ID（可选，留空使用目标场景默认 entry_point）
@export var target_spawn_id: String = ""

## HUD 交互提示文本
@export var prompt_text: String = "按 E 前往下一站"


func _ready() -> void:
	collision_layer = 2
	collision_mask = 0
	if target_scene_id.is_empty():
		GameLogger.warning("场景出口未设置 target_scene_id: " + name)


## 供 player.gd 的交互提示钩子调用
func get_interaction_prompt() -> String:
	return prompt_text


## 供 player.gd 的 E 键交互调用
func on_pickup() -> void:
	if target_scene_id.is_empty():
		return
	GameLogger.info("场景出口触发: %s -> %s (spawn=%s)" % [name, target_scene_id, target_spawn_id])
	SceneManager.load_scene(target_scene_id, target_spawn_id)
