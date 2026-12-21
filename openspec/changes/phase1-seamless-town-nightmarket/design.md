# Design

## Context

《归乡》`v1.1.0` 已具备稳定的双年代 3C 主角控制器（[player.gd](../../scripts/player/player.gd)）、统一物理层 `2` 交互检测（`InteractionRayCast` + `InteractionArea`）、场景基类（[scene_base.gd](../../scripts/world/scene_base.gd)）、双年代环境/音频切换（`EraController` / `AudioBus`）以及与探索模式完全隔离的田六村独立丧尸战斗模式（`tianliu_combat.tscn`）。

当前瓶颈在于：
1. [scene_manager.gd](../../scripts/autoload/scene_manager.gd) 仅支持 3 个孤立场景单点切换，没有多出生点与无缝开放小镇容器；
2. 缺乏 NPC、分支对话与任务状态机，所有叙事仅靠 `MemoryObject` 触发单向 `NarrationSystem` 字幕；
3. 既有 3 处场景以整块大 `.glb` 打包，后期用 Tripo 逐栋/逐摊位换皮不够灵活。

动机与范围详见 [proposal.md](proposal.md)，全局四阶段路线详见 [docs/v1.2-v1.5-seamless-town-roadmap.md](../../docs/v1.2-v1.5-seamless-town-roadmap.md)。

## Goals / Non-Goals

**Goals:**
- 构建**无缝主世界 + 模块化区块（Chunk）+ 独立分区特殊场景**的混合世界架构，保证 Iris Xe 集显 `≥ 60 FPS` 与 Android 流畅运行。
- 建立数据驱动的 **NPC / 分支对话 / 任务状态机 / HUD 方向罗盘 / 快速传送地图** 基础框架，支撑 Phase 1 故事线 A 及未来 Phase 2–3 的全部故事线与驾校载具扩展。
- 以**零返工模块化节点**方式改造桥东市场夜市（烧烤摊 + 新疆羊肉串摊），先用高质量程序化/灰盒占位跑通完整玩法，后续投入 Tripo 成品可直接覆盖 `.glb` 换皮。
- 落地 **Tripo 方式 A 本地一键批处理管线**（`tools/blender_scripts/process_tripo_inbox.py`），严格继承 `.agents/skills/ai-character-rigging/SKILL.md` 的四条铁律。
- 100% 向后兼容 `SAVE_VERSION = 1` 旧档、既有 10 件老物件归乡结局以及独立丧尸战斗模式。

**Non-Goals:**
- 本阶段**不**制作张塝大桥、桥西、张塝大河水体/钓鱼（归属 Phase 2）。
- 本阶段**不**制作东升驾校、可驾驶全镇载具、张塝中学及其室内场景（归属 Phase 3），但主世界路网宽度（`8 m`）、区块接口与快速传送数据结构需提前为其留好扩展槽。
- 本阶段**不**接入 Tripo 付费云端 API（采用方式 A 手动收件箱 + 本地批处理）。
- 本阶段**不**大规模翻新田六村与中心小学的旧建筑外观（留待 Phase 4 集中用 Tripo 替换）。

## Decisions

### Decision 1: 无缝主世界采用“连续路网底盘 + 区块子场景（Chunk）”而非单一大场景文件
- **Choice**: 新建 `scenes/world/zhangbang_town.tscn` 作为室外主世界容器，挂载统一 `WorldEnvironment`、`Player`、`HUD`、连续路网底盘与多个 `TownChunk` 节点（Phase 1 接入 `chunk_qiaodong`、`chunk_tianliu`、`chunk_central_school`，并在西/南/东南方向预留 Phase 2–3 路标与连接口）。
- **Rationale**:
  1. **多人/多阶段编辑不冲突**：每个区块仍是独立 `.tscn`，未来开发大桥、驾校、中学时互不干扰；
  2. **集显与手机性能可控**：`TownWorld` 每 0.25s 按玩家水平距离调度各区块的细节层（`DetailLayer` / 粒子 / 氛围 NPC）显隐与休眠，避免同屏渲染全镇所有细节；
  3. **兼容旧场景入口**：保留原 `scenes/locations/*.tscn` 不删除，确保既有单元测试/集成测试与独立战斗模式引用的资源路径零破坏；主菜单“开始归乡”默认进入 `zhangbang_town.tscn`（玩家从田六村出生，可沿村道无缝走进桥东市场与中心小学）。
- **Alternatives Considered**:
  - *继续纯切场景黑屏加载*：无法满足用户“无缝开放小镇 + 后续全镇开车过桥”的核心需求。
  - *把全镇所有网格拼在一个 `.tscn` + 单个超大 `.glb`*：Iris Xe / Android 显存与 DrawCall 会失控，且后期 Tripo 局部换皮极难维护。

### Decision 2: 复用物理层 `2` 统一交互契约，扩展 `NpcBase` 与 `NightmarketStall`
- **Choice**: `NpcBase` 与 `NightmarketStall`（及未来的 `TownVehicle`、分区门口 `SceneExit`）全部继承 `Area3D` 放在 `collision_layer = 2`，实现统一鸭子类型接口：
  - `get_interaction_prompt() -> String`
  - `on_interact()`（同时兼容现有 `on_pickup()`，确保 `player.gd` 对 `MemoryObject`、`SceneExit` 与新交互体一视同仁）。
- **Rationale**: [player.gd](../../scripts/player/player.gd#L750-L820) 已经完善了 1P 射线 + 3P 相机混合射线 + `InteractionArea` 近距兜底 + Android 动态交互按钮，复用该链路可避免第二套射线检测带来的手感割裂和移动端按钮冲突。
- **Detail**: 在 `player.gd` 中区分 `MemoryObject`（播放 0.26s 伸手拾取前摇）与 `NpcBase`（无需弯腰拾取，直接触发对话并锁定移动），避免与 NPC 聊天时主角做出弯腰捡东西的违和动作。

### Decision 3: 数据驱动 `DialogueManager` + `QuestManager` 双 Autoload 解耦设计
- **Choice**:
  - `DialogueManager`（Autoload）：读取 `data/dialogues.json`，维护当前对话会话状态，发出 `dialogue_started(npc_id)` / `dialogue_ended(npc_id)` / `line_changed(node_data)` 信号；通过一个轻量的 `ActionExecutor` 执行对话选项动作（`start_quest`、`advance_quest`、`give_item`、`set_flag`、`trigger_stall`、`switch_era`）。
  - `QuestManager`（Autoload）：读取 `data/quests.json`，监听 `DialogueManager`、`GameState`、`EraController` 与区域到达信号，按步骤条件自动推进任务，发出 `quest_updated(quest_id)` / `tracked_quest_changed(quest_id)` 信号。
- **Rationale**:
  - 与 `NarrationSystem` 职责分离（`NarrationSystem` 继续专职老物件回忆独白与结局旁白，`DialogueManager` 专职多轮 NPC 选项对话），互不干扰；
  - 纯数据 JSON 让 Phase 2–3 新增故事线 B/C/D 时几乎无需写新业务脚本，且方便 GUT 单元测试在无头模式下直接覆盖状态机流转。
- **Alternatives Considered**:
  - *引入第三方 Dialogic 插件*：增加 Godot 4.7.1 升级风险与 Android 导出包体积，且与本项目轻量化 JSON 数据规范不统一。

### Decision 4: `GameState` 升级 `SAVE_VERSION = 2` 与战斗模式强隔离
- **Choice**: 在 [game_state.gd](../../scripts/autoload/game_state.gd) 中将 `SAVE_VERSION` 升至 `2`，新增字段：
  - `quest_states: Dictionary`（`{quest_id: {"status": "...", "step_index": 0}}`）
  - `active_quest_id: String`
  - `npc_flags: Dictionary`（`{flag_key: true/value}`）
  - `unlocked_landmarks: Array[String]`（默认含 `"tianliu_village"`）
  - `town_player_pos: Dictionary`（`{x, y, z, rot_y}`，仅在无缝主世界保存）
  - `vehicle_unlocked: bool`（预留给 Phase 3，默认 `false`）
- **Migration**: `load_game()` 检测到 `save_version == 1` 或缺失新字段时，自动补全默认值并保留全部 `triggered_objects`、`backpack_items`、`travel_count`、`ending_triggered`。所有写盘入口继续严格检查 `if is_combat_session: return`。

### Decision 5: 桥东夜市模块采用“底座节点 + 可热替换子模型 + 简化 Box 碰撞”
- **Choice**: 烧烤摊（`StallBBQ`）与新疆羊肉串摊（`StallXinjiangKebab`）作为独立节点挂载于桥东市场区块内，每个摊位由三层组成：
  1. `Visual2008` / `Visual2026`（初期挂程序化/低模占位 `.glb`，后期放入 Tripo 成品直接替换路径或覆盖同名 `.glb`）；
  2. `CollisionBody`（独立 `StaticBody3D` + 简化 `BoxShape3D`，永不使用高模 `Trimesh`）；
  3. `VfxAndAudio`（炭火暖光 `OmniLight3D`、轻量 `GPUParticles3D` 烟雾、近距滋滋烤串循环音）+ `NpcBase` 摊主节点。
- **Rationale**: 彻底贯彻“防返工”架构——后续用 Tripo 生成更精美的烧烤摊/摊主模型后，只需覆盖 `assets/models/props/*.glb` 或 `assets/models/npcs/*.glb`，交互区、碰撞盒、故事线 A 脚本全部零改动。

### Decision 6: Tripo 方式 A 批处理脚本严格执行 `ai-character-rigging` 四大铁律
- **Choice**: 新建 `tools/blender_scripts/process_tripo_inbox.py`，支持命令行参数 `--category all|characters|props|vehicles|buildings` 与 `--dry-run`。
  - **characters**：调用现有主角参考骨架（20 骨）与 `Idle/Walk/Talk` 动画模板，执行“保留原始法线 + `use_backface_culling = False` + `DECIMATE 0.04~0.06`（目标 ≤ 8,000 tris）+ 解剖区域隔离权重 + 脚底归零 `Z = 0` + 粗糙度 ≥ 0.45”；
  - **props/vehicles/buildings**：按类目预算减面、强制双面、脚底归零、可选生成 `_lod1.glb`，并输出 `tripo_batch_report.json`（含推荐 Godot `BoxShape3D` 尺寸）。

## Risks / Trade-offs

- **[Risk] 无缝主世界合并 3 个现有区块后，坐标系与旧 `.tscn` 绝对坐标偏差导致物件/灯偏移** → **Mitigation**: 每个区块以独立 `Node3D` 子场景封装，区块内物件、幽灵点、路灯全部使用**区块局部坐标**；`TownWorld` 仅平移区块根节点，并用统一 `TownRoadChassis`（平铺或缓坡拼接）对齐各区块入口 `y = 0` 标高。
- **[Risk] 无缝世界同屏 DrawCall / 灯光过多导致 Iris Xe 低于 60 FPS** → **Mitigation**: 区块流式显隐默认按 `130 m` 启停细节层、粒子与局部 `OmniLight3D`；整个无缝世界同一时刻仅激活 1 盏主方向光（`Sun2008` 或 `Sun2026`），移除各区块内重复的 `DirectionalLight3D` 与 `WorldEnvironment`。
- **[Risk] 旧 GUT 测试依赖直接加载 `tianliu_village.tscn` / `qiaodong_market.tscn` / `central_school.tscn`** → **Mitigation**: 保留原 3 个独立场景文件及其入口兼容，同时新增针对 `zhangbang_town.tscn`、`QuestManager`、`DialogueManager`、`NpcBase` 与 `v1 → v2` 存档迁移的专属测试套件。
- **[Risk] 对话或小镇地图打开时与暂停菜单、手账、背包、拍照模式发生鼠标焦点或输入锁定冲突** → **Mitigation**: 在 `HUD` / `Player` 中统一 `is_any_overlay_open()` 仲裁机制，打开任一模态界面时互斥关闭其它面板并托管 `Input.mouse_mode` 与 `player.input_locked`。

## Migration Plan

1. 保持 `v1.1.0` 独立战斗模式与原 3 处场景文件可运行不破坏；
2. 先完成 `GameState`（`v2` 兼容迁移）、`SceneManager`（多出生点与地标传送）、`DialogueManager`、`QuestManager` 及单元测试；
3. 组装 `zhangbang_town.tscn` 无缝主世界与 `M` 键快速传送地图，并在桥东区块挂载烧烤摊、新疆羊肉串摊与故事线 A；
4. 落地 `process_tripo_inbox.py` 并配置 `.gitignore` 忽略 `assets/raw_tripo/`；
5. 运行 `godot --headless --import`、全量 GUT 测试与 D3D12 实机跑图验收；如出现回退，可通过 `StartMenu` 入口配置瞬切回独立场景模式。
