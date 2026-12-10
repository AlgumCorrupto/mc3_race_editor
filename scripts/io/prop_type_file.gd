class_name PropTypeFile
extends RefCounted
## Header information of a race prop pack, e.g. `sd_midnight_cloudy_s_prop_race_flare_01x.pck`
## (file name = `<city>_<time>_<weather>_<type>.pck`, the `$/resources/prop/%s_%s_%s_%s` pattern).
##
## Checked against four samples (rstar, flare, dirtramp, bulldoze): the pack is a relocated memory
## image (u32 base address at 0, objects from 0x80) and the prop type's name is the NUL-terminated
## string at 0x210. The rest (mesh, LODs, particle rules) is only listed by name for now: the
## geometry is decoded by PropMeshFile (positions only, flat shaded); `get_mesh()` gives it.
##
## A type can also live inside a city props pack (`<city>_<time>_<weather>_props.pck`, many types in one
## image, see PropPackSplitter): then `source_path` is that file, `image` the shared bytes and `model` / `span_*`
## where this type sits in it. `path` is then the virtual single-prop pack name `<city>_<time>_<weather>_<type>.pck`
## (the file race_editor would have read had the pack been split); no such file has to exist.

const NAME_OFFSET := 0x210

var path: String = "" ## the pack file (a virtual name for a type read from a city props pack)
var source_path: String = "" ## the `_props.pck` this type was read from ("" for a single-prop pack)
var type_name: String = "" ## s_prop_race_flare_01x
var prefix: String = "" ## sd_midnight_cloudy_ (empty when the file name does not end with the type)
var models := PackedStringArray() ## other `<x>_prop_...` names inside (e.g. s_prop_bulldozer)
var particle_rules := PackedStringArray() ## `..._particle_...` names (flare smoke)
var shaders := PackedStringArray() ## `*.shadert` names

var image := PackedByteArray() ## whole city props pack (shared by all its types); empty for a single-prop pack
var model: int = -1 ## offset of the model inside `image`
var span_start: int = 0 ## the type's own part of `image`
var span_end: int = 0
var context: PropPackContext ## shader group + embedded textures of the image (shared by the types of one pack), or null
var category: int = -1 ## prop class of the records that use this type in a city props pack (-1: none / unknown)

var _mesh: ArrayMesh
var _mesh_tried := false
var _details_loaded := false

## The prop's geometry (see PropMeshFile): one surface per shader, with its materials (textures embedded in the pack);
## loaded once per run; null if the pack has none in the known layout.
## Decoding is cached on disk as a .scn (PropCache), so after the first time the pack is not decoded again.
func get_mesh() -> ArrayMesh:
	if not _mesh_tried:
		_mesh_tried = true
		var cached := PropCache.try_load(path, source_path)
		if not cached.is_empty():
			_mesh = cached["mesh"]
		else:
			_mesh = PropMeshFile.load_mesh_at(image, model, context, type_name) if is_from_image() else PropMeshFile.load_mesh(path)
			PropCache.save(path, _mesh, source_path)
	return _mesh

## True when this type was read from a city props pack (its bytes are `image`, not a file of its own).
func is_from_image() -> bool:
	return source_path != ""

## A type of a city props pack. `image` is the whole pack, `model` the model's offset, `start`..`end` the type's span.
static func from_image(source: String, pfx: String, type: String, img: PackedByteArray, model_off: int, start: int, end: int, ctx: PropPackContext = null, cat: int = -1) -> PropTypeFile:
	var t := PropTypeFile.new()
	t.context = ctx
	t.category = cat
	t.source_path = source
	t.prefix = pfx
	t.type_name = type
	t.path = source.get_base_dir().path_join(pfx + type + ".pck")
	t.image = img
	t.model = model_off
	t.span_start = start
	t.span_end = end
	return t

## Cheap: only the first bytes of the pack are read (the type name sits at NAME_OFFSET), so listing hundreds
## of packs costs next to nothing. The names inside (models, particles, shaders) are read on demand: load_details().
static func read(p: String) -> PropTypeFile:
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return null
	var d := f.get_buffer(mini(f.get_length(), NAME_OFFSET + 96))
	f.close()
	if d.size() <= NAME_OFFSET + 4:
		return null
	var t := PropTypeFile.new()
	t.path = p
	t.type_name = _cstring(d, NAME_OFFSET)
	if t.type_name == "" or not t.type_name.contains("_prop_"):
		return null # not a prop pack
	var base := p.get_file().get_basename()
	if base.ends_with(t.type_name):
		t.prefix = base.substr(0, base.length() - t.type_name.length())
	return t

## Reads the whole pack and fills `models`, `particle_rules` and `shaders` (once). Not needed to draw or place props.
func load_details() -> void:
	if _details_loaded:
		return
	_details_loaded = true
	var d: PackedByteArray
	if is_from_image():
		d = image.slice(span_start, span_end) # only this type's part of the pack
	else:
		var f := FileAccess.open(path, FileAccess.READ)
		if f == null:
			return
		d = f.get_buffer(f.get_length())
		f.close()
	for s in _strings(d):
		if s == type_name:
			continue
		if s.ends_with(".shadert"):
			if not shaders.has(s):
				shaders.append(s)
		elif s.contains("_particle_") and s.contains("_prop_"):
			if not particle_rules.has(s):
				particle_rules.append(s)
		elif _is_model_name(s) and not models.has(s):
			models.append(s)

func display_name() -> String:
	return type_name.trim_prefix("s_prop_race_").trim_prefix("s_prop_")

func tooltip() -> String:
	var lines := PackedStringArray([path.get_file() if not is_from_image() else "%s > %s" % [source_path.get_file(), type_name]])
	if not models.is_empty(): # only once load_details() has run
		lines.append("models: " + ", ".join(models))
	if not particle_rules.is_empty():
		lines.append("particles: " + ", ".join(particle_rules))
	return "\n".join(lines)

static var _model_re: RegEx

static func _is_model_name(s: String) -> bool:
	# `s_prop_bulldozer`, `s_prop_race_flare_01x_locator1`: a lowercase tag, "_prop_", then a plain name
	if _model_re == null:
		_model_re = RegEx.create_from_string("^[a-z]_prop_[a-z0-9_]+$")
	return _model_re.search(s) != null and not s.contains("_particle_")

static func _cstring(d: PackedByteArray, off: int) -> String:
	var end := off
	while end < d.size() and d[end] != 0:
		end += 1
	return d.slice(off, end).get_string_from_ascii()

## Printable ASCII runs of at least `min_len` bytes.
static func _strings(d: PackedByteArray, min_len: int = 6) -> PackedStringArray:
	var out := PackedStringArray()
	var cur := PackedByteArray()
	for b in d:
		if b >= 0x20 and b < 0x7F:
			cur.append(b)
			continue
		if cur.size() >= min_len:
			out.append(cur.get_string_from_ascii())
		cur.clear()
	if cur.size() >= min_len:
		out.append(cur.get_string_from_ascii())
	return out
