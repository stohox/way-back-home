## ADDED Requirements

### Requirement: SceneManager autoload 单例
SceneManager SHALL 是 autoload 单例，提供 `load_scene(scene_id)` 接口加载核心场景。场景文件路径 MUST 从 `data/scenes.json` 读取。

#### Scenario: 加载存在的场景
- **WHEN** `SceneManager.load_scene("tianliu_village")` 被调用且 scenes.json 中存在该 ID
- **THEN** 对应的 .tscn 文件被加载为当前场景，返回成功

#### Scenario: 加载不存在的场景
- **WHEN** `SceneManager.load_scene("nonexistent")` 被调用
- **THEN** 返回失败，显示错误屏"场景加载失败：nonexistent"，提供"返回主菜单"按钮

### Requirement: 场景间快速跳转
玩家走到场景出口触发 Area3D 时，SHALL 触发 `SceneManager.load_scene(target_scene_id)`，过渡由 TransitionOverlay 完成（黑屏 + 脚步声/蝉鸣 1.5s）。MUST NOT 建模中间路途。

#### Scenario: 走到出口触发跳转
- **WHEN** 玩家进入场景出口 Area3D
- **THEN** HUD 显示"按 E [出口标签]"，按 E 后触发场景跳转

#### Scenario: 跳转过渡
- **WHEN** 场景跳转触发
- **THEN** 黑屏 + 脚步声/蝉鸣 1.5s 过渡，玩家出现在新场景入口位置

### Requirement: 穿越期间禁止场景切换
SceneManager SHALL 在 `EraController.is_transitioning` 为 true 时拒绝加载新场景，避免穿越与场景切换冲突。

#### Scenario: 穿越中尝试切场景
- **WHEN** `EraController.is_transitioning` 为 true 且 `SceneManager.load_scene()` 被调用
- **THEN** 加载请求被忽略，不执行场景切换

### Requirement: SceneBase 抽象基类
所有核心场景 SHALL 继承 SceneBase，包含 `Era2008`、`Era2026`、`SharedProps` 三个子节点容器。SceneBase MUST 提供 `toggle_era(era)` 与 `get_objects()` 接口。

#### Scenario: SceneBase 结构
- **WHEN** 核心场景被加载
- **THEN** 节点树包含 Era2008、Era2026、SharedProps 三个子节点

### Requirement: 玩家位置重置到入口
场景加载后 Player SHALL 被放置到该场景的入口点位置（从 scenes.json 读取或场景内定义的 Marker3D）。

#### Scenario: 新场景玩家位置
- **WHEN** 场景加载完成
- **THEN** Player 全局位置等于该场景入口点
