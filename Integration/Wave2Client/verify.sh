#!/usr/bin/env bash
# Fresh, isolated resolution of the Wave 2 integration client, with a record of what
# SwiftPM actually resolved, fetched and built. Usage:
#   ./verify.sh                 # candidate graph
#   WAVE2_CRYPTO=floor ./verify.sh   # same graph with swift-crypto exactly 5.2.0
# Writes results/<platform>-<variant>/ (resolution, dependency graph, checkouts,
# duplicate check, test log). Needs swift on PATH; on Linux unzip (engine binary artifacts), pkg-config, libharfbuzz-dev
# and libfreetype-dev.
set -euo pipefail
cd "$(dirname "$0")"
variant="${WAVE2_CRYPTO:-candidate}"
platform="$(uname -s | tr '[:upper:]' '[:lower:]')-$(uname -m)"
out="results/$platform-$variant"
scratch="$(mktemp -d)"
cache="$(mktemp -d)"
rm -rf "$out"; mkdir -p "$out"
trap 'rm -rf "$scratch" "$cache"' EXIT
# On failure, show the end of whichever log the failing step wrote (CI has no other view).
trap 'rc=$?; for f in "$out"/*.log; do [ -s "$f" ] && { echo "--- $f"; tail -n 60 "$f"; }; done >&2; exit $rc' ERR
swift --version > "$out/toolchain.txt" 2>&1
rm -f Package.resolved
spm=(--scratch-path "$scratch" --cache-path "$cache" --disable-dependency-cache)
swift package "${spm[@]}" resolve > "$out/resolve.log" 2>&1
cp Package.resolved "$out/Package.resolved"
swift package "${spm[@]}" show-dependencies --format json > "$out/dependencies.json"
ls "$scratch/checkouts" | sort > "$out/checkouts.txt"
ls "$scratch/artifacts" 2>/dev/null | sort > "$out/artifacts.txt" || true
python3 - "$out" "$scratch" <<'PY'
import json, sys, os, hashlib, collections, re
out, scratch = sys.argv[1], sys.argv[2]
pins = json.load(open(f"{out}/Package.resolved"))["pins"]
rows = sorted((p["identity"], p["state"].get("version") or "-", p["state"]["revision"]) for p in pins)
expected = {
    "swift-fonts": "19dc14b93419043665e6b292ee67cfdf7ccf128b",
    "swift-typography": "e7dcc898033df28ce5bb4e1d84f94a5369c78d59",
    "swift-style-engine": "6e24d78a02dae3dc9e91a0358f38e83042879fc8",
    "swift-typography-graphics": "45e0b6bb07ad230ca8360bdf53fb41b4b358491a",
}
problems = []
by_id = {r[0]: r for r in rows}
for identity, revision in expected.items():
    if by_id.get(identity, (None, None, None))[2] != revision:
        problems.append(f"{identity} resolved {by_id.get(identity)} instead of {revision}")
# Duplicate package identities (same repo under two URLs) and duplicate module names.
names = collections.Counter(p["location"].rstrip("/").lower().removesuffix(".git").split("/")[-1] for p in pins)
problems += [f"package {n} appears {c} times" for n, c in names.items() if c > 1]
modules = collections.defaultdict(set)
for pkg in os.listdir(f"{scratch}/checkouts"):
    manifest = os.path.join(scratch, "checkouts", pkg, "Package.swift")
    if not os.path.exists(manifest): continue
    text = open(manifest).read()
    tools = re.search(r"swift-tools-version:\s*([0-9.]+)", text)
    plat = re.search(r"platforms:\s*\[([^\]]*)\]", text)
    for m in re.finditer(r"\.(?:target|systemLibrary|binaryTarget)\(\s*name:\s*\"([^\"]+)\"", text):
        modules[m.group(1)].add(pkg)
    print(f"{pkg}: tools {tools.group(1) if tools else '?'}; platforms {plat.group(1).strip() if plat else '-'}",
          file=open(f"{out}/manifests.txt", "a"))
dups = {m: sorted(p) for m, p in modules.items() if len(p) > 1}
for former in ("swift-designtokens", "swift-styles"):
    if former in by_id:
        problems.append(f"{former} is in the graph; Swift-Style-Engine replaces it")
problems += [f"module {m} declared by {p}" for m, p in dups.items()]
with open(f"{out}/resolution.md", "w") as f:
    f.write("| identity | version | revision |\n|---|---|---|\n")
    for r in rows: f.write(f"| {r[0]} | {r[1]} | `{r[2]}` |\n")
    f.write("\nProblems: " + ("none" if not problems else "; ".join(problems)) + "\n")
# Versioned gallery copies against the resolved Typography-Graphics checkout.
source = json.load(open("Tests/Wave2ClientTests/Galleries/SOURCE.json"))
checkout = os.path.join(scratch, "checkouts", "Swift-Typography-Graphics", source["path"])
for name, meta in source["files"].items():
    copy = open(f"Tests/Wave2ClientTests/Galleries/{name}", "rb").read()
    upstream = open(os.path.join(checkout, name), "rb").read()
    if hashlib.sha256(copy).hexdigest() != meta["sha256"] or copy != upstream:
        problems.append(f"gallery copy {name} differs from {source['commit']}")
print(open(f"{out}/resolution.md").read())
if problems: sys.exit("FAIL: " + "; ".join(problems))
PY
swift build "${spm[@]}" --build-tests -j "${JOBS:-3}" > "$out/build.log" 2>&1
swift test "${spm[@]}" --skip-build > "$out/test.log" 2>&1
grep -E "Test run with" "$out/test.log" | tee "$out/summary.txt"
