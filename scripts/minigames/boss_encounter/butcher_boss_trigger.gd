## 原地图精英 Boss「张塝杀猪匠 · 铁牛」接近触发点（物理层 2）
##
## 遵守统一交互契约，并支持接近红圈自动警告与进入内圈触发挑战。
class_name ButcherBossTrigger
extends Area3D

signal player_warned(text: String)
signal player_left_zone()
signal boss_challenge_requested()

var boss_name: String = "张塝杀猪匠 · 铁牛"
var interact_prompt: String = "按 E 挑战「张塝杀猪匠 · 铁牛」（零存档污染）"
var warn_text: String = "⚠ 血腥杀气逼近：前方盘踞精英头目「张塝杀猪匠 · 铁牛」"
var warn_radius: float = 9.5
var enter_radius: float = 2.8
var _player_ref: CharacterBody3D = null
var _is_warning: bool = false
var _launch_locked: bool = false
var _pulse_time: float = 0.0
var _ring_mesh: MeshInstance3D = null


func setup(p_cfg: Dictionary, p_player: CharacterBody3D = null) -> void:
	_player_ref = p_player
	boss_name = str(p_cfg.get("boss_name", boss_name))
	interact_prompt = str(p_cfg.get("interact_prompt", interact_prompt))
	warn_text = str(p_cfg.get("warn_text", warn_text))
	warn_radius = float(p_cfg.get("warn_radius", warn_radius))
	enter_radius = float(p_cfg.get("enter_radius", enter_radius))
	collision_layer = 2
	collision_mask = 0
	_build_collider_and_visuals()


func _build_collider_and_visuals() -> void:
	if get_node_or_null("CollisionShape3D") == null:
		var cs := CollisionShape3D.new()
		cs.name = "CollisionShape3D"
		var cyl := CylinderShape3D.new()
		cyl.radius = maxf(2.0, enter_radius)
		cyl.height = 2.4
		cs.shape = cyl
		cs.position = Vector3(0.0, 1.2, 0.0)
		add_child(cs)

	if get_node_or_null("WarnRing") == null:
		_ring_mesh = MeshInstance3D.new()
		_ring_mesh.name = "WarnRing"
		var torus := TorusMesh.new()
		torus.inner_radius = maxf(1.5, enter_radius - 0.14)
		torus.outer_radius = maxf(1.7, enter_radius)
		torus.rings = 32
		torus.ring_segments = 8
		_ring_mesh.mesh = torus
		_ring_mesh.position = Vector3(0.0, 0.06, 0.0)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.76, 0.12, 0.12, 0.85)
		mat.emission_enabled = true
		mat.emission = Color(0.9, 0.14, 0.10)
		mat.emission_energy_multiplier = 1.6
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_ring_mesh.material_override = mat
		add_child(_ring_mesh)

	if get_node_or_null("LanternPost") == null:
		var post := MeshInstance3D.new()
		post.name = "LanternPost"
		var pm := BoxMesh.new()
		pm.size = Vector3(0.14, 2.2, 0.14)
		post.mesh = pm
		post.position = Vector3(0.0, 1.1, -enter_radius + 0.25)
		var pmat := StandardMaterial3D.new()
		pmat.albedo_color = Color(0.20, 0.14, 0.12)
		post.material_override = pmat
		add_child(post)

		var lbl := Label3D.new()
		lbl.name = "BossSignLabel"
		lbl.text = "⚠ 屠夫「铁牛」"
		lbl.position = Vector3(0.0, 2.55, -enter_radius + 0.25)
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.font_size = 44
		lbl.modulate = Color(1.0, 0.42, 0.34)
		lbl.outline_size = 10
		lbl.outline_modulate = Color(0.08, 0.02, 0.02)
		add_child(lbl)


func _process(delta: float) -> void:
	_pulse_time += delta
	if _ring_mesh != null and is_instance_valid(_ring_mesh):
		var s := 1.0 + 0.03 * sin(_pulse_time * 3.8)
		_ring_mesh.scale = Vector3(s, 1.0, s)
	if _player_ref == null or not is_instance_valid(_player_ref):
		if is_inside_tree():
			_player_ref = get_tree().get_first_node_in_group("player") as CharacterBody3D
		return
	check_player_distance(_player_ref.global_position)


## 纯可测的距离检测：外圈弹出警告，内圈直接发出开战请求
func check_player_distance(player_pos: Vector3) -> void:
	if _launch_locked:
		return
	var d_xz: float = Vector2(player_pos.x - global_position.x, player_pos.z - global_position.z).length()
	if d_xz <= enter_radius:
		_launch_locked = true
		boss_challenge_requested.emit()
		return
	if d_xz <= warn_radius:
		if not _is_warning:
			_is_warning = true
			player_warned.emit(warn_text)
	elif _is_warning:
		_is_warning = false
		player_left_zone.emit()


func reset_trigger() -> void:
	_launch_locked = false
	_is_warning = false


func is_non_pickup_interactable() -> bool:
	return true


func get_interaction_prompt() -> String:
	return interact_prompt


func on_pickup() -> void:
	on_interact()


func on_interact() -> void:
	if _launch_locked:
		return
	_launch_locked = true
	boss_challenge_requested.emit()
