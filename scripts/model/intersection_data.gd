class_name IntersectionData
extends RefCounted
## One intersection from a <city>.override file:
##   Ellipse <id> <pos xyz> <dir xyz> <radius_a> <radius_b>
## Waypoints in opponent routes and Shortcut Source/DestinationIntersection
## refer to `id`. Some ids appear twice (slightly different values); some ids used
## by races are NOT in the override (they presumably live in the base game data).
## Which radius lies along `direction` is unconfirmed (provisional).

var id: int = -1
var position := Vector3.ZERO
var direction := Vector3.FORWARD
var radius_a: float = 10.0
var radius_b: float = 10.0
