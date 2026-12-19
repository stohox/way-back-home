## 音频总线 autoload 单例
##
## 三轨音频路由：Narration（旁白）、Ambience（环境音）、Music（背景音乐）。
## 淡入淡出仅作用于单播放器 volume_db，绝不覆盖用户在设置菜单调节的 Bus 音量。
extends Node

const BUS_NARRATION := "Narration"
const BUS_AMBIENCE := "Ambience"
const BUS_MUSIC := "Music"

const AMBIENCE_PATHS := {
	"2008": "res://assets/audio/ambience/amb_2008_summer.wav",
	"2026": "res://assets/audio/ambience/amb_2026_dusk.wav",
}
const BGM_PATH := "res://assets/audio/music/bgm_homecoming_piano.wav"
const SFX_PATHS := {
	"travel": "res://assets/audio/sfx/sfx_travel_whoosh.wav",
	"pickup": "res://assets/audio/sfx/sfx_pickup_memory.wav",
	"step_dirt": "res://assets/audio/sfx/sfx_step_dirt.wav",
	"step_concrete": "res://assets/audio/sfx/sfx_step_concrete.wav",
	"ui_click": "res://assets/audio/sfx/sfx_ui_click.wav",
	"shutter": "res://assets/audio/sfx/sfx_camera_shutter.wav",
}

var _current_ambience: AudioStreamPlayer = null
var _current_ambience_era: String = ""
var _current_music: AudioStreamPlayer = null
var _sfx_cache: Dictionary = {}


func _ready() -> void:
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


func _load_looping_wav(path: String) -> AudioStream:
	if not ResourceLoader.exists(path):
		return null
	var res := load(path)
	if res is AudioStreamWAV:
		var wav := res.duplicate() as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		# 16-bit PCM mono: 2 bytes/sample; stereo: 4 bytes/sample
		var bytes_per_frame := 2
		if wav.format == AudioStreamWAV.FORMAT_8_BITS:
			bytes_per_frame = 1
		if wav.stereo:
			bytes_per_frame *= 2
		if bytes_per_frame > 0 and wav.data.size() > 0:
			wav.loop_end = wav.data.size() / bytes_per_frame
		return wav
	return res


## 主菜单仅播轻柔怀旧钢琴背景音乐（停止村庄环境音）
func ensure_menu_music() -> void:
	fade_out_ambience(0.4)
	_current_ambience_era = ""
	_ensure_bgm_playing()


## 进入游戏场景时确保对应年代环境音 + 背景音乐已平滑启动
func ensure_era_audio(era: String) -> void:
	_ensure_bgm_playing()
	if _current_ambience != null and is_instance_valid(_current_ambience) and _current_ambience_era == era:
		return
	var amb_path: String = AMBIENCE_PATHS.get(era, AMBIENCE_PATHS["2008"])
	var stream := _load_looping_wav(amb_path)
	if stream != null:
		_current_ambience_era = era
		play_ambience(stream, 0.9)


func _ensure_bgm_playing() -> void:
	if _current_music != null and is_instance_valid(_current_music) and _current_music.playing:
		return
	var stream := _load_looping_wav(BGM_PATH)
	if stream != null:
		play_music(stream, 1.4)


func play_ambience(stream: AudioStream, fade_duration: float = 0.6) -> void:
	if stream == null:
		return
	if _current_ambience != null and is_instance_valid(_current_ambience):
		_fade_out_and_stop(_current_ambience, minf(fade_duration, 0.5))

	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.bus = BUS_AMBIENCE
	player.volume_db = -36.0
	add_child(player)
	player.play()
	_current_ambience = player

	var tw := create_tween()
	tw.tween_property(player, "volume_db", -2.0, fade_duration)
	GameLogger.debug("播放环境音: %s" % stream.resource_path)


func play_music(stream: AudioStream, fade_duration: float = 1.0) -> void:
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

	var tw := create_tween()
	tw.tween_property(player, "volume_db", -6.0, fade_duration)
	GameLogger.debug("播放背景音乐: %s" % stream.resource_path)


## 播放一次性音效（穿越、拾取、脚步、UI）
func play_sfx(sfx_name: String, volume_db: float = -2.0, pitch_scale: float = 1.0) -> void:
	var path: String = SFX_PATHS.get(sfx_name, "")
	if path.is_empty() or not ResourceLoader.exists(path):
		return
	var stream: AudioStream = _sfx_cache.get(sfx_name, null)
	if stream == null:
		stream = load(path)
		if stream == null:
			return
		_sfx_cache[sfx_name] = stream

	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.bus = BUS_AMBIENCE if sfx_name.begins_with("step_") else "Master"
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
