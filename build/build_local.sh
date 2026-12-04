#!/usr/bin/env bash
# Local equivalent of .github/workflows/build.yml
#
#   1. builds STRIPPED Godot export templates from source (flags in build/godot_custom.py)
#   2. runs the headless tests that need no game files
#   3. exports Linux + Windows binaries with those templates
#   4. zips them into dist/
#
# Run from anywhere:   ./build/build_local.sh [options]      (see --help)
#
# Host support: Linux (Windows binary is cross-compiled with MinGW-w64).
# On a Windows PC, run it inside WSL.
#
# Everything the script downloads/builds lives in .local-build/ (git-ignored), and the
# Godot editor used for import/export gets its OWN data dir there, so your normally
# installed export templates are never touched.

set -euo pipefail

# ---------------------------------------------------------------- defaults
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT_VERSION="${GODOT_VERSION:-4.7.1-stable}"   # same default as the workflow
WORK_DIR="${WORK_DIR:-$PROJECT_DIR/.local-build}"
JOBS="${JOBS:-$(nproc 2>/dev/null || echo 4)}"
TARGETS=""            # empty = linux + windows (windows only if MinGW is found)
EDITOR_BIN="${GODOT_BIN:-}"
SKIP_TEMPLATES=0
SKIP_TESTS=0
CLEAN=0

TESTS=(route_header route route_import shortcut simple_route split_edge trigger_graph trigger)

usage() {
  cat <<EOF
Usage: build/build_local.sh [options]

  --targets LIST        comma separated: linux,windows   (default: both; windows is skipped
                        with a warning if MinGW-w64 is missing)
  --godot-version TAG   Godot tag to build templates from (default: $GODOT_VERSION).
                        Must match the editor used to export.
  --editor PATH         use this Godot editor binary instead of downloading one
                        (its version must match --godot-version)
  --skip-templates      reuse the templates already in the work dir (no scons run)
  --skip-tests          do not run the headless tests
  --jobs N              parallel scons jobs (default: $JOBS)
  --work-dir DIR        where sources / templates / caches go (default: .local-build)
  --clean               delete the work dir first (full rebuild)
  -h, --help            this text

Environment: GODOT_VERSION, GODOT_BIN, WORK_DIR, JOBS work as the matching options.
Output: dist/RaceEditor-linux-x86_64.zip, dist/RaceEditor-windows-x86_64.zip
EOF
}

# ---------------------------------------------------------------- arguments
while [ $# -gt 0 ]; do
  case "$1" in
    --targets)         TARGETS="${2:?--targets needs a value}"; shift 2 ;;
    --godot-version)   GODOT_VERSION="${2:?--godot-version needs a value}"; shift 2 ;;
    --editor)          EDITOR_BIN="${2:?--editor needs a path}"; shift 2 ;;
    --skip-templates)  SKIP_TEMPLATES=1; shift ;;
    --skip-tests)      SKIP_TESTS=1; shift ;;
    --jobs|-j)         JOBS="${2:?--jobs needs a value}"; shift 2 ;;
    --work-dir)        WORK_DIR="${2:?--work-dir needs a path}"; shift 2 ;;
    --clean)           CLEAN=1; shift ;;
    -h|--help)         usage; exit 0 ;;
    *) echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

log()  { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33mwarning: %s\033[0m\n' "$*" >&2; }
die()  { printf '\033[1;31merror: %s\033[0m\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

case "$(uname -s)" in
  Linux) ;;
  *) die "this script supports Linux hosts only (on Windows use WSL)" ;;
esac

# ---------------------------------------------------------------- which targets
want_linux=0; want_windows=0; windows_explicit=0
if [ -z "$TARGETS" ]; then
  want_linux=1; want_windows=1
else
  IFS=',' read -ra _t <<< "$TARGETS"
  for t in "${_t[@]}"; do
    case "$t" in
      linux)   want_linux=1 ;;
      windows) want_windows=1; windows_explicit=1 ;;
      *) die "unknown target '$t' (use linux and/or windows)" ;;
    esac
  done
fi

MINGW_CC="x86_64-w64-mingw32-gcc"
if [ "$want_windows" = 1 ] && ! have "$MINGW_CC"; then
  if [ "$windows_explicit" = 1 ]; then
    die "Windows target needs MinGW-w64:  sudo apt install g++-mingw-w64-x86-64-posix"
  fi
  warn "MinGW-w64 not found, skipping the Windows build (sudo apt install g++-mingw-w64-x86-64-posix)"
  want_windows=0
fi
[ "$want_linux$want_windows" != "00" ] || die "nothing to build"

# ---------------------------------------------------------------- paths
VER_DIR="${GODOT_VERSION/-/.}"                   # 4.7.1-stable -> 4.7.1.stable
SRC_DIR="$WORK_DIR/godot-src"
TPL_DIST="$WORK_DIR/templates"                   # templates under the names the exporter expects
XDG_DATA="$WORK_DIR/xdg-data"                    # private data dir for the editor
XDG_CONFIG="$WORK_DIR/xdg-config"
TPL_INSTALL="$XDG_DATA/godot/export_templates/$VER_DIR"
EDITOR_DIR="$WORK_DIR/editor"
export SCONS_CACHE="$WORK_DIR/scons_cache"
export SCONS_CACHE_LIMIT="${SCONS_CACHE_LIMIT:-3072}"   # MB

if [ "$CLEAN" = 1 ]; then
  log "Cleaning $WORK_DIR"
  rm -rf "$WORK_DIR"
fi
mkdir -p "$WORK_DIR" "$TPL_DIST" "$XDG_DATA" "$XDG_CONFIG"

# ---------------------------------------------------------------- tool checks
have git    || die "git is required"
have zip    || die "zip is required (sudo apt install zip)"
if [ "$SKIP_TEMPLATES" = 0 ]; then
  have python3 || die "python3 is required"
  have g++     || die "g++ is required (sudo apt install build-essential)"
fi
have curl || have wget || die "curl or wget is required"

download() { # url dest
  if have curl; then curl -fL --retry 3 -o "$2" "$1"; else wget -O "$2" "$1"; fi
}

# ---------------------------------------------------------------- 1. templates
build_templates() {
  if ! have scons; then
    log "Installing SCons into $WORK_DIR/venv"
    python3 -m venv "$WORK_DIR/venv" || die "python3-venv missing (sudo apt install python3-venv) or install scons yourself"
    "$WORK_DIR/venv/bin/pip" install --quiet scons
    export PATH="$WORK_DIR/venv/bin:$PATH"
  fi

  if [ "$want_linux" = 1 ]; then
    have pkg-config || die "pkg-config is required"
    local missing=()
    for m in x11 xcursor xinerama xi xrandr gl glu wayland-client xkbcommon; do
      pkg-config --exists "$m" || missing+=("$m")
    done
    have wayland-scanner || missing+=("wayland-scanner")
    if [ "${#missing[@]}" -gt 0 ]; then
      die "missing Linux build dependencies (${missing[*]}). On Debian/Ubuntu:
  sudo apt install build-essential pkg-config libx11-dev libxcursor-dev libxinerama-dev \\
    libxi-dev libxrandr-dev libgl1-mesa-dev libglu1-mesa-dev libwayland-dev libwayland-bin libxkbcommon-dev"
    fi
  fi

  # Godot source at the requested tag (re-cloned if a different tag is there)
  if [ -f "$SRC_DIR/.tag" ] && [ "$(cat "$SRC_DIR/.tag")" = "$GODOT_VERSION" ]; then
    log "Godot source $GODOT_VERSION already present"
  else
    log "Cloning Godot $GODOT_VERSION"
    rm -rf "$SRC_DIR"
    git clone --depth 1 --branch "$GODOT_VERSION" https://github.com/godotengine/godot.git "$SRC_DIR"
    echo "$GODOT_VERSION" > "$SRC_DIR/.tag"
  fi

  log "Applying stripped-down feature set (build/godot_custom.py)"
  cp "$PROJECT_DIR/build/godot_custom.py" "$SRC_DIR/custom.py"

  if [ "$want_linux" = 1 ]; then
    log "Building Linux template (scons, $JOBS jobs; the first run takes a while)"
    ( cd "$SRC_DIR" && scons platform=linuxbsd target=template_release arch=x86_64 \
        vulkan=yes opengl3=yes x11=yes wayland=yes \
        alsa=no pulseaudio=no speechd=no udev=no \
        -j"$JOBS" )
    local bin="$SRC_DIR/bin/godot.linuxbsd.template_release.x86_64"
    [ -f "$bin" ] || die "Linux template not produced: $bin"
    cp "$bin" "$TPL_DIST/linux_release.x86_64"
    strip --strip-unneeded "$TPL_DIST/linux_release.x86_64" || true
  fi

  if [ "$want_windows" = 1 ]; then
    log "Building Windows template (MinGW-w64 cross compile)"
    ( cd "$SRC_DIR" && scons platform=windows use_mingw=yes target=template_release arch=x86_64 \
        vulkan=yes opengl3=yes d3d12=no \
        -j"$JOBS" )
    local wbin="$SRC_DIR/bin/godot.windows.template_release.x86_64.exe"
    [ -f "$wbin" ] || die "Windows template not produced: $wbin"
    cp "$wbin" "$TPL_DIST/windows_release_x86_64.exe"
    if [ -f "$SRC_DIR/bin/godot.windows.template_release.x86_64.console.exe" ]; then
      cp "$SRC_DIR/bin/godot.windows.template_release.x86_64.console.exe" \
         "$TPL_DIST/windows_release_x86_64_console.exe"
    fi
  fi
  ls -lh "$TPL_DIST"
}

if [ "$SKIP_TEMPLATES" = 1 ]; then
  log "Skipping template build (--skip-templates)"
  ls "$TPL_DIST"/* >/dev/null 2>&1 || die "no templates in $TPL_DIST; run once without --skip-templates"
else
  build_templates
fi

# ---------------------------------------------------------------- 2. editor
godot_version_ok() { # binary
  local v
  v="$("$1" --headless --version 2>/dev/null | head -n1)" || return 1
  [[ "$v" == "$VER_DIR".* ]]
}

if [ -z "$EDITOR_BIN" ] && have godot && godot_version_ok godot; then
  EDITOR_BIN="$(command -v godot)"
fi

if [ -z "$EDITOR_BIN" ]; then
  EDITOR_BIN="$EDITOR_DIR/Godot_v${GODOT_VERSION}_linux.x86_64"
  if [ ! -x "$EDITOR_BIN" ]; then
    have unzip || die "unzip is required to unpack the Godot editor (sudo apt install unzip)"
    log "Downloading official Godot $GODOT_VERSION editor (only used to import + export)"
    mkdir -p "$EDITOR_DIR"
    download "https://github.com/godotengine/godot-builds/releases/download/${GODOT_VERSION}/Godot_v${GODOT_VERSION}_linux.x86_64.zip" \
             "$EDITOR_DIR/godot.zip"
    unzip -qo "$EDITOR_DIR/godot.zip" -d "$EDITOR_DIR"
    rm -f "$EDITOR_DIR/godot.zip"
    chmod +x "$EDITOR_BIN"
  fi
fi

[ -x "$EDITOR_BIN" ] || die "Godot editor not executable: $EDITOR_BIN"
godot_version_ok "$EDITOR_BIN" || die "editor $EDITOR_BIN is not Godot $VER_DIR (got: $("$EDITOR_BIN" --headless --version 2>&1 | head -n1))"

# Run the editor with a private data/config dir so the custom templates stay isolated.
godot() { XDG_DATA_HOME="$XDG_DATA" XDG_CONFIG_HOME="$XDG_CONFIG" "$EDITOR_BIN" "$@"; }

log "Installing the custom templates into $TPL_INSTALL"
rm -rf "$TPL_INSTALL"
mkdir -p "$TPL_INSTALL"
cp "$TPL_DIST"/* "$TPL_INSTALL/"
echo "$VER_DIR" > "$TPL_INSTALL/version.txt"
ls -lh "$TPL_INSTALL"

cd "$PROJECT_DIR"

# ---------------------------------------------------------------- 3. import + tests
log "Importing project (.godot/ and *.import are not in git)"
# first run builds the class cache; it can exit non-zero on a cold start
godot --headless --path . --import || true
[ -d .godot ] || die ".godot/ was not created by the import"

if [ "$SKIP_TESTS" = 0 ]; then
  for t in "${TESTS[@]}"; do
    [ -f "tests/${t}_test.gd" ] || continue
    log "tests/${t}_test.gd"
    godot --headless --path . -s "tests/${t}_test.gd" || die "${t}_test failed"
  done
else
  log "Skipping tests (--skip-tests)"
fi

# ---------------------------------------------------------------- 4. export + package
mkdir -p dist

if [ "$want_linux" = 1 ]; then
  log "Exporting Linux"
  mkdir -p build/linux
  godot --headless --path . --export-release "Linux x86_64" build/linux/RaceEditor.x86_64
  [ -s build/linux/RaceEditor.x86_64 ] || die "Linux export is empty"
  chmod +x build/linux/RaceEditor.x86_64
  rm -f dist/RaceEditor-linux-x86_64.zip
  ( cd build/linux && zip -9 ../../dist/RaceEditor-linux-x86_64.zip RaceEditor.x86_64 )
fi

if [ "$want_windows" = 1 ]; then
  log "Exporting Windows"
  mkdir -p build/windows
  godot --headless --path . --export-release "Windows x86_64" build/windows/RaceEditor.exe
  [ -s build/windows/RaceEditor.exe ] || die "Windows export is empty"
  rm -f dist/RaceEditor-windows-x86_64.zip
  ( cd build/windows && zip -9 ../../dist/RaceEditor-windows-x86_64.zip RaceEditor.exe )
fi

log "Done (Godot $GODOT_VERSION, stripped templates)"
ls -lh dist/*.zip
