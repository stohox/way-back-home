## 蕲春真实方言音频入库、博物馆原声展板与田六村/桥东市场行人靠近自动播音单元测试
extends GutTest


func before_each() -> void:
	GameState.is_combat_session = false
	GameState.reset_to_initial()
	EraController.current_era = "2008"
	TownResidentNpc._global_dialect_cooldown_msec = 0


func test_all_16_dialect_ogg_clips_exist_and_load() -> void:
	var f := FileAccess.open("res://data/qichun_dialect.json", FileAccess.READ)
	assert_not_null(f)
	var j := JSON.new()
	assert_eq(j.parse(f.get_as_text()), OK)
	var entries: Array = (j.data as Dictionary).get("entries", [])
	assert_eq(entries.size(), 16, "应配置 16 条蕲春方言原声词条")
	for e in entries:
		var apath := str((e as Dictionary).get("audio_path", ""))
		assert_false(apath.is_empty(), "每条方言都应绑定真实 audio_path")
		assert_true(ResourceLoader.exists(apath), "方言音频文件应存在: " + apath)
		var st := load(apath) as AudioStream
		assert_not_null(st, "方言音频应能正常加载为 AudioStream: " + apath)


func test_museum_dialect_plaque_plays_real_audio() -> void:
	var packed := load("res://scenes/locations/town_museum.tscn") as PackedScene
	var scene := packed.instantiate() as TownMuseumScene
	add_child_autofree(scene)
	await get_tree().process_frame

	scene.interact_dialect_plaque("mo_shi")
	assert_true(scene.dialect_plugin.is_unlocked("mo_shi"), "按 E 互动展板应解锁方言")
	assert_true(scene.dialect_plugin.is_voice_playing(), "按 E 互动博物馆方言展板应播放真实蕲春原声")


func test_tianliu_and_qiaodong_residents_play_dialect_voice_on_proximity() -> void:
	var fake_player := Node3D.new()
	fake_player.add_to_group("player")
	add_child_autofree(fake_player)

	var tl_npc := TownResidentNpc.new()
	tl_npc.setup_resident("tl_test_villager", "田六村民", NpcVariantFactory.build_random_recipe(11), [Vector3.ZERO, Vector3(5, 0, 0)], true, 1.3)
	add_child_autofree(tl_npc)

	var qd_npc := TownResidentNpc.new()
	qd_npc.setup_resident("qd_test_shopper", "桥东街坊", NpcVariantFactory.build_random_recipe(22), [Vector3(20, 0, 0), Vector3(26, 0, 0)], true, 1.3)
	add_child_autofree(qd_npc)

	await get_tree().process_frame
	assert_true(tl_npc.has_dialect_voice(), "田六村行人应挂载蕲春方言空间播音器")
	assert_true(qd_npc.has_dialect_voice(), "桥东市场行人应挂载蕲春方言空间播音器")

	fake_player.global_position = tl_npc.global_position + Vector3(2.2, 0.0, 0.0)
	tl_npc._physics_process(0.05)
	assert_true(tl_npc._voice_player_3d.playing, "玩家靠近田六村行人 6.2m 内应自动播放真实蕲春方言")
	assert_true(tl_npc._speech_label.visible and tl_npc._speech_label.text.begins_with("🔊"), "播放方言时应弹出同步台词气泡")

	# 验证桥东市场行人也能正常播放独立原声池
	TownResidentNpc._global_dialect_cooldown_msec = 0
	assert_true(qd_npc.play_dialect_voice(0), "桥东市场行人应能播放桥东专属方言原声")
