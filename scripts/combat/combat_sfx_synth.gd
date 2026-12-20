## 程序化战斗音效合成器（无外部素材依赖，启动一次合成并缓存 16-bit PCM AudioStreamWAV）
## 提供高辨识度的 3A 听觉反馈：枪声、空仓咔哒、换弹、挥棍、肉体/爆头命中、硬直提示、丧尸前摇嘶吼、闪避与时空震荡
class_name CombatSfxSynth
extends Object

const SAMPLE_RATE := 22050
static var _cache: Dictionary = {}


static func play(sfx_id: String, volume_db: float = -5.0, pitch_scale: float = 1.0) -> void:
	if AudioBus == null:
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
