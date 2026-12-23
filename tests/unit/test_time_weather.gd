## 天气与昼夜时间系统单元测试
extends GutTest


func before_each() -> void:
	TimeWeatherManager.set_auto_cycle(false)
	TimeWeatherManager.set_time_of_day(15.5)
	TimeWeatherManager.set_weather(TimeWeatherManager.WEATHER_CLEAR)


func test_night_lights_threshold_at_19_00() -> void:
	TimeWeatherManager.set_time_of_day(18.75)
	assert_false(TimeWeatherManager.is_night_lights_on(), "18:45 路灯与广告牌不应亮起")

	TimeWeatherManager.set_time_of_day(19.0)
	assert_true(TimeWeatherManager.is_night_lights_on(), "19:00 整路灯与市场广告牌必须亮起")

	TimeWeatherManager.set_time_of_day(22.5)
	assert_true(TimeWeatherManager.is_night_lights_on(), "22:30 夜间路灯与广告牌应保持亮起")

	TimeWeatherManager.set_time_of_day(5.0)
	assert_true(TimeWeatherManager.is_night_lights_on(), "凌晨 05:00 路灯仍应保持亮起")

	TimeWeatherManager.set_time_of_day(6.0)
	assert_false(TimeWeatherManager.is_night_lights_on(), "清晨 06:00 路灯应熄灭")


func test_day_sun_and_night_moon_stars() -> void:
	TimeWeatherManager.set_time_of_day(12.0)
	TimeWeatherManager.set_weather(TimeWeatherManager.WEATHER_CLEAR)
	var day_p := TimeWeatherManager.get_lighting_profile("2026")
	assert_gt(float(day_p["sun_vis"]), 0.9, "正午晴朗应可见太阳")
	assert_lt(float(day_p["moon_vis"]), 0.05, "正午不应出现月亮")
	assert_lt(float(day_p["star_vis"]), 0.05, "正午不应出现星星")
	assert_false(bool(day_p["night_lights_on"]), "正午路灯应关闭")

	TimeWeatherManager.set_time_of_day(22.0)
	var night_p := TimeWeatherManager.get_lighting_profile("2026")
	assert_lt(float(night_p["sun_vis"]), 0.05, "22:00 太阳应已落山")
	assert_gt(float(night_p["moon_vis"]), 0.7, "22:00 晴夜应可见月亮")
	assert_gt(float(night_p["star_vis"]), 0.7, "22:00 晴夜应可见星空")
	assert_true(bool(night_p["night_lights_on"]), "22:00 路灯与广告牌应点亮")


func test_weather_profiles_differ() -> void:
	TimeWeatherManager.set_time_of_day(14.0)
	TimeWeatherManager.set_weather(TimeWeatherManager.WEATHER_CLEAR)
	var clear_p := TimeWeatherManager.get_lighting_profile("2026")
	assert_false(bool(clear_p["rain_active"]))

	TimeWeatherManager.set_weather(TimeWeatherManager.WEATHER_RAIN)
	var rain_p := TimeWeatherManager.get_lighting_profile("2026")
	assert_true(bool(rain_p["rain_active"]), "阴雨天气应开启降雨粒子")
	assert_lt(float(rain_p["dir_energy"]), float(clear_p["dir_energy"]), "阴雨光照应弱于晴朗")

	TimeWeatherManager.set_weather(TimeWeatherManager.WEATHER_FOG)
	var fog_p := TimeWeatherManager.get_lighting_profile("2026")
	assert_gt(float(fog_p["fog_density"]), float(clear_p["fog_density"]) * 3.0, "薄雾天气雾浓度应明显更高")
