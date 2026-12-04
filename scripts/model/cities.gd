class_name Cities
extends RefCounted
## Known cities and race-environment values. Add a row here to support another
## city (its <city>.override, <city>_bnd.pck and <city>_city.aib are found by name).
## Time/weather lists contain only the values seen in sample races so far.

## [id, display name]
const LIST: Array = [
	["atlanta", "Atlanta"],
	["detroit", "Detroit"],
	["sd", "San Diego"],
	["tokyo", "Tokyo"],
]
const TIMES: Array = [["dawn", "Dawn"], ["midnight", "Midnight"]]
const WEATHERS: Array = [["clear", "Clear"]]

static func display_name(id: String) -> String:
	for c in LIST:
		if c[0] == id:
			return c[1]
	return id
