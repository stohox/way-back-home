## 1. 环境与项目骨架（阶段 0）

- [x] 1.1 安装 Godot 4.x 稳定版（建议 4.4 或 4.5，解压即用）
- [x] 1.2 在 Godot 编辑器新建项目到 `D:\code\game\way-back-home\`，生成 `project.godot`
- [x] 1.3 配置项目渲染 Forward+、视口 1920×1080、拉伸模式 canvas_items、宽高比 expand
- [x] 1.4 创建目录结构：scenes/、scripts/、assets/、data/、tests/、scripts/autoload/、scripts/player/、scripts/world/、scripts/ui/
- [x] 1.5 配置 .gitignore（已存在，验证排除 .godot/ 与 *.import）
- [x] 1.6 在 project.godot 注册 input action：move_forward/back/left/right、interact、pause、look
- [x] 1.7 通过 AssetLib 安装 GUT 插件到 addons/gut/（GUT 9.6.1 已安装，25/25 测试通过）
- [x] 1.8 创建 7 个 autoload 脚本空文件：SceneManager、EraController、NarrationSystem、AudioBus、GameState、Logger、ErrorReporter
- [x] 1.9 在 project.godot 注册 7 个 autoload 单例
- [x] 1.10 验证：按 F5 运行空场景不报错，autoload 单例可访问（用 OS.print_debug）

## 2. 玩家与第一人称控制（阶段 1）

- [x] 2.1 创建 scenes/world/player.tscn：CharacterBody3D + CollisionShape3D（胶囊 1.7m×0.3m）+ Head（1.6m）+ Camera3D + InteractionRayCast（2.5m）+ InteractionArea（球形 2.5m）
- [x] 2.2 实现 scripts/player/player.gd：WASD 移动（3.0 m/s）+ 鼠标视角（0.003 rad/像素，±85° 限位）+ 重力 + 阻尼平滑（加速度 8.0 m/s²）
- [x] 2.3 实现 _ready 中 Input.mouse_mode = CAPTURED，ESC 释放
- [x] 2.4 实现 input_locked 状态机骨架：监听 EraController.transition_started/ended、NarrationSystem.playback_started/ended 信号
- [x] 2.5 创建 scenes/sandbox.tscn 测试场景：地面 + 几个立方体墙
- [x] 2.6 实现 InteractionRayCast 检测逻辑：命中时 print log（暂不做 UI），设置 pending_object
- [ ] 2.7 创建 MobileControls 节点占位（虚拟摇杆 + 视角拖动 + 交互按钮骨架，先不深入）
- [ ] 2.8 验证：sandbox 中 WASD 走动、鼠标看周围、撞墙不穿、ESC 释放鼠标

## 3. 单场景双时空切换骨架 - 田六村（阶段 2）

- [x] 3.1 实现 scripts/world/scene_base.gd：抽象基类，含 Era2008/Era2026/SharedProps 三个子节点容器，提供 toggle_era(era) 与 get_objects() 接口
- [x] 3.2 创建 scenes/locations/tianliu_village.tscn：继承 SceneBase，2008 放暖色立方体占位、2026 放冷色立方体占位
- [x] 3.3 实现 scripts/autoload/era_controller.gd：current_era 字段、travel_to(era) 切换 visible + 发射 era_changed 信号、is_transitioning 状态
- [x] 3.4 创建 scenes/ui/transition_overlay.tscn：ColorRect 全屏黑屏节点 + 简单淡黑淡白动画（胶片效果留到阶段 4）
- [x] 3.5 集成穿越流程：玩家按测试键 T → EraController.travel_to() → 过渡动画 → 场景切换
- [x] 3.6 配置 WorldEnvironment：两套 Environment 资源（2008 暖色 / 2026 冷色），切换时由 EraController 替换
- [x] 3.7 实现 scripts/autoload/scene_manager.gd：load_scene(id) 从 data/scenes.json 读取场景文件路径并加载
- [x] 3.8 创建 data/scenes.json：3 个场景元数据（tianliu_village、qiaodong_market、central_school）
- [x] 3.9 实现穿越后玩家位置墙体检测：若被新时点墙体占据则微调到最近可行走位置
- [x] 3.10 验证：田六村占位场景按 T 切换 2008/2026，看到颜色变化 + 过渡动画 + 环境色变化（关键里程碑）

## 4. 穿越机制与物件触发（阶段 3）

- [x] 4.1 实现 scripts/world/memory_object.gd：Area3D + 触发逻辑 + 3 秒冷却 + 发射 triggered 信号
- [x] 4.2 创建 scenes/ui/hud.tscn：InteractionPrompt + SubtitleLabel 占位 UI
- [x] 4.3 实现 scripts/ui/hud.gd：RayCast 命中时显示"按 E 拾起 [物件名]"，远离时隐藏
- [x] 4.4 实现 scripts/autoload/narration_system.gd：从 data/narration.json 加载、按 ID 查询、字幕淡入淡出流程
- [x] 4.5 创建 data/narration.json：12 段旁白条目（10 物件 + 起点 + 结局）占位文案
- [x] 4.6 创建 data/objects.json：10 个物件元数据（id、name、scene_id、presence_mode、visible_in_eras、ghost_text、narration_on_trigger）
- [x] 4.7 集成穿越流程：拾起物件 → 过渡 → 切换时点 → 播放旁白字幕
- [x] 4.8 实现幽灵触发器：B/C 模式缺失物件时点放 Area3D + ghost_text 提示
- [x] 4.9 实现 MemoryObject 运行时从 objects.json 加载配置
- [x] 4.10 在田六村放 3-4 个红色立方体占位 MemoryObject，验证交互
- [x] 4.11 实现 GameState.mark_object_triggered() 记录已触发物件
- [x] 4.12 验证：走近占位物件 → 显示提示 → 按 E → 过渡 → 切换时点 → 显示旁白字幕（穿越机制跑通）

## 5. 内容填充 - 田六村场景（阶段 4.1）

- [x] 5.1 用 Blender 建模田六村 2008 老屋平房（土黄砖墙、木门、院墙）导出 .glb
- [x] 5.2 建模田六村 2008 院子物件：露天水井、塑料桶
- [x] 5.3 建模田六村 2008 室内物件：八仙桌、老收音机、2008 年 8 月挂历（福娃图案）
- [x] 5.4 建模田六村 2008 旧胶片相机（核心穿越物）
- [ ] 5.5 建模田六村稻田 billboard（金黄稻穗面片 + 透明贴图）（待贴图资源）
- [ ] 5.6 建模田六村远山轮廓（大别山余脉低多边形）（待后续完善）
- [x] 5.7 建模田六村 2026 新房（白瓷砖外墙、铝合金门窗）
- [x] 5.8 建模田六村 2026 院子：水泥地、封口水井（石板盖）、2017 生态村铜牌
- [ ] 5.9 建模田六村 2026 室内：液晶电视（待后续完善）
- [x] 5.10 配置田六村 2008 光照（暖黄）+ 程序化天空（偏暖 + 薄雾）
- [x] 5.11 配置田六村 2026 光照（冷白）+ 程序化天空（偏冷 + 清晰）
- [ ] 5.12 替换 tianliu_village.tscn 占位为真实模型（待集成）

## 6. 内容填充 - 桥东市场场景（阶段 4.2）

- [x] 6.1 建模桥东市场 2008 铁皮棚集市 + 砖墙店铺
- [x] 6.2 建模蕲河 + 老石桥（跨河连接桥东桥西）
- [x] 6.3 建模桥东市场 2008 物件：木算盘、老冰柜、可口可乐海报
- [x] 6.4 建模桥边旧自行车
- [x] 6.5 建模桥东市场 2026 玻璃门商铺 + 卷闸门（部分歇业）
- [x] 6.6 建模桥东市场 2026 新桥/加宽桥 + 水泥护坡
- [ ] 6.7 建模桥东市场 2026 物件：扫码支付牌、电动车（待后续完善）
- [ ] 6.8 创建 scenes/locations/qiaodong_market.tscn 继承 SceneBase（待集成）
- [ ] 6.9 配置桥东市场 2008/2026 光照与天空（待集成）

## 7. 内容填充 - 中心小学/华毅学校场景（阶段 4.3）

- [x] 7.1 建模中心小学 2008 红砖教学楼 + 土操场
- [x] 7.2 建模铁栅栏校门 + 黑板报 + 自行车棚
- [x] 7.3 建模中心小学 2026 华毅学校瓷砖新楼 + 塑胶操场
- [x] 7.4 建模电动伸缩门 + 电子屏 + 保安室
- [ ] 7.5 创建 scenes/locations/central_school.tscn 继承 SceneBase（待集成）
- [ ] 7.6 配置中心小学 2008/2026 光照与天空（待集成）

## 8. 内容填充 - 10 个物件建模（阶段 4.4）

- [x] 8.1 建模旧胶片相机（tianliu_village）
- [x] 8.2 建模露天水井（tianliu_village）
- [x] 8.3 建模 2008 年 8 月挂历（tianliu_village）
- [x] 8.4 建模旧收音机（tianliu_village）
- [x] 8.5 建模木算盘（qiaodong_market）
- [x] 8.6 建模老冰柜（qiaodong_market）
- [x] 8.7 建模桥边旧自行车（qiaodong_market）
- [x] 8.8 建模铁栅栏校门（central_school）
- [x] 8.9 建模黑板报（central_school）
- [x] 8.10 建模自行车棚（central_school）

## 9. 复古影像后处理 shader（阶段 4.5）

- [x] 9.1 编写 assets/shaders/retro_film.gdshader：颗粒噪声（UV + time noise）
- [x] 9.2 添加暗角效果（径向渐变）
- [x] 9.3 添加色偏效果（RGB 通道偏移）
- [x] 9.4 添加扫描线效果（仅 2008，sin(uv.y * freq) 调制）
- [x] 9.5 添加柔焦/锐化（卷积采样）
- [x] 9.6 创建 2008 Environment 资源（暖黄 + 粗颗粒 + 明显暗角 + 偶发扫描线）
- [x] 9.7 创建 2026 Environment 资源（冷白 + 细颗粒 + 轻微暗角 + 无扫描线）
- [x] 9.8 实现移动端后处理降级：检测 OS.has_feature("android")，只保留色偏 + 轻颗粒 + 轻暗角，0.75x 分辨率
- [x] 9.9 实现性能降级自动触发：帧率 <20fps 持续 3s 关闭颗粒/暗角，<15fps 持续 5s 关闭阴影 + 0.75x 分辨率
- [ ] 9.10 验证：2008/2026 视觉差异明显可辨，移动端降级后仍可辨识（需可视化验证）

## 10. 旁白文案与音频（阶段 4.6-4.9）

- [x] 10.1 撰写 10 段物件旁白文案（第一人称回忆口吻，20-60 字/段），填入 data/narration.json
- [x] 10.2 撰写起点引导旁白（玩家进入田六村老屋时）
- [x] 10.3 撰写结局旁白（30-60 秒回顾性）
- [ ] 10.4 配置思源宋体或方正书宋字体到 assets/fonts/（需用户协助获取字体）
- [x] 10.5 实现字幕 UI 规范：底部居中、距底 15% 屏高、白字 + 半透明黑底 + 投影、24 字行长自动换行
- [ ] 10.6 收集/制作 6 条主环境音（3 场景 × 2 时点，30-60s 循环）（需用户协助获取音频）
- [ ] 10.7 收集/制作 12-18 条事件音（每场景每时点 2-3 条，1-3s）（需用户协助获取音频）
- [ ] 10.8 选择 3 段背景音乐（开场/穿越/结局，优先 CC0 或 AI 生成占位）（需用户协助获取音频）
- [x] 10.9 实现 scripts/autoload/audio_bus.gd：三轨独立 bus + 穿越时统一调度
- [ ] 10.10 配置田六村环境音（蝉鸣+鸡犬+蛙声+风过稻田沙沙声，无蕲河水声）（需音频资源）
- [ ] 10.11 配置桥东市场环境音（叫卖声+蕲河流水声）（需音频资源）
- [ ] 10.12 配置中心小学环境音（电铃+孩子喊叫）（需音频资源）
- [ ] 10.13 验证：穿越时音频过渡完整（旧音淡出 → 穿越主题 → 新音淡入）（需音频资源）

## 11. UI / 存档 / 结局 / 平台适配（阶段 5）

- [x] 11.1 创建 scenes/ui/start_menu.tscn：新游戏 / 继续 / 设置（音量）/ 退出
- [x] 11.2 实现 scripts/ui/start_menu.gd：继续按钮根据存档状态启用/禁用
- [x] 11.3 实现新游戏二次确认对话框（覆盖存档前确认）
- [x] 11.4 创建 scenes/ui/pause_menu.tscn：继续 / 保存并退出
- [x] 11.5 实现 scripts/autoload/game_state.gd 完整存档/读档逻辑
- [x] 11.6 实现存档损坏检测与优雅降级
- [ ] 11.7 实现存档版本迁移逻辑（待后续完善）
- [x] 11.8 实现写入失败处理（提示"保存失败，请检查存储权限"）
- [x] 11.9 实现 Bootstrap 启动存档检查
- [x] 11.10 实现结局触发逻辑：所有 10 物件触发 + 回田六村 → ending_condition_met 信号
- [x] 11.11 实现结局旁白播放 + 结局主题音乐
- [x] 11.12 实现结局后玩家可继续探索或回主菜单
- [x] 11.13 完善 MobileControls：虚拟摇杆响应 + 右半屏视角拖动 + 交互按钮动态显示
- [x] 11.14 实现多点触控处理（第 3 个触摸点忽略）
- [ ] 11.15 实现 Android 误触返回键拦截 + 确认退出对话框（需 Android 平台验证）
- [ ] 11.16 实现 Android 后台返回恢复（NOTIFICATION_APPLICATION_PAUSED/RESUMED）（需 Android 平台验证）
- [x] 11.17 实现桌面鼠标焦点丢失自动暂停
- [x] 11.18 配置 HUD 多分辨率适配（anchors + 锚点）
- [ ] 11.19 安装 Android SDK，配置 keystore 签名（用户协助）
- [ ] 11.20 验证：Windows 与 Android 各跑一遍完整流程，存档/读档/结局都正常（需 Android 平台验证）

## 12. 测试、优化、发布（阶段 6）

- [x] 12.1 创建 tests/unit/test_game_state.gd：存档/读档 roundtrip、损坏存档返回 false、结局条件判定
- [x] 12.2 创建 tests/unit/test_narration_system.gd：narration.json 加载、按 ID 查询、缺失 ID 返回 null
- [x] 12.3 创建 tests/unit/test_era_controller.gd：travel_to 切换 current_era、is_transitioning 状态
- [x] 12.4 创建 tests/unit/test_scene_manager.gd：加载存在/不存在场景
- [x] 12.5 创建 tests/unit/test_memory_object.gd：on_pickup 发射 triggered 信号、3 秒冷却
- [x] 12.6 创建 tests/unit/test_data_validation.gd：scenes.json/objects.json/narration.json 字段完整性
- [x] 12.7 创建 tests/integration/test_travel_flow.gd：穿越完整流程
- [x] 12.8 创建 tests/integration/test_scene_transition.gd：场景间跳转
- [x] 12.9 用 GUT 跑所有单元测试，确保通过（25/25 全部通过）
- [ ] 12.10 按 §10 手动测试清单逐项过一遍（需可视化验证）
- [ ] 12.11 按 FPS 基线测试性能（Windows 60fps / Android 30fps）（需可视化验证）
- [ ] 12.12 在真实 Android 设备上验证 30fps（需 Android 设备）
- [x] 12.13 实现调试快捷键 F1-F5（FPS/坐标/直接切换时点/物件位置/触发结局）
- [ ] 12.14 文案校对（旁白 + UI 文案）（需用户审阅）
- [ ] 12.15 资源清理（删除未使用资源、占位文件、调试代码）（发布前执行）
- [ ] 12.16 打包 Windows：.exe + .pck（发布前执行）
- [ ] 12.17 打包 Android：.apk（需 Android SDK 配置）
- [x] 12.18 编写 README.md（项目说明、操作说明、技术栈、致谢）
- [ ] 12.19 验证：可分发的 .exe + .apk，能给朋友试玩（发布前执行）

## 13. 错误处理与日志（贯穿各阶段）

- [x] 13.1 实现 scripts/autoload/logger.gd：DEBUG/INFO/WARNING/ERROR 四级日志
- [x] 13.2 实现 scripts/autoload/error_reporter.gd：非致命错误收集 + 开发期 toast 显示
- [ ] 13.3 实现资源加载错误处理：.tscn 缺失显示错误屏、.glb 缺失用红立方占位、贴图缺失用紫色 checker（待资源就绪后完善）
- [x] 13.4 实现旁白数据缺失优雅降级（显示"[旁白数据缺失: id]"）
- [x] 13.5 实现音频文件缺失优雅降级（bus 静音 + 控制台警告）
- [x] 13.6 实现玩家卡墙自动恢复（5 秒未移动且输入非零 → 轻微推开）
- [x] 13.7 实现玩家掉出场景自动传送回入口（y < -10）
- [ ] 13.8 实现物件触发器重叠处理（取最近的那个）（待完善）
- [x] 13.9 配置 RayCast collision_mask 只含 MemoryObject 层
- [ ] 13.10 发布版关闭 error toast，只写入日志文件 user://logs/game.log（发布前执行）
