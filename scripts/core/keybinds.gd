class_name Keybinds
extends RefCounted
## Single source of truth for key bindings: registers the InputMap actions used
## by the camera AND feeds the Help > Keybinds dialog.

## Camera actions registered into the InputMap: action -> physical keycode.
const CAMERA_ACTIONS := {
	"camera_forward": KEY_W,
	"camera_back": KEY_S,
	"camera_left": KEY_A,
	"camera_right": KEY_D,
	"camera_down": KEY_Q,
	"camera_up": KEY_E,
}

static func register_input_map() -> void:
	for action in CAMERA_ACTIONS:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		var ev := InputEventKey.new()
		ev.physical_keycode = CAMERA_ACTIONS[action]
		InputMap.action_add_event(action, ev)

## Documentation table: [category, keys, description]
static func table() -> Array:
	return [
		["Camera", "W / A / S / D", "Move forward / left / back / right"],
		["Camera", "Q / E", "Move down / up"],
		["Camera", "Right Mouse + drag", "Pan (translate the camera)"],
		["Camera", "Alt + Right Mouse + drag", "Rotate the camera"],
		["Camera", "Alt + Shift + Right Mouse + drag", "Orbit around selection / focus point"],
		["Camera", "Mouse Wheel", "Dolly forward / back"],
		["Camera", "Shift (held)", "Move faster"],
		["Camera", "T", "Toggle the top-down camera (perspective, looking straight down; rotation disabled)"],
		["Camera", "Top-down: W / A / S / D", "Move over the map (screen up = -Z)"],
		["Camera", "Top-down: Q / E, Middle Mouse + drag", "Lower / raise the camera (drag up = raise); the wheel zooms"],
		["Camera", "F", "Frame selection (or whole race if nothing selected)"],
		["Selection", "Left Click", "Select"],
		["Selection", "Shift / Ctrl + Left Click", "Add to / toggle in selection"],
		["Selection", "Esc", "Clear selection"],
		["Selection", "' / Shift + '", "Select the closest object that is not selected; press again for the next closest (Shift: back). For piles of overlapping shortcuts / props"],
		["Tools", "1", "Select tool"],
		["Tools", "2", "Edit tool"],
		["Tools", "3", "Checkpoint tool"],
		["Tools", "4", "Shortcut tool"],
		["Tools", "5", "Scripted Events tool"],
		["Tools", "7", "Racer tool"],
		["Tools", "8", "Prop tool"],
		["Tools", "9", "VA tool (provisional: spawn ambient vehicles, not saved)"],
		["Scripted Events", "Controlled ambient: click, hold + drag", "Put an ambient vehicle on the ground; dragging turns it (Shift: 15° steps)"],
		["Scripted Events", "Controlled ambient: click ...", "Each following click adds a node of the vehicle's path"],
		["Scripted Events", "Controlled ambient: Enter / double click, Esc, Backspace", "Finish the ambient / cancel it / remove the last path node"],
		["Scripted Events", "Controlled tram: press, drag, release", "Put a tram on the ground, drag to turn it (Shift: 15° steps), release to add it (Esc cancels)"],
		["Edit tool", "Tram > Move / Rotate / Speed: drag", "Move the tram, turn it, or change its speed (up / down)"],
		["Edit tool", "Ambient > Move: drag (Alt: with its path)", "Move the vehicle (snapped to the bound), optionally with every path node"],
		["Edit tool", "Ambient > Rotate: drag", "Turn the vehicle towards the cursor (Shift: 15° steps)"],
		["Edit tool", "Ambient > Path nodes: drag / click segment / Shift+click / Ctrl+click", "Move a node / insert a node on a segment / delete a node / add a node at the end of the path"],
		["Edit tool", "Ambient > Speed: drag up / down", "Change the vehicle's speed (Shift: fine)"],
		["VA tool", "Lane subtool: click", "Put the chosen ambient vehicle on the nearest lane, facing the lane's direction (translucent preview follows the cursor)"],
		["VA tool", "Free subtool: click, hold + drag", "Put it on the ground; dragging turns it (Shift: 15° steps, Esc cancels)"],
		["VA tool", "Delete subtool: click a vehicle", "Remove that spawned vehicle"],
		["Prop tool", "Place subtool: click, hold + drag", "Place a prop of the chosen type; dragging turns it (Shift: 15° steps)"],
		["Prop tool", "Move subtool: drag a prop", "Move it, snapped to the bound"],
		["Prop tool", "Rotate subtool: drag a prop", "Turn it to face the cursor (Shift: 15° steps)"],
		["Prop tool", "Delete subtool: click a prop", "Delete it, like pressing Del"],
		["Prop tool", "Delete / Backspace", "Delete the selected props and prop splines"],
		["Prop tool", "Spline subtool: click, Enter / double click", "Add control points; Enter or a double click finishes the spline (Esc cancels, Backspace removes the last point)"],
		["Prop tool", "Edit spline: drag / click segment / Shift+click", "Move a control point / insert a point on a segment / delete a point"],
		["Racer tool", "Opponent subtool: click, hold + drag", "Place an opponent; dragging rotates it (Shift: 15° steps)"],
		["Racer tool", "Player subtool: click, hold + drag", "Set the player's start position; dragging rotates it"],
		["Edit tool", "Move subtool: drag the player start / an opponent", "Move it, snapped to the bound"],
		["Edit tool", "Rotate subtool: drag the player start / an opponent", "Turn it to face the cursor (Shift: 15° steps)"],
		["Racer tool", "Delete / Backspace", "Delete the selected opponents"],
		["Checkpoint tool", "Left Click", "Place a checkpoint at the Index (after the selected one by default), snapped to the bound"],
		["Checkpoint tool", "Index field", "Where the next checkpoint is inserted (0 to the checkpoint count)"],
		["Checkpoint tool", "Hold + drag after placing", "Set the radius of the new checkpoint (Shift: whole units)"],
		["Checkpoint tool", "Delete / Backspace", "Delete the selected checkpoints"],
		["Edit tool", "Move subtool: drag the circle", "Move the selected checkpoint, snapped to the bound"],
		["Edit tool", "Radius subtool: drag inside the cylinder", "Change the checkpoint's radius (Shift: whole units)"],
		["Edit tool", "Properties row > Index / ◀ ▶", "Move the selected checkpoint earlier / later in the chain"],
		["Edit tool", "Delete subtool: click a checkpoint", "Delete it (or the whole selection if it is selected), like pressing Del"],
		["Edit tool", "Probability subtool: click / drag up and down on an edge", "Select an AI route edge / raise or lower its probability (Shift: fine); or type it in the properties row"],
		["Edit tool", "Delete / Backspace", "Delete the selected checkpoints (or selected route waypoints / edges)"],
		["Shortcut tool", "New subtool: click an intersection", "Start a shortcut there"],
		["Shortcut tool", "Click the ground", "Add a point to the shortcut being drawn (snapped to the bound)"],
		["Shortcut tool", "Click another intersection", "Finish the shortcut (one undo step); the AI route is not touched"],
		["Shortcut tool", "Esc / Backspace", "Cancel the shortcut being drawn / remove its last point"],
		["Edit tool", "Shortcut > Move: drag a node", "Move a node of a shortcut, snapped to the bound (Esc cancels the drag)"],
		["Edit tool", "Shortcut > Add node: click a segment", "Insert a node on that segment (then drag it with Move)"],
		["Edit tool", "Shortcut > Delete node: click a node", "Delete an inner node; the nodes next to it are joined (the first / last node cannot be deleted)"],
		["Edit tool", "Shortcut > Delete shortcut: click a shortcut", "Delete the whole shortcut and the AI route edges that follow it (Del / Backspace: the selected shortcuts)"],
		["File", "Ctrl + N", "New race"],
		["File", "Ctrl + O", "Open race"],
		["File", "Ctrl + S", "Save"],
		["File", "Ctrl + Shift + S", "Save As"],
		["Edit", "Ctrl + Z", "Undo"],
		["Edit", "Ctrl + Y  /  Ctrl + Shift + Z", "Redo"],
	]
