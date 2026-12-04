class_name CompositeCommand
extends EditorCommand
## Several commands that undo/redo as one step.

var commands: Array[EditorCommand] = []

func add(cmd: EditorCommand) -> void:
	commands.append(cmd)

func do_it(race: RaceData) -> void:
	for c in commands:
		c.do_it(race)

func undo_it(race: RaceData) -> void:
	for i in range(commands.size() - 1, -1, -1):
		commands[i].undo_it(race)
