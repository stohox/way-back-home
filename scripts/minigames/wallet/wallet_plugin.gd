## 统一双年代钱包与经济插件（WalletPlugin）
##
## 非 Autoload；通过 FeatureFlags.is_enabled("wallet") 挂载到 TownWorld：
##   - 2008 零花钱（角 / 五毛钱经济）与 2026 人民币（元）双轨分舱存至 GameState.modules["wallet"]
##   - 提供安全 earn() / spend() / get_balance() API（防负数扣款）
##   - 在桥东放置 2008 卖汽水瓶 / 2026 乡间外卖两处可重复轻打工点（物理层 2）
class_name WalletPlugin
extends Node3D

const CONFIG_PATH := "res://data/wallet.json"
const MODULE_KEY := "wallet"

signal balance_changed(era: String, new_balance: int, delta_amount: int)

var coin_2008: int = 15
var rmb_2026: int = 320
var _jobs: Array = []
var _cooldowns: Dictionary = {}
var _is_setup: bool = false


func load_config(path: String = CONFIG_PATH) -> bool:
	_jobs.clear()
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var j := JSON.new()
	if j.parse(f.get_as_text()) != OK or not (j.data is Dictionary):
		return false
	var d := j.data as Dictionary
	coin_2008 = int(d.get("initial_coin_2008", 15))
	rmb_2026 = int(d.get("initial_rmb_2026", 320))
	_jobs = d.get("odd_jobs", [])
	return true


func setup(_player_ref: Node3D = null) -> void:
	if _is_setup:
		return
	load_config(CONFIG_PATH)
	_load_saved()
	_spawn_job_markers()
	_is_setup = true


func _load_saved() -> void:
	if GameState == null or not GameState.has_method("get_module_value"):
		return
	var saved_08: Variant = GameState.get_module_value(MODULE_KEY, "coin_2008", null)
	var saved_26: Variant = GameState.get_module_value(MODULE_KEY, "rmb_2026", null)
	if saved_08 != null:
		coin_2008 = maxi(0, int(saved_08))
	if saved_26 != null:
		rmb_2026 = maxi(0, int(saved_26))


func _save() -> void:
	if GameState == null or not GameState.has_method("patch_module"):
		return
	GameState.patch_module(MODULE_KEY, "coin_2008", coin_2008, true)
	GameState.patch_module(MODULE_KEY, "rmb_2026", rmb_2026, true)


func get_balance(era: String = "") -> int:
	var e := era if not era.is_empty() else (EraController.current_era if EraController != null else "2026")
	return coin_2008 if e == "2008" else rmb_2026


func get_formatted_balance(era: String = "") -> String:
	var e := era if not era.is_empty() else (EraController.current_era if EraController != null else "2026")
	if e == "2008":
		return "%.1f 元（%d 角）" % [float(coin_2008) * 0.1, coin_2008]
	return "%d 元" % rmb_2026


func earn(amount: int, era: String = "", reason: String = "") -> int:
	var add := maxi(0, amount)
	var e := era if not era.is_empty() else (EraController.current_era if EraController != null else "2026")
	if add == 0:
		return get_balance(e)
	if e == "2008":
		coin_2008 += add
	else:
		rmb_2026 += add
	_save()
	var bal := get_balance(e)
	balance_changed.emit(e, bal, add)
	if is_inside_tree() and not reason.is_empty():
		var hud := get_tree().current_scene.get_node_or_null("HUD") if get_tree().current_scene != null else null
		if hud != null and hud.has_method("show_toast"):
			var unit := "角" if e == "2008" else "元"
			hud.call("show_toast", "%s：+%d %s（余额 %s）" % [reason, add, unit, get_formatted_balance(e)], 2.8)
	return bal


func spend(amount: int, era: String = "") -> bool:
	var cost := maxi(0, amount)
	var e := era if not era.is_empty() else (EraController.current_era if EraController != null else "2026")
	if cost > get_balance(e):
		return false
	if e == "2008":
		coin_2008 -= cost
	else:
		rmb_2026 -= cost
	_save()
	balance_changed.emit(e, get_balance(e), -cost)
	return true


func complete_job(job_id: String) -> bool:
	if _cooldowns.has(job_id):
		return false
	for entry in _jobs:
		if entry is Dictionary and str((entry as Dictionary).get("id", "")) == job_id:
			var d := entry as Dictionary
			var cd := float(d.get("cooldown_sec", 30.0))
			_cooldowns[job_id] = cd
			earn(int(d.get("reward", 5)), str(d.get("era", "2026")), str(d.get("label", "支线零工")))
			return true
	return false


func _process(delta: float) -> void:
	for k in _cooldowns.keys():
		var left := float(_cooldowns[k]) - delta
		if left <= 0.0:
			_cooldowns.erase(k)
		else:
			_cooldowns[k] = left


func _spawn_job_markers() -> void:
	for entry in _jobs:
		if not (entry is Dictionary):
			continue
		var d := entry as Dictionary
		var jid := str(d.get("id", ""))
		var pa: Array = d.get("position", [0.0, 0.05, 0.0])
		if jid.is_empty() or pa.size() < 3:
			continue
		var area := Area3D.new()
		area.name = "Job_" + jid
		area.position = Vector3(float(pa[0]), float(pa[1]), float(pa[2]))
		area.collision_layer = 2
		area.collision_mask = 0
		area.set_meta("wallet_owner", self)
		area.set_meta("job_id", jid)
		area.set_meta("job_label", str(d.get("label", "零工")))
		var cs := CollisionShape3D.new()
		var sh := SphereShape3D.new()
		sh.radius = 1.6
		cs.shape = sh
		cs.position = Vector3(0.0, 0.9, 0.0)
		area.add_child(cs)
		var lbl := Label3D.new()
		lbl.text = "￥ " + str(d.get("label", "零工"))
		lbl.position = Vector3(0.0, 1.9, 0.0)
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.font_size = 38
		lbl.pixel_size = 0.0024
		lbl.modulate = Color(1.0, 0.86, 0.34, 0.96)
		area.add_child(lbl)
		var proxy := GDScript.new()
		proxy.source_code = """extends Area3D
func is_non_pickup_interactable() -> bool:
	return true
func get_interaction_prompt() -> String:
	return "按 E 接取：" + str(get_meta("job_label", "零工"))
func on_pickup() -> void:
	var w := get_meta("wallet_owner", null) as Node
	if w != null and w.has_method("complete_job"):
		w.call("complete_job", str(get_meta("job_id", "")))
"""
		proxy.reload()
		area.set_script(proxy)
		add_child(area)
