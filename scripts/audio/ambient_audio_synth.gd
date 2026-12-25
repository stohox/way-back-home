## 程序化环境/载具/脚步音效合成器（无外部素材依赖，启动一次合成并缓存 16-bit PCM AudioStreamWAV）
##
## 用途：当 assets/audio/ 下尚未放入对应的外部 CC0 .ogg/.wav 素材时，提供可直接听见的
## 柔和占位循环音与短音效；一旦用户放入同名外部文件，AudioBus 会自动优先加载外部素材。
class_name AmbientAudioSynth
extends Object

const SAMPLE_RATE := 22050
const LOOP_IDS := [
	"amb_paddy_wind",
	"amb_river_water",
	"amb_market_crowd",
	"amb_nightmarket_bbq",
	"amb_school_yard",
	"veh_car_engine",
	"veh_moto_engine",
	"veh_bike_freewheel",
]
const SFX_IDS := [
	"car_horn",
	"bike_bell",
	"school_bell",
	"step_grass",
	"step_wood",
	"step_water",
]

static var _cache: Dictionary = {}


static func has_id(audio_id: String) -> bool:
	return audio_id in LOOP_IDS or audio_id in SFX_IDS


static func is_loop_id(audio_id: String) -> bool:
	return audio_id in LOOP_IDS


static func get_stream(audio_id: String) -> AudioStreamWAV:
	if _cache.has(audio_id):
		return _cache[audio_id] as AudioStreamWAV
	var stream := _synthesize(audio_id)
	if stream != null:
		_cache[audio_id] = stream
	return stream


static func clear_cache() -> void:
	_cache.clear()


static func _synthesize(audio_id: String) -> AudioStreamWAV:
	match audio_id:
		"amb_paddy_wind":
			return _build_paddy_wind_loop(6.0)
		"amb_river_water":
			return _build_river_water_loop(5.0)
		"amb_market_crowd":
			return _build_market_crowd_loop(5.0)
		"amb_nightmarket_bbq":
			return _build_nightmarket_bbq_loop(4.0)
		"amb_school_yard":
			return _build_school_yard_loop(5.0)
		"veh_car_engine":
			return _build_car_engine_loop(1.2)
		"veh_moto_engine":
			return _build_moto_engine_loop(1.0)
		"veh_bike_freewheel":
			return _build_bike_freewheel_loop(1.0)
		"car_horn":
			return _build_one_shot(0.32, func(t: float, dur: float, _rng: RandomNumberGenerator) -> float:
				var env := _ad_env(t, dur, 0.015, 0.045)
				var a := sin(TAU * 349.23 * t) + 0.35 * sin(TAU * 698.46 * t) + 0.18 * sin(TAU * 1047.69 * t)
				var b := sin(TAU * 440.00 * t) + 0.30 * sin(TAU * 880.00 * t)
				return clampf((a * 0.42 + b * 0.36) * env * 0.72, -1.0, 1.0)
			, 0.42)
		"bike_bell":
			return _build_one_shot(0.62, func(t: float, _dur: float, _rng: RandomNumberGenerator) -> float:
				# 清脆双敲金属车铃（叮-铃-）
				var h1 := exp(-maxf(0.0, t) * 7.5) if t >= 0.0 else 0.0
				var h2 := exp(-maxf(0.0, t - 0.14) * 6.5) if t >= 0.14 else 0.0
				var hit := h1 + h2 * 0.9
				var bell := sin(TAU * 2349.0 * t) * 0.55 + sin(TAU * 3520.0 * t) * 0.28 + sin(TAU * 4698.0 * t) * 0.15
				return clampf(bell * hit * 0.58, -1.0, 1.0)
			, 0.40)
		"school_bell":
			return _build_one_shot(1.65, func(t: float, dur: float, _rng: RandomNumberGenerator) -> float:
				# 怀旧小学电铃/钟声（柔和三连响）
				var total := 0.0
				for start_t_v in [0.0, 0.48, 0.96]:
					var start_t: float = float(start_t_v)
					if t >= start_t:
						var dt: float = t - start_t
						var env := exp(-dt * 4.2) * clampf(dt / 0.012, 0.0, 1.0)
						var chime := sin(TAU * 523.25 * dt) * 0.48 + sin(TAU * 1046.5 * dt) * 0.26 + sin(TAU * 1567.98 * dt) * 0.14
						total += chime * env
				return clampf(total * 0.55 * _edge_fade(t, dur, 0.08), -1.0, 1.0)
			, 0.36)
		"step_grass":
			return _build_step_grass(0.18)
		"step_wood":
			return _build_one_shot(0.16, func(t: float, _dur: float, rng: RandomNumberGenerator) -> float:
				var knock := sin(TAU * (165.0 - t * 240.0) * t) * exp(-t * 26.0) * 0.55
				var body := sin(TAU * 310.0 * t) * exp(-t * 34.0) * 0.22
				var scrape := rng.randf_range(-0.28, 0.28) * exp(-t * 42.0)
				return clampf(knock + body + scrape, -1.0, 1.0)
			, 0.24)
		"step_water":
			return _build_step_water(0.24)
		_:
			return null


static func _build_paddy_wind_loop(duration: float) -> AudioStreamWAV:
	var n := int(duration * float(SAMPLE_RATE))
	var raw := PackedFloat32Array()
	raw.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20080715
	var lp1 := 0.0
	var lp2 := 0.0
	# 低通叠加形成风吹稻浪起伏 + 相位积分夏蝉（避免非积分 FM 产生的频移啸叫）
	var cicada_phase := 0.0
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var white := rng.randf_range(-1.0, 1.0)
		var gust := 0.55 + 0.32 * sin(TAU * t / duration) + 0.13 * sin(TAU * 2.0 * t / duration + 1.1)
		lp1 = lerpf(lp1, white, 0.055)
		lp2 = lerpf(lp2, lp1, 0.14)
		var swish := (lp1 - lp2) * 0.55 * gust
		var rumble := lp2 * 0.72 * (0.65 + 0.35 * sin(TAU * t / duration - 0.5))
		var cicada_env := maxf(0.0, sin(TAU * t / duration + 0.4))
		var cicada_freq := 4180.0 + 160.0 * sin(TAU * 14.0 * t)
		cicada_phase = fmod(cicada_phase + TAU * cicada_freq / float(SAMPLE_RATE), TAU)
		var cicada := sin(cicada_phase) * 0.025 * cicada_env
		raw[i] = clampf((rumble + swish) * 0.72 + cicada, -1.0, 1.0)
	_normalize_rms(raw, 0.042, 0.32)
	return _crossfade_to_loop_wav(raw, int(0.45 * SAMPLE_RATE))


static func _build_river_water_loop(duration: float) -> AudioStreamWAV:
	var n := int(duration * float(SAMPLE_RATE))
	var raw := PackedFloat32Array()
	raw.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20080801
	var lp := 0.0
	var hp_mem := 0.0
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var white := rng.randf_range(-1.0, 1.0)
		var ripple := 0.72 + 0.18 * sin(TAU * 2.0 * t / duration) + 0.10 * sin(TAU * 5.0 * t / duration + 0.8)
		lp = lerpf(lp, white, 0.16)
		hp_mem = lerpf(hp_mem, lp, 0.015)
		var band := lp - hp_mem
		var lap := sin(TAU * 210.0 * t + 1.8 * sin(TAU * 3.0 * t / duration)) * 0.03 * ripple
		raw[i] = clampf(band * 0.85 * ripple + lap, -1.0, 1.0)
	_normalize_rms(raw, 0.042, 0.32)
	return _crossfade_to_loop_wav(raw, int(0.40 * SAMPLE_RATE))


static func _build_market_crowd_loop(duration: float) -> AudioStreamWAV:
	var n := int(duration * float(SAMPLE_RATE))
	var raw := PackedFloat32Array()
	raw.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260501
	var lp_mid := 0.0
	var lp_low := 0.0
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var white := rng.randf_range(-1.0, 1.0)
		var swell := 0.68 + 0.18 * sin(TAU * 2.0 * t / duration) + 0.14 * sin(TAU * 3.0 * t / duration + 1.9)
		# 模拟远景人群中低频嘈杂共振（人声带通区间）
		lp_mid = lerpf(lp_mid, white, 0.11)
		lp_low = lerpf(lp_low, lp_mid, 0.024)
		var chatter := (lp_mid - lp_low) * 0.78 * swell
		var hum := (sin(TAU * 165.0 * t) * 0.04 + sin(TAU * 242.0 * t + 0.7) * 0.03) * swell
		raw[i] = clampf(chatter + hum, -1.0, 1.0)
	_normalize_rms(raw, 0.042, 0.32)
	return _crossfade_to_loop_wav(raw, int(0.45 * SAMPLE_RATE))


static func _build_nightmarket_bbq_loop(duration: float) -> AudioStreamWAV:
	var n := int(duration * float(SAMPLE_RATE))
	var raw := PackedFloat32Array()
	raw.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260815
	var lp := 0.0
	var crackle := 0.0
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var white := rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, white, 0.38)
		var sizzle := (white - lp) * 0.34 * (0.76 + 0.24 * sin(TAU * 3.0 * t / duration))
		if rng.randf() < 0.0022:
			crackle = rng.randf_range(0.45, 0.85)
		crackle *= 0.92
		var pop := crackle * white * 0.65
		raw[i] = clampf(sizzle + pop, -1.0, 1.0)
	_normalize_rms(raw, 0.038, 0.34)
	return _crossfade_to_loop_wav(raw, int(0.35 * SAMPLE_RATE))


static func _build_school_yard_loop(duration: float) -> AudioStreamWAV:
	var n := int(duration * float(SAMPLE_RATE))
	var raw := PackedFloat32Array()
	raw.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20080901
	var lp_mid := 0.0
	var lp_low := 0.0
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var white := rng.randf_range(-1.0, 1.0)
		var wave := 0.55 + 0.25 * sin(TAU * t / duration) + 0.20 * sin(TAU * 3.0 * t / duration + 0.6)
		lp_mid = lerpf(lp_mid, white, 0.085)
		lp_low = lerpf(lp_low, lp_mid, 0.018)
		var distant := (lp_mid - lp_low) * 0.58 * wave
		var breeze := lp_low * 0.38
		raw[i] = clampf(distant + breeze, -1.0, 1.0)
	_normalize_rms(raw, 0.040, 0.30)
	return _crossfade_to_loop_wav(raw, int(0.45 * SAMPLE_RATE))


static func _build_car_engine_loop(duration: float) -> AudioStreamWAV:
	var n := int(duration * float(SAMPLE_RATE))
	var raw := PackedFloat32Array()
	raw.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261201
	# 整数周期确保零接缝循环
	var base_freq := roundf(56.0 * duration) / duration
	var lp := 0.0
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var p := TAU * base_freq * t
		var engine := sin(p) * 0.42 + sin(p * 2.0) * 0.24 + sin(p * 3.0) * 0.10 + sin(p * 0.5) * 0.18
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.12)
		raw[i] = clampf((engine + lp * 0.14) * 0.56, -1.0, 1.0)
	_normalize_rms(raw, 0.082, 0.42)
	return _array_to_loop_wav(raw)


static func _build_moto_engine_loop(duration: float) -> AudioStreamWAV:
	var n := int(duration * float(SAMPLE_RATE))
	var raw := PackedFloat32Array()
	raw.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261202
	var base_freq := roundf(38.0 * duration) / duration
	var lp := 0.0
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var pulse := pow(maxf(0.0, sin(TAU * base_freq * t)), 2.2)
		var tone := sin(TAU * base_freq * 2.0 * t) * 0.28 + sin(TAU * base_freq * 4.0 * t) * 0.14
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.18)
		raw[i] = clampf((pulse * 0.52 + tone + lp * 0.16) * 0.55, -1.0, 1.0)
	_normalize_rms(raw, 0.080, 0.42)
	return _array_to_loop_wav(raw)


static func _build_bike_freewheel_loop(duration: float) -> AudioStreamWAV:
	var n := int(duration * float(SAMPLE_RATE))
	var raw := PackedFloat32Array()
	raw.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261203
	var tick_hz := 14.0
	var tick_period := int(roundf(float(SAMPLE_RATE) / tick_hz))
	for i in range(n):
		var phase_i := i % maxi(1, tick_period)
		var dt := float(phase_i) / float(SAMPLE_RATE)
		var click := (sin(TAU * 2850.0 * dt) * 0.48 + rng.randf_range(-0.35, 0.35)) * exp(-dt * 240.0)
		raw[i] = clampf(click * 0.52, -1.0, 1.0)
	_normalize_rms(raw, 0.032, 0.36)
	return _array_to_loop_wav(raw)


static func _build_step_grass(duration: float) -> AudioStreamWAV:
	var n := int(duration * float(SAMPLE_RATE))
	var raw := PackedFloat32Array()
	raw.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20080720
	var lp := 0.0
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var env := sin(PI * clampf(t / duration, 0.0, 1.0)) * exp(-t * 5.0)
		var white := rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, white, 0.30)
		var rustle := (white - lp) * 0.65 + lp * 0.35
		raw[i] = clampf(rustle * env * 0.72, -1.0, 1.0)
	_normalize_peak(raw, 0.22)
	return _array_to_pcm_wav(raw, false)


static func _build_step_water(duration: float) -> AudioStreamWAV:
	var n := int(duration * float(SAMPLE_RATE))
	var raw := PackedFloat32Array()
	raw.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20080721
	var lp := 0.0
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		var env := exp(-t * 9.5) * clampf(t / 0.015, 0.0, 1.0)
		var splash := rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, splash, 0.28)
		var plop := sin(TAU * (380.0 - t * 900.0) * t) * exp(-t * 24.0) * 0.28
		raw[i] = clampf((lp * 0.75 + plop) * env, -1.0, 1.0)
	_normalize_peak(raw, 0.26)
	return _array_to_pcm_wav(raw, false)


static func _build_one_shot(duration: float, sample_fn: Callable, target_peak: float = 0.42) -> AudioStreamWAV:
	var n := maxi(1, int(duration * float(SAMPLE_RATE)))
	var raw := PackedFloat32Array()
	raw.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20082026
	for i in range(n):
		var t := float(i) / float(SAMPLE_RATE)
		raw[i] = clampf(float(sample_fn.call(t, duration, rng)), -1.0, 1.0)
	_normalize_peak(raw, target_peak)
	return _array_to_pcm_wav(raw, false)


static func _normalize_peak(raw: PackedFloat32Array, target_peak: float) -> void:
	var peak := 0.0
	for i in range(raw.size()):
		var a := absf(raw[i])
		if a > peak:
			peak = a
	if peak < 0.0001:
		return
	var gain := target_peak / peak
	for i in range(raw.size()):
		raw[i] = clampf(raw[i] * gain, -1.0, 1.0)


static func _normalize_rms(raw: PackedFloat32Array, target_rms: float, max_peak: float) -> void:
	var sum_sq := 0.0
	var peak := 0.0
	for i in range(raw.size()):
		var s := raw[i]
		sum_sq += s * s
		var a := absf(s)
		if a > peak:
			peak = a
	if raw.is_empty() or peak < 0.0001:
		return
	var rms := sqrt(sum_sq / float(raw.size()))
	var gain := minf(target_rms / maxf(0.0001, rms), max_peak / peak)
	for i in range(raw.size()):
		raw[i] = clampf(raw[i] * gain, -1.0, 1.0)


static func _array_to_pcm_wav(raw: PackedFloat32Array, looping: bool) -> AudioStreamWAV:
	var buf := PackedByteArray()
	buf.resize(raw.size() * 2)
	for i in range(raw.size()):
		buf.encode_s16(i * 2, int(roundf(clampf(raw[i], -1.0, 1.0) * 32767.0)))
	return _make_wav(buf, looping)


static func _crossfade_to_loop_wav(raw: PackedFloat32Array, fade_samples: int) -> AudioStreamWAV:
	var n := raw.size()
	var xf := clampi(fade_samples, 0, n / 4)
	var out_n := n - xf
	var buf := PackedByteArray()
	buf.resize(out_n * 2)
	for i in range(out_n):
		var s := raw[i]
		if i < xf:
			var t := float(i) / float(maxi(1, xf))
			# 等功率交叉淡化，循环接缝完全平滑
			s = raw[out_n + i] * cos(t * PI * 0.5) + raw[i] * sin(t * PI * 0.5)
		buf.encode_s16(i * 2, int(roundf(clampf(s, -1.0, 1.0) * 32767.0)))
	return _make_wav(buf, true)


static func _array_to_loop_wav(raw: PackedFloat32Array) -> AudioStreamWAV:
	var buf := PackedByteArray()
	buf.resize(raw.size() * 2)
	for i in range(raw.size()):
		buf.encode_s16(i * 2, int(roundf(clampf(raw[i], -1.0, 1.0) * 32767.0)))
	return _make_wav(buf, true)


static func _make_wav(buf: PackedByteArray, looping: bool) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	if looping and buf.size() >= 64:
		var total_frames: int = buf.size() / 2
		# 在缓冲区末尾追加 32 帧循环回绕保护样本，并将 loop_end 前移 16 帧，
		# 彻底避免 Android 48kHz 重采样器（Scudo 严格越界保护页）读取 loop_end+1 触发 SIGSEGV
		var guard_frames := 32
		var padded := PackedByteArray()
		padded.resize(buf.size() + guard_frames * 2)
		for i in range(buf.size()):
			padded[i] = buf[i]
		for g in range(guard_frames):
			var src_i := g * 2
			var dst_i := buf.size() + g * 2
			padded[dst_i] = buf[src_i]
			padded[dst_i + 1] = buf[src_i + 1]
		wav.data = padded
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = maxi(1, total_frames - 16)
	else:
		wav.data = buf
	return wav


static func _ad_env(t: float, dur: float, attack: float, release: float) -> float:
	if t < attack:
		return clampf(t / maxf(0.001, attack), 0.0, 1.0)
	if t > dur - release:
		return clampf((dur - t) / maxf(0.001, release), 0.0, 1.0)
	return 1.0


static func _edge_fade(t: float, dur: float, fade: float) -> float:
	return _ad_env(t, dur, minf(fade, 0.02), fade)
