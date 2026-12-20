# 《归乡》3C 操作体验与双年代风格化主角设计文档

- **适用版本**：Godot `4.7.1-stable`（Forward+ / D3D12）
- **目标硬件基准**：Intel Iris Xe 核显（帧率降幅预算 `≤ 10%`）
- **共用场景**：`tianliu_village.tscn`（田六村）、`qiaodong_market.tscn`（桥东市场）、`central_school.tscn`（中心小学 / 华毅学校）

---

## 一、核心产品定位与设计原则

1. **慢节奏叙事优先**：保留步行模拟器沉静的归乡氛围，通过身体在场感、双年代体型反差与细腻观察操作增强沉浸感，而非动作游戏式快节奏操控。
2. **双年代身体与穿搭对照（2008 ↔ 2026）**：
   - **2008 年（10 岁孩童形态）**：总高 `1.38 m`、眼高 `1.24 m`、5.5 头身日系风格化比例。造型为焦糖橘棕→玫瑰粉挑染炸毛双耳状鬓角发型、彩色发夹、黑色铆钉项圈、骷髅印花黑 T 恤叠穿黑白条纹长袖、双交叉铆钉腰带、红格子补丁短裤与垂带、条纹袜套、彩色运动鞋。
   - **2026 年（现代都市成年形态）**：总高 `1.68 m`、眼高 `1.54 m`、6.5 头身青年比例。保留标志性焦糖粉挑染双耳鬓角发型以维持角色辨识度，穿搭升级为颈挂银灰头戴耳机、卡其短款飞行员夹克内搭米白上衣、黑色斜挎胸包、深灰工装长裤、智能手表与米白厚底运动鞋。
3. **1P 见身默认 + V 键无缝切换 3P**：
   - 默认第一人称沉浸视角：头部网格（`SM_Char_Head`）设为 `SHADOW_CASTING_SETTING_SHADOWS_ONLY`（不可见于 1P 相机但保留完整地面阴影），低头看脚时相机在水平坐标系内微前移（`-0.10 m → -0.22 m`），清晰展示衣摆、双手与双鞋且零衣领/脖颈穿模。
   - 按 **V 键** 平滑插值切换至第三人称越肩视角（`SpringArm3D` 臂长 `2.30 m`、右肩偏置 `+0.30 m`、防穿墙球体半径 `0.18 m`）；窄角/贴墙回缩距离 `< 0.52 m` 时头部自动切回 `SHADOWS_ONLY` 防止穿入颅内。

---

## 二、3C 系统架构（Character / Camera / Controls）

### 1. 角色物理碰撞与过坎机制
- **胶囊体脚底归零**：替换旧版局部原点 `SphereShape3D(r=0.30)`（原导致玩家脚底悬空、世界眼高高达 `1.90 m` 且上半身无碰撞）为脚底严格对齐 `y = 0` 的动态 `CapsuleShape3D`：
  - 2008 站立：`r=0.24 m, h=1.38 m` / 下蹲：`h=0.92 m`
  - 2026 站立：`r=0.26 m, h=1.68 m` / 下蹲：`h=1.08 m`
- **0.16 m 自动抬步辅助（Step-Up Assist）**：针对 `CapsuleShape3D` 底部半球接触 `9 cm` 水泥路缘石时法线死区（倾角 `47.3° > floor_max_angle 46°` 导致裸胶囊卡死）的问题，在 `move_and_slide()` 前执行轻量 `test_move` 三步抬步检测（`normal.y < cos(floor_max_angle) + 0.06`），配合视觉垂直平滑插值，实现 9 cm 路缘、15 cm 门槛与 15°/25° 斜坡全速顺滑通行。
- **切年代零位移与防卡墙修复**：
  - `SceneBase._set_era_static_collisions()` 改为立即生效（修复原 `set_deferred` 导致的同帧碰撞延迟）；
  - `EraController._do_travel_async()` 发出 `era_changed` 后等待 2 个 `physics_frame` 再用当前年代真实 `CapsuleShape3D`（抬高 `0.06 m` 避开地面）执行重叠检测：安全区严格保持 `0.000 m` 位移，若原地被新年代墙体/水井/车辆占据则向周围安全方向微调推出。

### 2. 镜头与交互检测系统
- **1P / 3P 混合交互判定**：
  - 1P 模式沿用 `Head/InteractionRayCast`（`3.5 m`，`collision_mask = 2`）；
  - 3P 模式从 `Camera3D` 发射 `spring_arm.get_hit_length() + 3.5 m` 射线，并叠加 `player_dist <= 3.35 m` 距离门限与 `InteractionArea (r=2.1 m)` 近距兜底，彻底解决 3P 朴素射线被弹簧臂吃掉射程（仅 30% 命中）的问题，实现全 3 场景 30 处交互 100% 命中。
- **屋檐与村口大树纯相机阻挡体**：`SceneBase._build_camera_blockers()` 在田六村低屋檐（`y = 2.05 m`）与村口大树倾斜主干处挂载 `collision_layer = 8` 阻挡体，仅被 `CameraSpringArm (collision_mask = 9)` 检测，完全不影响角色步行。

### 3. 探索操作映射与动画同步

| 操作 | 按键 | 参数与表现 |
|---|---|---|
| 漫步 | `W / A / S / D` | `2.85 m/s`，平滑加减速，驱动 `Walk` 动画 |
| 轻跑 | `Shift`（按住） | `4.55 m/s`，FOV 微增 `+3°`，驱动 `Run` 动画 |
| 下蹲 | `Ctrl`（按住）或 `C`（切换） | `1.55 m/s`，眼高降至 `0.78 m / 0.92 m` 平视桌面老物件，起身前经 `CeilingCheck (ShapeCast3D)` 防卡顶 |
| 视角切换 | `V` | 1P 见身 ↔ 3P 越肩平滑过渡 |
| 凝视缩放 | `鼠标右键`（按住） | FOV 平滑缩放 `70° → 42°`，鼠标灵敏度按 FOV 比例自适应降低 |
| 交互回忆 | `E` | 播放 `Interact` 伸手前摇（`0.26 s`）后无缝衔接记忆穿越或场景切换 |
| 拍照留念 | `P` | 自动隐藏 HUD 截屏存至 `user://photos/`，播放胶片快门音效与柔和曝光闪白提示 |
| 切年代 / 手账 | `T` / `Tab` | 原地切换 2008 ↔ 2026 / 打开归乡记忆手账 |

- **脚步音效与步态微晃锁相**：直接读取 `AnimationNodeStateMachinePlayback` 的归一化播放相位，在 Blender 动画脚掌触地帧（左脚 `0.25` / 右脚 `0.75`）同步触发泥路/水泥路脚步声与 1P 低幅正弦微晃（可通过 `head_bob_enabled` 关闭）。

---

## 三、Blender 角色资产与动画生产规范

### 主角双年代设定参考图与 Blender 成品渲染

![主角双年代参考设定图](images/design/protagonist_reference_sheet.jpg)

| 2008 杀马特孩童 · 正面 | 2008 杀马特孩童 · 背面 | 2026 都市成年 · 正面 | 2026 都市成年 · 背面 |
|---|---|---|---|
| ![2008 正面](images/blender_previews/protag_2008_front.png) | ![2008 背面](images/blender_previews/protag_2008_back.png) | ![2026 正面](images/blender_previews/protag_2026_front.png) | ![2026 背面](images/blender_previews/protag_2026_back.png) |

构建脚本：[tools/blender_scripts/build_protagonists.py](../tools/blender_scripts/build_protagonists.py)（基于 Blender 5.3.1，顶部集中参数化配置，可一键重跑校验）：

- **网格分层**：每套模型严格拆分 `SM_Char_Head` 与 `SM_Char_Body` 两个流形闭壳对象，挂载同一 19 骨轻量人形骨架（`Root / Hips / Spine / Chest / Neck / Head` + 双侧 `Shoulder / UpperArm / LowerArm / Hand` + 双侧 `UpperLeg / LowerLeg / Foot`）。
- **1K PBR 图集**：单套模型共用 1 套 `1024×1024` 打包贴图（`Albedo` sRGB + `Roughness` Non-Color + `Normal` Non-Color），按 9 语义 UV 分区排布，接缝严格落于背面边缘无拉伸串色，全角色仅 2 个 Draw Call。
- **质量红线**：自动输出诊断 JSON，强制校验 `non_manifold_edges == 0`、`unweighted_verts == 0`、`total_triangles <= 10000`、`min_z == 0.0`。
- **Godot `AnimationTree` 集成**：运行时为 `Model2008` 与 `Model2026` 分别构建 `AnimationNodeStateMachine`（`Idle / Walk / Run / Crouch / CrouchWalk / Interact`），仅激活当前年代的 `AnimationTree` 以节省 CPU 蒙皮开销。
