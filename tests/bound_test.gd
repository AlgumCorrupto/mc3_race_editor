extends SceneTree
## Headless check of the bound loader against counts from the reference parser
## (mc3_bound.py). Run:
##   godot --headless --path . -s tests/bound_test.gd -- /path/to/folder_with_pck_files

const EXPECTED := {
	"sd_bnd.pck": {9: [24314, 20297], 10: [292, 163]},
	"atlanta_bnd.pck": {9: [25395, 21617], 10: [191, 98]},
}

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var dir := args[0] if args.size() > 0 else "."
	var failures := 0
	for f in EXPECTED:
		var b := BoundFile.load_file(dir.path_join(f))
		if b.is_empty():
			print("FAIL ", f, ": ", BoundFile.last_error)
			failures += 1
			continue
		for kind in EXPECTED[f]:
			var bm: BoundMesh = b.get(kind)
			var want: Array = EXPECTED[f][kind]
			var ok: bool = bm != null and bm.vertex_count == want[0] and bm.polygon_count == want[1]
			print("OK   " if ok else "FAIL ", f, " kind ", kind, " verts=", bm.vertex_count if bm else -1,
				" polys=", bm.polygon_count if bm else -1, " aabb=", bm.aabb if bm else "")
			if not ok:
				failures += 1
	quit(failures)
