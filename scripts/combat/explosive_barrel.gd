## 战斗模式可引爆工业油桶（ExplosiveBarrel）
##
## 挂载于独立生存战斗模式（CombatArenaScene）：
## - 使用轻量化 prop_fuel_barrel.glb 并涂覆工业红漆警示色，清晰辨识
## - 拥有独立 ENEMY_HURTBOX，支持手枪/霰弹枪射击与消防斧劈砍引爆
## - 爆炸瞬间对 4.6m 内敌方造成 95 点高额爆发 + 115 点架势崩溃（可直接打断精英 Boss 霸体并炸出硬直！）
##   并点燃 3.5 秒残余火焰灼烧区
class_name ExplosiveBarrel
extends StaticBody3D

signal detonated(barrel_pos: Vector3, radius: float, damage: float, poise_damage: float)

const BARREL_MODEL_PATH := "res://assets/models/props_opt/prop_fuel_barrel.glb"

@export var max_hp: float = 18.0
@export var blast_radius: float = 4.6
@export var blast_damage: float = 95.0
@export var blast_poise_damage: float = 115.0

var hp: float = 18.0
var is_detonated: bool = false
var _visual_root: Node3D = null
var _body_col: CollisionShape3D = null
var _hurtbox: Hurtbox3D = null
var _hurt_col: CollisionShape3D = null
var _last_attack_id: int = -1


func _ready() -> void:
	collision_layer = CombatLayers.WORLD
	collision_mask = 0
	add_to_group("combat_explosive_barrels")
	hp = max_hp
	_build_body()
	_build_visual()
	_build_hurtbox()


func _build_body() -> void:
	_body_col = CollisionShape3D.new()
	_body_col.name = "BodyCollision"
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.32
	cyl.height = 0.94
	_body_col.shape = cyl
	_body_col.position = Vector3(0.0, 0.47, 0.0)
	add_child(_body_col)


func _build_visual() -> void:
	_visual_root = Node3D.new()
	_visual_root.name = "VisualRoot"
	add_child(_visual_root)

	var loaded_ok := false
	if ResourceLoader.exists(BARREL_MODEL_PATH):
		var packed := load(BARREL_MODEL_PATH) as PackedScene
		if packed != null:
			var inst := packed.instantiate() as Node3D
			if inst != null:
				_visual_root.add_child(inst)
				_tint_barrel_red(inst)
				loaded_ok = true
	if not loaded_ok:
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.30
		cm.bottom_radius = 0.30
		cm.height = 0.92
		mi.mesh = cm
		mi.position = Vector3(0.0, 0.46, 0.0)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.76, 0.14, 0.10)
		mat.roughness = 0.52
		mat.metallic = 0.45
		mi.material_override = mat
		_visual_root.add_child(mi)

	# 醒目黄黑危险警示腰带（3A 克制工业语言，绝不用浮夸光环）
	var band := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.312
	bm.bottom_radius = 0.312
	bm.height = 0.12
	band.mesh = bm
	band.position = Vector3(0.0, 0.52, 0.0)
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.92, 0.68, 0.12)
	bmat.roughness = 0.62
	bmat.emission_enabled = true
	bmat.emission = Color(0.75, 0.25, 0.04)
	bmat.emission_energy_multiplier = 0.28
	band.material_override = bmat
	_visual_root.add_child(band)


func _tint_barrel_red(root_node: Node) -> void:
	for ch in root_node.get_children():
		if ch is MeshInstance3D:
			var mi := ch as MeshInstance3D
			if mi.mesh != null:
				for si in range(mi.mesh.get_surface_count()):
					var src := mi.get_active_material(si)
					var mat: StandardMaterial3D
					if src is StandardMaterial3D:
						mat = (src as StandardMaterial3D).duplicate() as StandardMaterial3D
					else:
						mat = StandardMaterial3D.new()
					mat.albedo_color = Color(0.84, 0.20, 0.14)
					mat.roughness = 0.56
					mat.metallic = 0.40
					mi.set_surface_override_material(si, mat)
		_tint_barrel_red(ch)


func _build_hurtbox() -> void:
	_hurtbox = Hurtbox3D.new()
	_hurtbox.name = "BarrelHurtbox"
	add_child(_hurtbox)
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.42
	cyl.height = 1.05
	_hurtbox.setup(self, DamageEvent.HitZone.TORSO, cyl, Vector3(0.0, 0.52, 0.0), CombatLayers.ENEMY_HURTBOX)
	_hurt_col = _hurtbox.get_node_or_null("CollisionShape3D") as CollisionShape3D


func is_active() -> bool:
	return not is_detonated


func apply_damage(ev: DamageEvent) -> Dictionary:
	if is_detonated or ev == null:
		return {"applied": false, "final_damage": 0.0, "killed": false, "broke_poise": false}
	if ev.attack_id >= 0 and ev.attack_id == _last_attack_id:
		return {"applied": false, "final_damage": 0.0, "killed": false, "broke_poise": false}
	_last_attack_id = ev.attack_id

	var dmg := maxf(1.0, ev.base_damage)
	hp = maxf(0.0, hp - dmg)
	var killed := hp <= 0.0
	if killed:
		_trigger_detonation()
	else:
		# 受击轻微晃动并泛起火星提示快爆了
		if _visual_root != null:
			var tw := create_tween()
			tw.tween_property(_visual_root, "rotation:z", deg_to_rad(5.5), 0.05)
			tw.tween_property(_visual_root, "rotation:z", 0.0, 0.12)
	return {
		"applied": true,
		"final_damage": dmg,
		"killed": killed,
		"broke_poise": killed,
	}


func _trigger_detonation() -> void:
	if is_detonated:
		return
	is_detonated = true
	if _visual_root != null:
		_visual_root.visible = false
	if _body_col != null:
		_body_col.set_deferred("disabled", true)
	if _hurtbox != null:
		_hurtbox.set_deferred("monitorable", false)
		_hurtbox.set_deferred("monitoring", false)
	if _hurt_col != null:
		_hurt_col.set_deferred("disabled", true)
	detonated.emit(global_position, blast_radius, blast_damage, blast_poise_damage)


func reset_barrel() -> void:
	is_detonated = false
	hp = max_hp
	_last_attack_id = -1
	if _visual_root != null:
		_visual_root.visible = true
		_visual_root.rotation = Vector3.ZERO
	if _body_col != null:
		_body_col.disabled = false
	if _hurtbox != null:
		_hurtbox.monitorable = true
		_hurtbox.monitoring = true
	if _hurt_col != null:
		_hurt_col.disabled = false
