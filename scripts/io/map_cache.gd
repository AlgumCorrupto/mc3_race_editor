class_name MapCache
extends RefCounted
## Cache of the baked city map (CityMap): parsing <city>.pck in GDScript takes a while, loading the result does not.
## Stored next to CityCache's files as `<city>_map.scn` (user://cache): a Node3D (meta: version, stamp) with one
## MeshInstance3D per ArrayMesh (a mesh holds at most 250 surfaces) with its materials/textures. Valid only if the stamp (source path, size, mtime,
## cache version) still matches. `Clear cache` in the options removes these files too (all *.scn).
## Safe to call from a worker thread.

const CACHE_VERSION := 11 # 11: sky dome + clear colour; 10: city reader rewritten after mc3_extract_models.py
const DIR := "user://cache"

## `city` is the cache key: the map's file name without extension (e.g. "sd_dusk_rainy"), since one city has a
## map per time of day and weather.
static func cache_path(city: String) -> String:
	return "%s/%s_map.scn" % [DIR, city]

static func make_stamp(pck_path: String) -> String:
	var f := FileAccess.open(pck_path, FileAccess.READ)
	var length := f.get_length() if f != null else 0
	var ppf := PpfTextures.find_pair(pck_path) # the textures come from the .ppf, so it is part of the stamp
	var ppf_part := "none"
	if ppf != "":
		var pf := FileAccess.open(ppf, FileAccess.READ)
		ppf_part = "%s:%d:%d" % [ppf.get_file(), pf.get_length() if pf != null else 0, FileAccess.get_modified_time(ppf)]
	return "v%d|%d|%s:%d:%d|%s" % [CACHE_VERSION, int(CityFile.VCOL_GAIN * 100.0), pck_path, length, FileAccess.get_modified_time(pck_path), ppf_part]

## Timing of the last try_load, for the status line (where does the time go?).
static var last_timing: String = ""

## The cached map, or null if there is none or it is stale.
static func try_load(city: String, stamp: String) -> CityMap:
	var path := cache_path(city)
	if not FileAccess.file_exists(path):
		return null
	var t0 := Time.get_ticks_msec()
	var scene := ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if scene == null:
		return null
	var t1 := Time.get_ticks_msec()
	var root := scene.instantiate()
	last_timing = "%.1f MB file, read+decode %d ms, instantiate %d ms" % [_file_mb(path), t1 - t0, Time.get_ticks_msec() - t1]
	if root == null:
		return null
	var map: CityMap = null
	if root.get_meta("version", -1) == CACHE_VERSION and root.get_meta("stamp", "") == stamp:
		var first := root.get_child(0) as MeshInstance3D if root.get_child_count() > 0 else null
		if first != null and first.mesh != null:
			map = CityMap.new()
			for c in root.get_children():
				var cm := c as MeshInstance3D
				if cm == null or cm.mesh == null:
					continue
				var am := cm.mesh as ArrayMesh
				if cm.name == &"sky":
					map.sky_mesh = am
					map.has_sky_clear_color = cm.get_meta("has_clear", false)
					map.sky_clear_color = cm.get_meta("clear", Color.BLACK)
					continue
				map.meshes.append(am)
				map.aabb = am.get_aabb() if map.meshes.size() == 1 else map.aabb.merge(am.get_aabb())
			map.mesh = map.meshes[0]
			map.source_path = root.get_meta("source", "")
			map.ppf_path = root.get_meta("ppf", "")
			map.mesh_count = first.get_meta("meshes", 0)
			map.instance_count = first.get_meta("instances", 0)
			map.vertex_count = first.get_meta("vertices", 0)
			map.triangle_count = first.get_meta("triangles", 0)
			map.textured_triangles = first.get_meta("textured", 0)
			map.texture_count = first.get_meta("textures", 0)
	root.free()
	return map

static func save(city: String, stamp: String, map: CityMap) -> bool:
	DirAccess.make_dir_recursive_absolute(DIR)
	_compress_textures(map)
	var root := Node3D.new()
	root.name = "Map_" + city
	root.set_meta("version", CACHE_VERSION)
	root.set_meta("stamp", stamp)
	root.set_meta("source", map.source_path)
	root.set_meta("ppf", map.ppf_path)
	for i in map.meshes.size():
		var mi := MeshInstance3D.new()
		mi.name = "map%d" % i
		mi.mesh = map.meshes[i]
		if i == 0:
			mi.set_meta("meshes", map.mesh_count)
			mi.set_meta("instances", map.instance_count)
			mi.set_meta("vertices", map.vertex_count)
			mi.set_meta("triangles", map.triangle_count)
			mi.set_meta("textured", map.textured_triangles)
			mi.set_meta("textures", map.texture_count)
		root.add_child(mi)
		mi.owner = root
	if map.sky_mesh != null:
		var sky := MeshInstance3D.new()
		sky.name = "sky"
		sky.mesh = map.sky_mesh
		sky.set_meta("has_clear", map.has_sky_clear_color)
		sky.set_meta("clear", map.sky_clear_color)
		root.add_child(sky)
		sky.owner = root
	var packed := PackedScene.new()
	var ok := packed.pack(root) == OK
	root.free()
	if not ok:
		return false
	# No FLAG_COMPRESS: the textures are already S3TC (GPU format, loads without decoding) and the zstd pass over the
	# whole file only costs time on every load.
	return ResourceSaver.save(packed, cache_path(city), 0) == OK

## Replace the map's textures (tex0 / tex1 of every material) by S3TC-compressed copies, once per distinct texture.
## Done when the cache is written, so the map the person sees in this session looks like the cached one. A texture that
## cannot be compressed (too small, no compressor in this build) is kept as it is.
static func _compress_textures(map: CityMap) -> void:
	var done := {} ## original ImageTexture -> replacement
	var all: Array = map.meshes.duplicate()
	if map.sky_mesh != null:
		all.append(map.sky_mesh)
	for am: ArrayMesh in all:
		for s in am.get_surface_count():
			var m := am.surface_get_material(s) as ShaderMaterial
			if m == null:
				continue
			for param in ["tex0", "tex1"]:
				var t := m.get_shader_parameter(param) as ImageTexture
				if t == null:
					continue
				if not done.has(t):
					done[t] = _s3tc(t)
				if done[t] != t:
					m.set_shader_parameter(param, done[t])

static func _s3tc(t: ImageTexture) -> ImageTexture:
	var img := t.get_image()
	if img == null or img.is_compressed() or img.get_width() < 4 or img.get_height() < 4:
		return t
	if not img.has_mipmaps():
		img.generate_mipmaps()
	if img.compress(Image.COMPRESS_S3TC, Image.COMPRESS_SOURCE_SRGB) != OK: # source_color samplers: sRGB
		return t
	return ImageTexture.create_from_image(img)

static func _file_mb(path: String) -> float:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_length() / 1048576.0 if f != null else 0.0
