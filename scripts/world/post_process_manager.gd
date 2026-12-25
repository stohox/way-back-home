## 复古影像后处理管理器
##
## 管理 2008/2026 两个时点的后处理 shader 参数切换。[br]
## 设计理由：后处理是"2008 vs 2026"时代差异的核心表达。[br]
## [br]
## 2008 参数：暖黄粗颗粒 + 明显暗角 + 偶发扫描线 + 高饱和[br]
## 2026 参数：冷白细颗粒 + 轻微暗角 + 无扫描线 + 低饱和[br]
## [br]
## 移动端降级：只保留色偏 + 轻颗粒 + 轻暗角，0.75x 分辨率[br]
## 性能降级：帧率 <20fps 持续 3s 关闭颗粒/暗角，<15fps 关闭阴影
extends CanvasLayer

## 后处理 ColorRect（挂载 shader）
@onready var post_process: ColorRect = $PostProcess

## 2008 后处理参数（温和暖黄胶片质感，不刺眼不糊字）
const PARAMS_2008 := {
	"grain_intensity": 0.045,
	"grain_size": 2.0,
	"vignette_intensity": 0.24,
	"vignette_radius": 0.80,
	"color_tint": Vector3(1.05, 1.01, 0.94),
	"scanline_intensity": 0.05,
	"scanline_frequency": 720.0,
	"soft_focus": 0.05,
	"saturation": 1.06,
}

## 2026 后处理参数（清澈微冷现代数字感）
const PARAMS_2026 := {
	"grain_intensity": 0.015,
	"grain_size": 1.0,
	"vignette_intensity": 0.12,
	"vignette_radius": 0.88,
	"color_tint": Vector3(0.97, 0.99, 1.04),
	"scanline_intensity": 0.0,
	"scanline_frequency": 0.0,
	"soft_focus": 0.0,
	"saturation": 0.96,
}

## 移动端降级参数（覆盖关键参数）
const PARAMS_MOBILE_OVERRIDE := {
	"grain_intensity": 0.03,
	"vignette_intensity": 0.15,
	"scanline_intensity": 0.0,
	"scanline_frequency": 0.0,
	"soft_focus": 0.0,
}

## 性能降级参数（帧率过低时）
const PARAMS_PERF_DEGRADE := {
	"grain_intensity": 0.0,
	"vignette_intensity": 0.0,
	"soft_focus": 0.0,
}

## 是否为移动端
var _is_mobile: bool = false

## 是否已性能降级
var _perf_degraded: bool = false

## 帧率监控
var _low_fps_timer: float = 0.0
var _fps_check_interval: float = 1.0
var _fps_timer: float = 0.0


func _ready() -> void:
	_is_mobile = PlatformProfile.is_mobile()
	_apply_era_params(EraController.current_era)
	EraController.era_changed.connect(_on_era_changed)
	if GameState != null and GameState.has_signal("settings_changed"):
		GameState.settings_changed.connect(_on_settings_changed)


func _process(delta: float) -> void:
	# 更新 shader 时间 uniform（用于颗粒动画）
	if post_process != null and post_process.visible and post_process.material != null:
		var mat: ShaderMaterial = post_process.material
		mat.set_shader_parameter("time", Time.get_ticks_msec() / 1000.0)

	# 运行时低温/低帧率保护（双端生效，防止手机长时间高负载发烫卡顿）
	if not _perf_degraded and DisplayServer.get_name() != "headless":
		_fps_timer += delta
		if _fps_timer >= _fps_check_interval:
			_fps_timer = 0.0
			var fps := Engine.get_frames_per_second()
			var threshold := 24 if _is_mobile else 20
			if fps > 0 and fps < threshold:
				_low_fps_timer += _fps_check_interval
				if _low_fps_timer >= 3.5:
					_apply_perf_degrade()
			else:
				_low_fps_timer = 0.0


## 应用指定时点的后处理参数（联动 PlatformProfile 画质档位与用户复古滤镜开关）
## [param era] 时点（"2008" 或 "2026"）
func _apply_era_params(era: String) -> void:
	if post_process == null:
		GameLogger.warning("PostProcess ColorRect 未找到")
		return

	var mat: ShaderMaterial = post_process.material
	if mat == null:
		GameLogger.warning("PostProcess material 未找到")
		return

	var qid := GameState.quality_preset if GameState != null and not GameState.quality_preset.is_empty() else PlatformProfile.default_quality_preset()
	var preset := PlatformProfile.get_quality_preset(qid)
	var retro_on := GameState.retro_filter_enabled if GameState != null else true
	post_process.visible = retro_on

	var params: Dictionary = (PARAMS_2008 if era == "2008" else PARAMS_2026).duplicate()

	# 移动端降级基础参数
	if _is_mobile:
		for key in PARAMS_MOBILE_OVERRIDE:
			params[key] = PARAMS_MOBILE_OVERRIDE[key]

	# 按当前画质档位缩放后处理开销
	params["grain_intensity"] = float(params["grain_intensity"]) * float(preset.get("grain_scale", 1.0))
	params["vignette_intensity"] = float(params["vignette_intensity"]) * float(preset.get("vignette_scale", 1.0))
	if not bool(preset.get("allow_scanline", true)):
		params["scanline_intensity"] = 0.0
		params["scanline_frequency"] = 0.0
	if not bool(preset.get("allow_soft_focus", true)):
		params["soft_focus"] = 0.0

	# 性能降级
	if _perf_degraded:
		for key in PARAMS_PERF_DEGRADE:
			params[key] = PARAMS_PERF_DEGRADE[key]

	# 应用参数到 shader
	for key in params:
		mat.set_shader_parameter(key, params[key])

	GameLogger.info("后处理参数已切换到时点 %s（画质=%s 移动端=%s 降级=%s）" % [era, qid, str(_is_mobile), str(_perf_degraded)])


func _on_settings_changed() -> void:
	_perf_degraded = false
	_low_fps_timer = 0.0
	_apply_era_params(EraController.current_era)


## 性能降级——帧率过低时关闭颗粒/暗角/柔焦
func _apply_perf_degrade() -> void:
	_perf_degraded = true
	GameLogger.warning("帧率过低，启用性能降级：关闭颗粒/暗角/柔焦")
	_apply_era_params(EraController.current_era)

	# 进一步降级：关闭 WorldEnvironment 的高级特性
	var world_env := _find_world_environment()
	if world_env != null and world_env.environment != null:
		world_env.environment.ssr_enabled = false
		world_env.environment.sdfgi_enabled = false


## 查找当前场景中的 WorldEnvironment 节点
## [return] WorldEnvironment 节点（找不到则 null）
func _find_world_environment() -> WorldEnvironment:
	var scene_root := get_tree().current_scene
	if scene_root == null:
		return null
	return scene_root.find_child("WorldEnvironment", true, false) as WorldEnvironment


## 时点切换回调
## [param new_era] 新时点
func _on_era_changed(new_era: String) -> void:
	_apply_era_params(new_era)
