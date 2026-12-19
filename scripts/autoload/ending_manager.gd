## 结局管理器
extends Node

const ENDING_NARRATION_ID := "ending_tianliu"
var _ending_played: bool = false


func _ready() -> void:
	GameState.ending_condition_met.connect(_on_ending_condition_met)


func reset_ending_state() -> void:
	_ending_played = false


func _on_ending_condition_met() -> void:
	if _ending_played:
		return
	_ending_played = true
	GameLogger.info("结局触发，开始播放结局旁白")
	_play_ending_async()


func _play_ending_async() -> void:
	# 等待正在进行的穿越或旁白结束
	while EraController.is_transitioning or NarrationSystem.is_playing:
		await get_tree().create_timer(0.25).timeout

	await get_tree().create_timer(0.8).timeout
	NarrationSystem.play(ENDING_NARRATION_ID)
	await NarrationSystem.playback_ended

	GameState.save_game()
	GameLogger.info("结局旁白播放完成，显示结局画面")
	_show_ending_screen()


func _show_ending_screen() -> void:
	var ending_scene := load("res://scenes/ui/ending_screen.tscn") as PackedScene
	if ending_scene == null:
		GameLogger.error("结局画面场景加载失败")
		return
	var cur := get_tree().current_scene
	if cur == null:
		return
	var layer := CanvasLayer.new()
	layer.name = "EndingLayer"
	layer.layer = 40
	var ending_instance := ending_scene.instantiate()
	layer.add_child(ending_instance)
	cur.add_child(layer)
