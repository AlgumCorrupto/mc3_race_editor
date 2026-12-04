class_name MonokaiTheme
extends RefCounted
## Monokai Pro palette and a Theme built from it. Applied once to the root window
## (see main.gd), so every menu, dialog, popup and panel inherits it.
## Use the palette constants for any colour set from code, so the UI stays consistent.

const PRIMARY := Color("#ffd866")
const SECONDARY := Color("#ff6188")

const RED := Color("#ff6188")
const ORANGE := Color("#fc9867")
const YELLOW := Color("#ffd866")
const GREEN := Color("#a9dc76")
const CYAN := Color("#91dcaf")
const BLUE := Color("#78dce8")
const MAGENTA := Color("#ab9df2")

const TEXT := Color("#fcfcfa")
const SUBTEXT := Color("#c1c0c0")
const OVERLAY2 := Color("#939293")
const OVERLAY0 := Color("#727072")
const SURFACE2 := Color("#5b595c")
const SURFACE1 := Color("#4e4c4f")
const SURFACE0 := Color("#403e41")
const BASE := Color("#2d2a2e")
const MANTLE := Color("#221f22")
const CRUST := Color("#19181a")

const SELECTION := Color(1.0, 0.847, 0.4, 0.28) ## text / list selection fill (PRIMARY at 28%)

const RADIUS := 4


## Build the theme. Call once; assign the result to Window.theme.
static func build() -> Theme:
	var t := Theme.new()
	var default_theme := ThemeDB.get_default_theme()

	# ---- Label / RichTextLabel
	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0))
	t.set_color("font_outline_color", "Label", CRUST)
	t.set_color("default_color", "RichTextLabel", TEXT)
	t.set_color("font_selected_color", "RichTextLabel", TEXT)
	t.set_color("selection_color", "RichTextLabel", SELECTION)
	t.set_color("font_shadow_color", "RichTextLabel", Color(0, 0, 0, 0))
	t.set_color("table_odd_row_bg", "RichTextLabel", Color(0, 0, 0, 0))
	t.set_color("table_even_row_bg", "RichTextLabel", Color(SURFACE0, 0.5))
	t.set_color("table_border", "RichTextLabel", SURFACE1)

	# ---- Panels
	t.set_stylebox("panel", "Panel", _box(BASE, SURFACE0, 0, 0))
	t.set_stylebox("panel", "PanelContainer", _box(BASE, SURFACE0, 0, 1, 6))
	t.set_stylebox("panel", "PopupPanel", _box(MANTLE, SURFACE1, RADIUS, 1, 6))
	t.set_stylebox("panel", "TooltipPanel", _box(CRUST, SURFACE2, RADIUS, 1, 6))
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_color("font_shadow_color", "TooltipLabel", Color(0, 0, 0, 0))

	# ---- Buttons (MenuButton, OptionButton, ColorPickerButton, LinkButton-like inherit these)
	var btn_n := _box(SURFACE0, SURFACE1, RADIUS, 1, 6, 3)
	var btn_h := _box(SURFACE1, SURFACE2, RADIUS, 1, 6, 3)
	var btn_p := _box(SURFACE2, PRIMARY, RADIUS, 1, 6, 3) ## pressed / toggled on: yellow outline
	var btn_hp := _box(SURFACE1, PRIMARY, RADIUS, 1, 6, 3)
	var btn_d := _box(BASE, SURFACE0, RADIUS, 1, 6, 3)
	var focus := _box(Color(0, 0, 0, 0), PRIMARY, RADIUS, 1, 6, 3)
	focus.draw_center = false
	for type in ["Button", "MenuButton", "OptionButton", "ColorPickerButton"]:
		t.set_stylebox("normal", type, btn_n)
		t.set_stylebox("hover", type, btn_h)
		t.set_stylebox("pressed", type, btn_p)
		t.set_stylebox("hover_pressed", type, btn_hp)
		t.set_stylebox("disabled", type, btn_d)
		t.set_stylebox("focus", type, focus)
		t.set_color("font_color", type, TEXT)
		t.set_color("font_hover_color", type, TEXT)
		t.set_color("font_hover_pressed_color", type, PRIMARY)
		t.set_color("font_pressed_color", type, PRIMARY)
		t.set_color("font_focus_color", type, TEXT)
		t.set_color("font_disabled_color", type, OVERLAY0)
		t.set_color("font_outline_color", type, CRUST)
		t.set_color("icon_normal_color", type, TEXT)
		t.set_color("icon_hover_color", type, TEXT)
		t.set_color("icon_pressed_color", type, PRIMARY)
		t.set_color("icon_hover_pressed_color", type, PRIMARY)
		t.set_color("icon_focus_color", type, TEXT)
		t.set_color("icon_disabled_color", type, OVERLAY0)

	# ---- CheckBox / CheckButton: no box, just a hover tint
	var empty := StyleBoxEmpty.new()
	empty.set_content_margin_all(2)
	var check_h := _box(Color(SURFACE1, 0.5), Color(0, 0, 0, 0), RADIUS, 0, 4, 2)
	for type in ["CheckBox", "CheckButton"]:
		for state in ["normal", "pressed", "disabled", "hover_pressed"]:
			t.set_stylebox(state, type, empty)
		t.set_stylebox("hover", type, check_h)
		t.set_stylebox("hover_pressed", type, check_h)
		t.set_stylebox("focus", type, focus)
		t.set_color("font_color", type, TEXT)
		t.set_color("font_hover_color", type, TEXT)
		t.set_color("font_hover_pressed_color", type, TEXT)
		t.set_color("font_pressed_color", type, TEXT)
		t.set_color("font_focus_color", type, TEXT)
		t.set_color("font_disabled_color", type, OVERLAY0)

	# ---- MenuBar
	t.set_stylebox("normal", "MenuBar", _box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), RADIUS, 0, 8, 3))
	t.set_stylebox("hover", "MenuBar", _box(SURFACE1, Color(0, 0, 0, 0), RADIUS, 0, 8, 3))
	t.set_stylebox("pressed", "MenuBar", _box(SURFACE0, Color(0, 0, 0, 0), RADIUS, 0, 8, 3))
	t.set_stylebox("hover_pressed", "MenuBar", _box(SURFACE1, Color(0, 0, 0, 0), RADIUS, 0, 8, 3))
	t.set_stylebox("disabled", "MenuBar", _box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), RADIUS, 0, 8, 3))
	t.set_color("font_color", "MenuBar", TEXT)
	t.set_color("font_hover_color", "MenuBar", TEXT)
	t.set_color("font_hover_pressed_color", "MenuBar", PRIMARY)
	t.set_color("font_pressed_color", "MenuBar", PRIMARY)
	t.set_color("font_focus_color", "MenuBar", TEXT)
	t.set_color("font_disabled_color", "MenuBar", OVERLAY0)

	# ---- PopupMenu
	t.set_stylebox("panel", "PopupMenu", _box(MANTLE, SURFACE1, RADIUS, 1, 4))
	t.set_stylebox("hover", "PopupMenu", _box(SURFACE1, Color(0, 0, 0, 0), RADIUS, 0, 4, 2))
	t.set_stylebox("separator", "PopupMenu", _line(SURFACE1))
	t.set_stylebox("labeled_separator_left", "PopupMenu", _line(SURFACE1))
	t.set_stylebox("labeled_separator_right", "PopupMenu", _line(SURFACE1))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", TEXT)
	t.set_color("font_disabled_color", "PopupMenu", OVERLAY0)
	t.set_color("font_accelerator_color", "PopupMenu", OVERLAY2)
	t.set_color("font_separator_color", "PopupMenu", OVERLAY2)
	t.set_color("font_outline_color", "PopupMenu", CRUST)

	# ---- Text input (SpinBox embeds a LineEdit, so it follows this)
	var edit_n := _box(MANTLE, SURFACE1, RADIUS, 1, 6, 3)
	var edit_f := _box(MANTLE, PRIMARY, RADIUS, 1, 6, 3)
	var edit_ro := _box(BASE, SURFACE0, RADIUS, 1, 6, 3)
	t.set_stylebox("normal", "LineEdit", edit_n)
	t.set_stylebox("focus", "LineEdit", edit_f)
	t.set_stylebox("read_only", "LineEdit", edit_ro)
	for type in ["LineEdit", "TextEdit", "CodeEdit"]:
		t.set_color("font_color", type, TEXT)
		t.set_color("font_selected_color", type, TEXT)
		t.set_color("font_uneditable_color", type, OVERLAY2)
		t.set_color("font_placeholder_color", type, OVERLAY0)
		t.set_color("caret_color", type, PRIMARY)
		t.set_color("selection_color", type, SELECTION)
		t.set_color("clear_button_color", type, OVERLAY2)
		t.set_color("clear_button_color_pressed", type, PRIMARY)
		t.set_color("font_outline_color", type, CRUST)
	t.set_stylebox("normal", "TextEdit", edit_n)
	t.set_stylebox("focus", "TextEdit", edit_f)
	t.set_stylebox("read_only", "TextEdit", edit_ro)
	t.set_stylebox("normal", "CodeEdit", edit_n)
	t.set_stylebox("focus", "CodeEdit", edit_f)
	t.set_stylebox("read_only", "CodeEdit", edit_ro)

	# ---- Trees and lists
	var sel := _box(Color(PRIMARY, 0.18), Color(0, 0, 0, 0), 2, 0, 4, 1)
	var sel_focus := _box(Color(PRIMARY, 0.26), Color(0, 0, 0, 0), 2, 0, 4, 1)
	var hov := _box(Color(SURFACE1, 0.6), Color(0, 0, 0, 0), 2, 0, 4, 1)
	var list_panel := _box(MANTLE, SURFACE0, RADIUS, 1, 4)
	var list_focus := _box(Color(0, 0, 0, 0), PRIMARY, RADIUS, 1)
	list_focus.draw_center = false

	t.set_stylebox("panel", "Tree", list_panel)
	t.set_stylebox("focus", "Tree", list_focus)
	t.set_stylebox("selected", "Tree", sel)
	t.set_stylebox("selected_focus", "Tree", sel_focus)
	t.set_stylebox("hovered", "Tree", hov)
	t.set_stylebox("hovered_selected", "Tree", sel)
	t.set_stylebox("hovered_selected_focus", "Tree", sel_focus)
	t.set_stylebox("cursor", "Tree", list_focus)
	t.set_stylebox("cursor_unfocused", "Tree", list_focus)
	t.set_stylebox("button_hover", "Tree", hov)
	t.set_stylebox("button_pressed", "Tree", sel)
	t.set_stylebox("title_button_normal", "Tree", _box(SURFACE0, SURFACE1, 0, 1, 6, 3))
	t.set_stylebox("title_button_hover", "Tree", _box(SURFACE1, SURFACE2, 0, 1, 6, 3))
	t.set_stylebox("title_button_pressed", "Tree", _box(SURFACE2, SURFACE2, 0, 1, 6, 3))
	t.set_color("font_color", "Tree", TEXT)
	t.set_color("font_hovered_color", "Tree", TEXT)
	t.set_color("font_selected_color", "Tree", PRIMARY)
	t.set_color("font_disabled_color", "Tree", OVERLAY0)
	t.set_color("title_button_color", "Tree", SUBTEXT)
	t.set_color("guide_color", "Tree", Color(SURFACE1, 0.6))
	t.set_color("drop_position_color", "Tree", PRIMARY)
	t.set_color("relationship_line_color", "Tree", SURFACE2)
	t.set_color("parent_hl_line_color", "Tree", OVERLAY0)
	t.set_color("children_hl_line_color", "Tree", SURFACE2)
	t.set_color("custom_button_font_highlight", "Tree", PRIMARY)
	t.set_color("font_outline_color", "Tree", CRUST)

	t.set_stylebox("panel", "ItemList", list_panel)
	t.set_stylebox("focus", "ItemList", list_focus)
	t.set_stylebox("selected", "ItemList", sel)
	t.set_stylebox("selected_focus", "ItemList", sel_focus)
	t.set_stylebox("hovered", "ItemList", hov)
	t.set_stylebox("hovered_selected", "ItemList", sel)
	t.set_stylebox("hovered_selected_focus", "ItemList", sel_focus)
	t.set_stylebox("cursor", "ItemList", list_focus)
	t.set_stylebox("cursor_unfocused", "ItemList", list_focus)
	t.set_color("font_color", "ItemList", TEXT)
	t.set_color("font_hovered_color", "ItemList", TEXT)
	t.set_color("font_selected_color", "ItemList", PRIMARY)
	t.set_color("guide_color", "ItemList", Color(SURFACE1, 0.6))
	t.set_color("font_outline_color", "ItemList", CRUST)

	# ---- Tabs
	var tab_sel := _box(BASE, SURFACE1, RADIUS, 1, 10, 4)
	tab_sel.border_width_bottom = 2
	tab_sel.border_color = PRIMARY
	var tab_un := _box(MANTLE, SURFACE0, RADIUS, 1, 10, 4)
	var tab_hov := _box(SURFACE0, SURFACE1, RADIUS, 1, 10, 4)
	for type in ["TabContainer", "TabBar"]:
		t.set_stylebox("tab_selected", type, tab_sel)
		t.set_stylebox("tab_unselected", type, tab_un)
		t.set_stylebox("tab_hovered", type, tab_hov)
		t.set_stylebox("tab_disabled", type, tab_un)
		t.set_stylebox("tab_focus", type, focus)
		t.set_color("font_selected_color", type, PRIMARY)
		t.set_color("font_unselected_color", type, SUBTEXT)
		t.set_color("font_hovered_color", type, TEXT)
		t.set_color("font_disabled_color", type, OVERLAY0)
		t.set_color("font_outline_color", type, CRUST)
		t.set_color("drop_mark_color", type, PRIMARY)
	t.set_stylebox("panel", "TabContainer", _box(BASE, SURFACE1, RADIUS, 1, 6))
	t.set_stylebox("tabbar_background", "TabContainer", _box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 0))

	# ---- Scrollbars
	for type in ["HScrollBar", "VScrollBar"]:
		t.set_stylebox("scroll", type, _box(Color(MANTLE, 0.6), Color(0, 0, 0, 0), RADIUS, 0))
		t.set_stylebox("scroll_focus", type, _box(Color(MANTLE, 0.6), Color(0, 0, 0, 0), RADIUS, 0))
		t.set_stylebox("grabber", type, _box(SURFACE2, Color(0, 0, 0, 0), RADIUS, 0))
		t.set_stylebox("grabber_highlight", type, _box(OVERLAY0, Color(0, 0, 0, 0), RADIUS, 0))
		t.set_stylebox("grabber_pressed", type, _box(PRIMARY, Color(0, 0, 0, 0), RADIUS, 0))

	# ---- Sliders
	for type in ["HSlider", "VSlider"]:
		t.set_stylebox("slider", type, _box(SURFACE1, Color(0, 0, 0, 0), 2, 0))
		t.set_stylebox("grabber_area", type, _box(PRIMARY, Color(0, 0, 0, 0), 2, 0))
		t.set_stylebox("grabber_area_highlight", type, _box(PRIMARY.lightened(0.2), Color(0, 0, 0, 0), 2, 0))

	# ---- ProgressBar
	t.set_stylebox("background", "ProgressBar", _box(MANTLE, SURFACE1, RADIUS, 1))
	t.set_stylebox("fill", "ProgressBar", _box(PRIMARY, Color(0, 0, 0, 0), RADIUS, 0))
	t.set_color("font_color", "ProgressBar", TEXT)
	t.set_color("font_outline_color", "ProgressBar", CRUST)

	# ---- Separators and split bars
	t.set_stylebox("separator", "HSeparator", _line(SURFACE1))
	t.set_stylebox("separator", "VSeparator", _line(SURFACE1, true))

	# ---- Windows and dialogs. Keep the stock border geometry (it reserves the title bar),
	# only recolour it.
	for state in ["embedded_border", "embedded_unfocused_border"]:
		var sb: StyleBox = null
		if default_theme != null and default_theme.has_stylebox(state, "Window"):
			sb = default_theme.get_stylebox(state, "Window").duplicate() as StyleBox
		if sb is StyleBoxFlat:
			var flat := sb as StyleBoxFlat
			flat.bg_color = BASE
			flat.border_color = PRIMARY if state == "embedded_border" else SURFACE1
		elif sb == null:
			sb = _box(BASE, SURFACE1, RADIUS, 1, 8)
		t.set_stylebox(state, "Window", sb)
	t.set_color("title_color", "Window", TEXT)
	t.set_color("title_outline_modulate", "Window", Color(0, 0, 0, 0))
	t.set_stylebox("panel", "AcceptDialog", _box(BASE, SURFACE1, RADIUS, 1, 8))

	# ---- File dialog
	t.set_color("file_icon_color", "FileDialog", SUBTEXT)
	t.set_color("folder_icon_color", "FileDialog", YELLOW)
	t.set_color("file_disabled_color", "FileDialog", OVERLAY0)

	# ---- Color picker / graph-ish extras
	t.set_color("font_color", "ColorPicker", TEXT)

	return t


## Apply the theme to a window (usually the root), and set the engine clear colour
## so uncovered areas match the panels.
static func apply(window: Window) -> void:
	window.theme = build()
	RenderingServer.set_default_clear_color(BASE)


# ------------------------------------------------------------------ helpers

static func _box(bg: Color, border: Color, radius: int = 0, border_w: int = 0, margin_h: int = -1, margin_v: int = -1) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(border_w)
	s.set_corner_radius_all(radius)
	if margin_h >= 0:
		s.content_margin_left = margin_h
		s.content_margin_right = margin_h
		s.content_margin_top = margin_v if margin_v >= 0 else margin_h
		s.content_margin_bottom = margin_v if margin_v >= 0 else margin_h
	return s


static func _line(color: Color, vertical: bool = false) -> StyleBoxLine:
	var s := StyleBoxLine.new()
	s.color = color
	s.thickness = 1
	s.vertical = vertical
	return s
