## 旁白系统 autoload 单例
##
## 从 data/narration.json 加载旁白条目，播放字幕。[br]
## MVP 阶段只用文字字幕，无配音音频。[br]
## 设计理由：数据驱动内容，修改文案不需要改代码。[br]
## [br]
## 播放流程：[br]
##   1. 从 JSON 加载条目[br]
##   2. 字幕从底部淡入(0.3s)[br]
##   3. 按 subtitle_duration 显示[br]
##   4. 保持 pause_after 秒[br]
##   5. 字幕淡出(0.5s)[br]
##   6. 玩家恢复控制
extends Node

## 旁白数据（按 ID 索引）
var _narrations: Dictionary = {}

## 是否正在播放旁白
var is_playing: bool = false

## HUD 引用（用于显示字幕，由 SceneBase 在 _ready 时注册）
var _hud: Node = null

## 旁白播放开始信号（玩家输入应锁定）
signal playback_started()

## 旁白播放结束信号（玩家输入应解锁）
signal playback_ended()


func _ready() -> void:
	_load_narration_data()


## 注册 HUD 引用（由 SceneBase._ready 调用）
## [param hud] HUD 节点
func register_hud(hud: Node) -> void:
	_hud = hud
	GameLogger.debug("HUD 已注册到 NarrationSystem")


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
		# 显示缺失提示字幕
		if _hud != null and _hud.has_method("show_subtitle"):
			_hud.call("show_subtitle", "[旁白数据缺失: %s]" % narration_id)
			await get_tree().create_timer(3.0).timeout
			_hud.call("hide_subtitle")
		return

	is_playing = true
	playback_started.emit()

	var text: String = narration.get("text", "")
	var subtitle_duration: float = float(narration.get("subtitle_duration", 4.0))
	var pause_after: float = float(narration.get("pause_after", 1.0))

	GameLogger.info("播放旁白: %s（字幕显示 %ss + 暂停 %ss）" % [narration_id, subtitle_duration, pause_after])

	# 字幕淡入 → 显示 → 淡出
	await _play_subtitle_async(text, subtitle_duration, pause_after)

	is_playing = false
	playback_ended.emit()


## 异步播放字幕
## 步骤：淡入(0.3s) → 显示 duration 秒 → 暂停 pause_after 秒 → 淡出(0.5s)
## [param text] 字幕文本
## [param duration] 显示时长（秒）
## [param pause_after] 显示后暂停时长（秒）
func _play_subtitle_async(text: String, duration: float, pause_after: float) -> void:
	if _hud != null and _hud.has_method("show_subtitle"):
		# 真实 UI 字幕显示
		_hud.call("show_subtitle", text)
		# 显示 duration 秒
		await get_tree().create_timer(duration).timeout
		# 暂停 pause_after 秒
		await get_tree().create_timer(pause_after).timeout
		# 淡出
		_hud.call("hide_subtitle")
		# 等待淡出动画完成（0.5s）
		await get_tree().create_timer(0.5).timeout
	else:
		# 无 HUD 时仅控制台输出（占位）
		print("[旁白] ", text)
		await get_tree().create_timer(duration + pause_after).timeout
