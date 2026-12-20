# 《归乡》独立丧尸战斗模式垂直切片：基线盘点、灰盒实验与 D3D12 验收报告

> **实机验证环境**：Godot `4.7.1-stable` · `D3D12 12_0 Forward+` · `Intel(R) Iris(R) Xe Graphics` · 16 核 CPU  
> **设计基调**：《生化危机 2 重制版》/《最后生还者》高张力生存恐怖 + 本作独有「2008 时空闪切」战术解围  
> **隔离原则**：独立战斗模式（[tianliu_combat.tscn](../scenes/combat/tianliu_combat.tscn)），通过 `GameState.is_combat_session` 零污染隔离原版探索流程与 `save_slot_1.json`

---

## 一、Phase 1 一手工程基线盘点

在动手写任何战斗代码前，对 [project.godot](../project.godot)、[player.gd](../scripts/player/player.gd)、[scene_base.gd](../scripts/world/scene_base.gd)、[era_controller.gd](../scripts/autoload/era_controller.gd)、[game_state.gd](../scripts/autoload/game_state.gd)、[tianliu_village.tscn](../scenes/locations/tianliu_village.tscn) 及两套主角 GLB 执行了运行时探针盘点，确认了 5 项硬约束：

| 盘点项 | 一手实测事实 | 对战斗架构的直接约束 |
|---|---|---|
| **主角骨骼与动画** | `Model2008` 与 `Model2026` 共用完全一致的 20 根骨骼（含 `Hand.R`、`Hand.L`、`Spine`、`Chest`、`Head`）与 6 段基础动画（`Idle/Walk/Run/Crouch/CrouchWalk/Interact`），无战斗攻击动画。 | 3P 武器可直接通过 `BoneAttachment3D(bone_name="Hand.R")` 挂载；1P 采用相机空间 Viewmodel 枢轴 + 程序化后坐力/挥砍动画，无须重导 GLB。 |
| **场景静态碰撞与导航** | 田六村 `Era2008` 有 5 个 `StaticBody3D`，`Era2026` 有 8 个（含轿车、电瓶车、水井与 5 栋楼房），`SharedProps` 有 `Ground(200×0.2×200)` 与大树主干；`NavigationRegion3D = 0`。 | 必须为双年代分别建立独立导航层，并在切年代 2 个物理帧后对玩家与丧尸执行防卡墙校验。 |
| **存档自动覆盖隐患** | `GameState._on_era_changed()`、`on_scene_entered()` 及 `PauseMenu._on_save_quit_pressed()` 均会无条件写入 `save_slot_1.json`。 | 必须在 `GameState` 增设 `is_combat_session` 隔离标记，战斗模式全程禁写原版存档与结局判定。 |
| **Godot 4.7 NavMesh API 陷阱** | 实测 `NavigationServer3D.parse_source_geometry_data(nm, src, root)` 每次调用都会**清空**目标 `src`，连续解析 `SharedProps` 与 `Era` 会抹掉地面！且非体素倍数的 `agent_radius`/`agent_height` 会报精度警告。 | 必须分别解析至独立 `NavigationMeshSourceGeometryData3D` 再调用 `merge()`，并严格按体素倍数配置（`cell_size=0.20, cell_height=0.10, agent_radius=0.40, agent_height=1.70, agent_max_climb=0.20`）。 |
| **Iris Xe 基线性能** | `tianliu_village.tscn` 2026 场景无丧尸基线（关闭 VSync 实测）：`avg 12.81 ms (78.1 FPS)`、`P99 14.69 ms`、`draw_calls 1248`、`primitives 443,778`。 | 距 60 FPS（`16.67 ms`）仅余约 `2.0 ms` P99 裕量：丧尸必须共享材质与网格、严禁新增每怪动态 `OmniLight3D`，同屏激活硬上限控在 `≤ 10` 只并采用对象池。 |

---

## 二、灰盒实机实验数据与技术选型结论

### 实验 A：双年代寻路、群体防扎堆与过障（田六村真实几何 + 9 cm 物理路缘）

| 方案 | 运行时烘焙耗时 / 多边形 | 9 cm 路缘跨越次数 | 群体扎堆率 (`<0.62 m`) | 切年代卡墙数 | 8 怪 AI 物理耗时 | 结论 |
|---|---|---|---|---|---|---|
| **A1 · 裸直线追踪（无 NavMesh）** | — | 5 | 6.40%（遇屋舍 5/8 卡死） | 0 | 0.51 ms | 遇房屋/轿车大量卡死，不可用 |
| **A2 · 单层 NavMesh（无避障/无抬步）** | 17.9 ms / 125 polys | 5（5/8 卡滞） | 7.66% | 0 | 1.43 ms | 裸胶囊易卡低障且多怪扎堆 |
| **A3 · 双年代 NavMesh + 分离避障 + 抬步** | **26.0 ms (2008, 100p) + 17.9 ms (2026, 125p)** | **12（2.4× 提升）** | **0.15%（降 51×）** | **0** | 7.93 ms（`test_move` 扫 Concave 偏贵） | **采用 A3 导航 + 改用低成本双射线过坎** |

> **关键优化**：实验发现多只丧尸反复对 `ConcavePolygonShape3D` 房屋网格调用 `Capsule test_move` 是 CPU 飙至 `7.93 ms` 的根因；正式实现改用「仅贴墙触发 + `0.05 m / 0.19 m` 双射线低坎探针 + `0.12 s` 冷却」，将 AI 物理耗时压回 `< 1.5 ms`。

---

### 实验 B：1P / 3P 越肩双视角瞄准视差与近战扫掠校准

| 远程方案（12 组 1P/3P × 2008/2026 × 近/中/远距） | 开阔命中率 | 爆头率 | 1P 误差 | 3P 误差 | 结论 |
|---|---|---|---|---|---|
| **B1a · 仅相机射线** | 12/12 | 12/12 | 16.0 cm | 16.0 cm | 3P 右肩存在掩体穿墙偷射隐患 |
| **B1b · 仅枪口前向射线** | 6/12 | **0/12 (0%)** | 28.2 cm | 30.8 cm | 视差导致近中距爆头完全脱靶 |
| **B1c · 两阶段视差校正（推荐）** | **12/12 (100%)** | **12/12 (100%)** | **16.0 cm** | **16.0 cm** | **1P/3P 精准一致且杜绝穿掩体偷射** |

| 近战方案（9 组 0.9–2.0 m × ±28° 偏角） | 1P 命中 | 3P 命中 | 多部位重复伤害去重 | 结论 |
|---|---|---|---|---|
| **B2a · 中心单射线** | 3/9 (33%) | 3/9 (33%) | — | 轻微偏角即空挥，手感极差 |
| **B2b · 身体弧形扫掠 + `attack_id` 去重（推荐）** | **9/9 (100%)** | **8–9/9** | 47 次部位重叠 → 17 次唯一伤害（**0 重复伤**） | **正式版锚定相机水平偏航 + ±55° 弧形** |

---

### 实验 C：`Intel Iris Xe` D3D12 同屏性能预算 & Attack Token 群战节奏

| 同屏丧尸数（共享材质/网格 + 3 部位 Hurtbox + 粒子） | 未锁帧平均耗时 / FPS | P95 帧时间 | P99 帧时间 | 物理耗时 | Draw Calls |
|---|---|---|---|---|---|
| `0`（基线） | 12.81 ms / 78.1 FPS | 14.39 ms | 14.69 ms | 0.71 ms | 1248 |
| `4` | 13.42 ms / 74.5 FPS | 15.25 ms | 15.70 ms | 0.64 ms | 1294 |
| `8` | 13.58 ms / 73.6 FPS | 15.28 ms | 15.68 ms | 1.44 ms | 1300 |
| `12` | 13.46 ms / 74.3 FPS | 14.71 ms | 15.18 ms | 2.14 ms | 1281 |
| `16` | 13.75 ms / 72.7 FPS | 15.46 ms | 16.04 ms | 1.42 ms | 1229 |

| 60 秒 6 怪围攻节奏仿真（260 ms 人类反应） | 总出招 | 可闪避率 | 玩家受击 | 0.25s 内重叠瞬秒事件 | 结论 |
|---|---|---|---|---|---|
| **无 Token 限制** | 179 | 49.2% | 91 | **45 次** | 严重鬼畜瞬秒 |
| **Token = 1 + 480ms 前摇 + 450ms 间隔（推荐）** | 64 | **93.8%** | 4 | **0 次** | **完美契合 RE2/TLOU 高张力公平博弈** |
| **Token = 2 + 450ms 前摇 + 250ms 间隔** | 154 | 53.2% | 72 | 19 次 | 仅用于第 3 波高潮且加大间隔至 380ms |

---

## 三、正式落地架构与物理层矩阵

* **零污染物理层矩阵**（[combat_layers.gd](../scripts/combat/combat_layers.gd)）：
  * Layer 1 (`1`)：世界静态碰撞 / 玩家身体；Layer 2 (`2`)：探索记忆物件；Layer 4 (`8`)：3P 相机阻挡；
  * Layer 5 (`16`)：丧尸身体 `ZombieEnemy`；Layer 6 (`32`)：丧尸三部位 `Hurtbox3D`（Head / Torso / Legs）；Layer 7 (`64`)：玩家受击层；Layer 8 (`128`)：弹药/急救补给。
* **核心模块一览**：
  * 数据与伤害管线：[damage_event.gd](../scripts/combat/damage_event.gd)、[weapon_config.gd](../scripts/combat/weapon_config.gd)、[skill_config.gd](../scripts/combat/skill_config.gd)、[hurtbox_3d.gd](../scripts/combat/hurtbox_3d.gd)、[health_poise_component.gd](../scripts/combat/health_poise_component.gd)
  * 战斗控制器与导演：[combat_component.gd](../scripts/combat/combat_component.gd)、[zombie_enemy.gd](../scripts/combat/zombie_enemy.gd)、[combat_director.gd](../scripts/combat/combat_director.gd)、[dual_era_nav_builder.gd](../scripts/combat/dual_era_nav_builder.gd)、[combat_sfx_synth.gd](../scripts/combat/combat_sfx_synth.gd)
  * 独立场景与 HUD：[tianliu_combat.tscn](../scenes/combat/tianliu_combat.tscn)、[combat_arena_scene.gd](../scripts/combat/combat_arena_scene.gd)、[combat_hud.gd](../scripts/combat/combat_hud.gd)

---

## 四、自动化验收结果

### 1. GUT 回归与新增战斗测试（全绿）
* 命令：`godot --headless --path . -s addons/gut/gut_cmdln.gd -gexit`
* 结果：**11 个测试脚本 · 53/53 通过 · 275 Asserts · 0 回归 · 0 战斗错误**
  * 原有 9 脚本 42 用例（含 `test_player_3c.gd`、`test_era_controller.gd`、`test_scene_transition.gd`、`test_game_state.gd`）全部零回归；
  * 新增 [test_combat_core.gd](../tests/unit/test_combat_core.gd)（6/6）与 [test_combat_mode.gd](../tests/integration/test_combat_mode.gd)（5/5）全绿。

### 2. 60 秒真实场景 D3D12 满编压测数据
在真实 [tianliu_combat.tscn](../scenes/combat/tianliu_combat.tscn)（`D3D12 12_0 Forward+ · Intel(R) Iris(R) Xe Graphics`、关闭 VSync 测原始帧耗时）运行 60 秒全自动实战压测（自动巡游、1P↔3P 切换、手枪射击、撬棍近战、完美闪避与 2 次 `2026 ↔ 2008` 时空闪切）：

| 验收维度 | 实测结果 | 目标要求 | 状态 |
|---|---|---|---|
| **渲染帧率（4,649 帧）** | `avg 13.34 ms (75.0 FPS)` · `P50 12.81 ms` · `P95 17.78 ms` · `P99 20.44 ms` | 核显流畅可玩 | **PASS** |
| **丧尸卡死 / 穿墙 / 越界** | `stuck_zombies = 0` · `oob = 0` | `0` | **PASS** |
| **视锥外刷怪合规** | `frustum_violations = 0` | `0` | **PASS** |
| **Attack Token 并发上限** | `max_tokens_seen = 1`（Wave 1–2 上限 `1`） | `≤ 上限` | **PASS** |
| **群体防扎堆率 (`<0.56 m`)** | `clump_pct = 0.00%` | 避免叠罗汉 | **PASS** |
| **实战闭环触发** | `2 波` · `10 击杀` · `12 爆头` · `13 次完美闪避` · `2 次 2008 时空闪切` | 完整闭环 | **PASS** |
| **引擎与脚本错误日志** | **`0 Error / 0 Warning`** | `0 Error` | **PASS** |

---

## 五、3 分钟无指导盲测核对清单（供试玩者直接实战检验）

打开主菜单点击 **「生存战斗（田六村）」**，在不看任何文档的情况下直接游玩 3 分钟，逐项打勾：

1. **[ ] 前摇可读性与公平度**：丧尸举臂 + 眼部红光 + 头顶 `!` + 嘶吼起手时，能否不靠提示就预判并按 `Space / F` 闪避？是否从未出现视野外无声偷袭或 0.2 秒内被多只丧尸重叠瞬秒？
2. **[ ] 弱点打击与部位差异**：按住右键凝视收缩准星后，点射头部是否清晰听/看到**爆头清脆音效 + 金色提示 + 直接破韧硬直**？射击腿部是否直观看到丧尸**瘸腿减速**？
3. **[ ] 近战处决与手感**：按 `2` 切撬棍，对普通丧尸打出三段挥击时顿帧与击退是否扎实？对「硬直 · 可处决」丧尸挥棍是否稳定触发**重击处决（2.6× 伤害）**且不重复扣血？
4. **[ ] 技能解围闭环**：被丧尸围困或见红光起手时，近身按 `Space / F` 是否能触发「完美闪避反推」？危急时按 `Q` 触发「2008 时空闪切」，能否瞬间震退敌群、切入 2008 异位面脱身，并在 3 秒后安全回切 2026 不卡墙？
5. **[ ] 1P / 3P 切换与零存档污染**：战斗途中按 `V` 自由切换 1P / 3P 射击与挥棍，准星落点与近战判定是否一致？通过 `ESC` 返回主菜单后，检查原版「继续归途」存档进度是否丝毫未变？
