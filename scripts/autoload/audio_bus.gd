## 音频总线 autoload 单例
##
## 三轨音频路由：Narration（旁白）、Ambience（环境音）、Music（背景音乐）。
## 支持：
##   1. 外部资源自动优先（.ogg 优先于 .wav，方便直接放入 CC0 素材零改代码替换）
##   2. 脚步声/常用 SFX 多变体随机防重复（如 sfx_step_dirt_01..04.ogg/.wav）
##   3. 分槽位 BGM（menu / 2008 / 2026 / combat）与回退到默认钢琴曲
##   4. 无外部素材时回退到 AmbientAudioSynth 程序化合成占位循环音/短音效
##   5. 淡入淡出仅作用于单播放器 volume_db，绝不覆盖用户在设置菜单调节的 Bus 音量
extends Node

const BUS_NARRATION := "Narration"
const BUS_AMBIENCE := "Ambience"
const BUS_MUSIC := "Music"

const AMBIENCE_CANDIDATES := {
	"2008": [
		"res://assets/audio/ambience/amb_2008_summer.ogg",
		"res://assets/audio/ambience/amb_2008_summer.wav",
	],
	"2026": [
		"res://assets/audio/ambience/amb_2026_dusk.ogg",
		"res://assets/audio/ambience/amb_2026_dusk.wav",
	],
	"amb_paddy_wind": [
		"res://assets/audio/ambience/amb_paddy_wind.ogg",
		"res://assets/audio/ambience/amb_paddy_wind.wav",
	],
	"amb_river_water": [
		"res://assets/audio/ambience/amb_river_water.ogg",
		"res://assets/audio/ambience/amb_river_water.wav",
	],
	"amb_market_crowd": [
		"res://assets/audio/ambience/amb_market_crowd.ogg",
		"res://assets/audio/ambience/amb_market_crowd.wav",
	],
	"amb_nightmarket_bbq": [
		"res://assets/audio/ambience/amb_nightmarket_bbq.ogg",
		"res://assets/audio/ambience/amb_nightmarket_bbq.wav",
	],
	"amb_school_yard": [
		"res://assets/audio/ambience/amb_school_yard.ogg",
		"res://assets/audio/ambience/amb_school_yard.wav",
	],
	"veh_car_engine": [
		"res://assets/audio/vehicles/veh_car_engine.ogg",
		"res://assets/audio/vehicles/veh_car_engine.wav",
	],
	"veh_moto_engine": [
		"res://assets/audio/vehicles/veh_moto_engine.ogg",
		"res://assets/audio/vehicles/veh_moto_engine.wav",
	],
	"veh_bike_freewheel": [
		"res://assets/audio/vehicles/veh_bike_freewheel.ogg",
		"res://assets/audio/vehicles/veh_bike_freewheel.wav",
	],
}

const BGM_CANDIDATES := {
	"menu": [
		"res://assets/audio/music/bgm_menu.ogg",
		"res://assets/audio/music/bgm_menu.mp3",
		"res://assets/audio/music/bgm_2008.mp3",
	],
	"2008": [
		"res://assets/audio/music/bgm_2008.ogg",
		"res://assets/audio/music/bgm_2008.mp3",
	],
	"2026": [
		"res://assets/audio/music/bgm_2026.ogg",
		"res://assets/audio/music/bgm_2026.mp3",
	],
	"night": [
		"res://assets/audio/music/bgm_night_combat.ogg",
		"res://assets/audio/music/bgm_night_combat.mp3",
		"res://assets/audio/music/bgm_night_combat.wav",
		"res://assets/audio/music/bgm_2026.mp3",
	],
	"combat": [
		"res://assets/audio/music/bgm_combat.ogg",
		"res://assets/audio/music/bgm_combat.mp3",
		"res://assets/audio/music/bgm_night_combat.wav",
	],
	"temple": [
		"res://assets/audio/music/bgm_buddhist_chant.ogg",
		"res://assets/audio/music/bgm_buddhist_chant.mp3",
		"res://assets/audio/music/bgm_buddhist_chant.wav",
	],
}

const SFX_BASE_PATHS := {
	"travel": "res://assets/audio/sfx/sfx_travel_whoosh",
	"pickup": "res://assets/audio/sfx/sfx_pickup_memory",
	"step_dirt": "res://assets/audio/sfx/sfx_step_dirt",
	"step_concrete": "res://assets/audio/sfx/sfx_step_concrete",
	"step_grass": "res://assets/audio/sfx/sfx_step_grass",
	"step_wood": "res://assets/audio/sfx/sfx_step_wood",
	"step_water": "res://assets/audio/sfx/sfx_step_water",
	"swim_stroke": "res://assets/audio/sfx/sfx_swim_stroke",
	"pistol_fire": "res://assets/audio/sfx/sfx_pistol_9mm",
	"shotgun_blast": "res://assets/audio/sfx/sfx_shotgun",
	"ui_click": "res://assets/audio/sfx/sfx_ui_click",
	"shutter": "res://assets/audio/sfx/sfx_camera_shutter",
	"car_horn": "res://assets/audio/vehicles/sfx_car_horn",
	"bike_bell": "res://assets/audio/vehicles/sfx_bike_bell",
	"school_bell": "res://assets/audio/ambience/sfx_school_bell",
	"temple_bell": "res://assets/audio/sfx/sfx_temple_bell",
}

const MAX_SFX_VARIANTS := 6

var _current_ambience: AudioStreamPlayer = null
var _current_ambience_era: String = ""
var _ambience_base_db: float = -4.0
var _global_ambience_scale: float = 1.0
var _ambience_fade_tween: Tween = null
var _current_music: AudioStreamPlayer = null
var _current_music_path: String = ""
var _current_music_slot: String = ""
var _music_fade_tween: Tween = null
var _global_music_scale: float = 1.0
var _music_duck_sources: Dictionary = {}
var _music_base_db: float = -11.0
var _loop_cache: Dictionary = {}
var _sfx_variants_cache: Dictionary = {}
var _last_sfx_variant: Dictionary = {}
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_ensure_audio_buses()
	EraController.transition_started.connect(_on_travel_started)
	EraController.era_changed.connect(_on_era_changed)


func _ensure_audio_buses() -> void:
	for bus_name in [BUS_NARRATION, BUS_AMBIENCE, BUS_MUSIC]:
		if AudioServer.get_bus_index(bus_name) == -1:
			AudioServer.add_bus()
			var idx := AudioServer.get_bus_count() - 1
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, "Master")


func _resolve_first_existing(candidates: Array) -> String:
	for p in candidates:
		var path := str(p)
		if not path.is_empty() and ResourceLoader.exists(path):
			return path
	return ""


func _load_looping_stream(path: String) -> AudioStream:
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	if _loop_cache.has(path):
		return _loop_cache[path] as AudioStream
	var res := load(path)
	var out: AudioStream = res
	if res is AudioStreamWAV:
		var wav := res.duplicate() as AudioStreamWAV
		var bytes_per_frame := 2
		if wav.format == AudioStreamWAV.FORMAT_8_BITS:
			bytes_per_frame = 1
		if wav.stereo:
			bytes_per_frame *= 2
		if bytes_per_frame > 0 and wav.data.size() > bytes_per_frame * 32:
			var orig_data: PackedByteArray = wav.data
			var total_frames: int = orig_data.size() / bytes_per_frame
			# 末尾追加 32 帧回绕保护并前移 loop_end，杜绝 Android AudioTrack 重采样越界 SIGSEGV
			var guard_bytes: int = 32 * bytes_per_frame
			var padded := PackedByteArray()
			padded.resize(orig_data.size() + guard_bytes)
			for i in range(orig_data.size()):
				padded[i] = orig_data[i]
			for g in range(guard_bytes):
				padded[orig_data.size() + g] = orig_data[g % orig_data.size()]
			wav.data = padded
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			wav.loop_begin = 0
			wav.loop_end = maxi(1, total_frames - 16)
		out = wav
	elif res is AudioStreamOggVorbis:
		var ogg := res.duplicate() as AudioStreamOggVorbis
		ogg.loop = true
		out = ogg
	elif res is AudioStreamMP3:
		var mp3 := res.duplicate() as AudioStreamMP3
		mp3.loop = true
		out = mp3
	if out != null:
		_loop_cache[path] = out
	return out


## 获取可循环音频流（环境音 / 载具引擎）：优先外部 .ogg，其次 .wav，最后回退程序化合成音
func get_loop_stream(audio_id: String) -> AudioStream:
	var candidates: Array = AMBIENCE_CANDIDATES.get(audio_id, [])
	var found := _resolve_first_existing(candidates)
	if not found.is_empty():
		var ext_stream := _load_looping_stream(found)
		if ext_stream != null:
			return ext_stream
	if AmbientAudioSynth.has_id(audio_id):
		return AmbientAudioSynth.get_stream(audio_id)
	return null


## 获取某个循环/BGM/SFX 槽位的当前来源（用于排查与工具统计）
func describe_audio_source(category: String, audio_id: String) -> String:
	match category:
		"ambience", "vehicle":
			var found := _resolve_first_existing(AMBIENCE_CANDIDATES.get(audio_id, []))
			if not found.is_empty():
				return found
			return "synth:" + audio_id if AmbientAudioSynth.has_id(audio_id) else "missing"
		"music":
			var found_m := _resolve_first_existing(BGM_CANDIDATES.get(audio_id, []))
			return found_m if not found_m.is_empty() else "missing"
		"sfx":
			var base: String = SFX_BASE_PATHS.get(audio_id, "")
			if not base.is_empty():
				var vars := _collect_sfx_variants(audio_id)
				if not vars.is_empty():
					return str(vars[0].get("path", "")) if vars.size() == 1 else "%s (%d variants)" % [base, vars.size()]
			return "synth:" + audio_id if AmbientAudioSynth.has_id(audio_id) else "missing"
	return "unknown"


## 导出完整槽位状态字典（external / synth / missing）
func list_audio_status() -> Dictionary:
	var out := {"music": {}, "ambience": {}, "sfx": {}}
	for k in BGM_CANDIDATES.keys():
		out["music"][k] = describe_audio_source("music", str(k))
	for k in AMBIENCE_CANDIDATES.keys():
		out["ambience"][k] = describe_audio_source("ambience", str(k))
	for k in SFX_BASE_PATHS.keys():
		out["sfx"][k] = describe_audio_source("sfx", str(k))
	return out


## 主菜单仅播轻柔怀旧钢琴背景音乐（停止村庄环境音）
func ensure_menu_music() -> void:
	fade_out_ambience(0.4)
	_current_ambience_era = ""
	ensure_bgm_slot("menu")


## 进入游戏场景时确保对应年代环境音 + 背景音乐已平滑启动
func ensure_era_audio(era: String) -> void:
	ensure_bgm_slot(era)
	if _current_ambience != null and is_instance_valid(_current_ambience) and _current_ambience_era == era:
		return
	var amb_path := _resolve_first_existing(AMBIENCE_CANDIDATES.get(era, AMBIENCE_CANDIDATES["2008"]))
	var stream: AudioStream = _load_looping_stream(amb_path) if not amb_path.is_empty() else null
	if stream != null:
		_current_ambience_era = era
		play_ambience(stream, 0.9, amb_path)


## 按场景上下文自动切换背景音乐：通缉追捕/战斗→紧张钢琴；夜晚(19:00-05:30)→夜间钢琴；2008→童年曲目；2026→现代归乡曲目
func ensure_bgm_for_context(era: String, hour: float = 15.5, in_pursuit: bool = false) -> void:
	if in_pursuit:
		ensure_bgm_slot("combat")
	elif hour >= 19.0 or hour < 5.5:
		ensure_bgm_slot("night")
	else:
		ensure_bgm_slot(era)


## 按槽位播放背景音乐（"menu" / "2008" / "2026" / "night" / "combat"）；若解析到同一文件路径则保持不断播
func ensure_bgm_slot(slot: String) -> void:
	var candidates: Array = BGM_CANDIDATES.get(slot, BGM_CANDIDATES["2008"])
	var path := _resolve_first_existing(candidates)
	if path.is_empty():
		return
	if _current_music != null and is_instance_valid(_current_music) and _current_music.playing and _current_music_path == path:
		_current_music_slot = slot
		return
	var stream := _load_looping_stream(path)
	if stream != null:
		_current_music_slot = slot
		_current_music_path = path
		play_music(stream, 1.4, path)


func play_ambience(stream: AudioStream, fade_duration: float = 0.6, label_path: String = "") -> void:
	if stream == null:
		return
	if _current_ambience != null and is_instance_valid(_current_ambience):
		_fade_out_and_stop(_current_ambience, minf(fade_duration, 0.5))

	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.bus = BUS_AMBIENCE
	player.volume_db = -48.0
	add_child(player)
	player.play()
	_current_ambience = player

	var target_db := _calc_global_ambience_db()
	if _ambience_fade_tween != null and _ambience_fade_tween.is_valid():
		_ambience_fade_tween.kill()
	_ambience_fade_tween = create_tween()
	_ambience_fade_tween.tween_property(player, "volume_db", target_db, fade_duration)
	var shown := label_path if not label_path.is_empty() else stream.resource_path
	GameLogger.debug("播放环境音: %s" % (shown if not shown.is_empty() else "embedded_stream"))


## 根据当前所在区域动态缩放全局乡村底噪（如进入桥东市场/学校时压低并静音蝉鸣与麦浪）
func set_global_ambience_scale(scale: float) -> void:
	var clamped := clampf(scale, 0.0, 1.0)
	if absf(clamped - _global_ambience_scale) < 0.005:
		return
	_global_ambience_scale = clamped
	if _current_ambience != null and is_instance_valid(_current_ambience):
		if _ambience_fade_tween != null and _ambience_fade_tween.is_valid():
			_ambience_fade_tween.kill()
		_current_ambience.volume_db = _calc_global_ambience_db()


func get_global_ambience_scale() -> float:
	return _global_ambience_scale


func _calc_global_ambience_db() -> float:
	if _global_ambience_scale <= 0.01:
		return -48.0
	return lerpf(-48.0, _ambience_base_db, pow(_global_ambience_scale, 0.55))


func play_music(stream: AudioStream, fade_duration: float = 1.0, label_path: String = "") -> void:
	if stream == null:
		return
	if _current_music != null and is_instance_valid(_current_music):
		_fade_out_and_stop(_current_music, minf(fade_duration, 0.5))

	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.bus = BUS_MUSIC
	player.volume_db = -36.0
	add_child(player)
	player.play()
	_current_music = player

	var target_db := _calc_global_music_db()
	if _music_fade_tween != null and _music_fade_tween.is_valid():
		_music_fade_tween.kill()
	_music_fade_tween = create_tween()
	_music_fade_tween.tween_property(player, "volume_db", target_db, fade_duration)
	var shown := label_path if not label_path.is_empty() else stream.resource_path
	if not shown.is_empty():
		_current_music_path = shown
	GameLogger.debug("播放背景音乐: %s" % (shown if not shown.is_empty() else "embedded_stream"))


## 根据区域局部音乐（如老戏台黄梅戏）动态压低/恢复全局背景音乐，避免双曲混音打架
func set_global_music_scale(scale: float) -> void:
	var clamped := clampf(scale, 0.0, 1.0)
	if absf(clamped - _global_music_scale) < 0.005:
		return
	_global_music_scale = clamped
	if _current_music != null and is_instance_valid(_current_music):
		if _music_fade_tween != null and _music_fade_tween.is_valid():
			_music_fade_tween.kill()
		_current_music.volume_db = _calc_global_music_db()


func get_global_music_scale() -> float:
	return _global_music_scale


## 按来源键独立压低全局背景音乐（避免戏台与山顶寺庙等远距区域互相覆盖缩放值）
func set_music_duck(source_id: String, scale: float) -> void:
	if source_id.is_empty():
		return
	var clamped := clampf(scale, 0.0, 1.0)
	if clamped >= 0.995:
		if not _music_duck_sources.has(source_id):
			return
		_music_duck_sources.erase(source_id)
	else:
		var prev := float(_music_duck_sources.get(source_id, 1.0))
		if absf(clamped - prev) < 0.005:
			return
		_music_duck_sources[source_id] = clamped
	_apply_effective_music_volume()


func clear_music_duck(source_id: String) -> void:
	if _music_duck_sources.erase(source_id):
		_apply_effective_music_volume()


func get_effective_music_scale() -> float:
	var eff := _global_music_scale
	for v in _music_duck_sources.values():
		eff = minf(eff, float(v))
	return clampf(eff, 0.0, 1.0)


func _apply_effective_music_volume() -> void:
	if _current_music != null and is_instance_valid(_current_music):
		if _music_fade_tween != null and _music_fade_tween.is_valid():
			_music_fade_tween.kill()
		_current_music.volume_db = _calc_global_music_db()


func _calc_global_music_db() -> float:
	var eff := get_effective_music_scale()
	if eff <= 0.01:
		return -48.0
	return lerpf(-48.0, _music_base_db, pow(eff, 0.55))


func _collect_sfx_variants(sfx_name: String) -> Array:
	if _sfx_variants_cache.has(sfx_name):
		return _sfx_variants_cache[sfx_name] as Array
	var variants: Array = []
	var base: String = SFX_BASE_PATHS.get(sfx_name, "")
	if not base.is_empty():
		# 优先查找 _01.._06 多变体文件（.ogg 优先于 .wav）
		for idx in range(1, MAX_SFX_VARIANTS + 1):
			var chosen := _resolve_first_existing([
				"%s_%02d.ogg" % [base, idx],
				"%s_%02d.wav" % [base, idx],
			])
			if not chosen.is_empty():
				var st := load(chosen) as AudioStream
				if st != null:
					variants.append({"path": chosen, "stream": st})
		# 若没有编号变体，查找单文件（.ogg 优先于 .wav）
		if variants.is_empty():
			var single := _resolve_first_existing([base + ".ogg", base + ".wav"])
			if not single.is_empty():
				var st2 := load(single) as AudioStream
				if st2 != null:
					variants.append({"path": single, "stream": st2})
	_sfx_variants_cache[sfx_name] = variants
	return variants


func _pick_sfx_stream(sfx_name: String) -> AudioStream:
	var variants := _collect_sfx_variants(sfx_name)
	if not variants.is_empty():
		var idx := 0
		if variants.size() > 1:
			var prev_idx: int = int(_last_sfx_variant.get(sfx_name, -1))
			idx = _rng.randi_range(0, variants.size() - 1)
			if idx == prev_idx:
				idx = (idx + 1) % variants.size()
			_last_sfx_variant[sfx_name] = idx
		return variants[idx]["stream"] as AudioStream
	if AmbientAudioSynth.has_id(sfx_name):
		return AmbientAudioSynth.get_stream(sfx_name)
	return null


func get_bgm_stream(slot: String) -> AudioStream:
	var candidates: Array = BGM_CANDIDATES.get(slot, [])
	var path := _resolve_first_existing(candidates)
	return _load_looping_stream(path) if not path.is_empty() else null


## 播放一次性音效（穿越、拾取、脚步多变体、喇叭、车铃、校铃、寺庙钟声、UI）
func play_sfx(sfx_name: String, volume_db: float = -2.0, pitch_scale: float = 1.0) -> void:
	var stream := _pick_sfx_stream(sfx_name)
	if stream == null:
		return

	var p := AudioStreamPlayer.new()
	p.stream = stream
	var to_ambience := sfx_name.begins_with("step_") or sfx_name in ["swim_stroke", "pistol_fire", "shotgun_blast", "car_horn", "bike_bell", "school_bell", "temple_bell"]
	p.bus = BUS_AMBIENCE if to_ambience else "Master"
	p.volume_db = volume_db
	p.pitch_scale = pitch_scale
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


func fade_out_ambience(fade_duration: float = 0.35) -> void:
	if _current_ambience != null and is_instance_valid(_current_ambience):
		_fade_out_and_stop(_current_ambience, fade_duration)
		_current_ambience = null


func fade_out_music(fade_duration: float = 0.35) -> void:
	if _current_music != null and is_instance_valid(_current_music):
		_fade_out_and_stop(_current_music, fade_duration)
		_current_music = null
		_current_music_path = ""
		_current_music_slot = ""


func _on_travel_started() -> void:
	play_sfx("travel", -3.0)
	fade_out_ambience(0.35)
	_current_ambience_era = ""


func _on_era_changed(new_era: String) -> void:
	ensure_era_audio(new_era)


func _fade_out_and_stop(player: AudioStreamPlayer, duration: float) -> void:
	if not is_instance_valid(player):
		return
	var tw := create_tween()
	tw.tween_property(player, "volume_db", -40.0, duration)
	tw.tween_callback(func():
		if is_instance_valid(player):
			player.queue_free()
	)
