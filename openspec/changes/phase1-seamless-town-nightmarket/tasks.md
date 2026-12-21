# Tasks

## 1. Save v2, Multi-Spawn Routing & Autoload Foundations

- [ ] 1.1 Upgrade `scripts/autoload/game_state.gd` to `SAVE_VERSION = 2` (adding `quest_states`, `active_quest_id`, `npc_flags`, `unlocked_landmarks`, `town_player_pos`, `vehicle_unlocked`) with lossless `v1` save migration and strict `is_combat_session` isolation, and verify with new GUT cases in `tests/unit/test_game_state.gd` covering `v1 -> v2` upgrade and combat isolation.
- [ ] 1.2 Extend `scripts/autoload/scene_manager.gd` and `scripts/world/scene_exit.gd` to support named `spawn_id` entry points (`load_scene(scene_id, spawn_id)`) and town fast-travel target resolution, and verify with updated GUT tests in `tests/unit/test_scene_manager.gd`.
- [ ] 1.3 Register `DialogueManager`, `QuestManager` autoloads and the `open_map` (`M` key) input action in `project.godot`, and verify `godot --headless --import --path .` exits with zero errors.

## 2. NPC Framework, Branching Dialogue & Quest Engine

- [ ] 2.1 Implement `scripts/autoload/dialogue_manager.gd` and `data/dialogues.json` schema supporting speaker attribution, era/quest/flag branching, player choices, side-effect actions (`start_quest`, `advance_quest`, `give_item`, `set_flag`, `trigger_stall`), and missing-ID fallback, and verify with unit tests in `tests/unit/test_dialogue_manager.gd`.
- [ ] 2.2 Implement `scripts/autoload/quest_manager.gd` and `data/quests.json` schema managing `LOCKED / AVAILABLE / ACTIVE / COMPLETED` states, cross-era step progression, and tracked waypoint queries, and verify with unit tests in `tests/unit/test_quest_manager.gd`.
- [ ] 2.3 Create `scripts/world/npc_base.gd` and `data/npcs.json` on `collision_layer = 2` with dual-era model/position switching, smooth turn-to-player interaction, overhead `!`/`?` quest indicator, and non-bending interaction support in `scripts/player/player.gd`, and verify NPC interaction prompt and era switching in a GUT integration test (`tests/integration/test_npc_quest_flow.gd`).
- [ ] 2.4 Build `scenes/ui/dialogue_ui.tscn` + `scripts/ui/dialogue_ui.gd` (supporting keyboard `1/2/3`, mouse click, and Android large touch buttons) and extend `scripts/ui/hud.gd` with the GTA-style tracked quest card, top directional compass indicator, and unified `is_any_overlay_open()` modal arbitration; verify dialogue open/close restores `player.input_locked` and mouse mode without breaking photo mode or journal/backpack overlays.

## 3. Seamless Town World Skeleton & Fast Travel Map

- [ ] 3.1 Create `data/town_chunks.json`, `data/fast_travel.json`, `scripts/world/town_chunk.gd`, and `scripts/world/town_world.gd` implementing the continuous road chassis (`8.0 m` road width, `y = 0` elevation), single active era directional light, distance-based chunk detail/particle culling, and reserved signed roadblocks for Phase 2–3 exits (Zhangbang Bridge, Zhangbang Middle School, Dongsheng Driving School); verify chunk visibility toggling and era sync via GUT test `tests/integration/test_seamless_town.gd`.
- [ ] 3.2 Assemble `scenes/world/zhangbang_town.tscn` connecting modular district chunks for Tianliu Village, Qiaodong Market, and Central School while preserving existing `scenes/locations/*.tscn` and `scenes/combat/tianliu_combat.tscn` intact; update `scenes/ui/start_menu.tscn` / `scripts/ui/start_menu.gd` to enter the seamless town world and verify players can walk from Tianliu Village to Qiaodong Market and Central School with automatic HUD district updates and zero scene reload.
- [ ] 3.3 Build `scenes/ui/town_map_ui.tscn` + `scripts/ui/town_map_ui.gd` (bound to `M` key and Android HUD button) showing player heading, unlocked landmarks, active quest markers, and smooth fade fast travel with transition/dialogue blocking guards; verify landmark unlock and teleport arrival safety in `tests/integration/test_seamless_town.gd`.

## 4. Qiaodong Night Market Upgrade & Storyline A

- [ ] 4.1 Build modular night market stall scenes and `scripts/world/nightmarket_stall.gd` for the Barbecue Stall (`StallBBQ`) and Xinjiang Lamb Skewer Stall (`StallXinjiangKebab`) in Qiaodong Market with dual-era 2008/2026 visual placeholders, simplified `BoxShape3D` colliders, warm lighting, lightweight smoke `GPUParticles3D`, sizzling audio feedback, and hot-swappable `.glb` slots; verify era toggling and skewer ordering/eating interaction in-game and in GUT.
- [ ] 4.2 Author complete NPC configs (`npc_bbq_boss`, `npc_uyghur_uncle`), dialogue trees, quest steps, and commemorative backpack keepsake item for Storyline A《一串孜然的十八年》 across `data/npcs.json`, `data/dialogues.json`, `data/quests.json`, and `data/objects.json`; verify full end-to-end Storyline A completion across 2008 ↔ 2026 and post-quest reunion state in `tests/integration/test_npc_quest_flow.gd`.

## 5. Tripo Method-A Local Batch Asset Pipeline

- [ ] 5.1 Create `assets/raw_tripo/{characters,props,vehicles,buildings}/.gitkeep` (or directory README) and add `assets/raw_tripo/**/*.glb` to `.gitignore` while keeping `assets/models/` tracked; verify `git status` ignores dropped raw `.glb` files in `assets/raw_tripo/`.
- [ ] 5.2 Implement `tools/blender_scripts/process_tripo_inbox.py` supporting `--category all|characters|props|vehicles|buildings` and `--dry-run`, enforcing `ai-character-rigging` guardrails for characters (preserve normals, `doubleSided = true`, decimate ≤ 8k tris, `Z = 0`, 20-bone isolated weights, `Idle/Walk/Talk` animation transfer) and static optimization for props/vehicles/buildings (category budgets, roughness ≥ 0.45, optional `LOD1`, `tripo_batch_report.json` with recommended `BoxShape3D` dimensions); verify by running Blender headless `--dry-run` and processing at least one sample mesh with zero errors and valid report output.

## 6. Cross-System Integration & Release Gate Verification

- [ ] 6.1 Run full headless import (`godot --headless --import --path .`) and complete GUT test suite (`godot --headless --path . -s addons/gut/gut_cmdln.gd -gdir=res://tests -gexit`) verifying 100% pass across all existing 42+ exploration/combat tests and all new Phase 1 unit/integration tests.
- [ ] 6.2 Perform D3D12 runtime walkthrough on `Intel(R) Iris(R) Xe` verifying seamless traversal across Tianliu Village ↔ Qiaodong Market ↔ Central School, `M`-key fast travel, Storyline A completion, `0 Error`, average `≥ 60 FPS`, and Android touch HUD non-overlap check.
