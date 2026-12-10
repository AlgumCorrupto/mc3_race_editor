class_name CityMap
extends RefCounted
## The textured, vertex-coloured map of one city (<city>.pck), baked into world space: one ArrayMesh with one
## surface per material, ready to show in a MeshInstance3D. Built by CityFile, cached by MapCache.

## Godot allows at most 256 surfaces per mesh (RenderingServer.MAX_MESH_SURFACES); a city can have more materials than
## that, so the map is split over several meshes of at most MAX_SURFACES_PER_MESH surfaces each.
const MAX_SURFACES_PER_MESH := 250

var meshes: Array[ArrayMesh] = []
var mesh: ArrayMesh ## the first mesh (kept for code that only needs a mesh to exist)
var aabb := AABB()
var source_path: String = ""
var mesh_count: int = 0 ## distinct meshes that are placed in the world
var instance_count: int = 0 ## placements of those meshes (the same mesh is baked once per placement)
var vertex_count: int = 0 ## vertices of the baked mesh
var triangle_count: int = 0
var textured_triangles: int = 0 ## triangles that have a texture (the rest are plain grey / water)
var ppf_path: String = "" ## the .ppf the textures were read from ("" = none: untextured, baked lighting only)
var diagnostics: String = "" ## skip reasons counted while parsing (empty when loaded from the cache)
var sky_mesh: ArrayMesh ## the sky dome in unit coordinates (null = none); drawn by city_sky.gdshader around the camera
var sky_clear_color := Color.BLACK ## the game's clear colour of this time of day / weather
var has_sky_clear_color := false
var texture_count: int = 0 ## distinct materials with a texture

func summary() -> String:
	return "%d meshes x %d placements, %d triangles (%d textured), %d materials, %s" % [
		mesh_count, instance_count, triangle_count, textured_triangles, texture_count,
		("textures from " + ppf_path.get_file()) if ppf_path != "" else "no textures (no .ppf found)"]
