class_name AibRoad
extends RefCounted
## One road of the city's traffic network (<city>_city.aib, record 0x4107).
## `index` is the id of race Waypoint ids and Shortcut Source/DestinationIntersection. .override Ellipse
## ids only match it in some cities (the editor links an ellipse to a road only when it lies on it).
##
## Types seen in the retail files: 0 street, 1 street intersection, 3 railroad,
## 4 freeway road, 5 freeway intersection ("*_int_root*" names are intersections).

const TYPE_NAMES := {0: "street", 1: "street intersection", 3: "railroad", 4: "freeway", 5: "freeway intersection"}

var index: int = -1
var name: String = ""
var road_type: int = 0
var position := Vector3.ZERO ## x,z from the file; y averaged from its rails' nodes
var radius: float = 0.0 ## third float of the record (probably the road's extent)
var rails := PackedInt32Array() ## rail indices belonging to this road
var neighbors := PackedInt32Array() ## adjacent road indices (symmetric in nearly all cases)
## Override ellipse for this road id (from <city>.override), linked by the editor
## after loading; null if the road has none. With several ellipses for one id the
## first one wins.
var override_ellipse: IntersectionData = null

## Where the road really is: the override ellipse's x,z when one exists and
## Settings.apply_overrides is on (height stays the road's own), else the file position.
func effective_position() -> Vector3:
	if override_ellipse != null and Settings.apply_overrides:
		return Vector3(override_ellipse.position.x, position.y, override_ellipse.position.z)
	return position

func has_override() -> bool:
	return override_ellipse != null

func type_name() -> String:
	return TYPE_NAMES.get(road_type, "type %d" % road_type)

func is_intersection() -> bool:
	return road_type == 1 or road_type == 5
