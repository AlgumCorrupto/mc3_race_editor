class_name AboutDialog
extends AcceptDialog

const VERSION := "0.1.0"

func _ready() -> void:
	title = "About Race Editor"
	exclusive = true
	min_size = Vector2i(420, 260)
	var text := RichTextLabel.new()
	text.bbcode_enabled = true
	text.custom_minimum_size = Vector2(400, 180)
	text.text = "[center][b]Race Editor[/b]\nVersion %s\n\n" % VERSION \
		+ "[b]Credits[/b]\nProgramming: AlgumCorrupto (rato.jpg)\nRace format research: ZNX, AlgumCorrupto, Redline\nQA: <QA testers here>\nSpecial Thanks: Ribeiro, Ibara, Thiekus, offlbruno, Salty Sasha, ZNX, Victor, Kinai78, Almightypear, Nauhuahuh, Mati, Jackal\n\n" \
		+ "Built with the Godot Engine (godotengine.org).[/center]"
	add_child(text)
