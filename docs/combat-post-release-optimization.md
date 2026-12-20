# 《归乡》独立丧尸战斗模式 · 后期建模与深度优化路线图

> **适用版本**：基于 `v1.1.0` 独立战斗模式垂直切片（[combat-vertical-slice-report.md](combat-vertical-slice-report.md)）  
> **硬件性能红线**：`Intel(R) Iris(R) Xe Graphics`（D3D12 Forward+）同屏 10 怪作战维持平均 ≥ 60 FPS、`P99 ≤ 16.67–20 ms`、物理耗时目标 `< 3.0 ms`  
> **架构红线**：所有新增资产与系统必须保持与原版探索模式及 `save_slot_1.json` 彻底隔离。

---

## 一、丧尸 3D 建模、绑骨与动画升级规范

当前 `v1.1.0` 使用 [zombie_enemy.gd](../scripts/combat/zombie_enemy.gd) 中的关节化灰盒模型验证了 AI 寻路、三部位受击、前摇预警与对象池。后期替换为正式 Blender PBR 建模资产时，请严格遵循以下生产规范：

### 1. 风格、尺度与性能预算
* **世界观与乡土辨识度**：贴合 2026 年张塝镇/田六村的写实风格化基调，避免泛科幻怪兽感：
  * **蹒跚者（`zombie_shambler.glb`）**：身高 `1.74 m`，脚底严格归零 `y = 0`。微驼背轮廓、破旧劳保外套/雨靴/褪色农装，皮肤偏青灰干枯，头部对比度高于躯干便于右键凝视瞄准弱点。
  * **狂奔者（`zombie_runner.glb`）**：身高 `1.68 m`，脚底归零 `y = 0`。更瘦削前倾的剪影、暗红/深褐破损运动外套，跑动时摆臂幅度大，中远距离即可与蹒跚者一眼区分。
* **面数与材质硬预算（对齐 Iris Xe 60 FPS 红线）**：
  * `LOD0`：`3,500 – 5,500 tris`；`LOD1`（距相机 > 14 m 自动切换）：`1,400 – 2,200 tris`。
  * **单材质/共享图集**：每原型仅 1 张材质槽（`1K Albedo + 1K ORM + 1K Normal`），**严禁每只丧尸独立 Shader 或额外动态 `OmniLight3D`**。
  * **前摇自发光通道**：眼部使用独立 `Emission` 贴图掩码或极简双球面子网格，在 `WINDUP` 阶段驱动 `emission_energy` 飙升，保留“无需文字即可读懂前摇”的盲测优势。

### 2. 骨骼层级与骨骼绑定 Hurtbox
* **统一 20 根骨骼命名**（与现有 `protagonist_custom_2008/2026.glb` 保持一致）：
  `Root, Hips, Spine, Chest, Neck, Head, Shoulder.L/R, UpperArm.L/R, LowerArm.L/R, Hand.L/R, UpperLeg.L/R, LowerLeg.L/R, Foot.L/R`
* **部位受击盒升级**：
  * 将 [zombie_enemy.gd](../scripts/combat/zombie_enemy.gd) 中当前静态坐标的 3 个 `Hurtbox3D` 改为挂载在 `BoneAttachment3D` 上：
    * `Hurtbox_Head` → `Head`（球体 `r = 0.17 m`）
    * `Hurtbox_Torso` → `Chest`（胶囊 `r = 0.25 m, h = 0.65 m`）
    * `Hurtbox_Legs` → `UpperLeg.L / UpperLeg.R` 或 `Hips` 下移（胶囊 `r = 0.23 m, h = 0.65 m`）
  * 收益：丧尸低头前扑、后仰硬直或瘸腿摇晃时，爆头与打腿判定将严丝合缝跟随真实骨骼动画。

### 3. 必备动画清单与帧事件绑定
| 动画剪辑 | 循环模式 | 推荐时长 | 关键帧/事件要求 |
|---|---|---|---|
| `Idle` / `ShambleWalk` / `Run` | `LOOP_LINEAR` | 2.0s / 1.2s / 0.65s | 落脚相位对齐 `0.25 / 0.75`，便于同步丧尸脚步音 |
| `CrippleLimp` | `LOOP_LINEAR` | 1.35s | 单腿拖行、重心低倾，直观传达“打腿致残减速”状态 |
| `TelegraphWindup` | `LOOP_NONE` | **0.48s (Shambler) / 0.42s (Runner)** | 前 0.15s 猛抬双臂张口仰头，视觉辨识峰值集中在 0.20–0.40s |
| `LungeBite` | `LOOP_NONE` | 0.55s | 在第 `0.10s` 放置 Method Track 触发 `attack_strike_requested`，彻底对齐动作与伤害帧 |
| `HitReact_Head` / `HitReact_Body` | `LOOP_NONE` | 0.30s | 上半身叠加（Additive）受击抽搐，不打断步伐位移 |
| `StaggerLoop` | `LOOP_LINEAR` | 1.40s | 双手掩面/踉跄后仰，明确提示“可按 2 撬棍重击处决” |
| `DeathFall` / `FinisherDeath` | `LOOP_NONE` | 1.10s | 倒地后平滑沉降/溶解回对象池 |

---

## 二、武器与主角战斗建模 / 动画管线

当前 [combat_component.gd](../scripts/combat/combat_component.gd) 使用程序化几何体作为手枪与撬棍占位，后期替换为正式武器 GLB 与双视角动画时，按以下结构无缝对接：

### 1. 核心武器 GLB 建模与挂点标准
* **9mm 旧式手枪（`assets/models/weapons/pistol_9mm.glb`）**
  * **面数与贴图**：`1,200 – 2,000 tris`，1K PBR（冷轧做旧钢 + 木/胶木握把，呼应 2008–2026 年代质感）。
  * **层级与可动部件**：根原点对齐握把掌心（直连主角 `Hand.R`）；独立子节点 `Mesh_Slide`（开火向后滑膛 + 空仓挂机）、`Mesh_Magazine`（换弹可拔插）、`Marker3D` 挂点 `MuzzleSocket`（精确定位枪口火光与两阶段视差射线起点）与 `EjectSocket`（抛壳粒子出口）。
* **锈蚀撬棍（`assets/models/weapons/crowbar_melee.glb`）**
  * **面数与贴图**：`600 – 1,000 tris`，1K PBR（剥落红漆 + 磨损铁刃高光，暗处也具轮廓可读性）。
  * **挂点规范**：根原点对齐握持中心；设 `BladeStart` / `BladeEnd` 两个 `Marker3D` 用于生成挥击动态拖尾（Ribbon Trail）与精准命中火花落点。
* **补给道具 Prop（`ammo_box_9mm.glb`、`medkit_vintage.glb`）**
  * 每个 `< 400 tris`，共享发光描边/微弱地面光环，替换 [combat_director.gd](../scripts/combat/combat_director.gd) 中的方块补给箱。

### 2. 1P / 3P 持械与动作融合升级
* **3P 上半身分离融合（AnimationTree 升级）**：
  * 在 [player.gd](../scripts/player/player.gd) 现有的 `AnimationNodeStateMachine` 外包裹一层 `AnimationNodeBlend2`（启用 Bone Filter，仅覆盖 `Spine → Head` 与左右臂骨骼），下半身继续复用现有 `Walk / Run / CrouchWalk` 及锁相脚步声，上半身叠加 `AimPistol / FirePistol / ReloadPistol / MeleeCombo1-3 / EvadeShove`。
* **1P 沉浸持械手部 Viewmodel**：
  * 基于 `protagonist_custom_2026.glb` 裁切独立 1P 前臂+双手子骨骼网格（或沿用现有 1P 见身架构叠加专有手部动作轨），配合右键凝视（`FOV 70° → 42°`）平滑切入机械瞄具/过肩精瞄姿态。

### 3. 武器库与技能的受控扩展（数据驱动）
沿用 [weapon_config.gd](../scripts/combat/weapon_config.gd) 与 [skill_config.gd](../scripts/combat/skill_config.gd) 的 `Resource` 架构，后续只需新增 `.tres` + 对应 GLB 即可扩展，不侵入核心状态机：
* **候选扩展武器**：双管猎枪（极慢换弹、近距高削韧扇面击飞，强化 RE2 稀缺感）、土制燃烧瓶（区域封路 + 持续硬直）。
* **2008 时空闪切视觉升级**：加入独立全屏 Shader 通道（0.18s 胶片烧灼/色差撕裂 + 2008 异位面残影拖尾），让每次按 `Q` 的时空穿梭极具视觉冲击力。

---

## 三、战斗场景、视听反馈与多地图扩展

### 1. 田六村战斗版专属氛围与战术掩体
* 在 [tianliu_combat.tscn](../scenes/combat/tianliu_combat.tscn) 中叠加战斗专属层 `CombatProps`（不影响原版探索场景）：
  * **战术掩体与导流**：低矮木栅栏、院口沙袋/杂物堆、熄火面包车闪烁双闪（作为天然绕桩与卡视野掩体，并自动纳入 `DualEraNavBuilder` 烘焙）。
  * **生存恐怖光影**：2026 战斗版调暗全局环境光，强化暖黄路灯与手电筒锥光（1 盏玩家 `SpotLight3D`，关闭非必要阴影或低分辨率阴影），营造 RE2 警局式明暗压迫感。
  * **轻量化打击 VFX 池**：受击血雾粒子（`GPUParticles3D` 预分配池）、墙壁弹孔 `Decal` 环形队列（上限 24 个）、近战挥棍刀光与弹壳抛射。

### 2. 真实分层音效替换
* 当前 [combat_sfx_synth.gd](../scripts/combat/combat_sfx_synth.gd) 已实现完整 12 类程序化战斗音效事件路由。后期可将 `CombatSfxSynth` 升级为「优先加载 `assets/audio/combat/*.wav` 真实录音素材（含多变体随机防听觉疲劳）+ 缺失时自动回退程序化合成」，并把丧尸嘶吼/脚步升级为 `AudioStreamPlayer3D` 空间声源，让玩家听声辨位预判背后逼近的丧尸。

### 3. 扩展至桥东市场与中心小学
按现有独立场景范式复制即可，零改动原版地图：
* **`scenes/combat/qiaodong_combat.tscn`（桥东市场）**：窄巷摊位多，适合近距离撬棍格斗 + 拐角遇敌生存恐怖节奏。
* **`scenes/combat/school_combat.tscn`（中心小学 / 华毅学校）**：操场开阔、铁栅栏校门与车棚形成天然防御阵地，适合高波次尸潮攻防战。

---

## 四、性能与工程深度优化清单（按优先级排期）

| 优先级 | 优化项 | 现状与目标 | 落地方式 |
|---|---|---|---|
| **P0** | **丧尸与武器正式 GLB 替换 + 骨骼绑定 Hurtbox** | 灰盒几何体 → 风格化 3D PBR 资产 | 按第一节/第二节 Blender 规范导出 `.glb`，通过 `BoneAttachment3D` 挂载 `Hurtbox3D` 与 `MuzzleSocket` |
| **P0** | **AI 物理步耗时压降** | 60s 压测 `phys_avg_ms ≈ 9.0 ms` → 目标 `< 3.0 ms` | ① 战斗场景房屋碰撞改用简化 `BoxShape3D` 替代高精度 `ConcavePolygonShape3D`；② 距玩家 > 12 m 的外圈丧尸采用 30Hz 错峰移动/避障更新；③ 限制 `move_and_slide()` 最大滑移迭代次数 `max_slides = 3` |
| **P1** | **真实空间音效 + 弹孔/血雾 VFX 对象池** | 程序化单声道 SFX → 空间 3D 分层音效 + 视觉冲击 | `AudioStreamPlayer3D` + 多变体音效表 + `Decal` / `GPUParticles3D` 预分配池 |
| **P1** | **独立战斗战绩存档** | 当前仅单局结算 → 持久化最高波次/爆头率/通关时间 | 写入独立 `user://saves/combat_records.json`，与探索存档 `save_slot_1.json` 物理隔离 |
| **P2** | **处决特写与 1P/3P 动画融合** | 程序化摆动 → 上半身 `Blend2` + 处决短运镜 | 扩展主角 `AnimationTree` 骨骼过滤层 + 近战处决时 0.25s 轻微 FOV 推拉 |
| **P2** | **移动端触控战斗适配** | 当前支持桌面键鼠 → 补齐 Android 触控按钮 | 复用 `mobile_controls.tscn` 并在战斗模式动态显示射击/切枪/闪避/时空闪切虚拟键 |

---

## 五、后期每次迭代的自动化验收门禁

任何新模型、新武器、新地图合入前，必须通过以下 4 道硬门禁，防止画质升级导致手感或帧率回退：
1. **Blender 资产质检**：`non_manifold_edges == 0`、`unweighted_verts == 0`、`min_z == 0.0`、面数与材质槽在预算内。
2. **资源导入与类缓存检查**：`godot --headless --import --path .` 零报错。
3. **GUT 全量测试全绿**：`godot --headless --path . -s addons/gut/gut_cmdln.gd -gexit`（原有 42 探索用例 + 战斗单测/集成测试 100% 通过，存档零污染）。
4. **60 秒 D3D12 实机压测**：`Intel Iris Xe` 下满足 `stuck_zombies == 0`、`oob == 0`、`frustum_violations == 0`、`0 Error`，平均帧率 `≥ 60 FPS`。
