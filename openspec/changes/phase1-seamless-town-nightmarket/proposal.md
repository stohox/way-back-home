# Proposal

## Why

《归乡》`v1.1.0` 已验证双年代穿越（2008 ↔ 2026）、3C 探索与独立丧尸战斗，但目前仍停留在“3 个孤立场景单向跳转 + 仅拾取老物件听旁白”的纯步行模拟阶段，缺少 GTA 式的鲜活小镇连通感、可交互镇民 NPC 与多线交织的故事体验。Phase 1（`v1.2.0`）需要率先打通**无缝张塝镇主世界骨架、NPC/分支对话/任务指引底座、桥东市场夜市升级（烧烤摊 + 新疆羊肉串摊 + 故事线 A）以及 Tripo 本地批处理资产管线**，既立即产出可玩内容闭环，又为后续 Phase 2–4（张塝大桥/桥西/大河、东升驾校全镇载具、张塝中学、Tripo 全面换皮）奠定零返工的模块化架构。

## What Changes

- **无缝张塝镇主世界骨架与快速传送**：
  - 新建无缝主世界场景 `scenes/world/zhangbang_town.tscn` 与区块调度器，按真实相对方位将现有田六村、桥东市场、中心小学以独立子场景区块（Chunk）接入连续路网底盘，支持按玩家距离动态显隐/降频，并预留张塝大桥、桥西大河、张塝中学、东升驾校的道路接口。
  - 升级 `SceneManager`，同时支持“无缝主世界地标传送（`M` 键打开小镇地图快速传送）”与“独立分区特殊场景出入（携带命名 `spawn_id` 落点）”，完整保留独立战斗模式与既有场景的隔离性。
- **GTA 风格 NPC、分支对话与任务指引底座**：
  - 新增 `NpcBase`（挂在物理层 `2`，复用 `player.gd` 现有交互链路），支持双年代外观/位置/台词切换、对话转身与头顶 `!` / `?` 任务标识。
  - 新增 `DialogueManager`（Autoload）与双端适配的 `DialogueUI`，从 `data/dialogues.json` 加载支持条件判断与玩家选项的对话树，对话时平滑聚焦并锁定移动输入。
  - 新增 `QuestManager`（Autoload），从 `data/quests.json` 管理多条故事线的状态流转（`LOCKED / AVAILABLE / ACTIVE / COMPLETED`），并在 HUD 左上角与屏幕顶部提供紧凑任务目标卡与 GTA 式方向罗盘指引。
  - 升级 `GameState` 存档至 `SAVE_VERSION = 2`（自动无损迁移 `v1` 旧档），持久化任务进度、NPC 标记、已解锁传送地标与主世界坐标。
- **桥东市场夜市升级与故事线 A**：
  - 在桥东市场区块以**模块化独立子节点**新增**烧烤摊**与**新疆羊肉串摊**（2008 炭火老摊 ↔ 2026 环保新摊对比、炭烟粒子、暖光灯串与烤串滋滋环境音），支持点单/拿串/吃串日常互动。
  - 落地完整可玩的第一条跨年代故事线 **Story A《一串孜然的十八年》**（烧烤摊老王 & 新疆羊肉串阿力木大叔）。
- **Tripo 方式 A 本地一键批处理管线**：
  - 建立 `assets/raw_tripo/{characters,props,vehicles,buildings}/` 本地收件箱（加入 `.gitignore`）与 `tools/blender_scripts/process_tripo_inbox.py`，支持将 Tripo 网页版下载的高模 `.glb` 一键减面、保留法线与强制双面材质、校准粗糙度、脚底归零、NPC 自动 20 骨绑骨迁移基础动画，并输出碰撞包围盒报告。

## Capabilities

### New Capabilities

- `seamless-town-world`: 无缝张塝镇主世界容器、区块子场景距离调度、多入口/命名出生点路由与 `M` 键小镇快速传送地图，兼顾无缝室外探索与独立分区场景切换。
- `npc-dialogue-system`: 双年代可交互 NPC 实体框架（统一物理层 `2`、年代差异化显示、任务头标）及数据驱动分支对话引擎与桌面/移动端双端对话 UI。
- `quest-storyline-system`: 数据驱动多线任务/故事线状态机、跨年代条件推进、HUD 任务目标提示与方向罗盘指引，以及向后兼容 `v1` 的 `SAVE_VERSION = 2` 存档持久化。
- `qiaodong-nightmarket`: 桥东市场夜市模块化升级（双年代烧烤摊与新疆羊肉串摊、日常点单/吃串互动与烟火氛围）及跨年代故事线 A《一串孜然的十八年》。
- `tripo-asset-pipeline`: Tripo 方式 A 本地收件箱目录规范与 Blender 5.x 一键批处理脚本，实现角色自动绑骨/动画迁移与静态资产减面/LOD/材质校准/碰撞盒报告自动化。

### Modified Capabilities

无（`openspec/specs/` 当前无既有规范文件；所有与既有系统的兼容性约束均在上述新能力规格中明确声明）。

## Impact

- **工程与代码**：
  - `project.godot`：新增 `DialogueManager`、`QuestManager` 两个 Autoload，新增 `open_map`（`M` 键）输入动作。
  - `scripts/autoload/`：扩展 `scene_manager.gd`、`game_state.gd`；新增 `dialogue_manager.gd`、`quest_manager.gd`。
  - `scripts/world/`：新增 `npc_base.gd`、`town_world.gd`、`town_chunk.gd`、`nightmarket_stall.gd`；复用并保持 `scene_base.gd`、`player.gd`、`memory_object.gd` 现有接口向后兼容。
  - `scripts/ui/` & `scenes/ui/`：扩展 `hud.gd` 与 `mobile_controls.gd`；新增 `dialogue_ui.tscn/.gd`、`town_map_ui.tscn/.gd`。
  - `data/`：新增 `town_chunks.json`、`fast_travel.json`、`npcs.json`、`dialogues.json`、`quests.json`；兼容现有 `scenes.json`、`objects.json`、`narration.json`。
  - `tools/blender_scripts/`：新增 `process_tripo_inbox.py`，复用 `.agents/skills/ai-character-rigging/SKILL.md` 规范。
  - `.gitignore`：忽略 `assets/raw_tripo/` 中的原始高模。
- **独立战斗模式与旧档保护**：
  - `GameState.is_combat_session == true` 时禁止任务系统、NPC 状态与主世界坐标读写存档，确保 `tianliu_combat.tscn` 彻底零污染。
  - 现有 42+ 探索与战斗 GUT 用例保持 100% 通过，并新增 Phase 1 单元与集成测试。
- **性能预算**：
  - `Intel(R) Iris(R) Xe Graphics`（D3D12 Forward+）无缝主世界平均 `≥ 60 FPS`，单 NPC `≤ 8,000 tris`，严禁高模 `Trimesh` 碰撞；Android 触控按钮无遮挡重叠。
