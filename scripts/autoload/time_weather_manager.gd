## 天气与昼夜时间系统 autoload 单例
##
## 支持玩家自由选择时刻（0:00–24:00）与天气（晴朗 / 多云 / 阴雨 / 薄雾），
## 提供太阳/月亮/星空方位与光影配色计算，并在 19:00 后自动点亮街道路灯与市场广告牌。
extends Node

const WEATHER_CLEAR := "clear"
const WEATHER_CLOUDY := "cloudy"
const WEATHER_RAIN := "rain"
const WEATHER_FOG := "fog"

const VALID_WEATHERS := [WEATHER_CLEAR, WEATHER_CLOUDY, WEATHER_RAIN, WEATHER_FOG]

const WEATHER_LABELS := {
	WEATHER_CLEAR: "晴朗",
	WEATHER_CLOUDY: "多云",
	WEATHER_RAIN: "阴雨",
	WEATHER_FOG: "薄雾",
}

const WEATHER_ICONS := {
	WEATHER_CLEAR: "☀",
	WEATHER_CLOUDY: "⛅",
	WEATHER_RAIN: "🌧",
	WEATHER_FOG: "🌫",
}

## 19:00 之后至次日 05:30 街道路灯与市场广告牌自动点亮
const NIGHT_LIGHTS_ON_HOUR := 19.0
const NIGHT_LIGHTS_OFF_HOUR := 5.5

## 当前时间（小时，0.0 .. 24.0），默认午后 15:30
var time_of_day: float = 15.5

## 当前天气
var weather: String = WEATHER_CLEAR

## 是否开启自动时间流逝（默认关闭，玩家可一键开启）
var auto_cycle: bool = false

## 自动时间流逝速度：每秒推进的游戏小时数（默认 0.0667 小时/秒 ≈ 4 分钟/秒，6 分钟一昼夜）
var cycle_hours_per_sec: float = 0.0667

signal time_weather_changed(hour: float, weather_id: String, night_lights_on: bool)


func _process(delta: float) -> void:
	if not auto_cycle:
		return
	var prev_lights := is_night_lights_on()
	time_of_day = fposmod(time_of_day + delta * cycle_hours_per_sec, 24.0)
	var now_lights := is_night_lights_on()
	time_weather_changed.emit(time_of_day, weather, now_lights)
	if now_lights != prev_lights:
		GameLogger.info("昼夜切换：%s，路灯与市场广告牌%s" % [get_formatted_time(), "已亮起" if now_lights else "已熄灭"])


func set_time_of_day(hour: float) -> void:
	time_of_day = fposmod(hour, 24.0)
	time_weather_changed.emit(time_of_day, weather, is_night_lights_on())


func set_weather(new_weather: String) -> void:
	if new_weather not in VALID_WEATHERS:
		return
	weather = new_weather
	time_weather_changed.emit(time_of_day, weather, is_night_lights_on())


func set_auto_cycle(enabled: bool) -> void:
	auto_cycle = enabled
	time_weather_changed.emit(time_of_day, weather, is_night_lights_on())


func is_night_lights_on() -> bool:
	return time_of_day >= NIGHT_LIGHTS_ON_HOUR or time_of_day < NIGHT_LIGHTS_OFF_HOUR


func is_daytime() -> bool:
	return time_of_day >= 6.0 and time_of_day < 18.6


func get_formatted_time() -> String:
	var h := int(floor(time_of_day)) % 24
	var m := int(floor((time_of_day - floor(time_of_day)) * 60.0)) % 60
	return "%02d:%02d" % [h, m]


func get_period_label() -> String:
	if time_of_day < 5.0:
		return "深夜"
	elif time_of_day < 7.5:
		return "清晨"
	elif time_of_day < 11.0:
		return "上午"
	elif time_of_day < 14.0:
		return "正午"
	elif time_of_day < 17.0:
		return "午后"
	elif time_of_day < 19.0:
		return "黄昏"
	elif time_of_day < 22.0:
		return "夜晚"
	return "深夜"


func get_weather_label() -> String:
	return str(WEATHER_LABELS.get(weather, "晴朗"))


func get_hud_summary() -> String:
	var icon := str(WEATHER_ICONS.get(weather, "☀"))
	if weather == WEATHER_CLEAR and not is_daytime():
		icon = "🌙"
	return "%s %s %s" % [icon, get_formatted_time(), get_weather_label()]


## 计算当前时间、天气与年代对应的完整天穹、日月星与光照参数
func get_lighting_profile(era: String = "2008") -> Dictionary:
	var h := fposmod(time_of_day, 24.0)

	# 1. 太阳与月亮轨道路线（东升西落，带微偏南倾角）
	var sun_phase := (h - 6.0) / 12.0 * PI
	var sun_y := sin(sun_phase) * 0.88
	var sun_x := cos(sun_phase) * 0.92
	var sun_z := -0.34
	var sun_dir := Vector3(sun_x, sun_y, sun_z).normalized()

	var moon_phase := (fposmod(h - 18.0, 24.0)) / 12.0 * PI
	var moon_y := sin(moon_phase) * 0.84
	var moon_x := cos(moon_phase) * 0.90
	var moon_z := 0.38
	var moon_dir := Vector3(moon_x, moon_y, moon_z).normalized()

	# 2. 按时刻插值基础天穹与光照关键帧
	var daylight := clampf((sun_dir.y + 0.08) / 0.38, 0.0, 1.0)
	var sunset_glow := clampf(1.0 - absf(sun_dir.y - 0.08) / 0.24, 0.0, 1.0) * clampf((sun_dir.y + 0.16) / 0.18, 0.0, 1.0)
	var night_factor := clampf((-sun_dir.y + 0.04) / 0.24, 0.0, 1.0)

	# 晴朗基底色：深夜深蓝 -> 黎明/黄昏金橙 -> 正午湛蓝
	var sky_top := Color(0.03, 0.05, 0.13).lerp(Color(0.24, 0.50, 0.84), daylight)
	var sky_horizon := Color(0.07, 0.10, 0.20).lerp(Color(0.74, 0.85, 0.95), daylight)
	sky_top = sky_top.lerp(Color(0.26, 0.30, 0.52), sunset_glow * 0.65)
	sky_horizon = sky_horizon.lerp(Color(0.96, 0.56, 0.30), sunset_glow * 0.88)

	var ground_bottom := Color(0.04, 0.06, 0.08).lerp(Color(0.20, 0.28, 0.18), daylight)
	var ground_horizon := Color(0.07, 0.10, 0.14).lerp(Color(0.58, 0.68, 0.56), daylight).lerp(Color(0.76, 0.48, 0.30), sunset_glow * 0.65)

	# 2008 年代轻微怀旧暖调，2026 稍清爽
	if era == "2008":
		sky_horizon = sky_horizon.lerp(Color(0.96, 0.82, 0.58), 0.18 * daylight)

	# 主方向光：白天用太阳，夜晚切换为清冷月光
	var use_moon := sun_dir.y < -0.02
	var active_dir := moon_dir if use_moon else sun_dir
	if active_dir.y < 0.12:
		active_dir.y = 0.12
		active_dir = active_dir.normalized()

	var dir_color: Color
	var dir_energy: float
	if use_moon:
		dir_color = Color(0.62, 0.74, 0.96)
		dir_energy = lerpf(0.22, 0.40, clampf(moon_dir.y, 0.0, 1.0))
	else:
		var warm_sun := Color(1.0, 0.68, 0.38)
		var noon_sun := Color(1.0, 0.93, 0.80) if era == "2008" else Color(1.0, 0.96, 0.90)
		dir_color = noon_sun.lerp(warm_sun, sunset_glow * 0.85)
		dir_energy = lerpf(0.32, 1.24, daylight)

	var ambient_color := Color(0.14, 0.18, 0.30).lerp(Color(0.76, 0.82, 0.88), daylight).lerp(Color(0.92, 0.68, 0.48), sunset_glow * 0.45)
	var ambient_energy := lerpf(0.28, 0.48, daylight)
	var fog_color := sky_horizon
	var fog_density := lerpf(0.0024, 0.0014, daylight)
	var cloud_coverage := 0.22
	var cloud_color := Color(0.22, 0.26, 0.38).lerp(Color(0.98, 0.98, 0.99), daylight).lerp(Color(1.0, 0.74, 0.52), sunset_glow * 0.7)

	var sun_vis := clampf((sun_dir.y + 0.04) / 0.12, 0.0, 1.0)
	var moon_vis := clampf((moon_dir.y + 0.02) / 0.14, 0.0, 1.0) * night_factor
	var star_vis := night_factor

	# 3. 按天气叠加覆写（多云 / 阴雨 / 薄雾）
	var rain_active := false
	match weather:
		WEATHER_CLOUDY:
			var overcast := Color(0.42, 0.46, 0.52).lerp(Color(0.10, 0.12, 0.18), night_factor)
			sky_top = sky_top.lerp(overcast, 0.58)
			sky_horizon = sky_horizon.lerp(overcast.lightened(0.18), 0.55)
			dir_energy *= 0.58
			ambient_energy *= 0.92
			fog_density = 0.0048
			fog_color = sky_horizon
			cloud_coverage = 0.74
			cloud_color = cloud_color.lerp(overcast.lightened(0.15), 0.65)
			sun_vis *= 0.28
			moon_vis *= 0.35
			star_vis *= 0.18
		WEATHER_RAIN:
			rain_active = true
			var storm := Color(0.24, 0.29, 0.36).lerp(Color(0.05, 0.07, 0.12), night_factor)
			sky_top = sky_top.lerp(storm, 0.78)
			sky_horizon = sky_horizon.lerp(storm.lightened(0.12), 0.75)
			dir_color = dir_color.lerp(Color(0.68, 0.76, 0.88), 0.65)
			dir_energy *= 0.36
			ambient_color = ambient_color.lerp(Color(0.45, 0.54, 0.64), 0.55)
			ambient_energy *= 0.78
			fog_density = 0.0085
			fog_color = sky_horizon
			cloud_coverage = 0.95
			cloud_color = storm.lightened(0.08)
			sun_vis = 0.0
			moon_vis *= 0.08
			star_vis = 0.0
		WEATHER_FOG:
			var mist := Color(0.76, 0.80, 0.82).lerp(Color(0.12, 0.15, 0.22), night_factor)
			sky_top = sky_top.lerp(mist, 0.62)
			sky_horizon = sky_horizon.lerp(mist, 0.85)
			dir_energy *= 0.64
			fog_density = 0.0155
			fog_color = mist
			cloud_coverage = 0.62
			cloud_color = mist
			sun_vis *= 0.35
			moon_vis *= 0.35
			star_vis *= 0.15

	return {
		"hour": h,
		"weather": weather,
		"sun_dir": sun_dir,
		"moon_dir": moon_dir,
		"active_light_dir": active_dir,
		"sky_top": sky_top,
		"sky_horizon": sky_horizon,
		"ground_bottom": ground_bottom,
		"ground_horizon": ground_horizon,
		"dir_color": dir_color,
		"dir_energy": dir_energy,
		"ambient_color": ambient_color,
		"ambient_energy": ambient_energy,
		"fog_color": fog_color,
		"fog_density": fog_density,
		"sun_vis": sun_vis,
		"moon_vis": moon_vis,
		"star_vis": star_vis,
		"cloud_coverage": cloud_coverage,
		"cloud_color": cloud_color,
		"night_lights_on": is_night_lights_on(),
		"rain_active": rain_active,
	}
