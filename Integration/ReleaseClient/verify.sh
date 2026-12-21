#!/usr/bin/env bash
# Fresh, isolated resolution of the release client from published tags, with a record
# of what SwiftPM actually resolved. Usage: ./verify.sh
# Writes results/<platform>/ (toolchain, resolution, dependency graph, test log). Needs
# swift and python3; on Linux pkg-config, libharfbuzz-dev and libfreetype-dev.
set -euo pipefail
cd "$(dirname "$0")"
platform="$(uname -s | tr '[:upper:]' '[:lower:]')-$(uname -m)"
out="results/$platform"
scratch="$(mktemp -d)"
cache="$(mktemp -d)"
rm -rf "$out"; mkdir -p "$out"
trap 'rm -rf "$scratch" "$cache"' EXIT
trap 'rc=$?; for f in "$out"/*.log; do [ -s "$f" ] && { echo "--- $f"; tail -n 60 "$f"; }; done >&2; exit $rc' ERR
swift --version > "$out/toolchain.txt" 2>&1
rm -f Package.resolved
spm=(--scratch-path "$scratch" --cache-path "$cache" --disable-dependency-cache)
swift package "${spm[@]}" resolve > "$out/resolve.log" 2>&1
cp Package.resolved "$out/Package.resolved"
rm -f Package.resolved
swift package "${spm[@]}" show-dependencies --format json > "$out/dependencies.json"
python3 - "$out" "$scratch" <<'PY'
import json, sys, os, hashlib
out, scratch = sys.argv[1], sys.argv[2]
pins = json.load(open(f"{out}/Package.resolved"))["pins"]
problems = []
with open(f"{out}/resolution.md", "w") as f:
    f.write("| identity | version | revision |\n|---|---|---|\n")
    for p in sorted(pins, key=lambda p: p["identity"]):
        s = p["state"]
        if "version" not in s:
            problems.append(f"{p['identity']} is not resolved to a tag")
        f.write(f"| {p['identity']} | {s.get('version', '-')} | `{s['revision'][:12]}` |\n")
    f.write("\nProblems: " + ("none" if not problems else "; ".join(problems)) + "\n")
source = json.load(open("Tests/ReleaseClientTests/Galleries/SOURCE.json"))
checkout = os.path.join(scratch, "checkouts", "Swift-Typography-Graphics", source["path"])
for name, meta in source["files"].items():
    copy = open(f"Tests/ReleaseClientTests/Galleries/{name}", "rb").read()
    if hashlib.sha256(copy).hexdigest() != meta["sha256"] or copy != open(os.path.join(checkout, name), "rb").read():
        problems.append(f"gallery copy {name} differs from {source['tag']}")
print(open(f"{out}/resolution.md").read())
if problems: sys.exit("FAIL: " + "; ".join(problems))
PY
swift build "${spm[@]}" --build-tests -j "${JOBS:-3}" > "$out/build.log" 2>&1
swift test "${spm[@]}" --skip-build > "$out/test.log" 2>&1
grep -E "Test run with|DesignTokens 0.3.0|^projection" "$out/test.log" | tee "$out/summary.txt"
