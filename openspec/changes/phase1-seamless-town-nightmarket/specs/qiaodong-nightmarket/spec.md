# Spec Delta

## Purpose

升级桥东市场为充满乡土烟火气的双年代夜市节点，以模块化可替换资产形式新增烧烤摊与新疆羊肉串摊及日常点单吃串互动，并完整落地第一条跨年代故事线《一串孜然的十八年》。

## ADDED Requirements

### Requirement: Modular dual-era night market stalls in Qiaodong Market
The system SHALL add a Barbecue Stall (烧烤摊) and a Xinjiang Lamb Skewer Stall (新疆羊肉串摊) to Qiaodong Market as modular standalone scene nodes with distinct 2008 and 2026 visual setups, warm lighting, subtle smoke particles, and simplified box collision shapes.

#### Scenario: Visual and atmospheric contrast between 2008 and 2026 stalls
- **WHEN** the player visits Qiaodong Market in 2008 and switches to 2026 in front of the Barbecue Stall and Xinjiang Lamb Skewer Stall
- **THEN** the 2008 era presents vintage charcoal iron grills, red plastic stools, and warm incandescent lighting while the 2026 era presents updated smokeless grills, folding tables, and LED signage without blocking road navigation

#### Scenario: Non-destructive asset replacement readiness
- **WHEN** a standalone stall or vendor `.glb` asset is replaced later with an upgraded Tripo-generated model matching the same ground pivot and footprint
- **THEN** the stall's interaction triggers, NPC standing positions, smoke emitters, and collision boxes continue functioning without script changes

### Requirement: Everyday skewer ordering and eating interaction
The system SHALL allow players to interact with the night market stalls or vendors to order and enjoy skewers (烧烤 / 新疆羊肉串), providing sensory feedback (sizzling sound effect, brief interaction feedback, and localized flavor toast/dialogue) in both eras.

#### Scenario: Ordering skewers at the Xinjiang Lamb Skewer Stall
- **WHEN** the player chooses the order option during interaction with the Xinjiang vendor in either 2008 or 2026
- **THEN** the game plays a grilling/eating sound effect, shows a warm flavor narration toast reflecting that era's price and taste, and records the visit in player story state

### Requirement: Storyline A — "Eighteen Years of Cumin" (《一串孜然的十八年》)
The system SHALL deliver a complete, replay-safe cross-era questline starting at Qiaodong Market involving BBQ Boss Lao Wang and Xinjiang Skewer Vendor Uncle Alimu.

#### Scenario: Completing Storyline A across 2008 and 2026
- **WHEN** the player talks to Uncle Alimu in 2026 to learn he is considering closing the stall, travels back to 2008 to assist Lao Wang and young-era Uncle Alimu by retrieving the vintage cumin spice jar and old credit ledger/photo in Qiaodong Market, and returns to 2026 to deliver the keepsake
- **THEN** the storyline completes, awards a commemorative keepsake item into the 3D backpack, updates both vendors' post-quest dialogue, and activates a lively reunion atmosphere at the 2026 stalls
