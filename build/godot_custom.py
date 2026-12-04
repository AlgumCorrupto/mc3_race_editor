# SCons options for the stripped Godot export templates used by the Race Editor.
# The workflow copies this file to <godot source>/custom.py, so every option below is
# applied on top of the per-platform command line. Platform specific flags
# (platform=, arch=, target=) live in .github/workflows/build.yml.
#
# What the project actually uses (see the analysis in the chat): 3D rendering with a
# SubViewport, 3D physics ONLY for ray picking against StaticBody3D/CollisionShape3D,
# Control UI (Tree, RichTextLabel, FileDialog, MenuBar, SpinBox...), custom spatial shaders,
# two SVG textures, RegEx, ConfigFile/JSON/FileAccess. Nothing else.

production = "yes"            # lto=auto, no debug symbols, static C++ runtime
deprecated = "yes"            # keep: stripping it saves little and can break scripts
optimize = "speed"            # "size" gives a smaller but slower binary

# ---- engine areas not used by the project -----------------------------------------
disable_physics_2d = "yes"
disable_navigation_2d = "yes"
disable_navigation_3d = "yes"
disable_xr = "yes"
openxr = "no"
accesskit = "no"              # screen reader support; avoids fetching the AccessKit SDK
minizip = "no"                # only needed for loading .zip resource packs
# kept on purpose: disable_3d, disable_advanced_gui (Tree/TextEdit/RichTextLabel/FileDialog are used)

# ---- modules: start from nothing, enable only what is needed ----------------------
modules_enabled_by_default = "no"

module_gdscript_enabled = "yes"          # the whole app is GDScript
module_godot_physics_3d_enabled = "yes"  # picking (PhysicsRayQueryParameters3D); pinned in project.godot
module_jolt_physics_enabled = "no"
module_glslang_enabled = "yes"           # compiles the custom .gdshader files at runtime
module_meshoptimizer_enabled = "yes"     # mesh helpers used by the renderer when building ArrayMesh
module_regex_enabled = "yes"             # RegEx in prop_type_file.gd
module_svg_enabled = "yes"               # default theme icons + the two .svg textures
module_thorvg_enabled = "yes"            # SVG rasterizer used by the svg module
module_webp_enabled = "yes"              # lossless .ctex textures are stored as WebP
module_freetype_enabled = "yes"          # fonts
module_text_server_fb_enabled = "yes"    # fallback text server (no complex-script shaping)
module_text_server_adv_enabled = "no"    # harfbuzz/ICU: only for RTL / complex scripts
