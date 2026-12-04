class_name RaceInfo
extends RefCounted
## Contents of the .rinf companion file (world/meta settings of a race).

var city: String = "detroit"
var time_of_day: String = "midnight"
var weather: String = "clear"
var race_type: String = "cp_ordered"
var ambient_density: float = 2.0
var ped_density: float = 2.0
var forced_car: String = "Default"
var start_beacon := Vector3.ZERO
var opponent_count: int = 0
var num_laps: int = 1
var cutscene_bitmask: int = -1 ## -1 = key absent
var non_competitor_car_types: PackedStringArray = PackedStringArray()
var cop_car_types: PackedStringArray = PackedStringArray()
