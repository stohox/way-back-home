## 开放小镇可拾取掉落物（LootDropPickup）
##
## 由倒地的警员 / 联防队员 / 镇民掉落：
##   - 靠近 1.65m 自动拾取，或对准按 E 拾取（兼容物理层 2 统一交互契约）
##   - 自动写入 GameState.backpack_items（支持同 ID 数量叠加）
##   - 若为现金掉落，同时入账 GameState.modules["wallet"]
##   - 超时（38s）自动清理，零内存泄漏
class_name LootDropPickup
extends Area3D

var item_id: String = "loose_change_2026"
var item_name: String = "零钱"
var item_desc: String = "街头拾得"
var era: String = "2026"
var amount: int = 1
var wallet_amount: int = 0
var accent_color: Color = Color(1.0, 0.84, 0.28)

var _visual: Node3D = null
var _label: Label3D = null
var _bob_phase: float = 0.0
var _age: float = 0.0
var _collected: bool = false
var _player: Node3D = null
const MAX_LIFETIME := 38.0
const AUTO_PICKUP_DIST := 1.65


func setup_loot(p_id: String, p_name: String, p_era: String, p_amount: int = 1, p_wallet: int = 0, p_color: Color = Color(1.0, 0.84, 0.28), p_desc: String = "") -> void:
	item_id = p_id
	item_name = p_name
	era = p_era
	amount = maxi(1, p_amount)
	wallet_amount = maxi(0, p_wallet)
	accent_color = p_color
	item_desc = p_desc if not p_desc.is_empty() else "街头掉落物"
	name = "Loot_" + p_id + "_" + str(randi() % 9999)


func _ready() -> void:
	collision_layer = 2
	collision_mask = 0
	add_to_group("loot_drops")
	_bob_phase = randf() * TAU

	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 0.58
	cs.shape = sh
	cs.position = Vector3(0.0, 0.38, 0.0)
	add_child(cs)

	_visual = Node3D.new()
	add_child(_visual)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = accent_color
	mat.emission_enabled = true
	mat.emission = accent_color
	mat.emission_energy_multiplier = 1.25
	mat.roughness = 0.32

	var body := MeshInstance3D.new()
	if wallet_amount > 0:
		var cm := CylinderMesh.new()
		cm.top_radius = 0.16
		cm.bottom_radius = 0.16
		cm.height = 0.06
		body.mesh = cm
		body.rotation_degrees.z = 75.0
	else:
		var bm := BoxMesh.new()
		bm.size = Vector3(0.24, 0.20, 0.24)
		body.mesh = bm
	body.position = Vector3(0.0, 0.34, 0.0)
	body.material_override = mat
	_visual.add_child(body)

	var ring := MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.top_radius = 0.34
	rm.bottom_radius = 0.38
	rm.height = 0.015
	ring.mesh = rm
	ring.position = Vector3(0.0, 0.02, 0.0)
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = Color(accent_color.r, accent_color.g, accent_color.b, 0.55)
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rmat.emission_enabled = true
	rmat.emission = accent_color
	rmat.emission_energy_multiplier = 0.9
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring.material_override = rmat
	add_child(ring)

	_label = Label3D.new()
	var count_txt := " +%d" % wallet_amount if wallet_amount > 0 else (" ×%d" % amount if amount > 1 else "")
	_label.text = "%s%s" % [item_name, count_txt]
	_label.position = Vector3(0.0, 0.78, 0.0)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 34
	_label.pixel_size = 0.0024
	_label.outline_size = 5
	_label.modulate = Color(1.0, 0.96, 0.80, 1.0)
	_label.outline_modulate = Color(0.08, 0.08, 0.12, 0.88)
	add_child(_label)


func _physics_process(delta: float) -> void:
	if _collected:
		return
	_age += delta
	if _age >= MAX_LIFETIME:
		queue_free()
		return
	_bob_phase += delta * 3.4
	if _visual != null:
		_visual.position.y = sin(_bob_phase) * 0.07
		_visual.rotation.y += delta * 1.9

	if _player == null or not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player") as Node3D if is_inside_tree() else null
	if _player != null:
		var d := Vector2(_player.global_position.x - global_position.x, _player.global_position.z - global_position.z).length()
		var dy := absf(_player.global_position.y - global_position.y)
		if d <= AUTO_PICKUP_DIST and dy <= 1.8:
			collect()


func is_non_pickup_interactable() -> bool:
	return true


func get_interaction_prompt() -> String:
	var count_txt := " +%d" % wallet_amount if wallet_amount > 0 else (" ×%d" % amount if amount > 1 else "")
	return "按 E 拾取 %s%s" % [item_name, count_txt]


func on_pickup() -> void:
	collect()


func collect() -> bool:
	if _collected:
		return false
	_collected = true
	if GameState != null:
		if GameState.has_method("add_loot_item"):
			GameState.call("add_loot_item", item_id, item_name, era, amount, item_desc)
		if wallet_amount > 0 and GameState.has_method("get_module_value") and GameState.has_method("patch_module"):
			var field := "coin_2008" if era == "2008" else "rmb_2026"
			var cur := int(GameState.get_module_value("wallet", field, 0))
			GameState.patch_module("wallet", field, cur + wallet_amount, true)
	if AudioBus != null and AudioBus.has_method("play_sfx"):
		AudioBus.play_sfx("pickup", -3.0, 1.08)
	if is_inside_tree():
		var scene := get_tree().current_scene
		var hud := scene.get_node_or_null("HUD") if scene != null else null
		if hud != null and hud.has_method("show_toast"):
			var extra := "（钱包 +%d%s）" % [wallet_amount, "角" if era == "2008" else "元"] if wallet_amount > 0 else "（已放入背包 [B]）"
			hud.call("show_toast", "拾取：%s%s" % [item_name, extra], 2.4)
	queue_free()
	return true


static func spawn_drop(parent_node: Node, pos: Vector3, p_id: String, p_name: String, p_era: String, p_amount: int = 1, p_wallet: int = 0, p_color: Color = Color(1.0, 0.84, 0.28), p_desc: String = "") -> LootDropPickup:
	if parent_node == null:
		return null
	var loot := LootDropPickup.new()
	loot.setup_loot(p_id, p_name, p_era, p_amount, p_wallet, p_color, p_desc)
	parent_node.add_child(loot)
	loot.global_position = pos + Vector3(randf_range(-0.55, 0.55), 0.04, randf_range(-0.55, 0.55))
	return loot
