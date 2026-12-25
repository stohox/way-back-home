## 撤离点车辆信标（ExtractionVehicleBeacon）
##
## 位于桥东市场撤离区：
## - 物资未齐：琥珀色慢闪光柱（提示尚缺车钥匙/汽油桶）
## - 物资齐全：亮绿色呼吸光柱（按 E 或走入区域触发引擎启动）
## - 坚守撤离：高速青绿脉冲光柱（实时显示引擎启动进度）
## - 物理层 2 可交互契约：get_interaction_prompt() / is_non_pickup_interactable() -> true
class_name ExtractionVehicleBeacon
extends Area3D

signal beacon_interacted(beacon: ExtractionVehicleBeacon)
signal beacon_zone_entered(beacon: ExtractionVehicleBeacon)

@export var beacon_radius: float = 3.2
@export var label_text: String = "桥东市场撤离车"

var beacon_state: String = "LOCKED" # LOCKED / READY / HOLDING / EXTRACTED
var holdout_progress: float = 0.0
var _pulse_time: float = 0.0
var _was_player_inside: bool = false
var _player_ref: Node3D = null

var _column_mesh: MeshInstance3D = null
var _column_mat: StandardMaterial3D = null
var _ring_mesh: MeshInstance3D = null
var _ring_mat: StandardMaterial3D = null
var _label: Label3D = null


func setup(p_radius: float, p_pos: Vector3, p_label: String = "桥东市场撤离车") -> void:
	beacon_radius = maxf(1.2, p_radius)
	position = p_pos
	label_text = p_label


func set_player_ref(player_node: Node3D) -> void:
	_player_ref = player_node


func _ready() -> void:
	collision_layer = CombatLayers.INTERACTABLE
	collision_mask = 0
	monitoring = false
	monitorable = true
	add_to_group("extraction_beacons")
	_ensure_collision()
	_build_visual()
	set_beacon_state(beacon_state)


func _ensure_collision() -> void:
	if get_node_or_null("CollisionShape3D") != null:
		return
	var cs := CollisionShape3D.new()
	cs.name = "CollisionShape3D"
	var cyl := CylinderShape3D.new()
	cyl.radius = beacon_radius
	cyl.height = 3.0
	cs.shape = cyl
	cs.position = Vector3(0.0, 1.5, 0.0)
	add_child(cs)


func _build_visual() -> void:
	if _column_mesh != null:
		return

	# 1. 地面范围指示环
	_ring_mesh = MeshInstance3D.new()
	_ring_mesh.name = "BeaconGroundRing"
	var tm := TorusMesh.new()
	tm.inner_radius = maxf(0.4, beacon_radius - 0.16)
	tm.outer_radius = beacon_radius
	_ring_mesh.mesh = tm
	_ring_mesh.position = Vector3(0.0, 0.07, 0.0)
	_ring_mat = StandardMaterial3D.new()
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_mat.albedo_color = Color(1.0, 0.68, 0.18, 0.72)
	_ring_mesh.material_override = _ring_mat
	_ring_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ring_mesh)

	# 2. 半透明冲天信号光柱
	_column_mesh = MeshInstance3D.new()
	_column_mesh.name = "BeaconColumn"
	var cm := CylinderMesh.new()
	cm.top_radius = beacon_radius * 0.42
	cm.bottom_radius = beacon_radius * 0.65
	cm.height = 9.5
	_column_mesh.mesh = cm
	_column_mesh.position = Vector3(0.0, 4.75, 0.0)
	_column_mat = StandardMaterial3D.new()
	_column_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_column_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_column_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_column_mat.albedo_color = Color(1.0, 0.68, 0.18, 0.22)
	_column_mesh.material_override = _column_mat
	_column_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_column_mesh)

	# 3. 轻量撤离面包车轮廓占位（置于信标后方）
	var van_root := Node3D.new()
	van_root.name = "EvacVehicleVisual"
	van_root.position = Vector3(0.0, 0.0, -2.1)
	add_child(van_root)

	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.24, 0.30, 0.28)
	body_mat.roughness = 0.52
	body_mat.metallic = 0.45

	var van_body := MeshInstance3D.new()
	var vbm := BoxMesh.new()
	vbm.size = Vector3(1.95, 1.48, 3.85)
	van_body.mesh = vbm
	van_body.position = Vector3(0.0, 1.04, 0.0)
	van_body.material_override = body_mat
	van_root.add_child(van_body)

	var glass_mat := StandardMaterial3D.new()
	glass_mat.albedo_color = Color(0.14, 0.22, 0.28)
	glass_mat.roughness = 0.18
	glass_mat.metallic = 0.6

	var windshield := MeshInstance3D.new()
	var wm := BoxMesh.new()
	wm.size = Vector3(1.76, 0.54, 0.12)
	windshield.mesh = wm
	windshield.position = Vector3(0.0, 1.42, 1.91)
	windshield.material_override = glass_mat
	van_root.add_child(windshield)

	var light_mat := StandardMaterial3D.new()
	light_mat.albedo_color = Color(1.0, 0.96, 0.78)
	light_mat.emission_enabled = true
	light_mat.emission = Color(1.0, 0.92, 0.65)
	light_mat.emission_energy_multiplier = 2.6

	var lx_list: Array[float] = [-0.66, 0.66]
	for lx: float in lx_list:
		var hl := MeshInstance3D.new()
		var hlm := BoxMesh.new()
		hlm.size = Vector3(0.32, 0.16, 0.08)
		hl.mesh = hlm
		hl.position = Vector3(lx, 0.78, 1.94)
		hl.material_override = light_mat
		van_root.add_child(hl)

	_label = Label3D.new()
	_label.name = "BeaconLabel"
	_label.position = Vector3(0.0, 2.75, 0.0)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 44
	_label.outline_size = 10
	_label.pixel_size = 0.0052
	_label.text = label_text
	add_child(_label)


func set_beacon_state(new_state: String) -> void:
	beacon_state = new_state
	_update_visual_colors(0.0)
	if _label != null:
		match beacon_state:
			"LOCKED":
				_label.text = "%s\n（需要车钥匙与汽油桶）" % label_text
				_label.modulate = Color(1.0, 0.74, 0.25)
			"READY":
				_label.text = "%s\n按 E 启动引擎" % label_text
				_label.modulate = Color(0.28, 1.0, 0.56)
			"HOLDING":
				_label.text = "引擎启动中 %d%%" % int(roundf(holdout_progress * 100.0))
				_label.modulate = Color(0.35, 0.96, 1.0)
			"EXTRACTED":
				_label.text = "撤离通道已开启！"
				_label.modulate = Color(0.42, 1.0, 0.68)


func set_holdout_progress(ratio: float) -> void:
	holdout_progress = clampf(ratio, 0.0, 1.0)
	if beacon_state == "HOLDING" and _label != null:
		_label.text = "引擎启动中 %d%%" % int(roundf(holdout_progress * 100.0))


func is_player_inside(world_pos: Vector3) -> bool:
	var diff: Vector3 = world_pos - global_position
	diff.y = 0.0
	return diff.length() <= beacon_radius


func _process(delta: float) -> void:
	_pulse_time += delta
	_update_visual_colors(delta)
	if _player_ref != null and is_instance_valid(_player_ref):
		var inside: bool = is_player_inside(_player_ref.global_position)
		if inside and not _was_player_inside:
			beacon_zone_entered.emit(self)
		_was_player_inside = inside


func _update_visual_colors(_delta: float) -> void:
	if _column_mat == null or _ring_mat == null:
		return
	var speed: float = 2.6
	var col: Color = Color(1.0, 0.68, 0.18)
	match beacon_state:
		"READY":
			speed = 4.0
			col = Color(0.20, 0.96, 0.48)
		"HOLDING":
			speed = 7.5
			col = Color(0.26, 0.92, 1.0)
		"EXTRACTED":
			speed = 2.0
			col = Color(0.45, 1.0, 0.65)
	var pulse: float = 0.5 + 0.5 * sin(_pulse_time * speed)
	_column_mat.albedo_color = Color(col.r, col.g, col.b, 0.12 + pulse * 0.18)
	_ring_mat.albedo_color = Color(col.r, col.g, col.b, 0.52 + pulse * 0.38)


func get_interaction_prompt() -> String:
	match beacon_state:
		"READY":
			return "按 E 启动撤离车辆引擎"
		"HOLDING":
			return "引擎预热中（坚守撤离点）"
		"EXTRACTED":
			return "撤离完成"
		_:
			return "撤离车（需收集车钥匙与备用汽油桶）"


func is_non_pickup_interactable() -> bool:
	return true


func on_interact() -> void:
	beacon_interacted.emit(self)


func on_pickup() -> void:
	on_interact()
