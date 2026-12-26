## 程序化战斗音效合成器（无外部素材依赖，启动一次合成并缓存 16-bit PCM AudioStreamWAV）
## 提供高辨识度的 3A 听觉反馈：枪声、空仓咔哒、换弹、挥棍、肉体/爆头命中、硬直提示、丧尸前摇嘶吼、闪避与时空震荡
class_name CombatSfxSynth
extends Object

const SAMPLE_RATE := 22050
static var _cache: Dictionary = {}


static func play(sfx_id: String, volume_db: float = -5.0, pitch_scale: float = 1.0) -> void:
	if AudioBus == null:
		return
	# 优先播放外部 44.1kHz 立体声多变体实录/物理建模枪声音效
	if sfx_id in ["pistol_fire", "shotgun_blast"] and AudioBus.has_method("play_sfx"):
		var ext_check := AudioBus.describe_audio_source("sfx", sfx_id)
		if not ext_check.is_empty() and ext_check != "missing" and not ext_check.begins_with("synth:"):
			AudioBus.play_sfx(sfx_id, volume_db, pitch_scale)
			return
	var stream := get_stream(sfx_id)
	if stream == null:
		return
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.bus = AudioBus.BUS_AMBIENCE
	p.volume_db = volume_db
	p.pitch_scale = pitch_scale
	AudioBus.add_child(p)
	p.play()
	p.finished.connect(p.queue_free)


static func get_stream(sfx_id: String) -> AudioStreamWAV:
	if _cache.has(sfx_id):
		return _cache[sfx_id] as AudioStreamWAV
	var stream := _synthesize(sfx_id)
	if stream != null:
		_cache[sfx_id] = stream
	return stream


static func clear_cache() -> void:
	_cache.clear()


static func _synthesize(sfx_id: String) -> AudioStreamWAV:
	match sfx_id:
		"pistol_fire":
			return _build_wav(0.20, func(t: float, _dur: float, rng: RandomNumberGenerator) -> float:
				var env := exp(-t * 26.0)
				var punch := sin(TAU * (180.0 - t * 650.0) * t) * exp(-t * 35.0)
				var crack := rng.randf_range(-1.0, 1.0) * env
				return clampf(punch * 0.65 + crack * 0.72, -1.0, 1.0)
			)
		"dry_fire":
			return _build_wav(0.06, func(t: float, _dur: float, _rng: RandomNumberGenerator) -> float:
				return sin(TAU * 1650.0 * t) * exp(-t * 75.0) * 0.55
			)
		"reload":
			return _build_wav(0.24, func(t: float, _dur: float, rng: RandomNumberGenerator) -> float:
				var c1 := sin(TAU * 920.0 * t) * exp(-absf(t - 0.04) * 90.0)
				var c2 := sin(TAU * 1380.0 * t) * exp(-absf(t - 0.16) * 80.0)
				var slide := rng.randf_range(-0.2, 0.2) * exp(-absf(t - 0.11) * 35.0)
				return clampf((c1 + c2) * 0.55 + slide, -1.0, 1.0)
			)
		"melee_swing":
			return _build_wav(0.16, func(t: float, dur: float, rng: RandomNumberGenerator) -> float:
				var env := sin(PI * clampf(t / dur, 0.0, 1.0))
				var whoosh := sin(TAU * (240.0 + 180.0 * (1.0 - t / dur)) * t) * 0.35
				var air := rng.randf_range(-0.5, 0.5) * 0.45
				return clampf((whoosh + air) * env, -1.0, 1.0)
			)
		"hit_flesh":
			return _build_wav(0.12, func(t: float, _dur: float, rng: RandomNumberGenerator) -> float:
				var thud := sin(TAU * (125.0 * exp(-t * 8.0)) * t) * exp(-t * 28.0)
				var slap := rng.randf_range(-1.0, 1.0) * exp(-t * 55.0) * 0.45
				return clampf(thud * 0.8 + slap, -1.0, 1.0)
			)
		"hit_headshot":
			return _build_wav(0.15, func(t: float, _dur: float, rng: RandomNumberGenerator) -> float:
				var crunch := rng.randf_range(-1.0, 1.0) * exp(-t * 36.0) * 0.65
				var ping := sin(TAU * 1480.0 * t) * exp(-t * 24.0) * 0.48
				var sub := sin(TAU * 140.0 * t) * exp(-t * 30.0) * 0.50
				return clampf(crunch + ping + sub, -1.0, 1.0)
			)
		"stagger_break":
			return _build_wav(0.22, func(t: float, _dur: float, _rng: RandomNumberGenerator) -> float:
				var a := sin(TAU * 520.0 * t) * exp(-t * 14.0)
				var b := sin(TAU * 780.0 * t) * exp(-t * 16.0)
				return clampf((a * 0.5 + b * 0.45), -1.0, 1.0)
			)
		"zombie_telegraph":
			return _build_wav(0.36, func(t: float, dur: float, rng: RandomNumberGenerator) -> float:
				var env := sin(PI * clampf(t / dur, 0.0, 1.0))
				var freq := 135.0 + 75.0 * sin(t * 24.0) + 55.0 * (t / dur)
				var rasp := signf(sin(TAU * freq * t)) * 0.35 + rng.randf_range(-0.25, 0.25)
				return clampf(rasp * env * 0.72, -1.0, 1.0)
			)
		"player_hurt":
			return _build_wav(0.22, func(t: float, _dur: float, rng: RandomNumberGenerator) -> float:
				var low := sin(TAU * (95.0 - t * 140.0) * t) * exp(-t * 14.0)
				var grit := rng.randf_range(-0.6, 0.6) * exp(-t * 32.0)
				return clampf(low * 0.85 + grit * 0.4, -1.0, 1.0)
			)
		"dodge_whoosh":
			return _build_wav(0.18, func(t: float, dur: float, rng: RandomNumberGenerator) -> float:
				var env := sin(PI * clampf(t / dur, 0.0, 1.0))
				return clampf((rng.randf_range(-0.55, 0.55) + sin(TAU * 310.0 * t) * 0.25) * env, -1.0, 1.0)
			)
		"chrono_pulse":
			return _build_wav(0.42, func(t: float, dur: float, _rng: RandomNumberGenerator) -> float:
				var env := exp(-t * 5.2) * clampf(t / 0.02, 0.0, 1.0)
				var sweep := lerpf(620.0, 95.0, t / dur)
				var harmonic := sin(TAU * sweep * t) * 0.65 + sin(TAU * sweep * 1.5 * t) * 0.30
				return clampf(harmonic * env, -1.0, 1.0)
			)
		"pickup_ammo":
			return _build_wav(0.14, func(t: float, _dur: float, _rng: RandomNumberGenerator) -> float:
				var f := 880.0 if t < 0.06 else 1175.0
				return sin(TAU * f * t) * exp(-t * 18.0) * 0.48
			)
		"boss_roar":
			return _build_wav(0.75, func(t: float, dur: float, rng: RandomNumberGenerator) -> float:
				var env := sin(PI * clampf(t / dur, 0.0, 1.0)) * exp(-t * 1.1)
				var f := lerpf(118.0, 62.0, t / dur) + 14.0 * sin(t * 28.0)
				var growl := signf(sin(TAU * f * t)) * 0.42 + sin(TAU * (f * 0.5) * t) * 0.40
				var grit := rng.randf_range(-0.32, 0.32)
				return clampf((growl + grit) * env * 0.92, -1.0, 1.0)
			)
		"boss_danger":
			return _build_wav(0.32, func(t: float, _dur: float, _rng: RandomNumberGenerator) -> float:
				var env := exp(-t * 8.5) * clampf(t / 0.015, 0.0, 1.0)
				var a := sin(TAU * 620.0 * t) * 0.52
				var b := sin(TAU * 876.0 * t) * 0.46 # 增四度不协和警报感（只狼“危”风味）
				return clampf((a + b) * env, -1.0, 1.0)
			)
		"boss_slam":
			return _build_wav(0.36, func(t: float, _dur: float, rng: RandomNumberGenerator) -> float:
				var sub := sin(TAU * (82.0 * exp(-t * 7.0)) * t) * exp(-t * 9.5) * 0.85
				var debris := rng.randf_range(-0.85, 0.85) * exp(-t * 16.0) * 0.55
				return clampf(sub + debris, -1.0, 1.0)
			)
		"boss_parried":
			return _build_wav(0.28, func(t: float, _dur: float, _rng: RandomNumberGenerator) -> float:
				var ring1 := sin(TAU * 1320.0 * t) * exp(-t * 14.0) * 0.55
				var ring2 := sin(TAU * 1980.0 * t) * exp(-t * 18.0) * 0.42
				var punch := sin(TAU * 220.0 * t) * exp(-t * 28.0) * 0.35
				return clampf(ring1 + ring2 + punch, -1.0, 1.0)
			)
		"boss_wall_stun":
			return _build_wav(0.30, func(t: float, _dur: float, rng: RandomNumberGenerator) -> float:
				var thump := sin(TAU * (68.0 * exp(-t * 6.0)) * t) * exp(-t * 11.0) * 0.90
				var crack := rng.randf_range(-0.7, 0.7) * exp(-t * 26.0) * 0.48
				return clampf(thump + crack, -1.0, 1.0)
			)
		"shotgun_blast":
			return _build_wav(0.34, func(t: float, _dur: float, rng: RandomNumberGenerator) -> float:
				var boom := sin(TAU * (115.0 * exp(-t * 10.0)) * t) * exp(-t * 11.0) * 0.88
				var blast := rng.randf_range(-1.0, 1.0) * exp(-t * 14.0) * 0.85
				return clampf(boom + blast, -1.0, 1.0)
			)
		"heavy_slash":
			return _build_wav(0.24, func(t: float, dur: float, rng: RandomNumberGenerator) -> float:
				var env := sin(PI * clampf(t / dur, 0.0, 1.0))
				var metal := sin(TAU * lerpf(540.0, 160.0, t / dur) * t) * 0.48
				var wind := rng.randf_range(-0.7, 0.7) * 0.52
				return clampf((metal + wind) * env, -1.0, 1.0)
			)
		"firebomb_boom":
			return _build_wav(0.45, func(t: float, _dur: float, rng: RandomNumberGenerator) -> float:
				var glass := sin(TAU * 2400.0 * t) * exp(-t * 48.0) * 0.42
				var whoosh := rng.randf_range(-1.0, 1.0) * exp(-t * 6.5) * 0.75
				var low := sin(TAU * 75.0 * t) * exp(-t * 9.0) * 0.65
				return clampf(glass + whoosh + low, -1.0, 1.0)
			)
		"fury_activate":
			return _build_wav(0.50, func(t: float, dur: float, _rng: RandomNumberGenerator) -> float:
				var env := exp(-t * 4.0) * clampf(t / 0.025, 0.0, 1.0)
				var rise := lerpf(240.0, 760.0, t / dur)
				var chord := sin(TAU * rise * t) * 0.50 + sin(TAU * (rise * 1.5) * t) * 0.35 + sin(TAU * 95.0 * t) * 0.45
				return clampf(chord * env, -1.0, 1.0)
			)
		"blood_wave":
			return _build_wav(0.32, func(t: float, dur: float, rng: RandomNumberGenerator) -> float:
				var env := sin(PI * clampf(t / dur, 0.0, 1.0))
				var slice := sin(TAU * lerpf(420.0, 110.0, t / dur) * t) * 0.55
				var hiss := rng.randf_range(-0.6, 0.6) * 0.45
				return clampf((slice + hiss) * env, -1.0, 1.0)
			)
		_:
			return null


static func _build_wav(duration: float, sample_fn: Callable) -> AudioStreamWAV:
	var n := maxi(1, int(duration * float(SAMPLE_RATE)))
	var buf := PackedByteArray()
	buf.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20082026
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var v: float = clampf(float(sample_fn.call(t, duration, rng)), -1.0, 1.0)
		var s16 := int(roundf(v * 32767.0))
		buf.encode_s16(i * 2, s16)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = buf
	return wav
