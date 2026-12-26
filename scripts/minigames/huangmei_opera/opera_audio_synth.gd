## 黄梅戏戏台音频解析与五声戏曲伴奏兜底合成器（OperaAudioSynth）
##
## 优先热加载 res://assets/audio/opera/*.ogg/.mp3/.wav 真实黄梅戏选段；
## 尚未放入真实音频时自动合成中国五声调式高胡/板胡风格旋律 + 轻锣鼓节拍循环，
## 确保戏台开箱即响，放入真实音频后零改代码自动接管。
class_name OperaAudioSynth
extends RefCounted

const SAMPLE_RATE := 22050

const SCALES := {
	"G_gong": [392.00, 440.00, 493.88, 587.33, 659.25, 783.99, 659.25, 587.33],
	"D_zhi":  [587.33, 659.25, 739.99, 880.00, 739.99, 659.25, 587.33, 493.88],
	"C_shang":[523.25, 587.33, 659.25, 783.99, 880.00, 783.99, 659.25, 587.33],
}

static var _synth_cache: Dictionary = {}
static var _applause_stream: AudioStreamWAV = null


## 解析外部真实音频路径（存在则返回路径，否则返回空串）
static func resolve_external_audio(candidates: Array) -> String:
	for raw in candidates:
		var path := str(raw)
		if not path.is_empty() and (ResourceLoader.exists(path) or FileAccess.file_exists(path)):
			return path
	return ""


## 加载或合成剧目伴奏流，返回 {"stream": AudioStream, "is_external": bool, "source": String}
static func get_repertoire_stream(rep_def: Dictionary) -> Dictionary:
	var candidates: Array = rep_def.get("audio_candidates", [])
	var ext_path := resolve_external_audio(candidates)
	if not ext_path.is_empty():
		var loaded := ResourceLoader.load(ext_path) as AudioStream
		if loaded != null:
			if loaded is AudioStreamOggVorbis:
				(loaded as AudioStreamOggVorbis).loop = true
			elif loaded is AudioStreamMP3:
				(loaded as AudioStreamMP3).loop = true
			elif loaded is AudioStreamWAV:
				(loaded as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
			return {"stream": loaded, "is_external": true, "source": ext_path}

	var rep_id := str(rep_def.get("id", "tianxianpei"))
	var scale_key := str(rep_def.get("synth_scale_key", "G_gong"))
	var bpm := clampf(float(rep_def.get("bpm", 100.0)), 72.0, 140.0)
	var synth := _get_or_build_pentatonic_loop(rep_id, scale_key, bpm)
	return {"stream": synth, "is_external": false, "source": "procedural_pentatonic:" + scale_key}


static func _get_or_build_pentatonic_loop(rep_id: String, scale_key: String, bpm: float) -> AudioStreamWAV:
	var cache_key := "%s_%s_%d" % [rep_id, scale_key, int(bpm)]
	if _synth_cache.has(cache_key):
		return _synth_cache[cache_key] as AudioStreamWAV

	var notes: Array = SCALES.get(scale_key, SCALES["G_gong"])
	var beat_sec := 60.0 / bpm
	var total_beats := 16
	var duration := beat_sec * float(total_beats)
	var sample_count := int(duration * float(SAMPLE_RATE))

	var pcm := PackedByteArray()
	pcm.resize(sample_count * 2)

	var phase := 0.0
	for i in range(sample_count):
		var t := float(i) / float(SAMPLE_RATE)
		var beat_f := t / beat_sec
		var beat_idx := int(beat_f) % total_beats
		var beat_frac := beat_f - floorf(beat_f)

		var freq := float(notes[beat_idx % notes.size()])
		# 高胡揉弦（5.5 Hz 柔和颤音）
		var vibrato := 1.0 + 0.011 * sin(TAU * 5.5 * t)
		phase += TAU * freq * vibrato / float(SAMPLE_RATE)

		# 弓弦音色（基波 + 二次/三次泛音模拟高胡/板胡）
		var env := sin(PI * clampf(beat_frac, 0.0, 1.0))
		env = pow(maxf(0.0, env), 0.45)
		var huqin := (
			0.58 * sin(phase)
			+ 0.26 * sin(phase * 2.0)
			+ 0.12 * sin(phase * 3.0)
		) * env * 0.24

		# 戏曲板鼓/小锣轻击（每两拍强拍点缀）
		var perc := 0.0
		if beat_idx % 2 == 0 and beat_frac < 0.12:
			var pt := beat_frac * beat_sec
			var decay := exp(-pt * 34.0)
			var gong_f := 1180.0 if (beat_idx % 4 == 0) else 860.0
			perc = (sin(TAU * gong_f * pt) * 0.5 + sin(TAU * gong_f * 1.47 * pt) * 0.35) * decay * 0.16

		var mixed := clampf(huqin + perc, -0.92, 0.92)
		var s16 := int(mixed * 32767.0)
		pcm[i * 2] = s16 & 0xFF
		pcm[i * 2 + 1] = (s16 >> 8) & 0xFF

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = pcm
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = sample_count
	_synth_cache[cache_key] = wav
	return wav


## 合成一声短促欢快的戏曲小锣 + 掌声用于玩家按 Space 叫好
static func get_applause_sfx() -> AudioStreamWAV:
	if _applause_stream != null:
		return _applause_stream

	var duration := 0.85
	var sample_count := int(duration * float(SAMPLE_RATE))
	var pcm := PackedByteArray()
	pcm.resize(sample_count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20080808

	for i in range(sample_count):
		var t := float(i) / float(SAMPLE_RATE)
		# 清脆小锣一声
		var gong := (sin(TAU * 1040.0 * t) + 0.55 * sin(TAU * 1580.0 * t)) * exp(-t * 7.5) * 0.22
		# 模拟 5 次错落拍手
		var clap_env := 0.0
		for k in range(5):
			var ct := t - (0.06 + float(k) * 0.14)
			if ct >= 0.0 and ct < 0.09:
				clap_env += exp(-ct * 42.0)
		var clap := rng.randf_range(-1.0, 1.0) * minf(1.0, clap_env) * 0.26
		var mixed := clampf(gong + clap, -0.95, 0.95)
		var s16 := int(mixed * 32767.0)
		pcm[i * 2] = s16 & 0xFF
		pcm[i * 2 + 1] = (s16 >> 8) & 0xFF

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = pcm
	_applause_stream = wav
	return wav
