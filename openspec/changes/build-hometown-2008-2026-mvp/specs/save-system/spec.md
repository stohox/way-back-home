## ADDED Requirements

### Requirement: GameState autoload 单例
GameState SHALL 是 autoload 单例，维护 current_scene_id、current_era、triggered_objects、travel_count、ending_triggered 字段。MUST 发射 state_changed 与 ending_condition_met 信号。

#### Scenario: GameState 初始状态
- **WHEN** 游戏新开始
- **THEN** current_scene_id = "tianliu_village"，current_era = "2008"，triggered_objects = []，travel_count = 0，ending_triggered = false

### Requirement: 单槽位 JSON 存档
存档 SHALL 使用单槽位 JSON 格式，保存到 `user://saves/save_slot_1.json`。存档内容包含 save_version、saved_at、current_scene_id、current_era、player_position、player_rotation_y、triggered_objects、travel_count、ending_triggered。MUST NOT 保存场景内容（由 scenes.json 驱动）。

#### Scenario: 存档写入
- **WHEN** `GameState.save_game()` 被调用
- **THEN** JSON 文件被写入 `user://saves/save_slot_1.json`，包含所有状态字段

#### Scenario: 存档读取
- **WHEN** `GameState.load_game()` 被调用且存档存在
- **THEN** JSON 被解析，所有字段加载到 GameState

### Requirement: 自动存档时机
GameState SHALL 在以下时机自动保存：每次穿越完成（EraController.transition_ended 信号）、每次物件触发（MemoryObject.triggered 信号）、结局触发后（ending_triggered 信号）。手动保存由暂停菜单"保存并退出"触发。

#### Scenario: 穿越后自动存档
- **WHEN** EraController.transition_ended 信号触发
- **THEN** GameState.save_game() 被调用

#### Scenario: 物件触发后自动存档
- **WHEN** MemoryObject.triggered 信号触发
- **THEN** GameState.save_game() 被调用

### Requirement: 存档损坏优雅降级
GameState.load_game() 在存档文件不存在时 SHALL 返回 false（正常情况）。存档 JSON 解析失败时 SHALL 返回 false 并标记存档损坏。存档字段缺失时 SHALL 用默认值填充。开始菜单"继续"按钮在无存档或存档损坏时 MUST 禁用并提示。

#### Scenario: 无存档
- **WHEN** `load_game()` 被调用且存档文件不存在
- **THEN** 返回 false，"继续"按钮禁用

#### Scenario: 存档损坏
- **WHEN** `load_game()` 被调用且存档 JSON 解析失败
- **THEN** 返回 false，"继续"按钮禁用，提示"存档损坏，将开始新游戏"

#### Scenario: 存档字段缺失
- **WHEN** 存档 JSON 缺少 triggered_objects 字段
- **THEN** triggered_objects 被填充为空数组

### Requirement: 存档版本迁移
GameState SHALL 检查 save_version 字段，版本不匹配时尝试迁移；无法迁移时提示"存档版本过旧"。

#### Scenario: 存档版本不匹配
- **WHEN** 存档 save_version 大于当前版本
- **THEN** 提示"存档版本过旧"，"继续"按钮禁用

### Requirement: 写入失败处理
GameState.save_game() 在写入失败（磁盘满/权限）时 SHALL 显示"保存失败，请检查存储权限"，游戏 MUST 继续进行，下次穿越再尝试保存。

#### Scenario: 写入失败
- **WHEN** save_game() 写入文件失败
- **THEN** 显示"保存失败，请检查存储权限"，游戏继续

### Requirement: 跨平台存档路径
Windows 存档 SHALL 保存到 `%APPDATA%\Godot\app_userdata\hometown_2008_2026\saves\`，Android 保存到 `user://saves/`（Godot 抽象路径自动映射到应用私有目录）。

#### Scenario: Windows 存档路径
- **WHEN** 运行平台为 Windows
- **THEN** 存档写入到 `%APPDATA%\Godot\app_userdata\hometown_2008_2026\saves\save_slot_1.json`

### Requirement: 新游戏覆盖存档
开始菜单"新游戏" SHALL 覆盖现有存档，MUST 弹出二次确认对话框避免误操作。

#### Scenario: 新游戏二次确认
- **WHEN** 玩家点击"新游戏"且已有存档
- **THEN** 弹出"将覆盖现有存档，确认？"对话框，确认后才覆盖

### Requirement: Bootstrap 启动存档检查
应用启动时 Bootstrap 节点 SHALL 检查存档存在性与完整性，将结果传递给开始菜单决定"继续"按钮可用性。

#### Scenario: 启动检查存档
- **WHEN** 应用启动
- **THEN** Bootstrap 检查存档，"继续"按钮根据存档状态启用或禁用
