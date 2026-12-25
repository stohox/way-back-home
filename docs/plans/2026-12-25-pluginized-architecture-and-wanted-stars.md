# 插件化玩法管理架构规范 & 「熊孩子星级」M1 开坑方案

> **制定日期**：2026-12-25  
> **关联文档**：
> - [玩法头脑风暴与拓展设计总归档](2026-12-25-gameplay-brainstorm-archive.md)
> - [v1.2–v1.5 无缝小镇总规划](../v1.2-v1.5-seamless-town-roadmap.md)
> - **状态**：✅ 规范已落地并接入 `GameState (SAVE_VERSION = 3)`、`FeatureFlags` 与 `wanted_stars` M1 垂直切片

---

## 一、核心原则（防后期失控五条铁律）

1. **严控 Autoload 膨胀**：除现有核心单例外，后续所有新玩法（大人警觉星级、今昔对照摄影、十八年因果、春节限时版、钓鱼、打水漂、交警扣分等）**禁止新增 Autoload**。
2. **外围插件化**：
   - 独立体验/限时活动 → 独立主场景 + 会话隔离标记（如现有 `GameState.is_combat_session`）。
   - 镇内局部玩法 → 独立组件节点，按 `FeatureFlags` 条件挂载到 `TownWorld` 或对应区块子场景；开关关闭时不实例化、不占帧耗、不改存档。
3. **存档分舱**：核心 `GameState` 停止继续平铺新业务字段，所有拓展玩法统一读写 `GameState.modules["<module_id>"]` 命名空间。
4. **一机制一目录 + 一测试**：每个玩法独立放在 `scripts/minigames/<feature_id>/`，配独立 `data/<feature_id>.json` 与 `tests/unit/test_<feature_id>.gd`。
5. **统一交互契约**：可交互入口统一挂在物理层 `2`，实现 `get_interaction_prompt()`、`is_non_pickup_interactable() -> true`、`on_pickup()` / `on_interact()`，严禁侵入修改 `player.gd`。

---

## 二、`data/features.json` 玩法开关规范

### 1. 文件位置与读取器
- 配置文件：`res://data/features.json`
- 读取器：`res://scripts/core/feature_flags.gd`（`class_name FeatureFlags extends RefCounted`，**非 Autoload**，内置缓存与测试重载接口 `reload()` / `set_override()` / `clear_overrides()`）。

### 2. Schema 定义

```json
{
  "schema_version": 1,
  "features": {
    "wanted_stars_2008": {
      "enabled": true,
      "status": "prototype",
      "owner_folder": "scripts/minigames/wanted_stars",
      "module_key": "wanted_stars",
      "eras": ["2008"],
      "description": "2008 熊孩子版大人警觉星级（M1：1–5 星热度、安全屋消星、非致命挨训惩罚）"
    }
  }
}
```

| 字段 | 类型 | 说明 |
|---|---|---|
| `enabled` | `bool` | **总闸门**。设为 `false` 时，挂载点不实例化该插件、HUD 不显示、逻辑零运行 |
| `status` | `string` | 生命周期标记：`planned` / `prototype` / `stable` / `frozen` |
| `owner_folder` | `string` | 该玩法源码专属目录，便于清理与审计 |
| `module_key` | `string` | 对应 `GameState.modules[module_key]` 存档命名空间（无持久化需求可空） |
| `eras` | `string[]` | 允许生效的年代列表（如 `["2008"]` 或 `["2008", "2026"]`；空数组表示全年代） |
| `description` | `string` | 一句话说明玩法范围与当前里程碑 |

### 3. 调用约定

```gdscript
if FeatureFlags.is_enabled("wanted_stars_2008"):
    # 挂载插件节点
    ...

if FeatureFlags.is_enabled("wanted_stars_2008", EraController.current_era):
    # 在当前年代允许运行
    ...
```

> 任何处于调试中、尚未收口或需要出纯净包隔离的玩法，只需把 `data/features.json` 里对应 `enabled` 改为 `false`，**无需回滚代码**。

---

## 三、`GameState.modules` 存档分舱方案（`SAVE_VERSION = 3`）

### 1. 向后兼容策略
- 保留 `SAVE_VERSION = 1/2` 的全部既有顶层字段读写逻辑，确保老存档零损无痛升级。
- 新增顶层字典字段 `modules: Dictionary = {}`，写入 `save_slot_1.json` 时随存档一并保存；读档遇到 v1/v2 旧档没有 `modules` 键时默认初始化为 `{}`。

### 2. 标准读写 API（位于 `scripts/autoload/game_state.gd`）

| 方法 | 作用 |
|---|---|
| `get_module(module_id: String) -> Dictionary` | 返回该模块数据的深拷贝（避免外部误改脏引用），不存在时返回 `{}` |
| `set_module(module_id: String, data: Dictionary, auto_save: bool = true) -> void` | 整体覆盖写入某个模块分舱（`is_combat_session == true` 时自动拦截跳过） |
| `patch_module(module_id: String, key: String, value: Variant, auto_save: bool = true) -> void` | 单键增量更新模块分舱（自动创建缺失分舱） |
| `get_module_value(module_id: String, key: String, default_val: Variant = null) -> Variant` | 安全读取模块分舱中的单个字段 |

### 3. 命名空间登记表

| `module_key` | 所属玩法 | 当前状态 | 示例结构 |
|---|---|---|---|
| `wanted_stars` | 2008 大人警觉星级 | ✅ 已落地（M1+M2） | `{"total_escapes": 0, "total_caught": 0, "max_stars_reached": 0, "pocket_coins_lost": 0, "melon_heist_wins": 0}` |
| `traffic_police` | 2026 乡镇交警与驾照扣分 | ✅ 已落地（M3） | `{"points_left": 12, "license_suspended": false, "total_fines": 0, "violations_count": 0, "retakes_count": 0}` |
| `wallet` | 5 毛钱 / 返乡经济统一钱包 | ⏳ 规划中 | `{"coin_2008": 0, "rmb_2026": 0}` |
| `rephoto` | 今昔对照摄影 | ⏳ 规划中 | `{"completed": [], "best_scores": {}}` |
| `causality` | 十八年因果种子 | ⏳ 规划中 | `{"seeds": {}}` |
| `spring_festival` | 春节限时版 | ⏳ 规划中 | `{"cooked_dish": false, "relatives_cleared": false}` |

---

## 四、玩法 B：「熊孩子星级」M1 垂直切片（插件化落地）

### 1. 文件清单

| 文件 | 职责 |
|---|---|
| `data/wanted_stars.json` | 1–5 星阈值、追捕者文案、热度衰减、安全屋（奶奶家瞬清 / 草垛桥洞加速消星）、胡闹行为热度表、被抓挨训文案与零花钱惩罚 |
| `scripts/minigames/wanted_stars/wanted_stars_system.gd` | 核心插件逻辑节点：热度累计/衰减、星级升降、年代守卫（仅 `2008` 生效，切 `2026` 自动挂起）、安全屋消星、非致命挨训结算、信号派发与 `GameState.modules["wanted_stars"]` 持久化 |
| `scripts/minigames/wanted_stars/wanted_stars_hud.gd` | 极简非侵入右上角星级 HUD（`0` 星或非 `2008` 自动全隐藏）；含追捕者提示、消星进度条与喜剧挨训弹出卡 |
| `scripts/minigames/wanted_stars/mischief_trigger.gd` | 物理层 `2` 可交互胡闹触发器（复用 `player.gd` 交互契约，可挂接西瓜田、摔炮堆、鸡窝、逃学墙洞等） |
| `scripts/minigames/wanted_stars/safe_zone_area.gd` | 可复用安全屋/躲藏点触发区（奶奶家门口瞬清星级，草垛/桥洞加速衰减） |
| `tests/unit/test_wanted_stars.gd` | 完整单元测试覆盖热度升星、年代挂起、安全屋消星、挨训非致命惩罚与分舱持久化 |

### 2. 现有 `TownWorld` 最小接入
仅在 `scripts/world/town_world.gd` 中通过 `FeatureFlags.is_enabled("wanted_stars_2008")` 守卫挂载 `WantedStarsSystem` + `WantedStarsHud`，并在田六村放置 M1 首组体验点（**瓜田偷西瓜触发器** + **奶奶家安全屋**，仅 2008 可见可用）。

### 3. 后续迭代路线
- **✅ M2（实体追击 + 西瓜田大作战）已落地**：复用 `NpcVariantFactory` 绑骨村民原型与动画状态机，接入看瓜大爷（`keeper`）与提鸡毛掸子的妈妈（`mom`）实体追击；完成 `MischiefTrigger` → `MelonHeistController` → `MelonDropoffArea` 闭环，结算写入 `GameState.modules["wanted_stars"]` 与 `npc_flags["heist_melon_2008_split"]` 供 2026 年回忆引用。
- **✅ M3（2026 乡镇交警）已落地**：独立插件 `scripts/minigames/traffic_police/`（与 `wanted_stars_2008` 完全解耦，开启 `features.json` 中 `traffic_police_2026` 即可挂载）；支持张塝大桥与桥东集市测速抓拍（豁免自行车）、扣分罚款与满 12 分暂扣驾照，回东升驾校找张教练重考科目二恢复 12 分，全部数据独立落盘至 `GameState.modules["traffic_police"]`。
