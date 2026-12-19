## 旁白系统 autoload 单例
##
## 从 data/narration.json 加载旁白条目，播放字幕。
extends Node

var _narrations: Dictionary = {}
var is_playing: bool = false
var _hud: Node = null

signal playback_started()
signal playback_ended()


func _ready() -> void:
	_load_narration_data()


func register_hud(hud: Node) -> void:
	_hud = hud
	GameLogger.debug("HUD 已注册到 NarrationSystem")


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


func get_narration(narration_id: String) -> Dictionary:
	return _narrations.get(narration_id, {})


## 兼容 ending_screen.gd 的元数据查询接口
func get_narration_meta(narration_id: String) -> Dictionary:
	var item := get_narration(narration_id)
	if item.is_empty():
		return {}
	var meta := item.duplicate()
	if not meta.has("title"):
		meta["title"] = "归途"
	if not meta.has("subtitle"):
		meta["subtitle"] = item.get("text", "你回到了家。")
	return meta


func get_all_narrations() -> Dictionary:
	return _narrations


func play(narration_id: String) -> void:
	var narration := get_narration(narration_id)
	if narration.is_empty():
		GameLogger.error("旁白 ID 不存在: " + narration_id)
		if _hud != null and _hud.has_method("show_subtitle"):
			_hud.call("show_subtitle", "[旁白数据缺失: %s]" % narration_id)
			await get_tree().create_timer(3.0).timeout
			if is_instance_valid(_hud):
				_hud.call("hide_subtitle")
		return

	is_playing = true
	playback_started.emit()

	var text: String = narration.get("text", "")
	var subtitle_duration: float = float(narration.get("subtitle_duration", 4.0))
	var pause_after: float = float(narration.get("pause_after", 1.0))

	GameLogger.info("播放旁白: %s（字幕显示 %ss + 暂停 %ss）" % [narration_id, subtitle_duration, pause_after])
	await _play_subtitle_async(text, subtitle_duration, pause_after)

	is_playing = false
	playback_ended.emit()


func _play_subtitle_async(text: String, duration: float, pause_after: float) -> void:
	if _hud != null and is_instance_valid(_hud) and _hud.has_method("show_subtitle"):
		_hud.call("show_subtitle", text)
		await get_tree().create_timer(duration).timeout
		await get_tree().create_timer(pause_after).timeout
		if _hud != null and is_instance_valid(_hud) and _hud.has_method("hide_subtitle"):
			_hud.call("hide_subtitle")
		await get_tree().create_timer(0.5).timeout
	else:
		print("[旁白] ", text)
		await get_tree().create_timer(duration + pause_after).timeout
