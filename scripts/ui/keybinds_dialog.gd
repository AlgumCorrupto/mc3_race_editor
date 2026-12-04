class_name KeybindsDialog
extends AcceptDialog
## Lists the bindings from Keybinds.table() (read-only for now).

func _ready() -> void:
	title = "Keybinds"
	min_size = Vector2i(560, 480)
	var tree := Tree.new()
	tree.custom_minimum_size = Vector2(540, 420)
	tree.columns = 2
	tree.hide_root = true
	tree.set_column_title(0, "Keys")
	tree.set_column_title(1, "Action")
	tree.column_titles_visible = true
	tree.set_column_expand(0, false)
	tree.set_column_custom_minimum_width(0, 220)
	var root := tree.create_item()
	var cats := {}
	for row in Keybinds.table():
		var cat: String = row[0]
		if not cats.has(cat):
			var ci := tree.create_item(root)
			ci.set_text(0, cat)
			ci.set_selectable(0, false)
			ci.set_selectable(1, false)
			ci.set_custom_bg_color(0, MonokaiTheme.SURFACE0)
			ci.set_custom_bg_color(1, MonokaiTheme.SURFACE0)
			cats[cat] = ci
		var it := tree.create_item(cats[cat])
		it.set_text(0, row[1])
		it.set_text(1, row[2])
	add_child(tree)
