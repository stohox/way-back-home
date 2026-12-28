## 《归乡》统一视觉 Design Token 与样式工厂（UiTokens）
##
## 非 Autoload 工具类。依据 Genshin 双端实录拆解 + 《归乡》D3D12 实机 WCAG 2.1 实测固化：
##   - 大世界 HUD 壳层：暖炭墨半透（54% alpha）+ 旧黄铜细线 + 宣纸暖白文字（兼顾 2008 正午亮天空与 2026 黄昏）
##   - 弹窗/手账/设置详情卡：宣纸暖底（#F0E8D9）+ 深墨棕字（#2E2924，对比度 11.82:1 AAA）
##   - 统一 CanvasLayer 分层常量，避免插件互相硬重叠
class_name UiTokens
extends RefCounted

## 色彩 Token（H2_HOMECOMING_INK_PAPER 实验优胜方案）
const INK_HUD_BG := Color(0.09, 0.07, 0.06, 0.56)
const INK_HUD_BG_SOFT := Color(0.09, 0.07, 0.06, 0.42)
const INK_PANEL_STRONG := Color(0.08, 0.065, 0.055, 0.86)
const BRASS_BORDER := Color(0.84, 0.71, 0.42, 0.62)
const BRASS_BORDER_BRIGHT := Color(0.96, 0.82, 0.46, 0.94)
const PAPER_WHITE := Color(0.97, 0.94, 0.88, 1.0)
const PAPER_DIM := Color(0.86, 0.81, 0.72, 0.86)
const GOLD_HIGHLIGHT := Color(0.93, 0.75, 0.38, 0.72)
const GOLD_ACTIVE_BG := Color(0.86, 0.70, 0.36, 0.32)
const CYAN_TAP := Color(0.37, 0.74, 0.91, 0.68)

## 宣纸手账详情卡 Token（WCAG AAA 11.82:1）
const PAPER_CARD_BG := Color(0.94, 0.91, 0.85, 0.96)
const PAPER_CARD_BORDER := Color(0.68, 0.54, 0.32, 0.88)
const PAPER_CARD_INK := Color(0.18, 0.16, 0.14, 1.0)
const PAPER_CARD_SUB := Color(0.36, 0.31, 0.25, 0.92)
const PAPER_ROW_BG := Color(0.84, 0.80, 0.72, 0.82)

## 键帽 Token（参考原神 PC 端 [1]/[2]/[3]/[F] 象牙白方键帽）
const KEYCAP_BG := Color(0.94, 0.91, 0.85, 0.92)
const KEYCAP_INK := Color(0.14, 0.12, 0.10, 1.0)
const KEYCAP_DIM_BG := Color(0.45, 0.42, 0.38, 0.52)

## 字体路径
const FONT_SANS := "res://assets/fonts/NotoSansSC-Medium.otf"
const FONT_SERIF := "res://assets/fonts/SourceHanSerifSC-Heavy.ttf"

## CanvasLayer 层级约定
const LAYER_HUD_BASE := 10
const LAYER_MINIMAP := 12
const LAYER_CHARACTER_SWITCH := 13
const LAYER_WANTED := 14
const LAYER_SANDBOX_HUD := 16
const LAYER_PAUSE_MENU := 20
const LAYER_TOWN_MAP := 26
const LAYER_UPDATE_PROMPT := 40


static func make_stylebox(bg: Color, border: Color, radius: int = 10, border_w: int = 1, pad_h: float = 12.0, pad_v: float = 6.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	return sb


static func make_hud_capsule(radius: int = 14) -> StyleBoxFlat:
	return make_stylebox(INK_HUD_BG, BRASS_BORDER, radius, 1, 12.0, 6.0)


static func make_paper_card(radius: int = 12, pad_h: float = 18.0, pad_v: float = 14.0) -> StyleBoxFlat:
	return make_stylebox(PAPER_CARD_BG, PAPER_CARD_BORDER, radius, 2, pad_h, pad_v)


static func make_keycap_style(active: bool = false) -> StyleBoxFlat:
	var bg := KEYCAP_DIM_BG if active else KEYCAP_BG
	return make_stylebox(bg, BRASS_BORDER if active else Color(1.0, 1.0, 1.0, 0.35), 4, 1, 5.0, 1.0)


static func apply_text_shadow(lbl: Label, alpha: float = 0.85) -> void:
	if lbl == null:
		return
	lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, alpha))
	lbl.add_theme_constant_override("shadow_offset_x", 1)
	lbl.add_theme_constant_override("shadow_offset_y", 2)
