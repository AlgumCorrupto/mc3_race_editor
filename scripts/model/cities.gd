class_name Cities
extends RefCounted
## Known cities and race-environment values. Add a row here to support another
## city (its <city>.override, <city>_bnd.pck and <city>_city.aib are found by name).
## Times: dusk, dawn, midnight. Weathers: rainy, cloudy, clear.

## [id, display name]
const LIST: Array = [
	["atlanta", "Atlanta"],
	["detroit", "Detroit"],
	["sd", "San Diego"],
	["tokyo", "Tokyo"],
]
const TIMES: Array = [["dusk", "Dusk"], ["dawn", "Dawn"], ["midnight", "Midnight"]]
const WEATHERS: Array = [["rainy", "Rainy"], ["cloudy", "Cloudy"], ["clear", "Clear"]]

static func display_name(id: String) -> String:
	for c in LIST:
		if c[0] == id:
			return c[1]
	return id
