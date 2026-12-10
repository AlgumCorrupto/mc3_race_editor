class_name PropPackContext
extends RefCounted
## What the chunks of a prop model need from the pack they live in: the shader group (chunk shader index -> shader
## object) and the textures embedded in the pack. One context serves every type of a pack image (a city props pack
## shares one shader group), and turns a chunk's shader into a StandardMaterial3D.
##
## Shader group (rmcShaderGroup): +4 pointer to an array of shader pointers, +8 u16 count. Where it is:
##   city props pack  `<city>_<time>_<weather>_props.pck`: pointer at 0x80 + 12 (mcPropManagerData)
##   single race prop pack: pointer at the type object + 184 (0x90 + 184)
## Shader object: +4 type byte (0 = plain, 19 = mcShaderFlareTexScroll, additive), +8 the texture object, or when
## that is not a texture the first element of the array at +0x10 (flares and smoke keep it there).
## Texture object: +4 byte 0 and its first TEX0 descriptor at +16; byte 2 = an indirection through +12.
## Textures are decoded by PpfTextures (the pack alone, no .ppf: their pixels are inside the pack).
## Port of shader_texture_ptr / resolve_tex / is_additive / is_cutout of mc3_extract_models.py.

const SHADER_FLARE := 19 ## additive: black adds nothing, the texture's own alpha is solid

var image := PackedByteArray()
var _base := 0
var _array := -1 ## file offset of the shader pointer array
var _count := 0
var _tex: PpfTextures
var _tex_ready := false
var _textures := {} ## texture object offset -> { "texture": ImageTexture, "cutout": bool } or null
var _materials := {} ## "shader|alpha" -> StandardMaterial3D

## The context of the shader group whose pointer value is `group_value`; null when it is not a plausible group.
static func create(d: PackedByteArray, group_value: int) -> PropPackContext:
	if d.size() < 0x90:
		return null
	var base := d.decode_u32(0)
	var g := _off(d, base, group_value, 12)
	if g < 0:
		return null
	var array := _off(d, base, d.decode_u32(g + 4), 4)
	var count := d.decode_u16(g + 8)
	if array < 0 or count < 1 or count > 4096 or array + 4 * count > d.size():
		return null
	var ctx := PropPackContext.new()
	ctx.image = d
	ctx._base = base
	ctx._array = array
	ctx._count = count
	return ctx

func shader_count() -> int:
	return _count

## File offset of shader `si`, -1 when the index is out of range or the pointer is not valid.
func _shader(si: int) -> int:
	if si < 0 or si >= _count:
		return -1
	return _off(image, _base, image.decode_u32(_array + 4 * si), 0x14)

## The shader's type byte (0 plain, 19 flare), -1 when there is no such shader.
func shader_type(si: int) -> int:
	var s := _shader(si)
	return image[s + 4] & 0x7F if s >= 0 else -1

## File offset of the texture object of shader `si` (its first TEX0 descriptor is at +16), -1 when it has none.
func texture_object(si: int) -> int:
	var s := _shader(si)
	if s < 0 or not _ensure_textures():
		return -1
	var tv := _off(image, _base, image.decode_u32(s + 8), 16)
	if tv >= 0:
		var t := _resolve(tv)
		if t >= 0:
			return t
	var a := _off(image, _base, image.decode_u32(s + 0x10), 4)
	if a >= 0:
		var tp := _off(image, _base, image.decode_u32(a), 16)
		if tp >= 0:
			return _resolve(tp)
	return -1

## The material of a chunk drawn with shader `si`. `type_name` only matters for the `_alpha_` naming convention
## (props such as a_prop_alpha_tree_01x are alpha cut-outs whatever their texture).
func material_for(si: int, type_name: String = "") -> StandardMaterial3D:
	var alpha_name := type_name.contains("_alpha_")
	var key := "%d|%d" % [si, 1 if alpha_name else 0]
	if not _materials.has(key):
		_materials[key] = _make_material(si, alpha_name)
	return _materials[key]

func _make_material(si: int, alpha_name: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.cull_mode = BaseMaterial3D.CULL_DISABLED # two-sided: the packs store some faces once, for both sides
	m.roughness = 0.9
	m.albedo_color = Color(0.72, 0.72, 0.76) # a chunk without a texture
	var info: Variant = _texture(texture_object(si))
	var cutout := alpha_name
	if info != null:
		m.albedo_texture = info["texture"]
		m.albedo_color = Color.WHITE
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		cutout = cutout or bool(info["cutout"])
	if shader_type(si) == SHADER_FLARE:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	elif cutout:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		m.alpha_scissor_threshold = 0.5
	return m

## Builds the texture index of the pack once (scans it for TEX0 descriptors).
func _ensure_textures() -> bool:
	if not _tex_ready:
		_tex_ready = true
		var t := PpfTextures.new()
		if t.load_pair(image, ""):
			_tex = t
	return _tex != null

## Follows a texture object (or the indirections to one) to the object that has pixels; -1 when there is none.
func _resolve(tx: int) -> int:
	for _i in 4:
		if tx < 0 or tx + 16 > image.size():
			return -1
		if image[tx + 4] == 0 and _tex.has_chain(tx):
			return tx
		if image[tx + 4] == 2:
			tx = _off(image, _base, image.decode_u32(tx + 12), 16)
			continue
		return -1
	return -1

## { "texture", "cutout" } of the texture object `obj`, null when it cannot be decoded.
func _texture(obj: int) -> Variant:
	if obj < 0 or _tex == null:
		return null
	if _textures.has(obj):
		return _textures[obj]
	var info: Variant = null
	var decoded: Variant = _tex.decode(obj)
	if decoded != null:
		var img: Image = decoded[0]
		# A cut-out (foliage, grates, signs on a transparent background) has some, but not nearly all, transparent
		# pixels: 1 % to 95 %, as the Python tool decides it.
		var data := img.get_data()
		var clear := 0
		var total := data.size() / 4
		for k in range(3, data.size(), 4):
			if data[k] < 128:
				clear += 1
		var frac := float(clear) / float(maxi(total, 1))
		img.generate_mipmaps()
		info = {"texture": ImageTexture.create_from_image(img), "cutout": frac > 0.01 and frac < 0.95}
	_textures[obj] = info
	return info

static func _off(d: PackedByteArray, base: int, value: int, need: int) -> int:
	var o := value - base + 0x80
	if value < base or o < 0x80 or o + need > d.size():
		return -1
	return o
