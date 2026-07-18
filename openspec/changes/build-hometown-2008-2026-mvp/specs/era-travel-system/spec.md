## ADDED Requirements

### Requirement: 维护当前时点状态
EraController（autoload 单例）SHALL 维护一个 `current_era` 状态字段，取值为 `"2008"` 或 `"2026"`，初始值为 `"2008"`。该字段 MUST 在穿越完成后持久化到存档。

#### Scenario: 初始时点为 2008
- **WHEN** 游戏新开始
- **THEN** `EraController.current_era` 等于 `"2008"`

#### Scenario: 穿越后时点切换
- **WHEN** `EraController.travel_to("2026")` 调用完成
- **THEN** `EraController.current_era` 等于 `"2026"`

### Requirement: 执行原地穿越切换
`EraController.travel_to(era)` SHALL 在过渡动画的黑屏期间切换当前场景的 `Era2008.visible` 与 `Era2026.visible` 属性，并切换天空盒、光照、环境音。玩家位置 MUST 保持不变。

#### Scenario: 从 2008 穿越到 2026
- **WHEN** 玩家在 2008 时点拾起物件触发 `travel_to("2026")`
- **THEN** 过渡动画启动，黑屏期间 `Era2008.visible` 设为 false、`Era2026.visible` 设为 true，玩家全局位置不变

#### Scenario: 穿越期间输入锁定
- **WHEN** 穿越过渡进行中（约 1.5 秒）
- **THEN** `EraController.is_transitioning` 为 true，玩家移动与交互输入被锁定

### Requirement: 播放胶片曝光式过渡动画
穿越过渡 SHALL 按 5 阶段顺序播放：凝固(0.2s) → 曝光过冲(0.3s) → 黑屏(0.3s) → 显影(0.5s) → 稳定(0.2s)，总时长约 1.5 秒。过渡 MUST 由 TransitionOverlay 节点承载。

#### Scenario: 过渡完整播放
- **WHEN** `travel_to()` 被调用
- **THEN** 5 阶段过渡按顺序播放，总时长约 1.5 秒，过渡完成后 `era_changed` 信号被发射

### Requirement: 穿越后玩家位置墙体检测
EraController SHALL 在切换时点后检测玩家位置是否被新时点的墙体碰撞体占据，若是则 MUST 将玩家微调到最近的可行走位置。

#### Scenario: 穿越后位置被墙占据
- **WHEN** 穿越切换到 2026 后，玩家位置被 2026 的新建墙体占据
- **THEN** 玩家被自动微调到最近的不与墙体碰撞的位置

### Requirement: 同一物件穿越冷却
同一 MemoryObject 在触发穿越后 3 秒内 MUST NOT 再次触发穿越，避免误触来回跳。

#### Scenario: 冷却期内再次靠近
- **WHEN** 物件触发穿越后 3 秒内玩家再次靠近该物件
- **THEN** 不显示交互提示，不触发新的穿越
