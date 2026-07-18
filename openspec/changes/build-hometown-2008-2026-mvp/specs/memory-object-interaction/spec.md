## ADDED Requirements

### Requirement: MemoryObject 节点结构
每个 MemoryObject SHALL 是 Area3D 节点，包含 CollisionShape3D（球形，半径 = interaction_range）、VisualRoot（Node3D，挂载可见模型）、GhostTrigger（Area3D，B/C 模式时另一时点用）。配置 MUST 从 `data/objects.json` 运行时加载。

#### Scenario: 物件节点结构正确
- **WHEN** MemoryObject 初始化完成
- **THEN** 节点包含 CollisionShape3D、VisualRoot、GhostTrigger，配置从 objects.json 加载

### Requirement: RayCast 交互检测
Player 的 InteractionRayCast SHALL 从 Camera3D 位置向前发射 2.5m，collision_mask 只包含 MemoryObject 层（独立物理层），命中时 HUD 显示交互提示。

#### Scenario: 靠近物件显示提示
- **WHEN** RayCast 命中 MemoryObject 且距离 < 2.5m
- **THEN** HUD 显示"按 E 拾起 [物件名]"提示，设置 pending_object

#### Scenario: 远离物件提示消失
- **WHEN** RayCast 未命中或距离 ≥ 2.5m
- **THEN** HUD 隐藏交互提示，pending_object = null

### Requirement: 拾起触发穿越
玩家按 E 或点击交互按钮时，SHALL 调用 `pending_object.on_pickup()`，该方法 MUST 发射 `triggered` 信号，信号触发 `EraController.travel_to(另一时点)`。

#### Scenario: 拾起物件触发穿越
- **WHEN** 玩家按 E 且 pending_object 非空
- **THEN** `pending_object.on_pickup()` 被调用，`triggered` 信号发射，EraController 启动穿越

### Requirement: 三种 presence mode
MemoryObject SHALL 支持三种 presence mode：A（双向存在，2008 和 2026 都有可见物件）、B（单向消失，只在一个时点有可见物件，另一时点用幽灵触发器）、C（单向新增，2026 才出现，2008 用幽灵触发器）。

#### Scenario: A 模式双向存在
- **WHEN** 物件 presence_mode 为 "both_present"
- **THEN** 2008 和 2026 两个时点都有可见模型与触发器

#### Scenario: B 模式单向消失
- **WHEN** 物件 presence_mode 为 "single_vanish" 且当前时点为 2026
- **THEN** 2026 无可见模型，但有 GhostTrigger（Area3D），玩家进入范围显示"曾经这里有 [物件名]……"

### Requirement: 幽灵触发器
B/C 模式下缺失物件的时点 SHALL 放不可见 Area3D 幽灵触发器，玩家进入范围时 HUD 显示"这里曾经……（按 E 回忆）"，触发后穿越回有物件的时点。

#### Scenario: 幽灵触发器提示
- **WHEN** 玩家进入 B 模式物件在 2026 的幽灵触发器范围
- **THEN** HUD 显示"曾经这里有 [物件名]……（按 E 回忆）"

#### Scenario: 幽灵触发器穿越
- **WHEN** 玩家在幽灵触发器范围按 E
- **THEN** 触发穿越回 2008（有可见物件的时点）

### Requirement: 双向穿越
同一 MemoryObject 在两个时点都能触发穿越（2008 的物件穿到 2026，2026 同位置也能穿回 2008），实现"往返穿越"机制。

#### Scenario: 2008 穿到 2026
- **WHEN** 玩家在 2008 拾起旧相机
- **THEN** 穿越到 2026 同一位置

#### Scenario: 2026 穿回 2008
- **WHEN** 玩家在 2026 同位置触发（幽灵触发器或可见物件）
- **THEN** 穿越回 2008 同一位置

### Requirement: 触发后记录到 GameState
MemoryObject 触发后 SHALL 调用 `GameState.mark_object_triggered(object_id)`，记录已触发物件列表，用于结局条件判定。

#### Scenario: 触发物件被记录
- **WHEN** 物件 on_pickup 触发
- **THEN** `GameState.triggered_objects` 包含该物件 ID（若未已包含）
