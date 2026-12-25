## 居民 / 丧尸通用外观派生工厂（NpcVariantFactory）
##
## 基于 4 套 A-Pose 绑骨基础原型（uncle / aunt / youth_male / youth_female）：
## - 通过 npc_variant.gdshader 实现上衣/下装双区独立换色、肤色保护与发色微调（零贴图拷贝开销）
## - 支持轻量化体型微调（身高/肩宽）与随身配件挂载（草帽/鸭舌帽/斜挎包/竹篮）
## - 支持一键切换为生存模式丧尸感染态（青灰腐败肤色 + 衣物褪色污渍 + 血斑 + 受击闪白）
## - 自动构建 Idle / Walk / Run / Interact 的 AnimationTree 状态机
class_name NpcVariantFactory
extends RefCounted

const VARIANT_SHADER := preload("res://assets/shaders/npc_variant.gdshader")

const BASE_PROTOTYPES := {
	"uncle": {
		"path": "res://assets/models/npcs/npc_villager_uncle_base.glb",
		"label": "男村民",
		"height": 1.72,
		"allow_apron_care": false,
	},
	"aunt": {
		"path": "res://assets/models/npcs/npc_villager_aunt_base.glb",
		"label": "女村民",
		"height": 1.62,
		"allow_apron_care": true,
	},
	"youth_male": {
		"path": "res://assets/models/npcs/npc_town_youth_male_base.glb",
		"label": "镇上青年",
		"height": 1.75,
		"allow_apron_care": false,
	},
	"youth_female": {
		"path": "res://assets/models/npcs/npc_town_youth_female_base.glb",
		"label": "镇上姑娘",
		"height": 1.64,
		"allow_apron_care": false,
	},
}

const UPPER_PALETTE := [
	{"color": Color(1.0, 1.0, 1.0), "blend": 0.0},
	{"color": Color(0.36, 0.44, 0.30), "blend": 0.78}, # 军绿工装
	{"color": Color(0.56, 0.24, 0.22), "blend": 0.76}, # 砖红/枣红
	{"color": Color(0.24, 0.33, 0.46), "blend": 0.80}, # 藏青蓝
	{"color": Color(0.72, 0.64, 0.48), "blend": 0.72}, # 卡其米棕
	{"color": Color(0.34, 0.36, 0.40), "blend": 0.78}, # 深灰棉布
	{"color": Color(0.62, 0.46, 0.28), "blend": 0.74}, # 驼色外套
	{"color": Color(0.26, 0.44, 0.46), "blend": 0.76}, # 灰青色
	{"color": Color(0.80, 0.78, 0.74), "blend": 0.62}, # 浅麻白
]

const LOWER_PALETTE := [
	{"color": Color(1.0, 1.0, 1.0), "blend": 0.0},
	{"color": Color(0.18, 0.22, 0.30), "blend": 0.80}, # 深藏蓝裤
	{"color": Color(0.26, 0.25, 0.24), "blend": 0.78}, # 深灰黑
	{"color": Color(0.42, 0.36, 0.28), "blend": 0.76}, # 土褐农活裤
	{"color": Color(0.30, 0.40, 0.54), "blend": 0.75}, # 水洗牛仔蓝
	{"color": Color(0.54, 0.49, 0.40), "blend": 0.72}, # 浅卡其长裤
]

const HAIR_PALETTE := [
	Color(1.0, 1.0, 1.0),
	Color(0.82, 0.78, 0.74), # 略微发灰
	Color(0.66, 0.58, 0.52), # 深棕调
	Color(1.25, 1.25, 1.25), # 花白发丝提亮
]

static var _packed_cache: Dictionary = {}
static var _tex_cache: Dictionary = {}
static var _acc_meshes: Dictionary = {}


static func get_prototype_keys() -> Array[String]:
	return ["uncle", "aunt", "youth_male", "youth_female"]


static func build_random_recipe(seed_val: int, allowed_types: Array = [], is_zombie: bool = false) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(seed_val)
	var keys := get_prototype_keys()
	if not allowed_types.is_empty():
		var filtered: Array[String] = []
		for t in allowed_types:
			var ts := str(t)
			if BASE_PROTOTYPES.has(ts):
				filtered.append(ts)
		if not filtered.is_empty():
			keys = filtered

	var proto_id: String = keys[rng.randi() % keys.size()]
	var upper_pick: Dictionary = UPPER_PALETTE[rng.randi() % UPPER_PALETTE.size()]
	var lower_pick: Dictionary = LOWER_PALETTE[rng.randi() % LOWER_PALETTE.size()]
	var hair_idx := rng.randi() % HAIR_PALETTE.size()
	if proto_id in ["youth_male", "youth_female"] and hair_idx == 3:
		hair_idx = 0

	var acc := "none"
	if not is_zombie:
		var roll := rng.randf()
		if proto_id == "uncle":
			if roll < 0.28:
				acc = "straw_hat"
			elif roll < 0.44:
				acc = "cap"
		elif proto_id == "aunt":
			if roll < 0.24:
				acc = "straw_hat"
			elif roll < 0.42:
				acc = "headscarf"
		elif proto_id == "youth_male":
			if roll < 0.26:
				acc = "cap"
			elif roll < 0.48:
				acc = "sling_bag"
		elif proto_id == "youth_female":
			if roll < 0.34:
				acc = "sling_bag"

	var h_scale := rng.randf_range(0.96, 1.04)
	var w_scale := rng.randf_range(0.95, 1.06)

	return {
		"proto_id": proto_id,
		"upper_tint": upper_pick["color"],
		"upper_blend": upper_pick["blend"],
		"lower_tint": lower_pick["color"],
		"lower_blend": lower_pick["blend"],
		"hair_tint": HAIR_PALETTE[hair_idx],
		"skin_warmth": rng.randf_range(0.92, 1.08),
		"scale": Vector3(w_scale, h_scale, w_scale),
		"accessory": acc,
		"infection_amount": 1.0 if is_zombie else 0.0,
		"grime_tint": Color(rng.randf_range(0.18, 0.29), rng.randf_range(0.22, 0.31), rng.randf_range(0.14, 0.24)),
	}


static func instantiate_variant(recipe: Dictionary, tag: String = "npc") -> Dictionary:
	var proto_id := str(recipe.get("proto_id", "uncle"))
	if not BASE_PROTOTYPES.has(proto_id):
		proto_id = "uncle"
	var proto_info: Dictionary = BASE_PROTOTYPES[proto_id]
	var glb_path := str(proto_info["path"])

	var packed := _load_packed_cached(glb_path)
	if packed == null:
		return {"ok": false}

	var root := packed.instantiate() as Node3D
	if root == null:
		return {"ok": false}
	root.name = "Variant_" + proto_id + "_" + tag
	var scale_v: Vector3 = recipe.get("scale", Vector3.ONE)
	root.scale = scale_v

	var mats: Array[ShaderMaterial] = []
	var meshes: Array[MeshInstance3D] = []
	var anim_player: AnimationPlayer = null
	var skeleton: Skeleton3D = null

	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		for ch in cur.get_children():
			stack.append(ch)
		if cur is AnimationPlayer and anim_player == null:
			anim_player = cur as AnimationPlayer
		elif cur is Skeleton3D and skeleton == null:
			skeleton = cur as Skeleton3D
		elif cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			if "icosphere" in mi.name.to_lower():
				mi.visible = false
				continue
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			meshes.append(mi)
			var is_head := ("head" in mi.name.to_lower())
			var smat := _make_variant_shader_material(glb_path, mi, is_head, recipe)
			if smat != null:
				mi.material_override = smat
				mats.append(smat)

	# 挂载随身小配件（草帽 / 鸭舌帽 / 头巾 / 斜挎包）
	var acc_name := str(recipe.get("accessory", "none"))
	if skeleton != null and acc_name != "none":
		_attach_accessory(skeleton, acc_name, recipe)

	var anim_info := _setup_animation_tree(root, anim_player, tag)
	var anim_tree := anim_info.get("anim_tree") as AnimationTree
	var is_zombie := float(recipe.get("infection_amount", 0.0)) > 0.5
	if not is_zombie and anim_tree != null and skeleton != null:
		attach_natural_arm_relax(anim_tree, skeleton)

	return {
		"ok": true,
		"proto_id": proto_id,
		"label": str(proto_info["label"]),
		"height": float(proto_info["height"]) * scale_v.y,
		"root": root,
		"skeleton": skeleton,
		"meshes": meshes,
		"materials": mats,
		"anim_player": anim_player,
		"anim_tree": anim_tree,
		"playback": anim_info.get("playback"),
	}


## 为 A-Pose 生成的角色自动收拢双臂并微弯手肘，消除“张手走”的僵硬感（同时可用于普通剧情 NPC）
static func attach_natural_arm_relax(mixer: AnimationMixer, skel: Skeleton3D) -> void:
	if mixer == null or skel == null or not mixer.has_signal("mixer_applied"):
		return
	var uarm_l := skel.find_bone("UpperArm.L")
	var uarm_r := skel.find_bone("UpperArm.R")
	var larm_l := skel.find_bone("LowerArm.L")
	var larm_r := skel.find_bone("LowerArm.R")
	var hand_l := skel.find_bone("Hand.L")
	var hand_r := skel.find_bone("Hand.R")
	if uarm_l == -1 and uarm_r == -1:
		return

	var cb := func() -> void:
		if not is_instance_valid(skel):
			return
		# 上臂内收 11.5°（从展开 A-Pose 精准收拢至身侧 ±0.22~0.24m，不穿入衣摆），并给手肘 12° 自然微弯
		_apply_world_bone_rot(skel, uarm_l, Basis(Vector3.BACK, deg_to_rad(11.5)))
		_apply_world_bone_rot(skel, uarm_r, Basis(Vector3.BACK, deg_to_rad(-11.5)))
		_apply_world_bone_rot(skel, larm_l, Basis(Vector3.RIGHT, deg_to_rad(-12.0)))
		_apply_world_bone_rot(skel, larm_r, Basis(Vector3.RIGHT, deg_to_rad(-12.0)))
		_apply_world_bone_rot(skel, hand_l, Basis(Vector3.BACK, deg_to_rad(4.0)))
		_apply_world_bone_rot(skel, hand_r, Basis(Vector3.BACK, deg_to_rad(-4.0)))

	if not mixer.mixer_applied.is_connected(cb):
		mixer.mixer_applied.connect(cb)


static func _apply_world_bone_rot(skel: Skeleton3D, bone_idx: int, world_delta_basis: Basis) -> void:
	if bone_idx == -1:
		return
	var parent_idx := skel.get_bone_parent(bone_idx)
	var b_base := skel.get_bone_global_pose(parent_idx).basis if parent_idx != -1 else Basis.IDENTITY
	var local_delta := Quaternion((b_base.inverse() * world_delta_basis * b_base).orthonormalized())
	var cur_rot := skel.get_bone_pose_rotation(bone_idx)
	skel.set_bone_pose_rotation(bone_idx, local_delta * cur_rot)


static func set_infection(materials: Array, amount: float) -> void:
	var clamped := clampf(amount, 0.0, 1.0)
	for m in materials:
		if m is ShaderMaterial:
			(m as ShaderMaterial).set_shader_parameter("infection_amount", clamped)


static func set_hit_flash(materials: Array, amount: float) -> void:
	var clamped := clampf(amount, 0.0, 1.0)
	for m in materials:
		if m is ShaderMaterial:
			(m as ShaderMaterial).set_shader_parameter("hit_flash", clamped)


static func set_boss_aura(materials: Array, strength: float, aura_color: Color = Color(0.88, 0.14, 0.08)) -> void:
	var clamped := clampf(strength, 0.0, 2.5)
	for m in materials:
		if m is ShaderMaterial:
			(m as ShaderMaterial).set_shader_parameter("boss_aura_strength", clamped)
			(m as ShaderMaterial).set_shader_parameter("boss_aura_color", aura_color)


static func _load_packed_cached(glb_path: String) -> PackedScene:
	if _packed_cache.has(glb_path):
		return _packed_cache[glb_path] as PackedScene
	if not ResourceLoader.exists(glb_path):
		return null
	var packed := load(glb_path) as PackedScene
	if packed != null:
		_packed_cache[glb_path] = packed
	return packed


static func _make_variant_shader_material(glb_path: String, mi: MeshInstance3D, is_head: bool, recipe: Dictionary) -> ShaderMaterial:
	var cache_key := "%s_%s" % [glb_path, "head" if is_head else "body"]
	if not _tex_cache.has(cache_key):
		var src_mat := mi.get_active_material(0)
		var tex_info := {
			"albedo": null,
			"normal": null,
			"roughness": null,
		}
		if src_mat is StandardMaterial3D:
			var std := src_mat as StandardMaterial3D
			tex_info["albedo"] = std.albedo_texture
			tex_info["normal"] = std.normal_texture
			tex_info["roughness"] = std.roughness_texture
		_tex_cache[cache_key] = tex_info

	var info: Dictionary = _tex_cache[cache_key]
	if info.get("albedo") == null:
		return null

	var smat := ShaderMaterial.new()
	smat.shader = VARIANT_SHADER
	smat.set_shader_parameter("albedo_tex", info["albedo"])
	if info.get("normal") != null:
		smat.set_shader_parameter("normal_tex", info["normal"])
	if info.get("roughness") != null:
		smat.set_shader_parameter("roughness_tex", info["roughness"])
	smat.set_shader_parameter("is_head", is_head)
	smat.set_shader_parameter("upper_tint", recipe.get("upper_tint", Color.WHITE))
	smat.set_shader_parameter("upper_blend", float(recipe.get("upper_blend", 0.0)))
	smat.set_shader_parameter("lower_tint", recipe.get("lower_tint", Color.WHITE))
	smat.set_shader_parameter("lower_blend", float(recipe.get("lower_blend", 0.0)))
	smat.set_shader_parameter("hair_tint", recipe.get("hair_tint", Color.WHITE))
	smat.set_shader_parameter("skin_warmth", float(recipe.get("skin_warmth", 1.0)))
	smat.set_shader_parameter("infection_amount", float(recipe.get("infection_amount", 0.0)))
	smat.set_shader_parameter("grime_tint", recipe.get("grime_tint", Color(0.24, 0.27, 0.19)))
	smat.set_shader_parameter("hit_flash", 0.0)
	return smat


static func _attach_accessory(skeleton: Skeleton3D, acc_name: String, recipe: Dictionary) -> void:
	if acc_name == "straw_hat" or acc_name == "cap" or acc_name == "headscarf":
		if skeleton.find_bone("Head") == -1:
			return
		var ba := BoneAttachment3D.new()
		ba.name = "Acc_" + acc_name
		ba.bone_name = "Head"
		skeleton.add_child(ba)

		var mi := MeshInstance3D.new()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if acc_name == "straw_hat":
			var mesh := _get_or_create_straw_hat_mesh()
			mi.mesh = mesh
			mi.position = Vector3(0.0, 0.095, -0.005)
			var mat := StandardMaterial3D.new()
			mat.albedo_color = Color(0.76, 0.65, 0.38)
			mat.roughness = 0.92
			mi.material_override = mat
			ba.add_child(mi)
			var brim := MeshInstance3D.new()
			brim.mesh = _get_or_create_straw_brim_mesh()
			brim.position = Vector3(0.0, 0.068, -0.005)
			brim.material_override = mat
			ba.add_child(brim)
		elif acc_name == "cap":
			mi.mesh = _get_or_create_cap_crown_mesh()
			mi.position = Vector3(0.0, 0.088, 0.0)
			var cmat := StandardMaterial3D.new()
			cmat.albedo_color = (recipe.get("upper_tint", Color(0.25, 0.32, 0.44)) as Color).darkened(0.25)
			cmat.roughness = 0.85
			mi.material_override = cmat
			ba.add_child(mi)
			var visor := MeshInstance3D.new()
			visor.mesh = _get_or_create_cap_visor_mesh()
			visor.position = Vector3(0.0, 0.072, 0.115)
			visor.rotation_degrees.x = 12.0
			visor.material_override = cmat
			ba.add_child(visor)
		elif acc_name == "headscarf":
			mi.mesh = _get_or_create_headscarf_mesh()
			mi.position = Vector3(0.0, 0.078, -0.015)
			var hmat := StandardMaterial3D.new()
			hmat.albedo_color = Color(0.78, 0.34, 0.32)
			hmat.roughness = 0.88
			mi.material_override = hmat
			ba.add_child(mi)
	elif acc_name == "sling_bag":
		if skeleton.find_bone("Chest") == -1:
			return
		var ba := BoneAttachment3D.new()
		ba.name = "Acc_sling_bag"
		ba.bone_name = "Chest"
		skeleton.add_child(ba)
		var bag := MeshInstance3D.new()
		bag.mesh = _get_or_create_sling_bag_mesh()
		bag.position = Vector3(0.14, -0.18, -0.14)
		bag.rotation_degrees = Vector3(12.0, -18.0, 8.0)
		var bmat := StandardMaterial3D.new()
		bmat.albedo_color = Color(0.22, 0.23, 0.26)
		bmat.roughness = 0.82
		bag.material_override = bmat
		ba.add_child(bag)


static func _get_or_create_straw_hat_mesh() -> Mesh:
	if not _acc_meshes.has("straw_hat"):
		var m := CylinderMesh.new()
		m.top_radius = 0.095
		m.bottom_radius = 0.115
		m.height = 0.075
		m.radial_segments = 16
		_acc_meshes["straw_hat"] = m
	return _acc_meshes["straw_hat"]


static func _get_or_create_straw_brim_mesh() -> Mesh:
	if not _acc_meshes.has("straw_brim"):
		var m := CylinderMesh.new()
		m.top_radius = 0.225
		m.bottom_radius = 0.255
		m.height = 0.014
		m.radial_segments = 20
		_acc_meshes["straw_brim"] = m
	return _acc_meshes["straw_brim"]


static func _get_or_create_cap_crown_mesh() -> Mesh:
	if not _acc_meshes.has("cap_crown"):
		var m := SphereMesh.new()
		m.radius = 0.106
		m.height = 0.13
		m.radial_segments = 16
		m.rings = 8
		_acc_meshes["cap_crown"] = m
	return _acc_meshes["cap_crown"]


static func _get_or_create_cap_visor_mesh() -> Mesh:
	if not _acc_meshes.has("cap_visor"):
		var m := BoxMesh.new()
		m.size = Vector3(0.145, 0.012, 0.095)
		_acc_meshes["cap_visor"] = m
	return _acc_meshes["cap_visor"]


static func _get_or_create_headscarf_mesh() -> Mesh:
	if not _acc_meshes.has("headscarf"):
		var m := SphereMesh.new()
		m.radius = 0.112
		m.height = 0.135
		m.radial_segments = 14
		m.rings = 8
		_acc_meshes["headscarf"] = m
	return _acc_meshes["headscarf"]


static func _get_or_create_sling_bag_mesh() -> Mesh:
	if not _acc_meshes.has("sling_bag"):
		var m := BoxMesh.new()
		m.size = Vector3(0.11, 0.16, 0.20)
		_acc_meshes["sling_bag"] = m
	return _acc_meshes["sling_bag"]


static func _setup_animation_tree(model_root: Node3D, ap: AnimationPlayer, tag: String) -> Dictionary:
	if ap == null:
		return {"anim_tree": null, "playback": null}

	for anim_name in ap.get_animation_list():
		var anim := ap.get_animation(anim_name)
		if anim == null:
			continue
		if anim_name.to_lower() == "interact":
			anim.loop_mode = Animation.LOOP_NONE
		else:
			anim.loop_mode = Animation.LOOP_LINEAR

	var tree := AnimationTree.new()
	tree.name = "AnimationTree_" + tag
	var sm := AnimationNodeStateMachine.new()

	for cname in ["Idle", "Walk", "Run", "Interact"]:
		if ap.has_animation(cname):
			var node := AnimationNodeAnimation.new()
			node.animation = StringName(cname)
			sm.add_node(StringName(cname), node)

	var transitions := [
		["Start", "Idle", 0.0],
		["Idle", "Walk", 0.18], ["Walk", "Idle", 0.18],
		["Walk", "Run", 0.14], ["Run", "Walk", 0.14],
		["Idle", "Run", 0.16], ["Run", "Idle", 0.18],
		["Idle", "Interact", 0.12], ["Walk", "Interact", 0.12],
		["Interact", "Idle", 0.20],
	]
	for tr in transitions:
		var src := StringName(tr[0])
		var dst := StringName(tr[1])
		if (src == &"Start" or sm.has_node(src)) and sm.has_node(dst):
			var t := AnimationNodeStateMachineTransition.new()
			t.xfade_time = float(tr[2])
			if src == &"Start":
				t.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
			sm.add_transition(src, dst, t)

	tree.tree_root = sm
	model_root.add_child(tree)
	tree.anim_player = tree.get_path_to(ap)
	tree.active = true
	var playback = tree.get("parameters/playback")
	if playback != null and sm.has_node(&"Idle"):
		playback.travel(&"Idle")
	return {"anim_tree": tree, "playback": playback}
