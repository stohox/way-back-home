## 撤离突围战物资拾取体（ExtractionPickup）
##
## 支持车钥匙（car_key）/ 备用汽油桶（fuel_can）等关键撤离道具：
## - 物理层 2 可交互契约：get_interaction_prompt() / is_non_pickup_interactable() -> false / on_pickup()
## - 可选靠近 1.4m 自动拾取，同时带有发光悬浮程序化模型与旋转光环便于快速识别
class_name ExtractionPickup
extends Area3D

signal collected(supply_id: String, display_name: String, pickup: ExtractionPickup)

@export var supply_id: String = "car_key"
@export var display_name: String = "车钥匙"
@export var icon_text: String = "🔑"
@export var glow_color: Color = Color(1.0, 0.84, 0.24)
@export var auto_pickup_enabled: bool = true
@export var auto_pickup_radius: float = 1.4

var is_collected: bool = false
var _player_ref: Node3D = null
var _visual_root: Node3D = null
var _ring_mesh: MeshInstance3D = null
var _label: Label3D = null
var _bob_time: float = 0.0


func setup(p_supply_id: String, p_display_name: String, p_pos: Vector3, p_glow: Color = Color(1.0, 0.84, 0.24), p_icon: String = "", p_auto_radius: float = 1.4) -> void:
	supply_id = p_supply_id
	display_name = p_display_name
	position = p_pos
	glow_color = p_glow
	if not p_icon.is_empty():
		icon_text = p_icon
	auto_pickup_radius = p_auto_radius


func set_player_ref(player_node: Node3D) -> void:
	_player_ref = player_node


func _ready() -> void:
	collision_layer = CombatLayers.INTERACTABLE
	collision_mask = 0
	monitoring = false
	monitorable = true
	add_to_group("extraction_pickups")
	_ensure_collision()
	_build_visual()


func _ensure_collision() -> void:
	if get_node_or_null("CollisionShape3D") != null:
		return
	var cs := CollisionShape3D.new()
	cs.name = "CollisionShape3D"
	var sphere := SphereShape3D.new()
	sphere.radius = 1.1
	cs.shape = sphere
	cs.position = Vector3(0.0, 0.65, 0.0)
	add_child(cs)


func _build_visual() -> void:
	if _visual_root != null:
		return

	_visual_root = Node3D.new()
	_visual_root.name = "VisualRoot"
	_visual_root.position = Vector3(0.0, 0.72, 0.0)
	add_child(_visual_root)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = glow_color
	mat.emission_enabled = true
	mat.emission = glow_color
	mat.emission_energy_multiplier = 2.4
	mat.roughness = 0.32
	mat.metallic = 0.65

	if supply_id == "fuel_can":
		var body := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.36, 0.48, 0.24)
		body.mesh = bm
		body.material_override = mat
		_visual_root.add_child(body)

		var handle := MeshInstance3D.new()
		var hm := BoxMesh.new()
		hm.size = Vector3(0.24, 0.08, 0.08)
		handle.mesh = hm
		handle.position = Vector3(0.0, 0.28, 0.0)
		handle.material_override = mat
		_visual_root.add_child(handle)

		var spout := MeshInstance3D.new()
		var sm := CylinderMesh.new()
		sm.top_radius = 0.035
		sm.bottom_radius = 0.045
		sm.height = 0.16
		spout.mesh = sm
		spout.position = Vector3(0.11, 0.30, 0.0)
		spout.rotation.z = deg_to_rad(-24.0)
		spout.material_override = mat
		_visual_root.add_child(spout)
	else:
		# 默认车钥匙造型（钥匙环 + 钥身 + 齿）
		var ring := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.10
		tm.outer_radius = 0.16
		ring.mesh = tm
		ring.position = Vector3(0.0, 0.16, 0.0)
		ring.material_override = mat
		_visual_root.add_child(ring)

		var shaft := MeshInstance3D.new()
		var shm := BoxMesh.new()
		shm.size = Vector3(0.07, 0.34, 0.04)
		shaft.mesh = shm
		shaft.position = Vector3(0.0, -0.10, 0.0)
		shaft.material_override = mat
		_visual_root.add_child(shaft)

		var teeth := MeshInstance3D.new()
		var thm := BoxMesh.new()
		thm.size = Vector3(0.14, 0.11, 0.04)
		teeth.mesh = thm
		teeth.position = Vector3(0.06, -0.20, 0.0)
		teeth.material_override = mat
		_visual_root.add_child(teeth)

	# 地面发光指引环
	_ring_mesh = MeshInstance3D.new()
	_ring_mesh.name = "GroundGlowRing"
	var ring_m := TorusMesh.new()
	ring_m.inner_radius = 0.56
	ring_m.outer_radius = 0.68
	_ring_mesh.mesh = ring_m
	_ring_mesh.position = Vector3(0.0, 0.06, 0.0)
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = Color(glow_color.r, glow_color.g, glow_color.b, 0.72)
	rmat.emission_enabled = true
	rmat.emission = glow_color
	rmat.emission_energy_multiplier = 2.6
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_mesh.material_override = rmat
	_ring_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ring_mesh)

	_label = Label3D.new()
	_label.name = "PickupLabel"
	_label.position = Vector3(0.0, 1.48, 0.0)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 42
	_label.outline_size = 8
	_label.pixel_size = 0.0042
	_label.modulate = glow_color
	_label.text = "%s %s" % [icon_text, display_name]
	add_child(_label)


func _process(delta: float) -> void:
	if is_collected:
		return
	_bob_time += delta
	if _visual_root != null:
		_visual_root.position.y = 0.72 + sin(_bob_time * 3.0) * 0.12
		_visual_root.rotation.y += delta * 1.45
	if _ring_mesh != null:
		var pulse: float = 0.92 + sin(_bob_time * 4.2) * 0.12
		_ring_mesh.scale = Vector3(pulse, 1.0, pulse)

	if auto_pickup_enabled and _player_ref != null and is_instance_valid(_player_ref):
		var diff: Vector3 = _player_ref.global_position - global_position
		diff.y = 0.0
		if diff.length() <= auto_pickup_radius:
			on_pickup()


func get_interaction_prompt() -> String:
	return "按 E 拾取%s" % display_name


func is_non_pickup_interactable() -> bool:
	return false


func on_interact() -> void:
	on_pickup()


func on_pickup() -> void:
	if is_collected:
		return
	is_collected = true
	collision_layer = 0
	monitorable = false
	if _visual_root != null:
		_visual_root.visible = false
	if _ring_mesh != null:
		_ring_mesh.visible = false
	if _label != null:
		_label.visible = false
	CombatSfxSynth.play("pickup_ammo", -3.0, 1.12)
	collected.emit(supply_id, display_name, self)


func reset_pickup() -> void:
	is_collected = false
	collision_layer = CombatLayers.INTERACTABLE
	monitorable = true
	if _visual_root != null:
		_visual_root.visible = true
	if _ring_mesh != null:
		_ring_mesh.visible = true
	if _label != null:
		_label.visible = true
