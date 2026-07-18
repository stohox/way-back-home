## ADDED Requirements

### Requirement: 三轨音频架构
AudioBus SHALL 是 autoload 单例，包含三个独立 bus：Narration Bus（旁白轨）、Ambience Bus（环境音轨）、Music Bus（背景音乐轨）。每个 bus MUST 独立音量控制与淡入淡出。

#### Scenario: 三轨独立
- **WHEN** AudioBus 初始化完成
- **THEN** Master Bus 下有 Narration、Ambience、Music 三个子 bus

### Requirement: 环境音按场景与时点配置
每个场景的每个时点 SHALL 有 1 条主环境音（30-60 秒循环）+ 2-3 条事件音（1-3 秒，随机穿插）。AudioBus MUST 在场景加载与时点切换时切换环境音。

#### Scenario: 场景加载切换环境音
- **WHEN** SceneManager 加载新场景
- **THEN** Ambience Bus 切换到该场景当前时点的主环境音

#### Scenario: 时点切换切换环境音
- **WHEN** EraController 切换时点
- **THEN** Ambience Bus 切换到新时点的主环境音

### Requirement: 穿越时音频过渡
穿越时 AudioBus SHALL 按顺序：Ambience Bus 淡出(0.3s) → Music Bus 淡出(0.3s) → 黑屏期间播放穿越主题短乐句(4s) → 切换到新时点音轨 → Ambience Bus 淡入(0.5s)。

#### Scenario: 穿越音频过渡完整
- **WHEN** 穿越过渡启动
- **THEN** 旧环境音与音乐淡出，穿越主题短乐句播放，新环境音淡入

### Requirement: 背景音乐三段配置
MVP SHALL 只用 3 段背景音乐：开场主题（开始菜单 + 进入田六村 2008，钢琴 + 弦乐，2 分钟循环）、穿越主题（穿越过渡期间，模拟胶片声 + 单音钢琴，4 秒短乐句）、结局主题（结局旁白期间，钢琴 + 弦乐 + 远处童声，60-90 秒）。

#### Scenario: 开场主题播放
- **WHEN** 玩家进入开始菜单或首次进入田六村 2008
- **THEN** Music Bus 播放开场主题，2 分钟循环

#### Scenario: 结局主题播放
- **WHEN** 结局旁白触发
- **THEN** Music Bus 播放结局主题，60-90 秒

### Requirement: 音频资源规范
所有音频文件 SHALL 使用 .ogg 格式（Vorbis）。采样率：旁白 44.1kHz、环境音 44.1kHz、音乐 48kHz。声道：环境音立体声、旁白单声道、音乐立体声。音量基准归一化到 -16 LUFS。文件命名格式：`<scene>_<object>_<era>_<type>.ogg`。

#### Scenario: 音频格式正确
- **WHEN** 音频资源被加载
- **THEN** 文件为 .ogg 格式，采样率与声道符合规范

### Requirement: 音频文件缺失优雅降级
AudioBus 在环境音或音乐文件缺失时 SHALL 将该 bus 静音并输出控制台警告，MUST NOT 阻塞游戏。

#### Scenario: 环境音文件缺失
- **WHEN** 场景加载但环境音文件不存在
- **THEN** Ambience Bus 静音，控制台输出警告，游戏继续

### Requirement: 基于真实地理的环境音设计
环境音 SHALL 反映张塝镇真实地理：田六村（离蕲河有距离）用蝉鸣+鸡犬+蛙声+风过稻田沙沙声，不含蕲河水声；桥东市场（蕲河紧邻）用叫卖声+蕲河流水声；中心小学用上下课电铃+孩子喊叫。稻田沙沙声 MUST 在田六村 2008 与 2026 都保留（稻田是田六村的恒定身份）。

#### Scenario: 田六村无蕲河水声
- **WHEN** 玩家在田六村场景
- **THEN** 环境音不包含蕲河流水声

#### Scenario: 桥东市场有蕲河水声
- **WHEN** 玩家在桥东市场场景
- **THEN** 环境音包含蕲河流水声

#### Scenario: 田六村稻田沙沙声恒定
- **WHEN** 玩家在田六村 2008 或 2026
- **THEN** 环境音都包含风过稻田沙沙声
