## ADDED Requirements

### Requirement: 低多边形 3D 模型规范
所有 3D 模型 SHALL 采用低多边形风格，单个建筑 < 500 三角面，道具 < 100 三角面，角色手 128×128 贴图（MVP 不建模手部）。贴图尺寸：建筑 512×512、道具 256×256。贴图风格为手绘纯色块 + 简单明暗。模型 MUST 用 Blender 建模导出 .glb 格式。

#### Scenario: 模型多边形数符合规范
- **WHEN** 任意建筑模型被加载
- **THEN** 三角面数小于 500

#### Scenario: 模型格式
- **WHEN** 模型文件被引用
- **THEN** 文件为 .glb 格式

### Requirement: 2008 与 2026 视觉差异
两个时点 SHALL 通过后处理参数差异化表达时代对比：2008 暖黄色偏（~5500K）+ 高饱和 + 粗颗粒 + 明显暗角 + 偶发扫描线；2026 冷白偏蓝（~7000K）+ 中等饱和 + 细颗粒 + 轻微暗角 + 无扫描线。设计意图：2008 是"温暖但模糊的记忆"，2026 是"清晰但疏离的现实"。

#### Scenario: 2008 暖色调
- **WHEN** 当前时点为 2008
- **THEN** 画面色温偏暖黄，颗粒粗，暗角明显，偶发扫描线

#### Scenario: 2026 冷色调
- **WHEN** 当前时点为 2026
- **THEN** 画面色温偏冷白，颗粒细，暗角轻微，无扫描线

### Requirement: 后处理实现
后处理 SHALL 通过 WorldEnvironment 节点 + Environment 资源 + 自定义 shader 实现，包含颗粒噪声、暗角、色偏、扫描线（仅 2008）、柔焦/锐化。两个时点 MUST 用不同的 Environment 资源 + 不同的 shader 参数，切换时由 EraController 通知 WorldEnvironment 替换。

#### Scenario: 后处理切换
- **WHEN** EraController 切换时点
- **THEN** WorldEnvironment 的 environment 资源被替换为对应时点的资源

### Requirement: 程序化天空盒
天空盒 SHALL 用 Godot 的 ProceduralSkyMaterial 程序化生成，2008 配置偏暖天空 + 远处薄雾，2026 配置偏冷天空 + 远处清晰。MUST NOT 使用预渲染天空贴图。

#### Scenario: 2008 天空
- **WHEN** 当前时点为 2008
- **THEN** 天空偏暖色调，远处有薄雾

### Requirement: 移动端后处理降级
移动端（Android）SHALL 降级后处理：只保留色偏 + 轻颗粒 + 轻暗角，去掉扫描线和复杂卷积。后处理 MUST 在 0.75x 分辨率渲染再放大。桌面端开完整后处理。

#### Scenario: 移动端后处理降级
- **WHEN** 运行平台为 Android
- **THEN** 后处理只保留色偏 + 轻颗粒 + 轻暗角，渲染分辨率为 0.75x

### Requirement: 美术工作流策略
MVP SHALL 采用以下美术工作量控制策略：模块化建模（墙壁/屋顶/门窗/家具可复用模块）、照片转贴图（用真实张塝镇照片转低多边形贴图）、billboard 植被（远处树/田地用面片 + 透明贴图）、不出现活人 NPC、不显示玩家手部。

#### Scenario: 植被用 billboard
- **WHEN** 远处植被被渲染
- **THEN** 使用面片 + 透明贴图 billboard，不是真实 3D 模型

#### Scenario: 无活人 NPC
- **WHEN** MVP 游戏运行
- **THEN** 场景中不出现活人 NPC 角色

### Requirement: 资源缺失优雅降级
模型 .glb 缺失时 SHALL 用默认红色立方体占位 + 控制台警告，MUST NOT 阻塞游戏。贴图缺失时用 Godot 内置紫色 checker 默认贴图。

#### Scenario: 模型缺失占位
- **WHEN** MemoryObject 加载时模型资源为 null
- **THEN** 用红色立方体占位，控制台输出警告，游戏继续

### Requirement: 性能降级自动触发
帧率低于 20fps 持续 3 秒时 SHALL 自动降低后处理强度（关闭颗粒/暗角）。帧率低于 15fps 持续 5 秒时 SHALL 进一步降低（关闭阴影、渲染分辨率降到 0.75x）。

#### Scenario: 帧率过低自动降级
- **WHEN** 帧率低于 20fps 持续 3 秒
- **THEN** 后处理颗粒与暗角被关闭
