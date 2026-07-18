## 结局管理器
##
## 监听 GameState.ending_condition_met 信号，播放结局旁白 + 结局主题音乐。[br]
## 设计理由：MVP 只做单一结局（所有 10 物件触发 + 回到田六村）。[br]
## 结局旁白播放完成后玩家可继续自由探索或回到主菜单。
extends Node

## 结局旁白 ID
const ENDING_NARRATION_ID := "ending_tianliu"

## 是否已播放结局
var _ending_played: bool = false


func _ready() -> void:
	GameState.ending_condition_met.connect(_on_ending_condition_met)


## 结局条件满足回调
func _on_ending_condition_met() -> void:
	if _ending_played:
		return
	_ending_played = true
	GameLogger.info("结局触发，开始播放结局旁白")
	_play_ending_async()


## 异步播放结局
func _play_ending_async() -> void:
	# 等待当前可能的穿越/旁白完成
	await get_tree().create_timer(1.0).timeout

	# 播放结局旁白
	NarrationSystem.play(ENDING_NARRATION_ID)

	# 等待旁白播放完成
	await NarrationSystem.playback_ended

	# 自动存档
	GameState.save_game()
	GameLogger.info("结局旁白播放完成，显示结局画面")

	# 实例化结局画面
	_show_ending_screen()


## 显示结局画面
func _show_ending_screen() -> void:
	var ending_scene := load("res://scenes/ui/ending_screen.tscn") as PackedScene
	if ending_scene == null:
		GameLogger.error("结局画面场景加载失败")
		return
	var ending_instance := ending_scene.instantiate()
	get_tree().current_scene.add_child(ending_instance)
