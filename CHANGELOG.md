# Changelog

## [1.6.0] - 2026-12-28

### 四大核心新模块
- **桥西地域 Boss「桥西剑鬼 · 霸王」（`qiaoxi_world_boss`）**：
  - 桥西空旷地新增 36m 青石圆阵、5 阶段战斗循环（苏醒/二阶段浮空/眩晕/消融/刷宝箱）、Boss 刷新倒计时与自动重生、战后雕花宝箱与电影黑边横排奖品卡。
  - 接入独立高精度资产：`boss_qiaoxi.glb`（**30 骨，含右手 10 根手指骨真握持**，5 个战斗动作）、`boss_qiaoxi_halberd.glb` 与 `prop_boss_treasure_chest.glb`，运行时按真实指节骨动态适配握点与握轴。
  - 清理粗糙占位面具/棍棒与死黑罩层，升级 `boss_kenki_aura.gdshader`（`blend_add` 菲涅尔战气镶边）与 `boss_ground_telegraph.gdshader`。
  - 战斗区域隔离不触发派出所出警抓捕；联防/通缉星级新增主动退出、跨区传送与年代切换清空及 22s 无法抵达自动撤销。
- **田六村西山顶古刹「懷林庵」（`huailin_temple`）**：
  - 新增西侧山顶盘山公路直达平场与快速传送地标（`data/fast_travel.json`、`data/scenes.json`）。
  - 独立三进空间步入场景（`scenes/locations/huailin_temple.tscn`）：天王殿（四大天王 / 弥勒韦驮）→ 露天中庭 → 大雄宝殿（三世大佛），配套 `bgm_buddhist_chant.wav` 与 `sfx_temple_bell.wav`。
- **原神风格快捷切人 & 独立队伍血量（`character_switch`）**：
  - PC 固定 3 槽键帽（`Z` 轮切 / `Alt+1/2/3` 直切），手机仅显示后台 2 槽；预热瞬切、暖金光柱、0.8s 冷却与防抖写盘。
  - 角色血量独立结算，支持回血道具、回复机制与倒地自动切人。
- **左上角圆形实时小地图 & 宣纸手账 UI（`town_minimap` / `homecoming_notebook_ui`）**：
  - 真实蕲水河、主干道、地标与任务导航圆形小地图，PC 按住 `Alt` 调出鼠标点击小地图秒开全屏地图。
  - 合并 `Tab` 记忆手账 / 蕲春方言本 / 任务列表为宣纸摊开实体笔记本 UI，并抽离统一视觉 Token（`scripts/core/ui_tokens.gd`）。

### PC 高保真 / 手机轻量双端资产管线与加载性能
- 新增 `addons/platform_asset_tier` 导出插件、`PlatformModelMount` 与 `PlatformProfile.resolve_model_path()`：PC 打包剔除 `*_mobile.glb`，移动端自动剔除重型 PC `.glb`。
- **24 对双端模型资产**全覆盖（建筑、载具、道具、主角、小樱、坤坤、虞姬、霸王、画戟、宝箱、懷林庵与佛像）：**PC 合计 `273.62 MB` / Mobile 合计 `63.31 MB`（Android 立省 `210.31 MB`）**。
- **异步线程加载页**（`scripts/ui/loading_screen.gd` + `SceneManager.load_scene_file_async()`）：覆盖主菜单、进出寺庙/宗祠/博物馆/学校、战斗与撤离全部场景切换。
- **Vulkan 显存 OOM 根因修复**：将 `assets/models/` 下全部模型贴图 `.import` 统一切换为 `compress/mode=2`（GPU VRAM 压缩 + mipmaps），消除 Intel 核显 `VkResult -2` 崩溃。
- 更新 4 个 Blender 构建脚本（`tools/blender_scripts/build_*.py`）的原始母模路径至 `D:\devkit\Godot\original-model\`。

### 场景与体验修复
- **田氏宗祠**（`tian_ancestral_hall`）：主体向东北微退彻底避让 S205 公路及路肩，台基与祠前广场升级为 PBR 青石板并清理临时石香炉。
- **载具骑乘姿态**（`town_vehicle.gd`）：新增骑手骨骼绑定与自适应骨盆高度、屈膝、前倾握把与踩踏姿态（兼容默认主角、小樱、坤坤）。
- **古戏台地面清理**（`huangmei_opera`）：清理戏台广场异物占用。

### 质量校验
- Godot 4.7.1 无头导入零报错；GUT 全量自动化回归 **49 脚本 / 214 用例 / 3,005 断言 100% 通过**（29.69s）。

## [1.5.0] - 2026-12-27

### 张塝老戏台、田氏宗祠与乡土记忆博物馆
- **张塝老戏台广场（`huangmei_opera`）**：接入 `bldg_opera_stage_2008.glb`、霸王/虞姬（`npc_opera_xiaosheng.glb` / `npc_opera_huadan.glb`）、青石板观演座（`prop_opera_chair.glb`）、3D 巨幕视频屏（`OperaStageScreen`）与《天仙配》《女驸马》《梁祝》唱段（`.ogv` + `.ogg`）。
- **田氏宗祠（`tian_ancestral_hall`）**：在田六村村头中轴新增坐北朝南独立室内外宗祠场景（`scenes/locations/tian_ancestral_hall.tscn` / `bldg_tian_ancestral_hall.glb`），支持双年代瞻仰上香。
- **张塝镇乡土记忆博物馆（`old_house_museum` / `qichun_dialect`）**：新建独立博物馆场景（`scenes/locations/town_museum.tscn`），西展厅布置 10 座双年代记忆展台，东展厅布置 16 块蕲春方言传习展板并配备 16 条 `.ogg` 方言语音（按 `F8` 打开方言本）。

### 幻想层首战、经济/手机/电台与小镇沙盒
- **童年幻想层地域 Boss（`fantasy_bosses`）**：落地 2008 年首战「村口大黄 · 獒王」（含纯怀旧模式开关与 2026 和解尾声）。
- **统一双年代钱包与随身手机/车载电台**：落地 `wallet`（`GameState.modules["wallet"]`）、`retro_phone_radio`（`U` 打开双年代手机，驾车 `Q` 切换 5 频道电台）。
- **张塝大河可调水深 & 自由泳**：接入 `river_swim_controller.gd`，支持平滑水深过渡、游泳姿态切换与涉水/划水音效。
- **开放小镇沙盒武器 & 派出所出警（`town_sandbox_combat`）**：新增 `0/X 空手` / `1 斧头` / `2 菜刀` / `3 手枪` / `4 猎枪`（左键 / `J` 攻击）、精修「张塝派出所」（`bldg_police_station_2026.glb`）与 GTA 风格警车/摩托巡逻出警追捕系统。
- **角色模型与动画实验管线**：引入 `protagonist_xiaoying.glb`、`npc_kunkun_basketball.glb`、`statue_li_shizhen.glb` 以及 `scripts/animation_lab/` + `locomotion_v2.glb` / `bone_map_wbh_20.tres`。

### 音频、渲染兼容与包体瘦身收口
- **四首实录 BGM 与 26 个多变体音效**：接入 `bgm_2008.mp3`、`bgm_2026.mp3`、`bgm_night_combat.wav`（QOA 24kHz 压缩）与 `bgm_combat.ogg`；更新 44.1 kHz 脚步、涉水、游泳与枪声回声。
- **Intel 核显 D3D12 兼容修复**：`platform_profile.gd` 针对 Intel Iris/UHD 限额 MSAA_2X 与阴影图集 2048，降低启动卡死风险。
- **新增贴图 `Lossy WebP` 瘦身**：将 44 张 `v1.5.0` 新增模型与 `hubei_pbr` / 青石板无损贴图（`compress/mode=0`）切换为 `Lossy WebP`（漫反射 `0.85` / 法线与粗糙度 `0.90`），该组 `.ctex` 总体积由 **`75.44 MiB` 降至 `15.10 MiB`（-60.34 MiB / -80.0%）**。
- **质量校验**：Godot 4.7.1 无头导入零报错；GUT 全量自动化回归 **42 脚本 / 187 用例 / 1563 断言 100% 通过**。

## [1.4.2] - 2026-12-25

### 包体无痛瘦身（Android APK -58.6%）
- **APK 体积由 `403.95 MB` 降至 `167.38 MB`**：在 `export_presets.cfg` 排除 17 组未引用重复 `props/` 原模与遗留 `protagonist_2008/2026`；保留 9 个在用 `*_homecoming_*.glb`。
- **贴图压缩校准**：主角 `protagonist_custom_2008/2026` 贴图由 `4K` 调整为 `2K`（保留硬件 ETC2/S3TC 压缩），并将 `npcs/`、`props_opt/`、`vehicles/`、`environment/`、`weapons/` 中 114 张误用无损导入的 `.jpg` 贴图切换为高质量 `Lossy WebP`（`0.85` / `0.90`）。所有模型网格、动画与 Shader 零改动。

### 移动端暂停/设置修复与体验升级
- **修复局内暂停键失灵**：`MobileControls._on_pause_pressed()` 改为优先直调 `PauseMenu.handle_pause_request()`（兜底派发 `InputEventAction`，彻底替代无法触发 `_unhandled_input` 的 `Input.action_press`）；同步修复交互键兜底逻辑。
- **Android 系统返回手势与安全区**：`PauseMenu` 接入 `NOTIFICATION_WM_GO_BACK_REQUEST` 逐级关闭弹层或切换暂停；移动端右上角暂停键放大并接入挖孔/圆角安全区避让，暂停菜单按钮增高至 `52px`。
- **跨平台画质分级与音频防崩溃**：新增 `PlatformProfile`（省电/均衡/高清/极致四档画质、30/60/不限帧率上限、字号缩放）与设置菜单联动；`AudioBus` 循环 `.wav` 末尾增加回绕保护防止 Android AudioTrack 重采样崩溃。

### 全新小镇插件玩法与撤离突围战
- **Phase 2 · 桥西与张塝大河（`river_activities`）**：打水漂、河边钓鱼、浅滩涉水与 Story D《大河边的夏天》。
- **Phase 3 · 东升驾校 & 张塝中学（`driving_school_exam` / `middle_school_campus`）**：科目二考核（解锁全镇驾驶）与 Story C、露天水泥乒乓球与 Story B《张塝中学的未寄信》。
- **Phase 4 · 彩蛋与撤离战斗（`kunkun_basketball` / `extraction_combat_mode` / `butcher_boss_encounter`）**：校园篮球场「坤坤」60s 1v1 投篮赛；主菜单升级为三阶段「生化危机 · 撤离突围」并新增丧犬（`ZombieDogEnemy`）；精英 Boss「张塝杀猪匠 · 铁牛」独立拆为桥东旧肉铺后巷接近触发插件，全程零探索存档污染。
- **自动更新检测（`update_checker`）**：启动静默检查 GitHub Releases 新版本（5s 超时离线跳过，支持跳过此版本）。
- **质量校验**：Godot 4.7.1 无头导入零报错；GUT 全量自动化回归 **33 脚本 / 155 用例 / 1202 断言 100% 通过**。

## [1.3.0] - 2026-12-25

### 张塝镇全镇视觉与空间大翻新
- **空间质量自动化审计归零**：通过 `tools/spatial_qa_audit.gd` 修复浮空、埋地、穿墙与堵路问题（21 → **0**）；修复教练车穿地兜底与 NPC 胶囊回退逻辑。
- **真·鄂东植被与河谷细节**：新增香樟、垂柳、翠竹与稻田斑块 Blender 资产，重建蕲水河谷与桥东枢纽（109 棵沿河树木、262 块立体稻田、烧烤摊、电杆、竹篱笆与 4 块 AI 贴图 2008 老招牌）。
- **材质与光影升级**：生成湖北乡村 PBR 贴图集（`assets/textures/hubei_pbr/`），新增 5 个 Shader（蕲水河波光、植被风动、稻浪波动、河谷地形与表面细节），优化双年代曝光平衡。
- **19 件优化道具入库**：经 `optimize_town_props.py` 减面后部署至 `assets/models/props_opt/` 并由 `TownDressingManager` 驱动装点小镇。

### 精细化地图、沿路导航、传送、飞行、鸟瞰与拍照保存
- **沿路平滑 GPS 导航**：新增 `TownRoadNavigator`，基于 `Curve3D` + Dijkstra 沿主路与张塝大桥拱面生成动态青色导航光带（`gps_route.gdshader`）。
- **精细化交互地图（`M`）**：绘制 S 形蕲水河、3 处沙洲、262 块稻田、109 处树木、建筑轮廓、绿岛与校园操场；支持滚轮/按钮缩放（100%–360%）、拖拽平移、图例、指南针、比例尺与左侧直传栏。
- **直传地标扩展（3 → 10）**：新增三角绿岛广场、桥东烧烤夜市、张塝大桥桥心、桥西下河滩、205 省道稻浪、东升驾校路口、张塝中学路口 7 处直传点。
- **自由飞行（`F`）与全镇鸟瞰（`N`）**：支持 `Space/Ctrl` 升降与 `Shift` 加速（最高 155m），鸟瞰视角支持环绕、平移、缩放与高空拍照，移动端同步适配按钮。
- **跨平台拍照保存相册（`P`）**：新增 `PhotoSaver`，自动隐藏 HUD 截屏并保存至电脑/手机 `Pictures/WayBackHome/`（桌面支持一键打开相册文件夹，Android 兼容存储权限回退）。

### 只狼风精英 Boss 战、武器建模与全局字体升级
- 新增精英头目「**张塝杀猪匠 · 铁牛**」与只狼风格对抗体验（格挡弹刀、危字警报、看破、架势条处决、阶段转换与Boss气场），新增 4 把 Blender PBR 武器模型与可引爆工业油桶。
- 全面升级全局中文字体排版（`NotoSansSC-Medium`、`SourceHanSerifSC-Heavy`、`STXingkai`）。

### 童年恶作剧通缉与 2026 交警测速系统
- 新增模块化的 `wanted_stars`（2008 西瓜田大作战 / 奶奶家安全区 / 追逐 NPC）与 `traffic_police_2026`（大桥/集市限速测速、扣分重考）插件系统与开关配置。

### 音频架构全面升级与防爆音校准
- **三层无缝加载（`.ogg` → `.wav` → `AmbientAudioSynth` 合成兜底）**：支持脚步声多变体随机防重复与独立 BGM 槽位（`menu` / `2008` / `2026` / `combat`）。
- **数据驱动小镇 5 大分区环境音**：懒加载田六村稻田风声、蕲水河水声、桥东集市、2026 夜市炭火（时段门控）与中心小学操场（2008 远处电铃），支持飞行/鸟瞰高空衰减与 5 种材质脚步自动切换。
- **载具真实音效**：接入汽车/摩托引擎动态变调与自行车飞轮棘轮，新增独立鸣笛/车铃键 `H`（修复长按刹车连环按喇叭），弹窗期间引擎音自动闪避 `-10 dB`。
- **DSP 与响度校准**：修复夏蝉 FM 混叠啸叫与 `step_wood` 削波问题，统一环境音 RMS 响度并在 Master 总线挂载 `AudioEffectLimiter`。

### 质量校验
- Godot 4.7.1 无头导入零报错；GUT 全量自动化回归 **26 脚本 / 110 项测试 / 819 断言 100% 通过**。

---

## [1.2.0] - 2026-12-23
- 打通张塝镇无缝开放生活圈（田六村 ↔ 张塝大桥 ↔ 桥东市场 ↔ 中心小学），重建桥东连排街区与 340 米 205 省道稻田乡道。
- 新增天气与昼夜时间系统（`G` 键，19:00 自动亮灯）。
- 新增阿力木大叔、门卫陈伯、夜市桌椅与乒乓球台模型，以及三座驾自由召唤（`R` 键）与手机端横屏分栏入口。

## [1.1.0] - 2026-12-20
- 新增独立「生存战斗（田六村）」模式（零存档污染）、3D 记忆背包与全身观察视角，以及 Android 触控适配。

## [1.0.0] - 2026-12-19
- 首个 Windows 64-bit 探索版发布，包含田六村、桥东市场、中心小学双年代切换与 10 段归乡记忆。
