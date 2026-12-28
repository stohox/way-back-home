# 《归乡 Way Back Home》待办任务与需求规划总表

> **当前已发布基线**：`v1.4.2`（commit `8d59a2f` · tag `v1.4.2` · [GitHub Pages](https://stohox.github.io/way-back-home/)）  
> **最新本地开发基线（`v1.5.0`，P0 瘦身与文档已收口）**：Godot 4.7.1 · GUT **42 脚本 / 187 用例 / 1563 断言 100% 通过**  
> **架构铁律**：严格遵循 [插件化玩法管理架构规范](plans/2026-12-25-pluginized-architecture-and-wanted-stars.md) —— **禁增 Autoload、一机制一目录、开关由 `data/features.json` 控制、存档分舱写入 `GameState.modules[id]`、物理层 2 统一交互契约、战斗模式零存档污染。**  
> **关联文档**：[v1.2–v1.5 无缝小镇总规划](v1.2-v1.5-seamless-town-roadmap.md) | [玩法头脑风暴归档](plans/2026-12-25-gameplay-brainstorm-archive.md)

---

## 一、已落地里程碑（含 `v1.4.2` 已发版 & `v1.5.0-dev` 本地）

### `v1.4.2` 已发布基线
- [x] **Android APK 与 PC 包瘦身**：Android `403.95 MB → 167.38 MB (-58.6%)`、Win64 `353.47 MB → 163.88 MB (-53.6%)`
- [x] **移动端暂停 / 设置 / 返回键修复**（Xiaomi 14 实机验证）
- [x] **Win64 单文件内嵌 `.pck` + 可缩放 1280×720 窗口 + `F11` / `Alt+Enter` 全屏**
- [x] **AAA 双年代对比官网 + 四语（zh/en/fr/es）国际化 + 全新 `v1.4.2` 实机截图**
- [x] **Phase 2–4 全部小镇插件落地**：`river_activities`、`driving_school_exam`、`middle_school_campus`、`kunkun_basketball`、`extraction_combat_mode`、`butcher_boss_encounter`、`wanted_stars_2008`（M1+M2）、`traffic_police_2026`（M3）、`update_checker`

### `v1.5.0-dev` 本地已完成（待验收后统一发版）
- [x] **Intel 核显启动卡死适配**：本地启动器切 Vulkan 1.3、`platform_profile.gd` 对 Intel Iris/UHD 限额 MSAA_2X 与阴影图集 2048
- [x] **分区域环境音 + 四首实录 BGM 分场景切换**：
  - 桥东市场/学校自动压低全局蝉鸣与稻浪风声
  - 主菜单 / 2008：`bgm_2008.mp3`（`oga_a_second_a_day_from_birth.mp3`）
  - 2026 / 白天与黄昏：`bgm_2026.mp3`（`September (Master).mp3`）
  - 夜晚（19:00–05:30）：`bgm_night_combat.wav`（`vampires_piano.wav`）
  - 追捕 / 战斗 / Boss：`bgm_combat.ogg`（`car_theft_101.ogg`）
- [x] **26 个 44.1 kHz 多变体音效升级**：土路/水泥/草地（柔和低中频 + 防双连冷却）、涉水气泡簇、立体声自由泳划水、9mm 与双管猎枪室外反射回声尾音
- [x] **张塝大河可调水深 & 自由泳姿态**：平滑挖掘 `COL_Terrain_Valley` 河床、按身高比例自动切游泳、水平自由泳划臂/打腿与薄层水波纹水花
- [x] **开放小镇沙盒武器 + 右手骨骼挂载 + 主角 GLB 断桥修模**：`0空手`（左键直接出拳）/ `1斧头` / `2菜刀` / `3手枪` / `4猎枪`；切断 2008（1,062 面）/ 2026（448 面）手与腰裤粘连面；大妈/追击者/路人/警员均可被枪械或高速车辆击倒
- [x] **桥东街道末尾「张塝派出所」精修 + GTA 警车/摩托出警**：二层楼体、玻璃窗框、蓝雨棚、玻璃大门、警务公示栏、执勤车位常驻警车；报警后从派出所发车沿真实路网与张塝大桥赶来，再下车追捕

---

## 二、P0 · 收口与验收（当前阶段 · 暂不发包）

- [x] **精修「张塝派出所」外观**（二层窗框、大门雨棚、公示栏、停车位画线与备用警车）
- [x] **同步本总表与 `data/features.json` 近期规划开关**
- [ ] **手机端（小米 14）实机走查**：检查底部新武器栏与移动端「出拳/攻击」按钮遮挡情况，试听新 BGM、脚步、游泳与枪声在 Android 上的音量与循环流畅度
- [x] **压缩 `bgm_night_combat.wav` 并清理旧合成备用 `.wav`**：启用 QOA `compress/mode=2` + `24000 Hz` 降采样，导入体积 `3.18 MB → 1.65 MB（1,733,259 B，-48%）`；已清理 `bgm_2008.wav`、`bgm_2026.wav`、`bgm_homecoming_piano.wav` 及其 `.import` 与 `.godot/imported/` 孤立缓存
- [ ] **提交推送 & 打包 `v1.5.0`**（等待实机确认并收到发包指令后再执行）

---

## 三、近期开发规划（P1 · 重点推进）

> 所有项均已在 `data/features.json` 预留 `planned` 开关，严格遵循插件化与 `GameState.modules` 存档分舱规范。

### 1. 🏺 老屋记忆陈列馆（`old_house_museum`）[已迁入镇上博物馆独立场景]
- [x] 在桥东大道南侧（张塝派出所对面）新建「张塝镇乡土记忆博物馆」（`res://scenes/locations/town_museum.tscn`），老屋院坪不再摆放室外展台；西展厅布置 10 座暗木暖金记忆展台 + 一键归位导览台，支持 2008 ↔ 2026 双年代铭牌
- 存档分舱：`GameState.modules["old_house_museum"]`

### 2. 🗣️ 蕲春地方文化 · 方言记录（`qichun_dialect`）[已迁入博物馆东展厅]
- [x] 收录 16 条地道**蕲春方言词条**（拼音/发音提示 + 普通话释义 + 使用年代 + 乡土例句），对话自动识别解锁，按 `F8` 打开「蕲春方言本」；博物馆东展厅同步展示 16 块交互方言传习展板墙 + 研读台
- 存档分舱：`GameState.modules["qichun_dialect"]`

### 3. ⚔️ 童年幻想层 · 塞尔达式地域 Boss（`fantasy_bosses`）[已完成首战]
- [x] 已落地首批教学首战 **田六村 · 村口大黄「獒王」**（2008 年幻想层 Boss，支持 `纯怀旧模式` 开关，击败后缩回摇尾巴的小黄狗并在 2026 完成情感和解）
- [ ] 后续候选：井龙王 / 炭火饕餮 / 粉笔头狙击手 / 水猴子
- 存档分舱：`GameState.modules["fantasy_bosses"]`

### 4. 体验与探索深化（同步排期）
- [ ] **音频系统拆出独立 `SFX` 总线**：设置菜单拆出「音效 / 环境 / 音乐 / 旁白」四轨独立滑块
- [ ] **今昔对照摄影**（`rephoto_comparison`）：复用 `P` 拍照与 `T` 切年代，同机位叠影拍对比卡
- [ ] **十八年因果种子**（`butterfly_causality`）：2008 种桃核/刻课桌/埋弹珠/救猫 → 2026 结果
- [ ] **双身高谜题**：`1.38m` 孩童钻洞 vs `1.68m` 成人够高与跨年代藏取
- [ ] **主角模型标准 T-pose 重做（治本）**：彻底替换当前单壳粘连扫描件，消除近景腋下/袖口细节瑕疵

---

## 四、P2 · GTA 小镇生态与资产升级

- [x] **警匪追捕进阶**：警车漂移急刹与开关门音效、高星（4★–5★）从田六村方向包抄增援、0★ 常态巡逻车在 2026 桥东与田六村间往返
- [ ] **补齐 Tripo 精修 3D 资产（共 14 件）**：`npc_bbq_boss_2008`、`npc_fishing_elder`、`npc_childhood_friend_2008/2026`、`npc_driving_coach`、`npc_classmate_2008`、`npc_kunkun_basketball`、`enemy_zombie_brute`、`enemy_zombie_dog`、`prop_wooden_river_boat`、`prop_bridge_stone_stele`、`bldg_dongsheng_gate`、`bldg_zhangbang_middle_gate`、`prop_basketball_hoop`
- [x] **统一钱包与经济系统**（`GameState.modules["wallet"]`）：打通 2008 角（`coin_2008`）与 2026 元（`rmb_2026`）双年代货币 + 桥东两处可重复零工触发点
- [x] **车载电台 + 双年代手机**：驾车时按 `Q` 切电台（5 频道），随时按 `U` 打开双年代随身手机查看余额、陈列馆进度、方言进度、电台与年代消息
- [x] **修复既有警告**：已修复 `tests/integration/test_town_polish_and_barrels.gd:63` 的 `float` 构造报错（改为读取 `boss.health.hp` / `boss.health.posture`）

---

## 五、远期创意储备

- [ ] **春节限时特别篇**（`spring_festival_event`：雪景 + 年夜饭 + 亲戚连环问 + 放鞭炮）
- [ ] **干脆面集卡 / 拍画片 / 弹珠 / 抽陀螺**、**蕲艾本草图鉴**、**收音机调频**
- [ ] **时光取景器**（取景框内实时预览另一年代）
- [ ] **终章与长线**：记忆偏差、给 10 岁的自己写信、多结局 & 「家乡记忆包」Mod 支持
