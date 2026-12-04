class_name ToolRegistry
extends RefCounted

static func create_all() -> Array[EditorTool]:
	return [
		SelectTool.new(), EditTool.new(), CheckpointTool.new(),
		ShortcutTool.new(), ScriptedEventsTool.new(), RacerTool.new(), PropTool.new(),
	]
