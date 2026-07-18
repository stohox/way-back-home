## ADDED Requirements

### Requirement: 第一人称玩家节点结构
Player SHALL 是 CharacterBody3D 节点，包含 CollisionShape3D（胶囊形，高 1.7m，半径 0.3m）、Head（Node3D，高度 1.6m）挂载 Camera3D、InteractionRayCast（RayCast3D，向前 2.5m）、InteractionArea（Area3D，半径 2.5m 球形）。

#### Scenario: 玩家节点结构正确
- **WHEN** Player 节点初始化完成
- **THEN** 节点树包含 CollisionShape3D、Head/Camera3D、Head/InteractionRayCast、InteractionArea

### Requirement: 桌面端键鼠移动
Player SHALL 在 Windows 平台支持 WASD 移动、鼠标移动控制视角（鼠标锁定模式）、E 键交互、ESC 释放鼠标。行走速度 MUST 为 3.0 m/s，视角灵敏度 0.003 rad/像素，视角上下限俯仰各 85°。

#### Scenario: WASD 移动
- **WHEN** 玩家按住 W 键
- **THEN** 玩家以 3.0 m/s 速度向前移动

#### Scenario: 鼠标视角控制
- **WHEN** 玩家移动鼠标且鼠标处于锁定模式
- **THEN** 玩家左右旋转、Head 上下旋转，上下旋转被 clamp 在 ±85°

#### Scenario: ESC 释放鼠标
- **WHEN** 玩家按 ESC
- **THEN** 鼠标模式切换为可见，游戏暂停

### Requirement: 玩家状态机
Player SHALL 维护三态状态机：空闲/移动（可控制）、穿越过渡中（input_locked，约 1.5s）、旁白播放中（input_locked，字幕时长 + 1s）。状态切换 MUST 由信号驱动。

#### Scenario: 穿越中输入锁定
- **WHEN** `EraController.transition_started` 信号触发
- **THEN** Player 进入"穿越过渡中"状态，`input_locked = true`，移动与交互被忽略

#### Scenario: 旁白中输入锁定
- **WHEN** `NarrationSystem.playback_started` 信号触发
- **THEN** Player 进入"旁白播放中"状态，`input_locked = true`

### Requirement: 玩家碰撞与边界
Player SHALL 与建筑墙体（StaticBody3D）发生碰撞，不能穿墙。物件（MemoryObject）用 Area3D 而非实体碰撞，玩家可以靠近但不会撞到物件本身。玩家掉出场景（y < -10）MUST 自动传送回场景入口点。

#### Scenario: 玩家不能穿墙
- **WHEN** 玩家走向墙体
- **THEN** 玩家被墙体碰撞体阻挡，不能穿过

#### Scenario: 玩家掉出场景自动恢复
- **WHEN** 玩家 y 坐标小于 -10
- **THEN** 玩家被自动传送到当前场景入口点

### Requirement: 重力与平滑移动
Player SHALL 受重力作用（不接触地面时 y 速度递减），移动 MUST 带阻尼平滑（加速度 8.0 m/s²），避免瞬移感。

#### Scenario: 空中受重力
- **WHEN** 玩家不接触地面
- **THEN** 玩家 y 方向速度按重力加速度递减，最终落回地面
