# Ambient vehicle models

The `va_*` models of the city traffic container (`va_civic_sh`, ...) are used to draw the controlled ambients in the 3D view
and to fill the model pickers. (The provisional "VA (temp)" spawn tool was removed;
the loaders stay.)

**Loose folders first:** `<game path>/assets/vehicle/<va_name>/` (see `scripts/va/va_loose.gd`), then the pack below, then a plain box.

## Where the models come from

`<game path>/assets/resources/city/<city>_traffic.pck` (found by name anywhere under the game path, then by any
`.pck` with "traffic" and the city in its name; **Load .pck...** picks one by hand and is used for every city until the
editor restarts). The city is the open race's (`.rinf`). The traffic network needs `<city>_city.aib` as before.

Without a pack the tool still works with a plain box (`va_placeholder`), so the lane placement can be tried alone.

### Container layout (from `mc3_traffic.py`, mc3-znx-tools)

`VaPack` reads it; offsets are file offsets, pointers are `value - base + 0x80` with `base` = the u32 at 0.

| Where | What |
|---|---|
| `0xB0` | vehicle directory: u32 -> list of vehicle objects, u16 count at `+4`, u32 -> name table at `+8` |
| name table | 104 bytes per entry, NUL-terminated name at `+4` |
| vehicle object `+0x2A4` | -> root |
| root `+0x10` | -> mesh group: u16 count at `+2`, u32 -> array of piece pointers at `+8` |
| root `+0x68` | -> skeleton header: u16 node count, tag `0x00010039` at `+4`, u32 -> nodes at `+8`; nodes are 68 bytes: f32 x,y,z at `+0`, name pointer at `+0x0C`, parent pointer at `+0x1C`, u16 bone id at `+0x38` |
| piece | a standalone-mesh structure: u16 piece id at `+6` (= a bone id: 0 `vroot` the body, `whl0..3` the wheels, `shadow`), u32 group count at `+8`, u32 -> block table at `+0x10` |

A piece has the same group / block layout as a prop model, so its geometry is decoded with `PropMeshFile`'s VIF reader
(positions only, flat shaded, double sided). The shadow piece is not drawn. Not decoded: UVs, colours, textures, LODs,
materials, damage parts. Each vehicle gets one colour from its name; wheels are dark grey.

## Not verified - read before trusting what you see

No `_traffic.pck` (or any game file) was available when this was written, and Godot was not either, so:

* The GDScript has **not been run**. Expect a typo or two on first launch (as the README already says for the whole project).
* The container layout was checked only against the research repo's own Python reader (`tests/make_va_fixture.py --check`
  builds a synthetic pack in the documented layout and the reference `mc3_traffic.TrafficPck` reads it back), never against a retail file.
  If a vehicle shows as a box, its geometry did not decode in this layout (or the pack has no mesh for it: some vehicles load an external file).
  `godot --headless --path . -s tests/va_test.gd -- /path/to/sd_traffic.pck` prints, per vehicle, its pieces and whether it decoded.
* **Yaw** (default 90 degrees) assumes the vehicle mesh faces its local -X like the prop packs do. If vehicles drive sideways or backwards, change it.
* **Wheels** default to "At anchor": the wheel piece is moved by its bone's own anchor. "Anchor + parents" adds the parents' anchors up the
  skeleton, "None" leaves them out. Whether the wheel meshes are modelled around the origin or already in place is unknown; try the modes.
* The vehicle's origin is assumed to be on the ground; the lowest point of the mesh is put on the lane.
* A lane rail is taken to be the line the vehicle drives along (no lateral offset), at the rail's height.

## Code

| File | Role |
|---|---|
| `scripts/va/va_pack.gd` | `VaPack`: reads the container, vehicle list, piece kinds, builds one `ArrayMesh` per vehicle |
| `scripts/va/va_loose.gd` | `VaLoose`: the same for loose `<va_name>/` folders |
| `scripts/va/va_library.gd` | `VaLibrary`: finds / remembers the pack of the open city; the shared yaw and wheel mode |
| `scripts/viewport/ambient_draw.gd` | `AmbientDraw`: mesh / placement used by the 3D view and the previews |
| `scripts/ui/vehicle_pck_button.gd` | `VehiclePckButton`: "Load .pck..." |
| `tests/va_test.gd`, `tests/make_va_fixture.py`, `tests/fixtures/va_synthetic_traffic.pck` | headless test on a synthetic pack |
