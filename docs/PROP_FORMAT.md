# Prop models (city props pack and single race-prop packs)

Decoded by `PropModelParser` (geometry), `PropPackContext` (shaders / textures / materials) and `PropPackSplitter`
(type discovery). Port of the prop part of MC3_Extract_City (`mc3_extract_models.py`), verified against it:
`tests/prop_model_test.gd` compares every type of the Tokyo sample with `tests/fixtures/prop_golden.json`
(regenerate with `tests/make_prop_golden.py`).

All pointers are `value - base + 0x80`, `base` = u32 at file offset 0.

## Finding the types
* City props pack = `mcPropManagerData` at 0x80: 29 u32 record counters at +16, 29 record-array pointers at +132,
  shader group pointer at +12. Record `+0x0c` -> type object; type `+8` -> name, `+180` -> model, `+184` -> (single
  packs only) shader group. Only this list is used for such a pack: scanning for `x_prop_` names also returns the
  pieces inside a prop (`*_breakpart01`, `*_red`; 36 bogus entries next to the 52 real types in Tokyo).
* Anything else (single race-prop pack, hand-made fixtures): the type object is found by the name at `+0x180`.

## Model -> geometry
`model +8` u16 chunk count, `+12` -> u16[chunks] shader index, `+16` -> per chunk `[ptr][u16 n]` -> packet list
`[ptr][u16 quadwords][u16 verts]` -> VIF stream. One chunk = one material = one mesh surface.

VIF batch (ends with MSCAL): `V1-32 x2` scale header; `V3-16` positions (STMOD 1/2 = offset / delta with STROW);
`V2-16`/`V4-16`/`V2-8` UVs `/4096`; `V4-8` int8 normal + palette index, or masked `V3-8` with `STMASK 0x40404040`.
**Strip restarts are bit 0 of `u`** (set on vertices 0 and 1 of every batch, never elsewhere); triangle i is
`(i-2, i-1, i)` for even i, `(i-1, i-2, i)` for odd i, counted from the start of the batch, and is dropped when
vertex i carries the flag. (The previous decoder read the flag from the normals' low bit: wrong, e.g. a crate came
out with 20 triangles instead of 12.)

## Shader -> texture
Shader group: `+4` pointer to u32[count] shader pointers, `+8` u16 count. Shader `+4` = type (19 = flare, additive),
`+8` -> texture object, else `+0x10` -> array whose first element is one. Texture object: `+4` = 0 with TEX0 at +16
(2 = indirection through +12). Pixels are decoded by `PpfTextures` from the pack alone (they are embedded). Rows stay
in file order and UVs are used unchanged. Cut-out = 1-95 % of pixels with alpha < 128, or `_alpha_` in the type name.

## Known gaps
* `t_prop_gar_interior`: 45 batches store UVs as V4-8 under STMOD 2; not decoded (drawn untextured, as the Python tool does).
* The baked-light palette index is kept (`PropModel.Chunk.palette`) but the palette (in the city file) is not applied.
