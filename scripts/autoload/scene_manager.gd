## 场景管理器 autoload 单例
##
## 加载/卸载核心场景，处理命名出生点跳转与无缝小镇快速传送。[br]
## 场景元数据从 data/scenes.json 读取，传送地标从 data/fast_travel.json 读取。
extends Node

## 当前场景 ID
var current_scene_id: String = ""

## 当前场景根节点
var current_scene: Node = null

## 待消费的命名出生点 ID（跨场景切换后由目标场景消费）
var pending_spawn_id: String = ""

## 待消费的快速传送地标 ID（主菜单或分区切换回主世界时使用）
var pending_fast_travel_id: String = ""

## 是否正在异步加载场景（防重入 / 防连点）
var is_loading_scene: bool = false

## 常驻异步加载页面覆盖层（零新增 Autoload）
var _loading_screen: LoadingScreen = null

## scenes.json 加载的数据
var _scenes_data: Dictionary = {}

## fast_travel.json 加载的数据
var _fast_travel_data: Dictionary = {}


func _ready() -> void:
	_load_scenes_data()
	reload_fast_travel_data()
	_ensure_loading_screen()


func _ensure_loading_screen() -> LoadingScreen:
	if _loading_screen == null or not is_instance_valid(_loading_screen):
		_loading_screen = LoadingScreen.new()
		_loading_screen.name = "LoadingScreenLayer"
		add_child(_loading_screen)
	return _loading_screen


func get_loading_screen() -> LoadingScreen:
	return _ensure_loading_screen()


## 加载 scenes.json 数据
func _load_scenes_data() -> void:
	var path := "res://data/scenes.json"
	if not ResourceLoader.exists(path):
		GameLogger.error("scenes.json 不存在: " + path)
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		GameLogger.error("无法打开 scenes.json")
		return
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		GameLogger.error("scenes.json 解析失败: " + json.get_error_message())
		return
	_scenes_data = json.data
	GameLogger.info("scenes.json 加载完成，共 %d 个场景" % _scenes_data.get("scenes", []).size())


## 加载 fast_travel.json 数据
func reload_fast_travel_data() -> void:
	var path := "res://data/fast_travel.json"
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		_fast_travel_data = {}
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return
	var json := JSON.new()
	if json.parse(file.get_as_text()) == OK and json.data is Dictionary:
		_fast_travel_data = json.data
		GameLogger.info("fast_travel.json 加载完成，共 %d 个地标" % get_all_fast_travel_landmarks().size())


## 加载指定 ID 的场景（可选命名 spawn_id 出生点）
## 实机环境下自动启用异步多线程加载与进度页；无头测试环境下保持同步避免阻塞断言。
## [param scene_id] 场景 ID（如 "tianliu_village" 或 "zhangbang_town"）
## [param spawn_id] 可选命名出生点 ID（如 "from_market"）
## [return] 是否成功发起加载
func load_scene(scene_id: String, spawn_id: String = "") -> bool:
	if EraController.is_transitioning:
		GameLogger.warning("穿越进行中，拒绝场景切换: " + scene_id)
		return false
	if is_loading_scene:
		GameLogger.warning("场景加载进行中，忽略重复请求: " + scene_id)
		return false

	var scene_meta := _find_scene_by_id(scene_id)
	if scene_meta.is_empty():
		GameLogger.error("场景 ID 不存在: " + scene_id)
		return false

	var scene_file: String = scene_meta.get("scene_file", "")
	if scene_file.is_empty() or not ResourceLoader.exists(scene_file):
		GameLogger.error("场景文件不存在: " + scene_file)
		return false

	pending_spawn_id = spawn_id
	pending_fast_travel_id = ""
	current_scene_id = scene_id
	GameState.current_scene_id = scene_id

	if DisplayServer.get_name() == "headless":
		var err := get_tree().change_scene_to_file(scene_file)
		if err != OK:
			pending_spawn_id = ""
			GameLogger.error("场景切换失败: %s (错误码 %d)" % [scene_file, err])
			return false
		GameLogger.info("场景切换: %s (spawn=%s) -> %s" % [scene_id, spawn_id, scene_file])
		return true

	var sname: String = str(scene_meta.get("name", scene_id))
	var era_str: String = EraController.current_era if EraController != null else "2008"
	load_scene_file_async(scene_file, "正在前往 · %s · %s" % [sname, era_str], era_str, scene_id)
	return true


## 通用异步场景文件加载（供主菜单开始新游戏 / 继续归途 / 撤离模式与场景切换共用）
func load_scene_file_async(scene_file: String, dest_title: String = "", era: String = "", scene_id_override: String = "") -> void:
	if is_loading_scene:
		return
	if scene_file.is_empty() or not ResourceLoader.exists(scene_file):
		GameLogger.error("异步加载场景文件不存在: " + scene_file)
		return

	is_loading_scene = true
	if not scene_id_override.is_empty():
		current_scene_id = scene_id_override
		GameState.current_scene_id = scene_id_override

	var show_era := era if not era.is_empty() else (EraController.current_era if EraController != null else "2008")
	var title := dest_title if not dest_title.is_empty() else "正在前往 · 张塝镇 · %s" % show_era

	var screen := _ensure_loading_screen()
	screen.show_loading(title, show_era, "正在读取场景结构与配置…")
	await get_tree().process_frame
	await get_tree().process_frame

	var req_err := ResourceLoader.load_threaded_request(scene_file, "PackedScene", true)
	if req_err != OK:
		GameLogger.warning("多线程加载启动失败 (%d)，回退同步加载: %s" % [req_err, scene_file])
		screen.set_progress(0.75, "正在搭建小镇场景与角色…", true)
		await get_tree().process_frame
		var sync_err := get_tree().change_scene_to_file(scene_file)
		if sync_err != OK:
			GameLogger.error("同步回退加载失败: %s (%d)" % [scene_file, sync_err])
		screen.set_progress(1.0, "欢迎归乡", true)
		await get_tree().create_timer(0.15).timeout
		await screen.fade_out_and_hide(0.32)
		is_loading_scene = false
		return

	var progress_arr: Array = []
	var packed: PackedScene = null
	var timed_out := false
	var start_ms := Time.get_ticks_msec()

	while true:
		var status := ResourceLoader.load_threaded_get_status(scene_file, progress_arr)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			var raw_p := float(progress_arr[0]) if not progress_arr.is_empty() else 0.0
			var mapped := 0.04 + clampf(raw_p, 0.0, 1.0) * 0.68
			var stage_msg := "正在读取场景结构与配置…"
			if mapped >= 0.50:
				stage_msg = "正在加载高清贴图与环境音频…"
			elif mapped >= 0.24:
				stage_msg = "正在载入建筑、载具与角色模型…"
			screen.set_progress(mapped, stage_msg)
			await get_tree().process_frame
			if Time.get_ticks_msec() - start_ms > 60000:
				timed_out = true
				break
		elif status == ResourceLoader.THREAD_LOAD_LOADED:
			packed = ResourceLoader.load_threaded_get(scene_file) as PackedScene
			break
		else:
			GameLogger.error("多线程加载异常状态 (%d): %s" % [status, scene_file])
			break

	if packed == null or timed_out:
		GameLogger.warning("异步结果为空或超时，尝试同步加载兜底: " + scene_file)
		screen.set_progress(0.80, "正在搭建小镇场景与角色…", true)
		await get_tree().process_frame
		get_tree().change_scene_to_file(scene_file)
	else:
		screen.set_progress(0.80, "正在搭建小镇场景与角色…", true)
		await get_tree().process_frame
		await get_tree().process_frame
		var ch_err := get_tree().change_scene_to_packed(packed)
		if ch_err != OK:
			GameLogger.error("change_scene_to_packed 失败: %s (%d)" % [scene_file, ch_err])

	screen.set_progress(0.94, "正在预热首帧光影与视角…", true)
	await get_tree().process_frame
	await get_tree().process_frame

	screen.set_progress(1.0, "欢迎归乡", true)
	await get_tree().create_timer(0.16).timeout
	await screen.fade_out_and_hide(0.36)
	is_loading_scene = false
	GameLogger.info("异步场景加载完成: %s -> %s" % [current_scene_id, scene_file])


## 请求快速传送至小镇地标（若当前已在主世界则由 TownWorld 消费；否则切入主世界）
func request_fast_travel(landmark_id: String) -> bool:
	var target := get_fast_travel_target(landmark_id)
	if target.is_empty():
		GameLogger.warning("未找到快速传送地标: " + landmark_id)
		return false
	pending_fast_travel_id = landmark_id
	var cur := get_tree().current_scene
	if cur != null and cur.has_method("teleport_to_landmark"):
		var ok: bool = bool(cur.call("teleport_to_landmark", landmark_id))
		if ok:
			pending_fast_travel_id = ""
		return ok
	var target_scene := str(target.get("scene_id", "zhangbang_town"))
	return load_scene(target_scene)


## 按 ID 查找场景元数据
func _find_scene_by_id(scene_id: String) -> Dictionary:
	var scenes: Array = _scenes_data.get("scenes", [])
	for scene in scenes:
		if scene.get("id", "") == scene_id:
			return scene
	return {}


## 获取所有场景列表
func get_all_scenes() -> Array:
	return _scenes_data.get("scenes", [])


## 获取已加载场景数量
func get_scene_count() -> int:
	return _scenes_data.get("scenes", []).size()


## 获取场景入口点位置（默认 entry_point）
func get_entry_point(scene_id: String) -> Dictionary:
	var scene_meta := _find_scene_by_id(scene_id)
	return scene_meta.get("entry_point", {})


## 获取命名出生点（未指定或不存在时回退 entry_point）
func get_spawn_point(scene_id: String, spawn_id: String = "") -> Dictionary:
	var scene_meta := _find_scene_by_id(scene_id)
	if scene_meta.is_empty():
		return {}
	if not spawn_id.is_empty():
		var spawns: Variant = scene_meta.get("spawn_points", {})
		if spawns is Dictionary and (spawns as Dictionary).has(spawn_id):
			return (spawns as Dictionary).get(spawn_id, {})
	return scene_meta.get("entry_point", {})


## 消费跨场景待处理出生点
func consume_pending_spawn(scene_id: String) -> Dictionary:
	if pending_spawn_id.is_empty():
		return {}
	var sid := pending_spawn_id
	pending_spawn_id = ""
	return get_spawn_point(scene_id, sid)


## 获取快速传送地标列表
func get_all_fast_travel_landmarks() -> Array:
	return _fast_travel_data.get("landmarks", [])


## 按 ID 获取快速传送地标元数据
func get_fast_travel_target(landmark_id: String) -> Dictionary:
	for lm in get_all_fast_travel_landmarks():
		if lm is Dictionary and str((lm as Dictionary).get("id", "")) == landmark_id:
			return lm as Dictionary
	return {}


## 获取场景的出口点列表
func get_exit_points(scene_id: String) -> Array:
	var scene_meta := _find_scene_by_id(scene_id)
	return scene_meta.get("exit_points", [])
