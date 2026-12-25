## 2008 童年大作战 · 《西瓜田大作战》微型流程控制器（MelonHeistController）
##
## 闭环：抱走大西瓜（触发热度与看瓜大爷追击）→ 甩掉追击送回秘密基地 →
## 结算成功并写入 GameState.modules["wanted_stars"] + npc_flags（供 2026 年回忆引用）。
## 若抱着西瓜期间被大人抓到，则没收西瓜并温和重置为 IDLE。
class_name MelonHeistController
extends Node

const PHASE_IDLE := "IDLE"
const PHASE_CARRYING := "CARRYING"
const PHASE_COMPLETED := "COMPLETED"

signal phase_changed(new_phase: String, objective_text: String)
signal heist_completed(split_mode: String, total_wins: int)
signal heist_failed(reason: String)

var phase: String = PHASE_IDLE
var _system: WantedStarsSystem = null
var _heist_cfg: Dictionary = {}
var _npc_flag: String = "heist_melon_2008_split"
var _default_split: String = "shared_with_friends"
var _heat_on_grab: float = 32.0
var _grab_bark: String = "得手！抱紧大西瓜甩掉追击，送回秘密基地！"
var _caught_bark: String = "大西瓜被大爷没收了，等风头过了再来！"
var _success_bark: String = "大作战成功！冰镇西瓜分给胖墩和小宇！"


func bind_system(sys: WantedStarsSystem) -> void:
	_system = sys
	if _system == null:
		return
	_heist_cfg = _system.get_melon_heist_config()
	_npc_flag = str(_heist_cfg.get("npc_flag", _npc_flag))
	_default_split = str(_heist_cfg.get("default_split", _default_split))
	_heat_on_grab = float(_heist_cfg.get("heat_on_grab", _heat_on_grab))
	_grab_bark = str(_heist_cfg.get("grab_bark", _grab_bark))
	_caught_bark = str(_heist_cfg.get("caught_bark", _caught_bark))
	_success_bark = str(_heist_cfg.get("success_bark", _success_bark))

	if not _system.player_caught.is_connected(_on_player_caught):
		_system.player_caught.connect(_on_player_caught)


## 玩家在瓜田抱起西瓜时调用
func start_grab() -> bool:
	if _system == null or _system.current_state == WantedStarsSystem.STATE_SUSPENDED:
		return false
	if phase == PHASE_CARRYING:
		return false

	phase = PHASE_CARRYING
	_system.report_mischief("steal_melon", _heat_on_grab)
	phase_changed.emit(phase, "抱紧大西瓜！甩掉追击并送到秘密基地")
	_system.emit_custom_notice(_grab_bark)
	return true


## 玩家抵达秘密基地交瓜结算
func deliver_melon(split_mode: String = "") -> bool:
	if _system == null or phase != PHASE_CARRYING:
		return false

	var chosen_split := split_mode if not split_mode.is_empty() else _default_split
	phase = PHASE_COMPLETED

	var prev_wins := int(GameState.get_module_value("wanted_stars", "melon_heist_wins", 0))
	var next_wins := prev_wins + 1
	GameState.patch_module("wanted_stars", "melon_heist_wins", next_wins, false)
	GameState.patch_module("wanted_stars", "last_melon_split", chosen_split, true)
	GameState.set_npc_flag(_npc_flag, chosen_split, true)

	_system.emit_custom_notice(_success_bark)
	phase_changed.emit(phase, "")
	heist_completed.emit(chosen_split, next_wins)
	return true


func get_objective_text() -> String:
	if phase == PHASE_CARRYING:
		return "《西瓜田大作战》：抱紧大西瓜，快送到秘密基地！"
	return ""


func reset_heist() -> void:
	phase = PHASE_IDLE
	phase_changed.emit(phase, "")


func _on_player_caught(_role: String, _message: String, _penalty_coins: int) -> void:
	if phase != PHASE_CARRYING:
		return
	phase = PHASE_IDLE
	phase_changed.emit(phase, "")
	if _system != null:
		_system.emit_custom_notice(_caught_bark)
	heist_failed.emit("caught")
