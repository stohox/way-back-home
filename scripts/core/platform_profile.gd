## 跨平台适配与画质分级核心工具（PlatformProfile）
##
## 零新增 Autoload，统一收敛平台判断、安全区、字号缩放、按键提示分流与多档画质/帧率控制。
## 画质档位：
##   - "eco"      省电降温（0.65x 分辨率 / 关抗锯齿 / 关阴影 / 默认 30 FPS / 关重后处理）
##   - "balanced" 均衡流畅（0.78x 分辨率 / 关抗锯齿 / 中等阴影 / 默认 60 FPS，手机默认）
##   - "high"     高清画质（1.0x 分辨率 / 2x MSAA / 高清阴影 / 默认 60 FPS，桌面默认）
##   - "ultra"    极致画质（1.0x 分辨率 / 4x MSAA / 超远阴影 / 无帧率上限）
class_name PlatformProfile
extends RefCounted

const QUALITY_ORDER: Array[String] = ["eco", "balanced", "high", "ultra"]

const QUALITY_PRESETS := {
	"eco": {
		"label": "省电降温",
		"desc": "0.65x 渲染 · 关闭阴影与抗锯齿 · 低发热",
		"render_scale": 0.65,
		"msaa_3d": Viewport.MSAA_DISABLED,
		"shadows": false,
		"shadow_atlas": 1024,
		"shadow_distance": 40.0,
		"soft_shadow_quality": RenderingServer.SHADOW_QUALITY_HARD,
		"default_fps": 30,
		"grain_scale": 0.0,
		"vignette_scale": 0.0,
		"allow_scanline": false,
		"allow_soft_focus": false,
		"mesh_lod_threshold": 3.5,
	},
	"balanced": {
		"label": "均衡流畅",
		"desc": "0.78x 渲染 · 轻量阴影 · 手机推荐",
		"render_scale": 0.78,
		"msaa_3d": Viewport.MSAA_DISABLED,
		"shadows": true,
		"shadow_atlas": 2048,
		"shadow_distance": 75.0,
		"soft_shadow_quality": RenderingServer.SHADOW_QUALITY_SOFT_LOW,
		"default_fps": 60,
		"grain_scale": 0.65,
		"vignette_scale": 0.65,
		"allow_scanline": false,
		"allow_soft_focus": false,
		"mesh_lod_threshold": 2.2,
	},
	"high": {
		"label": "高清画质",
		"desc": "1.0x 原生 · 2x MSAA · 完整光影",
		"render_scale": 1.0,
		"msaa_3d": Viewport.MSAA_2X,
		"shadows": true,
		"shadow_atlas": 4096,
		"shadow_distance": 140.0,
		"soft_shadow_quality": RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM,
		"default_fps": 60,
		"grain_scale": 1.0,
		"vignette_scale": 1.0,
		"allow_scanline": true,
		"allow_soft_focus": true,
		"mesh_lod_threshold": 1.0,
	},
	"ultra": {
		"label": "极致画质",
		"desc": "1.0x 原生 · 4x MSAA · 超远阴影",
		"render_scale": 1.0,
		"msaa_3d": Viewport.MSAA_4X,
		"shadows": true,
		"shadow_atlas": 4096,
		"shadow_distance": 200.0,
		"soft_shadow_quality": RenderingServer.SHADOW_QUALITY_SOFT_HIGH,
		"default_fps": 0,
		"grain_scale": 1.0,
		"vignette_scale": 1.0,
		"allow_scanline": true,
		"allow_soft_focus": true,
		"mesh_lod_threshold": 0.6,
	},
}

const FPS_OPTIONS: Array[int] = [30, 60, 0]

const FONT_SCALE_ORDER: Array[String] = ["normal", "large", "xlarge"]
const FONT_SCALES := {
	"normal": {"label": "标准", "multiplier": 1.0, "base_size": 16},
	"large": {"label": "偏大", "multiplier": 1.2, "base_size": 19},
	"xlarge": {"label": "超大", "multiplier": 1.38, "base_size": 22},
}

## 测试/桌面预览时可临时覆盖移动端判定（-1 自动，0 强制桌面，1 强制移动）
static var _mobile_override: int = -1


static func set_mobile_override_for_test(mode: int) -> void:
	_mobile_override = mode


static func is_mobile() -> bool:
	if _mobile_override == 1:
		return true
	if _mobile_override == 0:
		return false
	return OS.has_feature("android") or OS.has_feature("ios") or OS.has_feature("mobile")


static func has_touch() -> bool:
	return is_mobile() or DisplayServer.is_touchscreen_available()


static func default_quality_preset() -> String:
	return "balanced" if is_mobile() else "high"


static func default_fps_cap() -> int:
	return 60


static func default_font_scale_id() -> String:
	return "large" if is_mobile() else "normal"


static func normalize_quality_id(quality_id: String) -> String:
	if QUALITY_PRESETS.has(quality_id):
		return quality_id
	return default_quality_preset()


static func normalize_font_scale_id(scale_id: String) -> String:
	if FONT_SCALES.has(scale_id):
		return scale_id
	return default_font_scale_id()


static func normalize_fps_cap(fps_val: int) -> int:
	if fps_val in FPS_OPTIONS:
		return fps_val
	return default_fps_cap()


static func get_quality_preset(quality_id: String) -> Dictionary:
	var key := normalize_quality_id(quality_id)
	return (QUALITY_PRESETS[key] as Dictionary).duplicate(true)


static func get_font_multiplier(scale_id: String = "") -> float:
	var key := scale_id
	if key.is_empty():
		key = _read_saved_font_scale_id()
	key = normalize_font_scale_id(key)
	var cfg: Dictionary = FONT_SCALES[key]
	return float(cfg.get("multiplier", 1.0))


static func scaled_font(base_size: int, scale_id: String = "") -> int:
	return maxi(12, int(roundf(float(base_size) * get_font_multiplier(scale_id))))


static func min_touch_height(desktop_height: float = 36.0, mobile_height: float = 52.0) -> float:
	return mobile_height if is_mobile() else desktop_height


static func format_hint(pc_text: String, mobile_text: String) -> String:
	return mobile_text if is_mobile() else pc_text


static func get_safe_insets(logical_width: float = 1920.0, logical_height: float = 1080.0) -> Dictionary:
	var out := {"left": 0.0, "right": 0.0, "top": 0.0, "bottom": 0.0}
	if not is_mobile():
		return out
	var safe := DisplayServer.get_display_safe_area()
	var win_sz := DisplayServer.window_get_size()
	if win_sz.x <= 0 or win_sz.y <= 0 or safe.size.x <= 0 or safe.size.y <= 0:
		return out
	var sx := logical_width / float(win_sz.x)
	var sy := logical_height / float(win_sz.y)
	out["left"] = maxf(0.0, float(safe.position.x) * sx)
	out["right"] = maxf(0.0, float(win_sz.x - (safe.position.x + safe.size.x)) * sx)
	out["top"] = maxf(0.0, float(safe.position.y) * sy)
	out["bottom"] = maxf(0.0, float(win_sz.y - (safe.position.y + safe.size.y)) * sy)
	return out


## 统一双端模型路径解析：
##   - 手机端优先加载同目录同名 `*_mobile.glb`（若存在）
##   - 桌面端优先加载原路径 PC 高保真 `.glb`（缺失时兜底 `*_mobile.glb`）
static func get_mobile_model_path(pc_path: String) -> String:
	if pc_path.is_empty():
		return ""
	if pc_path.ends_with("_mobile.glb"):
		return pc_path
	if pc_path.ends_with(".glb"):
		return pc_path.substr(0, pc_path.length() - 4) + "_mobile.glb"
	return pc_path


static func resolve_model_path(pc_path: String, force_mobile: Variant = null) -> String:
	if pc_path.is_empty():
		return ""
	var use_mobile: bool = bool(force_mobile) if force_mobile != null else is_mobile()
	var mobile_path := get_mobile_model_path(pc_path)
	if use_mobile and mobile_path != pc_path and ResourceLoader.exists(mobile_path):
		return mobile_path
	if ResourceLoader.exists(pc_path):
		return pc_path
	if mobile_path != pc_path and ResourceLoader.exists(mobile_path):
		return mobile_path
	return ""


static func load_model_scene(pc_path: String, force_mobile: Variant = null) -> PackedScene:
	var resolved := resolve_model_path(pc_path, force_mobile)
	if resolved.is_empty():
		return null
	return load(resolved) as PackedScene


## 将画质档位与帧率上限真正落到 Viewport / RenderingServer / Engine 与场景光照
static func apply_graphics(tree: SceneTree, quality_id: String, fps_cap: int = -1, scene_root: Node = null) -> Dictionary:
	var qid := normalize_quality_id(quality_id)
	var p: Dictionary = QUALITY_PRESETS[qid]
	var effective_fps: int = normalize_fps_cap(fps_cap if fps_cap >= 0 else int(p["default_fps"]))

	Engine.max_fps = effective_fps

	# 无头模式下部分 RenderingServer/Viewport 属性仅安全写入，不做重型管线假设
	if DisplayServer.get_name() != "headless":
		var eff_msaa: int = int(p["msaa_3d"])
		var eff_shadow_atlas: int = int(p["shadow_atlas"])
		var eff_soft_q: int = int(p["soft_shadow_quality"])
		# Intel 核显 + D3D12 在 MSAA 4X + 4096 高级软阴影下易触发 0x887a0005 (DEVICE_REMOVED) 画面卡死
		var adapter := RenderingServer.get_video_adapter_name().to_lower()
		var is_intel_igpu := adapter.contains("intel") and (adapter.contains("iris") or adapter.contains("uhd") or adapter.contains("hd graphics"))
		if is_intel_igpu:
			if eff_msaa > Viewport.MSAA_2X:
				eff_msaa = Viewport.MSAA_2X
			if eff_shadow_atlas > 2048:
				eff_shadow_atlas = 2048
			if eff_soft_q > RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM:
				eff_soft_q = RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM
		RenderingServer.directional_shadow_atlas_set_size(eff_shadow_atlas, true)
		RenderingServer.directional_soft_shadow_filter_set_quality(eff_soft_q)
		if tree != null and tree.root != null:
			var vp := tree.root.get_viewport()
			if vp != null:
				vp.scaling_3d_scale = float(p["render_scale"])
				vp.msaa_3d = eff_msaa as Viewport.MSAA
				vp.positional_shadow_atlas_size = eff_shadow_atlas
				vp.mesh_lod_threshold = float(p.get("mesh_lod_threshold", 1.0))

	var target := scene_root if scene_root != null else (tree.current_scene if tree != null else null)
	if target != null:
		apply_to_scene_lights(target, qid)

	return {
		"quality": qid,
		"fps_cap": effective_fps,
		"render_scale": float(p["render_scale"]),
		"msaa_3d": int(p["msaa_3d"]),
		"shadows": bool(p["shadows"]),
		"mesh_lod_threshold": float(p.get("mesh_lod_threshold", 1.0)),
	}


static func apply_to_scene_lights(root: Node, quality_id: String) -> void:
	if root == null or not is_instance_valid(root):
		return
	var p: Dictionary = QUALITY_PRESETS[normalize_quality_id(quality_id)]
	var shadows_on: bool = bool(p["shadows"])
	var shadow_dist: float = float(p["shadow_distance"])
	for node in root.find_children("*", "DirectionalLight3D", true, false):
		var light := node as DirectionalLight3D
		if light != null:
			light.shadow_enabled = shadows_on
			light.directional_shadow_max_distance = shadow_dist


static func apply_theme_font_scale(scale_id: String) -> int:
	var key := normalize_font_scale_id(scale_id)
	var cfg: Dictionary = FONT_SCALES[key]
	var base_sz: int = int(cfg.get("base_size", 16))
	var theme_path := "res://assets/default_theme.tres"
	if ResourceLoader.exists(theme_path):
		var theme := load(theme_path) as Theme
		if theme != null:
			theme.default_font_size = base_sz
	return base_sz


static func _read_saved_font_scale_id() -> String:
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null:
		var gs := tree.root.get_node_or_null("GameState")
		if gs != null and "ui_font_scale" in gs:
			var val := str(gs.get("ui_font_scale"))
			if not val.is_empty():
				return val
	return default_font_scale_id()
