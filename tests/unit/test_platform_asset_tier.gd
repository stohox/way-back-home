extends GutTest

const PlatformAssetTierExportScript := preload("res://addons/platform_asset_tier/export_plugin.gd")

const DUAL_TIER_ASSETS := [
	"res://assets/models/buildings/bldg_opera_stage_2008.glb",
	"res://assets/models/buildings/bldg_tian_ancestral_hall.glb",
	"res://assets/models/buildings/bldg_police_station_2026.glb",
	"res://assets/models/props/statue_li_shizhen.glb",
	"res://assets/models/vehicles/veh_motorcycle_2008.glb",
	"res://assets/models/vehicles/veh_bicycle_2008.glb",
	"res://assets/models/vehicles/veh_driving_school_car_2026.glb",
	"res://assets/models/props/prop_opera_chair.glb",
	"res://assets/models/props/prop_bbq_stall_2008.glb",
	"res://assets/models/props/prop_pingpong_table_concrete.glb",
	"res://assets/models/props/prop_nightmarket_table_set.glb",
	"res://assets/models/characters/protagonist_custom_2008.glb",
	"res://assets/models/characters/protagonist_custom_2026.glb",
	"res://assets/models/characters/protagonist_xiaoying.glb",
	"res://assets/models/npcs/npc_kunkun_basketball.glb",
	"res://assets/models/npcs/npc_opera_huadan.glb",
	"res://assets/models/npcs/npc_opera_xiaosheng.glb",
	"res://assets/models/bosses/boss_qiaoxi.glb",
	"res://assets/models/weapons/boss_qiaoxi_halberd.glb",
	"res://assets/models/props/prop_boss_treasure_chest.glb",
	"res://assets/models/buildings/bldg_huailin_temple.glb",
	"res://assets/models/props/statue_maitreya_weituo.glb",
	"res://assets/models/props/statue_tianwang_east.glb",
	"res://assets/models/props/statue_shakyamuni_buddha.glb",
]


func test_mesh_lod_threshold_tiers() -> void:
	var eco := PlatformProfile.get_quality_preset("eco")
	var bal := PlatformProfile.get_quality_preset("balanced")
	var high := PlatformProfile.get_quality_preset("high")
	var ultra := PlatformProfile.get_quality_preset("ultra")

	assert_true(eco.has("mesh_lod_threshold"), "eco preset has mesh_lod_threshold")
	assert_lt(float(ultra["mesh_lod_threshold"]), float(high["mesh_lod_threshold"]), "ultra < high LOD threshold")
	assert_lt(float(high["mesh_lod_threshold"]), float(bal["mesh_lod_threshold"]), "high < balanced LOD threshold")
	assert_lt(float(bal["mesh_lod_threshold"]), float(eco["mesh_lod_threshold"]), "balanced < eco LOD threshold")

	var applied := PlatformProfile.apply_graphics(get_tree(), "balanced", 60)
	assert_almost_eq(float(applied.get("mesh_lod_threshold", -1.0)), 2.2, 0.01, "apply_graphics reports balanced LOD threshold")


func test_dual_tier_paths_and_sizes() -> void:
	var pc_total_bytes: int = 0
	var mob_total_bytes: int = 0

	for pc_path in DUAL_TIER_ASSETS:
		var mob_path := PlatformProfile.get_mobile_model_path(pc_path)
		assert_ne(mob_path, pc_path, "mobile path differs from pc path: %s" % pc_path)
		assert_true(FileAccess.file_exists(pc_path), "PC HQ exists: %s" % pc_path)
		assert_true(FileAccess.file_exists(mob_path), "Mobile exists: %s" % mob_path)

		assert_eq(PlatformProfile.resolve_model_path(pc_path, false), pc_path, "desktop resolves PC HQ: %s" % pc_path)
		assert_eq(PlatformProfile.resolve_model_path(pc_path, true), mob_path, "mobile resolves _mobile: %s" % pc_path)

		var pc_sz := FileAccess.get_file_as_bytes(pc_path).size()
		var mob_sz := FileAccess.get_file_as_bytes(mob_path).size()
		assert_gt(pc_sz, mob_sz, "PC HQ should be larger than mobile for %s (pc=%d mob=%d)" % [pc_path, pc_sz, mob_sz])
		pc_total_bytes += pc_sz
		mob_total_bytes += mob_sz

	gut.p("[DualTier] %d pairs total: PC=%.2f MB  Mobile=%.2f MB  Savings=%.2f MB" % [
		DUAL_TIER_ASSETS.size(),
		float(pc_total_bytes) / 1048576.0,
		float(mob_total_bytes) / 1048576.0,
		float(pc_total_bytes - mob_total_bytes) / 1048576.0,
	])


func test_platform_model_mount_pc_and_mobile() -> void:
	PlatformProfile.set_mobile_override_for_test(0)
	var mount_pc := PlatformModelMount.new()
	mount_pc.model_path = "res://assets/models/props/prop_opera_chair.glb"
	mount_pc.child_name = "ChairTest"
	add_child_autofree(mount_pc)
	assert_eq(mount_pc.get_loaded_path(), "res://assets/models/props/prop_opera_chair.glb", "mount loads PC HQ on desktop")
	assert_not_null(mount_pc.get_node_or_null("ChairTest"), "mount adds child node on desktop")

	PlatformProfile.set_mobile_override_for_test(1)
	var mount_mob := PlatformModelMount.new()
	mount_mob.model_path = "res://assets/models/props/prop_opera_chair.glb"
	mount_mob.child_name = "ChairTestMob"
	add_child_autofree(mount_mob)
	assert_eq(mount_mob.get_loaded_path(), "res://assets/models/props/prop_opera_chair_mobile.glb", "mount loads mobile on mobile")
	assert_not_null(mount_mob.get_node_or_null("ChairTestMob"), "mount adds child node on mobile")
	PlatformProfile.set_mobile_override_for_test(-1)


func test_export_plugin_script_compiles_and_initializes() -> void:
	assert_true(FileAccess.file_exists("res://addons/platform_asset_tier/plugin.cfg"), "plugin.cfg exists")
	assert_true(FileAccess.file_exists("res://addons/platform_asset_tier/plugin.gd"), "plugin.gd exists")
	assert_true(FileAccess.file_exists("res://addons/platform_asset_tier/export_plugin.gd"), "export_plugin.gd exists")
	var ep_src := FileAccess.get_file_as_string("res://addons/platform_asset_tier/export_plugin.gd")
	assert_true(ep_src.contains("extends EditorExportPlugin"), "export_plugin extends EditorExportPlugin")
	assert_true(ep_src.contains("_mobile.glb") and ep_src.contains("skip()"), "export_plugin skips alternate tier GLBs")
	var proj_cfg := FileAccess.get_file_as_string("res://project.godot")
	assert_true(proj_cfg.contains("res://addons/platform_asset_tier/plugin.cfg"), "plugin enabled in project.godot")
	if Engine.is_editor_hint():
		var ep = PlatformAssetTierExportScript.new()
		assert_not_null(ep, "EditorExportPlugin instantiates in editor runtime")
		assert_eq(ep.call("_get_name"), "PlatformAssetTier", "Export plugin name matches")
