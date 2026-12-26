## test_audio_system.gd
##
## 音频架构与空间环境音单元测试：
##   - AmbientAudioSynth 全量循环音与短音效合成校验（含防削波峰值 & 响度一致性）
##   - AudioBus 外部资源解析、槽位状态统计与 SFX 播放兜底
##   - Master 总线防爆音 Limiter 检查
##   - TownAudioZones 懒加载、坐标权重、高度衰减、时段门控、年代区分与材质脚步判断
##   - TownVehicle 引擎音频与喇叭/车铃接线校验
extends GutTest


func before_each() -> void:
	EraController.current_era = "2008"


func _measure_wav(st: AudioStreamWAV) -> Dictionary:
	var data: PackedByteArray = st.data
	var n: int = data.size() / 2
	var peak := 0.0
	var sum_sq := 0.0
	for i in range(n):
		var s := float(data.decode_s16(i * 2)) / 32767.0
		var a := absf(s)
		if a > peak:
			peak = a
		sum_sq += s * s
	return {
		"peak": peak,
		"rms": sqrt(sum_sq / maxf(1.0, float(n))),
	}


func test_ambient_audio_synth_generates_balanced_streams() -> void:
	AmbientAudioSynth.clear_cache()
	for audio_id in AmbientAudioSynth.LOOP_IDS:
		var stream := AmbientAudioSynth.get_stream(audio_id)
		assert_not_null(stream, "循环占位音应能合成: " + audio_id)
		assert_gt(stream.data.size(), 1000, "循环音数据不应为空: " + audio_id)
		assert_eq(stream.loop_mode, AudioStreamWAV.LOOP_FORWARD, "应启用前向循环: " + audio_id)
		assert_gt(stream.loop_end, 0, "loop_end 应大于 0: " + audio_id)
		var total_frames: int = stream.data.size() / 2
		assert_lte(stream.loop_end, total_frames - 16, "loop_end 必须预留重采样保护余量防 Android SIGSEGV: " + audio_id)
		var m := _measure_wav(stream)
		assert_lt(float(m["peak"]), 0.55, "循环音峰值不应削波: " + audio_id)
		if audio_id.begins_with("amb_"):
			assert_between(float(m["rms"]), 0.025, 0.065, "环境音 RMS 应保持均衡: " + audio_id)

	for sfx_id in AmbientAudioSynth.SFX_IDS:
		var sfx := AmbientAudioSynth.get_stream(sfx_id)
		assert_not_null(sfx, "短音效占位应能合成: " + sfx_id)
		assert_gt(sfx.data.size(), 1000, "短音效数据不应为空: " + sfx_id)
		assert_eq(sfx.loop_mode, AudioStreamWAV.LOOP_DISABLED, "短音效不应循环: " + sfx_id)
		var ms := _measure_wav(sfx)
		assert_lt(float(ms["peak"]), 0.55, "短音效峰值不应削波: " + sfx_id)


func test_master_bus_has_limiter() -> void:
	var count := AudioServer.get_bus_effect_count(0)
	var has_limiter := false
	for i in range(count):
		if AudioServer.get_bus_effect(0, i) is AudioEffectLimiter:
			has_limiter = true
			break
	assert_true(has_limiter, "Master 总线应挂载 AudioEffectLimiter 防止叠加爆音")


func test_audio_bus_status_and_fallbacks() -> void:
	assert_not_null(AudioBus, "AudioBus autoload 应存在")
	var status: Dictionary = AudioBus.list_audio_status()
	assert_true(status.has("music"), "状态应包含 music")
	assert_true(status.has("ambience"), "状态应包含 ambience")
	assert_true(status.has("sfx"), "状态应包含 sfx")
	assert_ne(str(status["music"].get("2008", "missing")), "missing", "2008 BGM 槽位应有可播放资源")
	assert_true(str(status["music"].get("2008", "")).ends_with("bgm_2008.mp3"), "2008 BGM 应优先使用用户实录 bgm_2008.mp3")
	assert_true(str(status["music"].get("2026", "")).ends_with("bgm_2026.mp3"), "2026 BGM 应优先使用用户实录 bgm_2026.mp3")
	assert_true(str(status["music"].get("night", "")).ends_with("bgm_night_combat.wav"), "夜间 BGM 应使用 bgm_night_combat.wav")
	assert_true(str(status["music"].get("combat", "")).ends_with("bgm_combat.ogg"), "战斗/追捕 BGM 应优先使用 car_theft_101 (bgm_combat.ogg)")
	assert_ne(str(status["music"].get("combat", "missing")), "missing", "combat BGM 槽位应能回退")
	AudioBus.set_global_ambience_scale(0.0)
	assert_almost_eq(AudioBus.get_global_ambience_scale(), 0.0, 0.001, "全局乡村底噪支持归零压低")
	AudioBus.set_global_ambience_scale(1.0)
	assert_ne(str(status["ambience"].get("amb_paddy_wind", "missing")), "missing", "稻田风声应可用（外部或合成）")
	assert_ne(str(status["sfx"].get("car_horn", "missing")), "missing", "汽车喇叭应可用（外部或合成）")
	assert_ne(str(status["sfx"].get("bike_bell", "missing")), "missing", "自行车铃铛应可用（外部或合成）")
	for sfx_key in ["step_dirt", "step_concrete", "step_grass", "step_water", "swim_stroke"]:
		assert_true("4 variants" in str(status["sfx"].get(sfx_key, "")), "%s 应加载 4 个真实多变体 WAV" % sfx_key)
	for gun_key in ["pistol_fire", "shotgun_blast"]:
		assert_true("3 variants" in str(status["sfx"].get(gun_key, "")), "%s 应加载 3 个立体声室外回声枪声变体" % gun_key)

	var paddy_stream := AudioBus.get_loop_stream("amb_paddy_wind")
	assert_not_null(paddy_stream, "get_loop_stream 应返回有效流")
	var car_stream := AudioBus.get_loop_stream("veh_car_engine")
	assert_not_null(car_stream, "车辆引擎循环音应可用")


func test_town_audio_zones_lazy_altitude_hours_and_surfaces() -> void:
	var zones := TownAudioZones.new()
	assert_true(zones.load_config("res://data/town_audio_zones.json"), "town_audio_zones.json 应正常加载")
	assert_eq(zones.get_loaded_player_count(), 0, "加载配置后应保持懒加载（0 个预创建播放器）")
	var ids := zones.get_zone_ids()
	for expected_id in ["paddy_wind", "qishui_river", "qiaodong_market", "nightmarket_bbq", "central_school"]:
		assert_true(expected_id in ids, "应包含区域: " + expected_id)

	# 田六村稻田风声
	var w_paddy := zones.get_zone_weights_at(Vector3(-72.0, 0.0, -230.0), "2008", 15.0)
	assert_almost_eq(float(w_paddy["paddy_wind"]), 1.0, 0.01, "稻田中心权重应为 1.0")
	assert_eq(float(w_paddy["nightmarket_bbq"]), 0.0, "稻田远处夜市权重应为 0.0")

	# 桥东烧烤夜市：2008 关闭；2026 夜晚全量、白天极轻
	var w_bbq_2008 := zones.get_zone_weights_at(Vector3(54.5, 0.0, 79.0), "2008", 21.0)
	var w_bbq_night := zones.get_zone_weights_at(Vector3(54.5, 0.0, 79.0), "2026", 21.0)
	var w_bbq_day := zones.get_zone_weights_at(Vector3(54.5, 0.0, 79.0), "2026", 10.0)
	assert_eq(float(w_bbq_2008["nightmarket_bbq"]), 0.0, "2008 夜市不应播放炭火音")
	assert_almost_eq(float(w_bbq_night["nightmarket_bbq"]), 1.0, 0.01, "2026 夜晚夜市中心权重应为 1.0")
	assert_lt(float(w_bbq_day["nightmarket_bbq"]), 0.25, "2026 白天夜市炭火音应显著减弱")

	# 高度衰减（飞行 / 鸟瞰视角）：地面嘈杂退去，高空保留轻柔微风
	var w_high := zones.get_zone_weights_at(Vector3(54.5, 95.0, 79.0), "2026", 21.0)
	assert_almost_eq(float(w_high["nightmarket_bbq"]), 0.0, 0.01, "高空应听不到夜市炭火滋啦声")
	assert_almost_eq(float(w_high["qiaodong_market"]), 0.0, 0.01, "高空应衰减集市人声")
	assert_gt(float(w_high["paddy_wind"]), 0.25, "高空应保留柔和风声")

	# 桥东市场中心应播放集市环境音，并自动抑制稻田风声避免“逛市场还听见麦浪”
	var w_market := zones.get_zone_weights_at(Vector3(24.5, 0.0, 39.5), "2026", 15.5)
	assert_almost_eq(float(w_market["qiaodong_market"]), 1.0, 0.01, "桥东市场中心权重应为 1.0")
	assert_almost_eq(float(w_market["paddy_wind"]), 0.0, 0.01, "桥东市场内稻田风声应被抑制为 0")

	# 材质脚步判定
	assert_eq(zones.get_surface_step_sfx_at(Vector3(-52.5, 0.0, -28.0), "2026"), "step_water", "河滩应为水声脚步")
	assert_eq(zones.get_surface_step_sfx_at(Vector3(-16.0, 1.85, -14.5), "2026"), "step_wood", "桥面应为木质脚步")
	assert_eq(zones.get_surface_step_sfx_at(Vector3(-72.0, 0.0, -230.0), "2026"), "step_grass", "稻田边应为草地脚步")
	assert_eq(zones.get_surface_step_sfx_at(Vector3(-48.0, 0.0, -376.0), "2008"), "step_dirt", "2008 田六村应为泥土脚步")
	assert_eq(zones.get_surface_step_sfx_at(Vector3(122.0, 0.0, 151.0), "2026"), "step_concrete", "2026 校门水泥路应为水泥脚步")
	zones.free()


func test_town_vehicle_engine_audio_and_horn() -> void:
	var car := TownVehicle.new()
	car.vehicle_type = "car"
	add_child_autofree(car)
	await get_tree().process_frame
	var engine_node := car.get_node_or_null("EngineAudio") as AudioStreamPlayer
	assert_not_null(engine_node, "轿车应自动挂载 EngineAudio")
	assert_not_null(engine_node.stream, "EngineAudio 应有音频流")
	assert_eq(engine_node.bus, AudioBus.BUS_AMBIENCE, "引擎音应走 Ambience 总线")
	car.honk()

	var bike := TownVehicle.new()
	bike.vehicle_type = "bike"
	add_child_autofree(bike)
	await get_tree().process_frame
	var bike_engine := bike.get_node_or_null("EngineAudio") as AudioStreamPlayer
	assert_not_null(bike_engine, "自行车应自动挂载飞轮音效节点")
	bike.honk()
