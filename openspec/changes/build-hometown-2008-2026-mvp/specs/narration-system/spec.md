## ADDED Requirements

### Requirement: 旁白数据驱动
NarrationSystem SHALL 从 `data/narration.json` 加载旁白条目，每条包含 id、scene_id、era、trigger_object_id、text、audio_clip、subtitle_duration、pause_after 字段。MUST 支持按 ID 查询。

#### Scenario: 加载旁白数据
- **WHEN** NarrationSystem 初始化
- **THEN** narration.json 被加载到内存，可通过 ID 查询到对应条目

#### Scenario: 查询缺失 ID
- **WHEN** 查询不存在的 narration_id
- **THEN** 返回 null

### Requirement: 旁白播放流程
NarrationSystem.play(narration_id) SHALL 按顺序：从 JSON 加载条目 → 字幕从底部淡入(0.3s) → 按 subtitle_duration 显示（如有配音音频则播放音频） → 保持 pause_after 秒 → 字幕淡出(0.5s) → 玩家恢复控制。

#### Scenario: 旁白播放完整流程
- **WHEN** `NarrationSystem.play("tianliu_camera_2008")` 被调用
- **THEN** 字幕淡入显示，持续 subtitle_duration 秒，保持 pause_after 秒，淡出，玩家恢复控制

#### Scenario: 旁白期间输入锁定
- **WHEN** 旁白播放中
- **THEN** `NarrationSystem.playback_started` 信号触发，Player 进入"旁白播放中"状态，input_locked = true

### Requirement: 字幕 UI 规范
字幕 SHALL 显示在屏幕底部居中，距底部约 15% 屏幕高度。字体 MUST 为思源宋体或方正书宋（中文衬线），字号桌面 28px / 移动端 32px，白字 + 半透明黑色背景框 + 投影。单行不超过 24 个汉字，超过自动换行。

#### Scenario: 字幕位置与样式
- **WHEN** 字幕显示
- **THEN** 字幕位于屏幕底部居中，距底部 15% 屏幕高度，白字 + 半透明黑底 + 投影

#### Scenario: 长文本自动换行
- **WHEN** 旁白文本超过 24 个汉字
- **THEN** 文本自动换行，每行不超过 24 个汉字

### Requirement: 旁白文案规范
旁白文案 SHALL 用第一人称（"我"）回忆口吻，单段 20-60 字不超过 2 行，风格简洁口语留白。每段旁白 MUST 明确关联当前物件和场景。

#### Scenario: 旁白人称
- **WHEN** 任意旁白显示
- **THEN** 文案使用第一人称"我"口吻

### Requirement: 旁白数据缺失优雅降级
NarrationSystem 在 narration.json 解析失败或查询的 narration_id 不存在时，SHALL 显示"[旁白数据缺失: narration_id]"字幕，MUST NOT 阻塞游戏或崩溃。

#### Scenario: 旁白 ID 缺失
- **WHEN** `NarrationSystem.play("nonexistent")` 被调用
- **THEN** 字幕显示"[旁白数据缺失: nonexistent]"，游戏继续

#### Scenario: 旁白音频缺失
- **WHEN** 旁白条目的 audio_clip 文件不存在
- **THEN** 字幕仍按 subtitle_duration 显示，无音频播放，游戏继续

### Requirement: MVP 无配音
MVP 阶段旁白 SHALL 只用文字字幕，不播放配音音频。配音作为可选扩展，不阻塞 MVP。audio_clip 字段可为空。

#### Scenario: 无配音播放
- **WHEN** 旁白条目 audio_clip 为空字符串
- **THEN** 只显示字幕，不尝试播放音频
