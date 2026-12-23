#!/usr/bin/env bash
# Resolves the published packages afresh, checks what SwiftPM took, and runs the client
# against Reference/. Usage: ./verify.sh   (PYTHON=<python with fonttools and uharfbuzz>
# also recomputes the reference from the resolved font files.)
# Writes results/<platform>/. On Linux: pkg-config, libharfbuzz-dev and libfreetype-dev.
set -euo pipefail
cd "$(dirname "$0")"
out="results/$(uname -s | tr '[:upper:]' '[:lower:]')-$(uname -m)"
rm -rf "$out"; mkdir -p "$out"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
swift --version > "$out/toolchain.txt" 2>&1
if [ "$(uname -s)" = Linux ]; then pkg-config --print-errors --modversion harfbuzz freetype2 >> "$out/toolchain.txt"; else sw_vers >> "$out/toolchain.txt"; fi
rm -f Package.resolved
spm=(--scratch-path "$scratch")
swift package "${spm[@]}" resolve > "$out/resolve.log" 2>&1 || { cat "$out/resolve.log"; exit 1; }
mv Package.resolved "$out/Package.resolved"
python3 - "$out/Package.resolved" <<'PY' | tee "$out/summary.txt"
import json, sys
expected = {"swift-typography": ("0.3.2", "6cbd07b10dfc54947667e88af9c3c2f0facc101c"),
            "swift-fonts": ("0.3.1", "d08145f1361886ebb8929092bed45f4689ffdd21")}
pins = {p["identity"]: p["state"] for p in json.load(open(sys.argv[1]))["pins"]}
for name, state in sorted(pins.items()): print(f"resolved {name} {state.get('version')} {state['revision']}")
wrong = [n for n, (v, r) in expected.items() if (pins[n].get("version"), pins[n]["revision"]) != (v, r)]
if wrong: sys.exit(f"FAIL: not the published revision: {wrong}")
PY
cp "$out/Package.resolved" Package.resolved
swift build "${spm[@]}" -j "${JOBS:-3}" > "$out/build.log" 2>&1 || { tail -n 60 "$out/build.log"; exit 1; }
if [ -n "${PYTHON:-}" ]; then
  "$PYTHON" -I Tools/reference.py "$scratch/checkouts/Swift-Fonts/Sources" Reference/office-av-0123.json --check | tee -a "$out/summary.txt"
fi
swift run "${spm[@]}" --skip-build TextRunClient Reference/office-av-0123.json "$out/report.json" | tee -a "$out/summary.txt"
