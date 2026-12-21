#!/usr/bin/env bash
# External Math client: fresh SwiftPM resolution in a scratch directory, then the
# checks in Sources/MathClient against the unchanged Swift Math Engine 1.0.1 files.
#
#   ./run.sh local   <release|candidate>                 build and run here (Linux or macOS)
#   ./run.sh pack    <macos|ios-simulator> <variant> <archive.tar.gz>   build for the Apple floors
#   ./run.sh exec    <macos|ios-simulator> <archive.tar.gz>             run a packed build here
#
# Results go to results/<platform>-<variant>/ (toolchain, resolution, log, dump.json).
# Needs swift and python3 with fonttools; on Linux pkg-config, libharfbuzz-dev and
# libfreetype-dev, plus libcairo2-dev and libfontconfig1-dev for Math's native product.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/../.." && pwd)"
mode="${1:?mode: local, pack or exec}"
python="${PYTHON:-python3}"

prepare() {  # variant → sets scratch, package (a private copy of the client package)
  local variant="$1"
  [[ "$variant" == release || "$variant" == candidate ]] || { echo "variant: release or candidate" >&2; exit 2; }
  scratch="$(mktemp -d)"
  package="$scratch/client"
  mkdir -p "$package"
  cp -R "$here/Package.swift" "$here/Sources" "$package/"
  export MATH_CLIENT_TYPOGRAPHY="$variant"
  # A path dependency's identity is its directory name, so link the checkout under the
  # package's own name whatever this clone is called.
  ln -s "$repo" "$scratch/Swift-Typography"
  export MATH_CLIENT_TYPOGRAPHY_PATH="$scratch/Swift-Typography"
  spm=(--package-path "$package" --scratch-path "$scratch/build" --cache-path "$scratch/cache" --disable-dependency-cache)
}

record_resolution() {  # out
  local out="$1"
  swift --version > "$out/toolchain.txt" 2>&1
  swift package "${spm[@]}" resolve > "$out/resolve.log" 2>&1
  cp "$package/Package.resolved" "$out/Package.resolved"
  "$python" - "$out" <<'PY'
import json, sys
out = sys.argv[1]
pins = json.load(open(f"{out}/Package.resolved"))["pins"]
with open(f"{out}/resolution.md", "w") as f:
    f.write("| package | version | revision |\n|---|---|---|\n")
    for p in sorted(pins, key=lambda p: p["identity"]):
        s = p["state"]
        f.write(f"| {p['identity']} | {s.get('version') or s.get('branch') or '-'} | {s.get('revision', 'local')[:12]} |\n")
PY
  if [ "$MATH_CLIENT_TYPOGRAPHY" = candidate ]; then
    dirty="$(git -C "$repo" status --porcelain --untracked-files=no | grep -q . && echo " + uncommitted changes" || true)"
    echo "| swift-typography | candidate | $(git -C "$repo" rev-parse --short=12 HEAD)$dirty |" >> "$out/resolution.md"
  fi
}

references() {  # math sources → work
  "$python" -I "$here/Tools/references.py" "$1" "$2"
  cp "$here/Tools/cases.json" "$2/"
}

case "$mode" in
local)
  variant="${2:?variant}"
  prepare "$variant"
  trap 'rm -rf "$scratch"' EXIT
  platform="$(uname -s | tr '[:upper:]' '[:lower:]')-$(uname -m)"
  out="$here/results/$platform-$variant"
  rm -rf "$out"; mkdir -p "$out/work"
  record_resolution "$out"
  math="$scratch/build/checkouts/Swift-Math-Engine/Sources"
  references "$math" "$out/work"
  swift build "${spm[@]}" -j "${JOBS:-4}" --product MathClient > "$out/build.log" 2>&1 || { tail -n 40 "$out/build.log"; exit 1; }
  bin="$(swift build "${spm[@]}" --show-bin-path)"
  MATH_CLIENT_WORK="$out/work" MATH_CLIENT_FONTS="$math" "$bin/MathClient" | tee "$out/client.log"
  "$python" -I "$here/Tools/compare_svg_contours.py" "$out/work" | tee -a "$out/client.log"
  mv "$out/work/dump.json" "$out/dump.json"
  rm -rf "$out/work"
  ;;
pack)
  platform="${2:?platform}" variant="${3:?variant}" archive="${4:?archive}"
  prepare "$variant"
  trap 'rm -rf "$scratch"' EXIT
  case "$platform" in
    macos) args=() ;;
    # As in Swift Math Engine's own floor qualification: the native build system leaves
    # resource bundles as plain folders next to the executable, which Bundle.module finds.
    ios-simulator) args=(--build-system native --triple arm64-apple-ios18.0-simulator
                         --sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)") ;;
    *) echo "platform: macos or ios-simulator" >&2; exit 2 ;;
  esac
  stage="$scratch/stage"
  mkdir -p "$stage/record" "$stage/work" "$stage/fonts"
  record_resolution "$stage/record"
  math="$scratch/build/checkouts/Swift-Math-Engine/Sources"
  references "$math" "$stage/work"
  # Only the font files the client opens, at their relative paths.
  (cd "$math" && find SwiftMathOpenTypeResources/Resources -name '*.otf' && find SwiftMathKaTeXResources/Resources/Fonts -name '*.ttf') |
    while read -r f; do mkdir -p "$stage/fonts/$(dirname "$f")"; cp "$math/$f" "$stage/fonts/$f"; done
  swift build "${spm[@]}" -c release --product MathClient ${args[@]+"${args[@]}"}
  bin="$(swift build "${spm[@]}" -c release --show-bin-path ${args[@]+"${args[@]}"})"
  cp "$bin/MathClient" "$stage/"
  cp -R "$bin"/*.bundle "$stage/"
  xcrun vtool -show-build "$stage/MathClient" | grep -E 'platform|minos' | tee "$stage/record/minos.txt"
  echo "$platform $variant" > "$stage/record/variant.txt"
  mkdir -p "$(dirname "$archive")"
  tar -C "$stage" -czf "$archive" .
  ;;
exec)
  platform="${2:?platform}" archive="${3:?archive}"
  dir="$(mktemp -d)"
  tar -C "$dir" -xzf "$archive"
  variant="$(cut -d' ' -f2 "$dir/record/variant.txt")"
  out="$here/results/$platform-floor-$variant"
  rm -rf "$out"; mkdir -p "$out"
  cp "$dir"/record/* "$out/"
  sw_vers > "$out/system.txt"
  launch=()
  if [ "$platform" = ios-simulator ]; then
    read -r runtime device < <(xcrun simctl list runtimes -j | "$python" -c '
import json, sys
runtimes = [r for r in json.load(sys.stdin)["runtimes"]
            if r.get("isAvailable") and r["platform"] == "iOS" and r["version"].startswith("18.")]
if not runtimes:
    sys.exit("no iOS 18 simulator runtime is installed")
r = min(runtimes, key=lambda r: [int(p) for p in r["version"].split(".")])
phones = [d["identifier"] for d in r["supportedDeviceTypes"] if d.get("productFamily") == "iPhone"]
print(r["identifier"], phones[0])')
    echo "runtime $runtime device $device" | tee -a "$out/system.txt"
    udid="$(xcrun simctl create math-client "$device" "$runtime")"
    trap 'xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true; xcrun simctl delete "$udid" || true' EXIT
    xcrun simctl boot "$udid"
    xcrun simctl bootstatus "$udid" -b
    launch=(xcrun simctl spawn "$udid")
    export SIMCTL_CHILD_MATH_CLIENT_WORK="$dir/work" SIMCTL_CHILD_MATH_CLIENT_FONTS="$dir/fonts"
  fi
  MATH_CLIENT_WORK="$dir/work" MATH_CLIENT_FONTS="$dir/fonts" ${launch[@]+"${launch[@]}"} "$dir/MathClient" | tee "$out/client.log"
  "$python" -I "$here/Tools/compare_svg_contours.py" "$dir/work" | tee -a "$out/client.log"
  mv "$dir/work/dump.json" "$out/dump.json"
  ;;
*) echo "mode: local, pack or exec" >&2; exit 2 ;;
esac
