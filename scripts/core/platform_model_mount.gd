## 跨平台双档模型挂载器（PlatformModelMount）
##
## 用于 .tscn 场景（如 player.tscn / central_school.tscn / qiaodong_nightmarket_addon.tscn）
## 替代静态 ext_resource 硬引用高保真 PC .glb：
##   - PC 端挂载原路径高保真 `.glb`
##   - 手机端自动挂载同目录 `*_mobile.glb`（导出 Android 时可无痛剔除 PC 大模型，零断链）
class_name PlatformModelMount
extends Node3D

@export_file("*.glb") var model_path: String = ""
@export var child_name: String = "TierModel"

var _mounted: bool = false
var _loaded_path: String = ""


func _enter_tree() -> void:
	_mount_if_needed()


func _ready() -> void:
	_mount_if_needed()


func get_loaded_path() -> String:
	return _loaded_path


func _mount_if_needed() -> void:
	if _mounted or model_path.is_empty():
		return
	var resolved := PlatformProfile.resolve_model_path(model_path)
	if resolved.is_empty():
		return
	var packed := load(resolved) as PackedScene
	if packed == null:
		return
	var inst := packed.instantiate() as Node3D
	if inst == null:
		return
	inst.name = child_name
	add_child(inst)
	_mounted = true
	_loaded_path = resolved
