# 《归乡 Way Back Home》待办任务与需求规划总表

> **当前已发布基线**：`v1.3.0`（commit `6bfb182` · tag `v1.3.0` · 2026-12-25）  
> **最新开发测试基线（含 Phase 2–4 插件与 Boss 触发器）**：Godot 4.7.1 · GUT **31 脚本 / 144 用例 / 1124 断言 100% 通过**  
> **架构铁律**：严格遵循 [插件化玩法管理架构规范](plans/2026-12-25-pluginized-architecture-and-wanted-stars.md) —— **禁增 Autoload、一机制一目录、开关由 `data/features.json` 控制、存档分舱写入 `GameState.modules[id]`、物理层 2 统一交互契约、战斗模式零存档污染。**  
> **关联文档**：[v1.2–v1.5 无缝小镇总规划](v1.2-v1.5-seamless-town-roadmap.md) | [玩法头脑风暴归档](plans/2026-12-25-gameplay-brainstorm-archive.md)

---

## 一、近期工程收尾与优化

- [ ] **P0 · Android APK 瘦身**：当前 `v1.3.0.apk` 为 403.7 MB（弱网下载易损）；排除未直接引用的源 `assets/models/props/`（保留 5 个被引用文件）及冗余角色大图/贴图压缩，目标压至 ~150–200 MB。
- [ ] **P0 · Phase 1 实机验收**（[tasks.md 6.2](../openspec/changes/phase1-seamless-town-nightmarket/tasks.md)）：田六村 ↔ 桥东 ↔ 中心小学无缝跑图、`M` 直传、Story A 完结、D3D12 `≥ 60 FPS`、小米 14 手机端 UI 不遮挡与音频试听。
- [ ] **P1 · 替换真实 CC0 音频素材**：按 [AUDIO_PACK_GUIDE.md](../assets/audio/AUDIO_PACK_GUIDE.md) 放入 `.ogg` / `.wav` 零改代码覆盖占位合成音。
- [ ] **P2 · 音频设置拆出独立 `SFX` 总线**：当前脚步、载具、喇叭与环境底噪共用 `Ambience` 总线；后续可拆出 `SFX` 总线与独立音量滑块。
- [ ] **P2 · 补齐 Tripo 精修 3D 资产（共 14 件）**：`npc_bbq_boss_2008`、`npc_fishing_elder`、`npc_childhood_friend_2008/2026`、`npc_driving_coach`、`npc_classmate_2008`、`npc_kunkun_basketball`、`enemy_zombie_brute`、`enemy_zombie_dog`、`prop_wooden_river_boat`、`prop_bridge_stone_stele`、`bldg_dongsheng_gate`、`bldg_zhangbang_middle_gate`、`prop_basketball_hoop`。

---

## 二、已落地 Swarm 插件开发（v1.4.0 候选 · 全部插件化并通过 GUT）

### Phase 2 · 桥西 & 张塝大河完整玩法（`river_activities`）
- [x] 打水漂小游戏（蓄力投石抛物线、水面弹跳计分、涟漪与最高纪录）
- [x] 河边提竿钓鱼小游戏（抛竿、咬钩时机、钓获图鉴）
- [x] 桥西浅滩涉水踩水花触发区
- [x] Story D《大河边的夏天》（2008 童年玩伴小宇 ↔ 2026 钓鱼周大爷）
- [x] 独立开关 `river_activities` + `data/river_activities.json` + `tests/unit/test_river_activities.gd`（9/9 通过）

### Phase 3 · 东升驾校 & 张塝中学（`driving_school_exam` + `middle_school_campus`）
- [x] 东升驾校科目二考核（倒车入库 / 侧方停车 / S 弯检查点、扣分、合格解锁全镇驾驶）
- [x] Story C《东升驾校的“科二战神”》
- [x] 张塝中学露天水泥乒乓球轻量化对打小游戏
- [x] 张塝中学旧教室怀旧线索 & Story B《张塝中学的未寄信》
- [x] 独立开关 `driving_school_exam`、`middle_school_campus` + JSON 配置 + `tests/unit/test_phase3_school_drive.gd`（8/8 通过）

### Phase 4 · 彩蛋 & 生存战斗大扩展（`kunkun_basketball` + `extraction_combat_mode`）
- [x] 校园篮球场彩蛋：和「坤坤」60 秒 1v1 限时投篮积分赛（蓄力绿区「空心刷网」双倍分 + 「练习两年半纪念篮球徽章」）
- [x] 生存战斗「撤离突围战」三阶段状态机（搜集车钥匙+汽油桶 → 突围过桥 → 启动引擎坚守 45s 登车 `S/A/B` 评级结算）
- [x] 新增高速低矮扑咬型敌方 **丧犬（`ZombieDogEnemy`）**（低伏嚎叫预警 → 飞扑 → 闪避打断）
- [x] 严格保持 `GameState.is_combat_session = true` 零存档污染
- [x] 独立开关 `kunkun_basketball`、`extraction_combat_mode` + JSON 配置 + 单元测试 / 集成测试（全部通过）
- [x] 主菜单「生存战斗（田六村）」已正式替换为 **「生化危机 · 撤离突围」**（持续尸潮 + 丧犬 + 物资 + 45s 坚守 `S/A/B` 评级，不自动切原 Boss）。
- [x] 精英 Boss「张塝杀猪匠 · 铁牛」已拆为原地图接近触发插件 **`butcher_boss_encounter`**（桥东旧肉铺后巷 `(64.0, 0.05, 58.0)` 警告圈 + 内圈/按 `E` 开战，退出返回小镇且零存档污染）。
- [ ] 待实机 D3D12 / Android 走查 5 套新小镇插件与新版撤离突围体验，并按需压减 APK 体积后发布 `v1.4.0`。

---

## 三、待拍板与远期创意储备

### 已登记 `planned` 的插件开关（`data/features.json`）
- [ ] `rephoto_comparison` · 今昔对照摄影（20 张 2008 老照片虚影对齐合成对比卡片）
- [ ] `butterfly_causality` · 十八年因果种子（2008 种桃核 / 刻课桌 / 埋弹珠 / 救猫 → 2026 结果）
- [ ] `spring_festival_event` · 春节限时特别篇（雪景 + 年夜饭 + 亲戚连环问 + 放鞭炮）
- [ ] `fantasy_bosses` · 童年幻想层塞尔达式地域 Boss（需拍板世界观与纯怀旧开关）

### 归乡 / 童年 / GTA 储备
- [ ] 双身高谜题（1.38m 钻洞 vs 1.68m 够高）、时光取景器（取景框内看另一年代）、老屋记忆陈列馆
- [ ] 5 毛钱 / 返乡创业统一钱包（`GameState.modules["wallet"]`）、干脆面集卡、拍画片/弹珠/抽陀螺
- [ ] 蕲春文化：蕲艾本草图鉴、方言词典、收音机调频
- [ ] GTA 层：双年代手机、车载电台、载具改装与特技跳台、物业经营、随机事件与小镇奇人
- [ ] 终章与长线：记忆偏差、给 10 岁的自己写信、多结局 & 「家乡记忆包」Mod 支持
