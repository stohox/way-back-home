## 3D 模型预览组件（SubViewportContainer + 独立 World3D）
##
## 支持在暂停菜单、背包界面中实时渲染主角或收集物件的 3D 模型，
## 支持左键拖拽 360° 旋转、滚轮缩放与柔和自动展示旋转（暂停状态下同样可用）。
extends SubViewportContainer

@export var default_model_path: String = "res://assets/models/characters/protagonist_custom_2008.glb"
@export var auto_rotate_speed: float = 0.38
@export var target_model_height: float = 1.25

var _viewport: SubViewport
var _pivot: Node3D
var _camera: Camera3D
var _model_instance: Node3D = null
var _yaw: float = 0.25
var _pitch: float = -0.14
var _distance: float = 2.05
var _dragging: bool = false
var _current_path: String = ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_STOP

	_viewport = SubViewport.new()
	_viewport.name = "PreviewViewport"
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.msaa_3d = Viewport.MSAA_2X
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_viewport)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.08, 0.08, 0.11, 0.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.72, 0.68, 1.0)
	env.ambient_light_energy = 0.85

	var world_env := WorldEnvironment.new()
	world_env.environment = env
	_viewport.add_child(world_env)

	var key_light := DirectionalLight3D.new()
	key_light.rotation = Vector3(deg_to_rad(-35.0), deg_to_rad(30.0), 0.0)
	key_light.light_energy = 1.45
	key_light.light_color = Color(1.0, 0.96, 0.90, 1.0)
	_viewport.add_child(key_light)

	var rim_light := DirectionalLight3D.new()
	rim_light.rotation = Vector3(deg_to_rad(-20.0), deg_to_rad(-145.0), 0.0)
	rim_light.light_energy = 0.65
	rim_light.light_color = Color(0.75, 0.86, 1.0, 1.0)
	_viewport.add_child(rim_light)

	_pivot = Node3D.new()
	_pivot.name = "ModelPivot"
	_viewport.add_child(_pivot)

	_camera = Camera3D.new()
	_camera.fov = 38.0
	_camera.near = 0.05
	_viewport.add_child(_camera)
	_update_camera_transform()

	if not default_model_path.is_empty():
		load_model(default_model_path)


func _process(delta: float) -> void:
	if not visible or _pivot == null:
		return
	if not _dragging and auto_rotate_speed != 0.0:
		_yaw += auto_rotate_speed * delta
		_update_camera_transform()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed
			if mb.double_click:
				reset_view()
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_distance = clampf(_distance - 0.16, 1.0, 3.8)
			_update_camera_transform()
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_distance = clampf(_distance + 0.16, 1.0, 3.8)
			_update_camera_transform()
			accept_event()
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		_yaw -= mm.relative.x * 0.012
		_pitch = clampf(_pitch - mm.relative.y * 0.010, deg_to_rad(-55.0), deg_to_rad(35.0))
		_update_camera_transform()
		accept_event()


func reset_view() -> void:
	_yaw = 0.25
	_pitch = -0.14
	_distance = 2.05
	_update_camera_transform()


func load_model(model_path: String) -> void:
	if model_path == _current_path and _model_instance != null:
		return
	_current_path = model_path
	if _model_instance != null and is_instance_valid(_model_instance):
		_model_instance.queue_free()
		_model_instance = null

	var resolved := PlatformProfile.resolve_model_path(model_path)
	if resolved.is_empty():
		return
	var packed := load(resolved) as PackedScene
	if packed == null:
		return
	_model_instance = packed.instantiate() as Node3D
	if _model_instance == null:
		return
	_pivot.add_child(_model_instance)
	_fit_model_to_center(_model_instance)
	_play_idle_if_available(_model_instance)
	reset_view()


func _play_idle_if_available(node: Node) -> void:
	if node is AnimationPlayer:
		var ap := node as AnimationPlayer
		if ap.has_animation("Idle"):
			var anim := ap.get_animation("Idle")
			if anim != null:
				anim.loop_mode = Animation.LOOP_LINEAR
			ap.play("Idle")
		return
	for c in node.get_children():
		_play_idle_if_available(c)


func _fit_model_to_center(root: Node3D) -> void:
	var aabb := _compute_combined_aabb(root)
	if aabb.size.length() < 0.001:
		return
	var max_dim := maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z))
	var scale_factor := target_model_height / maxf(0.05, max_dim)
	root.scale = Vector3.ONE * scale_factor
	var center := aabb.get_center() * scale_factor
	root.position = -center


func _compute_combined_aabb(node: Node) -> AABB:
	var has_box := false
	var combined := AABB()
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			combined = mi.mesh.get_aabb()
			has_box = true
	for child in node.get_children():
		var child_box := _compute_combined_aabb(child)
		if child_box.size.length() > 0.0001:
			if not has_box:
				combined = child_box
				has_box = true
			else:
				combined = combined.merge(child_box)
	return combined


func _update_camera_transform() -> void:
	if _camera == null:
		return
	var offset := Vector3(
		sin(_yaw) * cos(_pitch),
		-sin(_pitch),
		cos(_yaw) * cos(_pitch)
	) * _distance
	_camera.position = offset
	_camera.look_at(Vector3.ZERO, Vector3.UP)
