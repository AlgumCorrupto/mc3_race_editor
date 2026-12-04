class_name RouteEdge
extends RefCounted
## A directed leg of an opponent's route graph: "from this waypoint the AI may go to that one".
##
## File line:  edge <from wp index> <to wp index> <probability> <shortcut>
## `from` / `to` are waypoint OBJECTS here (indices only exist in the file, so deleting or
## inserting waypoints never leaves edges pointing at the wrong one). null = the file's -1:
## from == null is the opponent's start, to == null is the end of the route.
## `shortcut` is the index of a race Shortcut block the AI follows on this leg, -1 = it aims
## in a straight line between the two waypoints.

var from: RouteWaypoint = null
var to: RouteWaypoint = null
var probability: float = 1.0
var shortcut: int = -1
var raw_line: String = "" ## original file text ("" = created in the editor)
var raw_sig: String = "" ## RouteData.sig() when raw_line was read
