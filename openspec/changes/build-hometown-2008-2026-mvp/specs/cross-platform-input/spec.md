## ADDED Requirements

### Requirement: 统一 input action 抽象
所有交互 SHALL 通过 Godot input action 抽象（move_forward/back/left/right、interact、pause、look），桌面键鼠与移动端触屏都绑定到同一组 action。UI 按钮 MUST 模拟同一个 input action。

#### Scenario: 桌面交互绑定
- **WHEN** 运行平台为 Windows
- **THEN** move_* 绑定 WASD，interact 绑定 E，pause 绑定 ESC

#### Scenario: 移动端交互绑定
- **WHEN** 运行平台为 Android
- **THEN** move_* 由虚拟摇杆输入，interact 由屏幕中央按钮触发，pause 由右上角按钮触发

### Requirement: 移动端虚拟摇杆
Android 平台 SHALL 在屏幕左下显示虚拟摇杆控制移动方向与速度。摇杆可用 TouchScreenButton 或自定义 Control + InputEventScreenDrag 实现。

#### Scenario: 虚拟摇杆响应
- **WHEN** 玩家在 Android 拖动左下虚拟摇杆
- **THEN** 玩家按摇杆方向与强度移动

### Requirement: 移动端视角拖动
Android 平台 SHALL 支持右半屏拖动控制视角转动。MUST 捕获 InputEventScreenDrag 转换为相机旋转。

#### Scenario: 右半屏拖动视角
- **WHEN** 玩家在 Android 右半屏拖动
- **THEN** 相机左右旋转与上下旋转，上下旋转被 clamp 在 ±85°

### Requirement: 移动端交互按钮
Android 平台 SHALL 在交互提示出现时显示屏幕中央圆形交互按钮，按钮点击触发 interact input action。无提示时按钮 MUST 隐藏。

#### Scenario: 提示出现时按钮显示
- **WHEN** RayCast 命中 MemoryObject 且运行平台为 Android
- **THEN** 屏幕中央显示圆形交互按钮

#### Scenario: 无提示时按钮隐藏
- **WHEN** RayCast 未命中且运行平台为 Android
- **THEN** 交互按钮隐藏

### Requirement: 多点触控处理
Android 平台 SHALL 只处理第一个触摸点作为摇杆，第二个作为视角，第三个以后 MUST 被忽略，避免多点触控混乱。

#### Scenario: 多点触控忽略
- **WHEN** Android 上同时有 3 个触摸点
- **THEN** 第一个处理为摇杆，第二个处理为视角，第三个被忽略

### Requirement: Android 误触返回键
Android 平台 SHALL 拦截系统返回键，弹出"确认退出"对话框，MUST NOT 直接退出游戏。

#### Scenario: 误触返回键
- **WHEN** 玩家在 Android 按系统返回键
- **THEN** 弹出"确认退出"对话框，不直接退出

### Requirement: Android 后台返回恢复
Android 平台 SHALL 在应用退到后台时暂停穿越流程，回到前台时从中断点继续。MUST 监听 Godot MainLoop.NOTIFICATION_APPLICATION_PAUSED 与 NOTIFICATION_APPLICATION_RESUMED 信号。

#### Scenario: 后台暂停穿越
- **WHEN** 穿越过渡进行中且应用退到后台
- **THEN** 穿越流程暂停，回到前台时从中断点继续

### Requirement: 桌面鼠标焦点丢失自动暂停
Windows 平台 SHALL 在鼠标未锁定（点击窗外）时自动暂停游戏 + 显示"点击继续"，重新点击窗口恢复锁定。

#### Scenario: 鼠标焦点丢失
- **WHEN** 玩家点击窗口外，鼠标模式变为可见
- **THEN** 游戏自动暂停，显示"点击继续"提示

### Requirement: 平台检测
平台检测 SHALL 使用 `OS.has_feature("android")` 判断 Android，其他情况默认走桌面键鼠方案。

#### Scenario: Android 平台检测
- **WHEN** 运行平台为 Android
- **THEN** `OS.has_feature("android")` 返回 true，启用移动端控件

### Requirement: HUD 多分辨率适配
HUD SHALL 用 CanvasItem + anchors 锚点适配从手机到桌面的多种分辨率。字号、按钮大小、摇杆位置 MUST 在不同分辨率下保持可用。

#### Scenario: 手机分辨率适配
- **WHEN** 运行在手机分辨率（如 1080×1920 竖屏或旋转横屏）
- **THEN** HUD 元素按 anchors 正常布局，字号与按钮大小可读可点

### Requirement: 移动端性能优化
Android 平台 SHALL 关闭复杂碰撞（只保留玩家 vs 建筑 + 玩家 vs 物件触发器）、物理帧率降到 30Hz、开启距离剔除、关闭实时阴影用烘焙光照贴图代替。

#### Scenario: 移动端阴影关闭
- **WHEN** 运行平台为 Android
- **THEN** 实时阴影被关闭，使用烘焙光照贴图
