# 《归乡》3C 基线盘点与灰盒实机实验报告（Phase 1）

> **实机测试环境**：Godot `4.7.1-stable` · `D3D12 12_0 Forward+` · `Intel(R) Iris(R) Xe Graphics` · 通过非破坏性灰盒实验脚本在真实 `tianliu_village.tscn` / `qiaodong_market.tscn` / `central_school.tscn` 上实测（所有隐患均已在 Phase 2 正式落地时修复）。

---

## 一、一手基线盘点与实测发现的 4 个隐患

对 [player.tscn](../scenes/world/player.tscn)、[player.gd](../scripts/player/player.gd)、[era_controller.gd](../scripts/autoload/era_controller.gd)、[scene_base.gd](../scripts/world/scene_base.gd) 与三张真实场景（[tianliu_village.tscn](../scenes/locations/tianliu_village.tscn)、[qiaodong_market.tscn](../scenes/locations/qiaodong_market.tscn)、[central_school.tscn](../scenes/locations/central_school.tscn)）完成全量盘点后，发现以下关键基线事实：

| 隐患编号 | 现象与根因 | 实机影响 |
|---|---|---|
| **B1 · 巨人视角与缺失上半身碰撞** | `player.tscn` 原 `CollisionShape3D` 为 `SphereShape3D(r=0.30)` 且位于局部原点 `(0,0,0)`；角色落地时 `global_position.y ≈ 0.30`，加上 `Head.y = 1.60`，**真实视点高达 `1.90 m`**，且 `0.60–1.90 m` 躯干/头部无物理碰撞。 | 2008 年（旁白设定 10 岁）却以近 2 米巨人视角俯视水井与相机；低屋檐/悬枝不会阻挡上半身。 |
| **B2 · 切年代防卡墙读到过期物理状态** | `SceneBase._set_era_static_collisions()` 原用 `sub.set_deferred("disabled", ...)` 延迟启停新年代碰撞体，但 `EraController._check_player_position_after_travel()` 在**同一帧**同步执行 `intersect_shape`。 | 实测站在 2026 水井位置 `(-3.35, 0, -5.2)` 切年代：`same-frame overlap = false`，**2 个物理帧后 `overlap = true`**，玩家被直接封进新年代碰撞体，防卡墙保护失效。 |
| **B3 · 环境 GLB 中屋檐/路缘/树干视觉体无独立碰撞** | 田六村 `StaticBody3D` 仅包含平地面 `y=0`、树干底柱、5 栋老屋与 2026 的轿车/电瓶车/水井/5 栋楼房；`SM_Present_Road_Curbs`（高 9 cm）、`SM_Past_House_ML/MR_Roof`（低檐至 `y=2.05 m`）、`SM_Shared_Tree_Trunk` 倾斜主干与 `SM_Past_Wooden_Fences` 均为纯视觉网格。 | 3P `SpringArm3D` 仅回缩于物理碰撞体；若不限制镜头高度/臂长或补充轻量相机阻挡体，镜头在低檐与大树倾斜主干下仍会发生视觉穿模。 |
| **B4 · 后处理降级脚本只读字典报错（顺带发现）** | [post_process_manager.gd](../scripts/world/post_process_manager.gd) 直接修改 `const PARAMS_2008` 未调用 `.duplicate()`。 | 低帧触发性能降级时会抛出 `Invalid assignment on read-only value (Dictionary)`。 |

---

## 二、灰盒实机实验数据与技术推荐方案

### 实验 1：碰撞体与过坎 / 斜坡顺滑度测试

在田六村实景与按真实尺度搭建的障碍测试道（`9 cm` 水泥路缘石、`15 cm` 门槛台阶、`15°` 与 `25°` 桥面斜坡）上，对比 4 种配置：

| 碰撞配置 | 9 cm 路缘石 | 15 cm 台阶 | 15° 斜坡 | 25° 斜坡 | 过坎平均速 (目标 3.0) | 垂直抖动 `y_jitter` | 田六村 2026 巡游 |
|---|---|---|---|---|---|---|---|
| 原版 `Sphere(r=0.30)` | 通过 | **失败** | 通过 | 通过 | 2.96 m/s (9cm) | 0.0018 | 5/5 (0卡帧) |
| 裸 `Capsule(r=0.28, h=1.68)` | **失败（卡死）** | **失败** | 通过 | 通过 | 1.52 m/s (卡住) | — | — |
| **`Capsule(0.28, 1.68) + StepAssist(0.16m)`** | **通过** | **通过** | **通过** | **通过** | **2.99 m/s** | **0.0018** | **5/5 (0卡帧)** |
| **`Capsule(0.24, 1.38) + StepAssist(0.16m)`（孩童）** | **通过** | **通过** | **通过** | **通过** | **2.98 m/s** | **0.0018** | **5/5 (0卡帧)** |

> **关键实验结论（为何不能裸换 Capsule）**：`Capsule(r=0.28)` 接触 `9 cm` 路缘石顶棱时，接触法线倾角超过 `floor_max_angle`（`46°`），裸胶囊会被 9 cm 路缘石直接挡死。加入轻量 `test_move` 抬步辅助（触发条件 `normal.y < cos(floor_max_angle) + 0.06`，最大抬步 `0.16 m`）后，9 cm 路缘与 15 cm 台阶均以 **2.99/3.00 m/s** 无阻滞通过，且脚底严格归零于 `y = 0`。

---

### 实验 2：镜头防穿墙（1P 见身 vs 3P `SpringArm3D`）与交互命中率

在 `1.75 m` 窄院门、`2.05 m` 低屋檐（`SM_Past_House_ML_Roof`）及村口大树下实测 `SpringArm3D`（`SphereShape3D r=0.20`, `margin=0.12`, 右肩偏置 `+0.32 m`）：

| 测试位置 | 臂长 `1.8 m` | 臂长 `2.4 m`（推荐） | 臂长 `3.0 m` | 视觉网格穿模检查 |
|---|---|---|---|---|
| 村口土路（开阔） | 1.80 m (`y=1.79`) | **2.40 m (`y=1.90`)** | 3.00 m (`y=2.00`) | 无 |
| `1.75 m` 窄院门正穿 | 1.80 m (`y=1.73`) | **2.40 m (`y=1.81`)** | 3.00 m (`y=1.90`) | 无 |
| `1.75 m` 窄院门斜转 45° | 0.64 m (`y=1.57`) | **0.64 m (`y=1.57`)** | 0.63 m (`y=1.57`) | 无（平稳回缩不穿墙） |
| `2.05 m` 低屋檐旁 | 1.80 m (`y=1.64`) | 2.40 m (`y=1.69`) | 2.62 m (`y=1.71`) | **触发视觉墙/檐穿模**（Phase 2 已补相机阻挡体） |
| 村口大树下 | 1.80 m (`y=1.85`) | 2.40 m (`y=1.98`) | 3.00 m (`y=2.10`) | **触发斜主干穿模**（Phase 2 已补相机阻挡体） |

**全 3 场景 × 2 年代（共 30 个有效记忆物件/幽灵/出口状态）射线命中率实测**：

| 交互检测方案 | 有效命中数 / 30 | 命中率 | 说明 |
|---|---|---|---|
| 1P 孩童眼高 (`1.24 m`, 3.5 m 射线) | 27 / 30 | 90.0% | 叠加 `InteractionArea` 兜底后 **100%** |
| 1P 成人眼高 (`1.54 m`, 3.5 m 射线) | 27 / 30 | 90.0% | 叠加 `InteractionArea` 兜底后 **100%** |
| **3P 朴素相机射线 (`3.5 m`)** | **9 / 30** | **30.0%（不可用）** | `2.4 m` 弹簧臂吃掉大半射程 |
| **3P 混合判定（相机射线 `arm + 3.5 m` + 角色距离 `≤ 3.2 m` + Area 兜底）** | **27 / 30（兜底 30/30）** | **90.0% → 100%** | 与 1P 交互体验完全对齐 |

#### 灰盒实机防穿墙截图

![1P 低头见身灰盒验证](images/greybox/clean_1p_lookdown_z14.png)
![3P 穿过 1.75m 窄院门](images/greybox/04_3p_narrow_gate_175.png)
![3P 窄院门斜转 45° 回缩](images/greybox/05_3p_narrow_gate_yaw45.png)
![3P 低屋檐下表现](images/greybox/06_3p_under_eave_205.png)
![3P 村口大树下表现](images/greybox/07_3p_under_hero_tree.png)

---

### 实验 3：2008（孩童）↔ 2026（成人）视角高度差与操作手感实测

**距物件 `1.6 m` 处的低头俯仰角对比**：

| 记忆物件（中心高度） | 2008 孩童 (`眼高 1.24 m`) | 2026 成人 (`眼高 1.54 m`) | 原版基线 (`眼高 1.90 m`) |
|---|---|---|---|
| 旧胶片相机 (`y=0.78 m`) | **-16.0°**（平视微俯） | -25.4°（自然低头） | -35.0°（居高临下） |
| 露天水井 (`y=0.86 m`) | **-13.4°**（井栏齐胸） | -23.0° | -33.0° |
| 2008 挂历 (`y=0.88 m`) | **-12.7°** | -22.4° | -32.5° |
| 旧收音机 (`y=0.72 m`) | **-18.0°** | -27.1° | -36.4° |
| 黑板报 (`y=1.06 m`) | **-6.4°**（几乎平视） | -16.7° | -27.7° |

![2008 孩童视角（眼高 1.24 m）](images/greybox/08_height_2008_child_124m.png)
![2026 成人视角（眼高 1.54 m）](images/greybox/09_height_2008_adult_154m.png)
![原版巨人基线视角（眼高 1.90 m）](images/greybox/10_height_baseline_190m.png)
![右键凝视缩放（FOV 70°→42°）](images/greybox/11_focus_zoom_fov42.png)
![下蹲细看旧胶片相机（眼高 0.92 m）](images/greybox/12_crouch_inspect_camera.png)

**2008 孩童占位人偶 vs 2026 成人占位人偶 3P 同地对比**：

![2008 孩童占位人偶 3P](images/greybox/clean_3p_child_2008.png)
![2026 成人占位人偶 3P](images/greybox/clean_3p_adult_2026.png)

---

### 实验 4：Intel Iris Xe D3D12 灰盒性能基线（关闭 VSync 同屏 A/B 对照）

| 田六村实测场景 | 原版 `player.tscn` 基线 | 1P 见身灰盒原型 | 3P `SpringArm3D` 灰盒原型 |
|---|---|---|---|
| **2008 年（暖阳）** | `116.8 fps` (`8.56 ms`) | `113.7 fps` (**-2.7%**) | `115.0 fps` (**-1.6%**) |
| **2026 年（暮色+路灯）** | `112.0 fps` (`8.93 ms`) | `113.8 fps` (**+1.6%**) | `113.4 fps` (**+1.3%**) |

---

## 三、主角双年代参考设定图（已用于正式建模定版）

![主角双年代参考设定图](images/design/protagonist_reference_sheet.jpg)
