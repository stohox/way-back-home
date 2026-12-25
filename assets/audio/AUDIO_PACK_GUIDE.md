# 音频资源替换清单（零改代码即插即用）

`AudioBus` 会按 **`.ogg` → `.wav` → `AmbientAudioSynth` 程序化占位音** 的顺序自动解析。
下载好 CC0 / 免署名商用素材后，只需按下方路径与文件名放入对应目录（在 Godot 编辑器重新导入一次），即可立即覆盖占位音。

## 1. 背景音乐（建议 `.ogg` Vorbis，44.1kHz，96–128kbps，60–180s 无缝循环）

| 目标路径 | 用途 | 推荐搜索词 |
|---|---|---|
| `assets/audio/music/bgm_menu.ogg` | 主菜单背景曲（无则回退 `bgm_homecoming_piano.wav`） | `nostalgic piano`, `sentimental healing` |
| `assets/audio/music/bgm_2008.ogg` | 2008 夏日怀旧乡村 | `nostalgic acoustic guitar`, `countryside summer` |
| `assets/audio/music/bgm_2026.ogg` | 2026 暮色抒情钢琴 | `warm dusk piano`, `melancholic piano` |
| `assets/audio/music/bgm_combat.ogg` | 生存丧尸 / Boss 战独立曲目 | `dark tense percussion`, `samurai tension` |

## 2. 分区环境音（建议 `.ogg` Vorbis，44.1kHz，96kbps，20–60s 无缝循环）

区域位置与衰减半径可在 `data/town_audio_zones.json` 调整：

| 目标路径 | 覆盖区域 | 推荐搜索词（Freesound CC0） |
|---|---|---|
| `assets/audio/ambience/amb_2008_summer.ogg` | 2008 全局夏日基底（覆盖现有 `.wav`） | `summer countryside cicadas` |
| `assets/audio/ambience/amb_2026_dusk.ogg` | 2026 全局黄昏基底（覆盖现有 `.wav`） | `evening rural ambience` |
| `assets/audio/ambience/amb_paddy_wind.ogg` | 田六村稻田风声 | `wind grass field loop`, `wheat field wind` |
| `assets/audio/ambience/amb_river_water.ogg` | 蕲水河岸 / 大桥流水 | `gentle river stream loop` |
| `assets/audio/ambience/amb_market_crowd.ogg` | 桥东集市人声 | `outdoor market crowd ambience` |
| `assets/audio/ambience/amb_nightmarket_bbq.ogg` | 2026 桥东夜市炭火滋滋声 | `bbq sizzling charcoal` |
| `assets/audio/ambience/amb_school_yard.ogg` | 中心小学操场远景 | `school playground ambience distant` |
| `assets/audio/ambience/sfx_school_bell.wav` | 2008 中心小学远处电铃（单声道短音效） | `school bell chime` |

## 3. 载具音效（引擎用 `.ogg` 循环，喇叭/铃铛用单声道 `.wav`）

| 目标路径 | 用途 | 推荐搜索词 |
|---|---|---|
| `assets/audio/vehicles/veh_car_engine.ogg` | 东升教练车引擎循环（随速度动态变调） | `car engine idle loop` |
| `assets/audio/vehicles/veh_moto_engine.ogg` | 125 摩托引擎循环 | `motorcycle scooter idle loop` |
| `assets/audio/vehicles/veh_bike_freewheel.ogg` | 二八大杠飞轮棘轮循环 | `bicycle freewheel clicking` |
| `assets/audio/vehicles/sfx_car_horn.wav` | 汽车/摩托喇叭 | `car horn short` |
| `assets/audio/vehicles/sfx_bike_bell.wav` | 自行车车铃 | `bicycle bell ring` |

## 4. 脚步声（支持 `_01`~`_06` 多变体随机防重复，单声道 `.wav` 44.1kHz）

- `assets/audio/sfx/sfx_step_dirt_01.wav` ~ `_04.wav`（或单文件 `sfx_step_dirt.wav`）
- `assets/audio/sfx/sfx_step_concrete_01.wav` ~ `_04.wav`
- `assets/audio/sfx/sfx_step_grass_01.wav` ~ `_04.wav`
- `assets/audio/sfx/sfx_step_wood_01.wav` ~ `_04.wav`
- `assets/audio/sfx/sfx_step_water_01.wav` ~ `_04.wav`
