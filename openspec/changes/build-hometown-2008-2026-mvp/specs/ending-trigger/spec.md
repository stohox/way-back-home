## ADDED Requirements

### Requirement: 单一结局触发条件
结局 SHALL 在所有 10 个 MemoryObject 都至少触发过一次且玩家回到田六村（current_scene_id == "tianliu_village"）时触发。MUST NOT 做分支结局（MVP 阶段 YAGNI）。

#### Scenario: 满足结局条件
- **WHEN** triggered_objects 包含全部 10 个物件 ID 且 current_scene_id == "tianliu_village"
- **THEN** GameState 发射 ending_condition_met 信号

#### Scenario: 未满足条件
- **WHEN** triggered_objects 只包含 9 个物件 ID
- **THEN** ending_condition_met 信号不触发

### Requirement: 结局旁白播放
结局触发后 SHALL 播放约 30-60 秒的结局旁白（回顾性），同时播放结局主题音乐。旁白播放完成后玩家 MUST 能继续自由探索或回到主菜单。

#### Scenario: 结局旁白播放
- **WHEN** ending_condition_met 信号触发
- **THEN** 结局旁白字幕显示 30-60 秒，结局主题音乐播放

#### Scenario: 结局后可继续探索
- **WHEN** 结局旁白播放完成
- **THEN** 玩家恢复控制，可继续自由探索或选择回主菜单

### Requirement: 结局触发后存档标记
结局触发后 GameState SHALL 将 ending_triggered 设为 true 并自动存档，标记通关状态。

#### Scenario: 结局后存档标记
- **WHEN** ending_condition_met 信号触发
- **THEN** ending_triggered = true，GameState.save_game() 被调用

### Requirement: 10 个物件 ID 固定列表
结局判定 SHALL 使用固定的 10 个物件 ID 列表：old_camera、water_well、calendar_2008、radio、abacus、old_freezer、riverside_bike、iron_gate、blackboard、bike_shed。

#### Scenario: 物件 ID 列表完整
- **WHEN** _check_ending_condition() 检查触发列表
- **THEN** 比对的完整列表为 ["old_camera", "water_well", "calendar_2008", "radio", "abacus", "old_freezer", "riverside_bike", "iron_gate", "blackboard", "bike_shed"]

### Requirement: 调试快捷结局触发
debug build 下 SHALL 支持按 F5 跳过收集直接触发结局，便于调试结局流程。发布版 MUST 禁用此快捷键。

#### Scenario: 调试快捷结局
- **WHEN** debug build 下按 F5
- **THEN** ending_condition_met 信号被强制触发，跳过物件收集
