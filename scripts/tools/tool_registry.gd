class_name ToolRegistry
extends RefCounted

static func create_all() -> Array[EditorTool]:
	return [
		SelectTool.new(), EditTool.new(), CheckpointTool.new(),
		ShortcutTool.new(), ScriptedEventsTool.new(), RacerTool.new(), PropTool.new(),
		VaTool.new(), # PROVISIONAL (docs/VA_PROVISIONAL.md): remove with scripts/va/
	]
