## 旁白系统 autoload 单例
##
## 从 data/narration.json 加载旁白条目，播放字幕。[br]
## MVP 阶段只用文字字幕，无配音音频。[br]
## 设计理由：数据驱动内容，修改文案不需要改代码。
extends Node

## 旁白数据（按 ID 索引）
var _narrations: Dictionary = {}

## 是否正在播放旁白
var is_playing: bool = false

## 旁白播放开始信号（玩家输入应锁定）
signal playback_started()

## 旁白播放结束信号（玩家输入应解锁）
signal playback_ended()


func _ready() -> void:
	_load_narration_data()


## 加载 narration.json 数据
func _load_narration_data() -> void:
	var path := "res://data/narration.json"
	if not ResourceLoader.exists(path):
		GameLogger.error("narration.json 不存在: " + path)
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		GameLogger.error("无法打开 narration.json")
		return
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		GameLogger.error("narration.json 解析失败: " + json.get_error_message())
		return
	var data: Dictionary = json.data
	var narrations: Array = data.get("narrations", [])
	for narration in narrations:
		var nid: String = narration.get("id", "")
		if not nid.is_empty():
			_narrations[nid] = narration
	GameLogger.info("narration.json 加载完成，共 %d 条旁白" % _narrations.size())


## 按 ID 查询旁白条目
## [param narration_id] 旁白 ID
## [return] 旁白条目字典（不存在则返回空字典）
func get_narration(narration_id: String) -> Dictionary:
	return _narrations.get(narration_id, {})


## 播放指定 ID 的旁白
## [param narration_id] 旁白 ID
func play(narration_id: String) -> void:
	var narration := get_narration(narration_id)
	if narration.is_empty():
		GameLogger.error("旁白 ID 不存在: " + narration_id)
		# TODO: 阶段 3 显示"[旁白数据缺失: id]"字幕
		return

	is_playing = true
	playback_started.emit()

	var text: String = narration.get("text", "")
	var subtitle_duration: float = float(narration.get("subtitle_duration", 4.0))
	var pause_after: float = float(narration.get("pause_after", 1.0))

	GameLogger.info("播放旁白: %s（占位实现，待阶段 3 完善字幕 UI）" % narration_id)
	print("[旁白] ", text)

	# TODO: 阶段 3 实现——字幕淡入(0.3s) → 显示 subtitle_duration 秒 →
	# 保持 pause_after 秒 → 字幕淡出(0.5s)
	# 当前用 await 模拟时长
	await _play_subtitle_async(text, subtitle_duration, pause_after)

	is_playing = false
	playback_ended.emit()


## 异步播放字幕（占位实现）
## [param text] 字幕文本
## [param duration] 显示时长
## [param pause_after] 显示后暂停时长
func _play_subtitle_async(_text: String, duration: float, pause_after: float) -> void:
	# TODO: 阶段 3 替换为真实 UI 字幕淡入淡出
	await get_tree().create_timer(duration + pause_after).timeout
