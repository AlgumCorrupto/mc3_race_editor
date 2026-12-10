extends SceneTree
## Headless check of the prop decoder (PropModelParser / PropPackContext / PropPackSplitter), no autoloads needed:
##   godot --headless --path . -s tests/prop_model_test.gd
## runs the synthetic checks (a hand-built VIF packet, and the props fixture). With real packs as user arguments
##   godot --headless --path . -s tests/prop_model_test.gd -- <city>_props.pck [<city>_<type>.pck ...]
## it also compares every type with tests/fixtures/prop_golden.json (made by tests/make_prop_golden.py from the
## Python reference tool) and checks that the textures resolve.

var failures := 0

func check(ok: bool, what: String) -> void:
	if not ok:
		print("FAIL: ", what)
		failures += 1

## One VIF batch: scale header, V3-16 positions, V2-16 UVs (u bit 0 = restart flag), MSCAL.
func _packet(points: Array, uvs: Array) -> PackedByteArray:
	var b := PackedByteArray()
	b.append_array(PackedByteArray([0, 0, 2, 0x60]))
	b.resize(b.size() + 8)
	b.encode_float(4, 1.0 / 4096.0)
	var n := points.size()
	b.append_array(PackedByteArray([0, 0, n, 0x69]))
	var at := b.size()
	b.resize(at + ((n * 6 + 3) / 4) * 4)
	for i in n:
		for k in 3:
			b.encode_s16(at + 6 * i + 2 * k, points[i][k])
	b.append_array(PackedByteArray([0, 0, n, 0x65]))
	at = b.size()
	b.resize(at + n * 4)
	for i in n:
		b.encode_s16(at + 4 * i, uvs[i][0])
		b.encode_s16(at + 4 * i + 2, uvs[i][1])
	b.append_array(PackedByteArray([0, 0, 0, 0x14]))
	b.resize(b.size() + (-b.size() & 15))
	return b

func _initialize() -> void:
	# -- strip restarts come from bit 0 of u: flags on vertices 0, 1 and 3 -> faces (0,1,2) and (2,3,4); the one ending on 3 is skipped
	var pts := [[0, 0, 0], [4096, 0, 0], [0, 4096, 0], [4096, 4096, 0], [0, 8192, 0]]
	var uvs := [[1, 0], [4097, 0], [0, 4096], [4097, 4096], [0, 8192]] # u & 1 set on 0, 1 and 3
	var pk := _packet(pts, uvs)
	var batches := PropModelParser.parse_packet(pk, 0, pk.size() / 16)
	check(batches.size() == 1 and batches[0].positions.size() == 5, "one batch of five vertices")
	if batches.size() == 1:
		check(batches[0].positions[1].is_equal_approx(Vector3(1, 0, 0)), "positions are int16 * scale")
		var chunk := PropModel.Chunk.new()
		PropModelParser._append_batch(chunk, batches[0])
		check(chunk.triangle_count() == 2, "restart flags drop the face ending on vertex 3 (got %d faces)" % chunk.triangle_count())
		check(chunk.uvs[1].is_equal_approx(Vector2(1, 0)) and chunk.uvs[3].is_equal_approx(Vector2(1, 1)), "the flag is not part of u: %s %s" % [chunk.uvs[1], chunk.uvs[3]])
		check(chunk.indices.slice(0, 3) == PackedInt32Array([0, 1, 2]), "even faces wind (i-2, i-1, i)")

	# -- a packet that is not VIF stops the decoder instead of producing rays
	var junk := PackedByteArray()
	junk.resize(32)
	junk.fill(0x7E)
	check(PropModelParser.parse_packet(junk, 0, 2).is_empty(), "junk gives no batch")

	# -- the fixture (two types: 1 and 2 triangles)
	var fx := FileAccess.get_file_as_bytes("res://tests/fixtures/sd_test_clear_props.pck")
	var types := PropPackSplitter.find_types(fx)
	check(types.size() == 2 and not PropPackSplitter.is_prop_manager(fx), "fixture: two types found by name")
	if types.size() == 2:
		check(PropModelParser.parse_model(fx, types[0]["model"]).triangle_count() == 1, "fixture a: one triangle")
		check(PropModelParser.parse_model(fx, types[1]["model"]).triangle_count() == 2, "fixture b: two triangles")

	# -- real packs
	var golden: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/prop_golden.json"))
	for path in OS.get_cmdline_user_args():
		var found := PropPackSplitter.read_file(path)
		check(not found.is_empty(), "%s: types found" % path.get_file())
		var compared := 0
		var textured := 0
		var chunks := 0
		for t in found:
			check(not t.type_name.contains("breakpart"), "%s: a piece of a prop is not a type" % t.type_name)
			var model := PropModelParser.parse_model(t.image, t.model)
			var rows := []
			for c in model.chunks:
				rows.append([c.shader, c.positions.size(), c.triangle_count()])
			if golden.has(t.type_name):
				compared += 1
				var want := []
				for r in golden[t.type_name]:
					want.append([int(r[0]), int(r[1]), int(r[2])]) # JSON numbers come back as floats
				check(rows == want, "%s: chunks %s, reference %s" % [t.type_name, rows, want])
			var mesh := t.get_mesh()
			check(mesh != null and mesh.get_surface_count() == model.chunks.size(), "%s: one surface per chunk" % t.type_name)
			if mesh != null:
				for s in mesh.get_surface_count():
					chunks += 1
					var m := mesh.surface_get_material(s) as StandardMaterial3D
					if m != null and m.albedo_texture != null:
						textured += 1
		print("%s: %d types, %d compared with the reference, %d / %d surfaces textured" % [path.get_file(), found.size(), compared, textured, chunks])
		if path.ends_with("_props.pck"):
			check(PropPackSplitter.is_prop_manager(FileAccess.get_file_as_bytes(path)), "props pack recognised by its records")
			check(textured == chunks, "every chunk of the props pack resolves a texture")
		for t in found:
			if t.type_name.ends_with("crate_01x"):
				check(PropModelParser.parse_model(t.image, t.model).triangle_count() == 12, "a crate is a box: 12 triangles")

	print("FAILED: %d" % failures if failures > 0 else "prop_model_test: all checks passed")
	quit(1 if failures > 0 else 0)
