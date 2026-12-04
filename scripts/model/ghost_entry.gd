class_name GhostEntry
extends RefCounted
## A shortcut the opponent's route could use but does not yet: waypoints exist on the shortcut's source
## and destination roads and the route connects them (RouteView.ghost_shortcuts), yet no edge follows the
## shortcut between them. Drawn as a pale "0.00 (add)" entry on the shortcut; clicking it adds the real
## edge (RouteActions.add_ghost). Not part of the race and never saved: rebuilt on every redraw.

var from: RouteWaypoint
var to: RouteWaypoint
var shortcut: int = -1
