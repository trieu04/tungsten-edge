#!/usr/bin/env bash
# Rebrand a release checkout of this fork as "T04 Dock".
#
# Tungsten Edge's name and icon are Moonbai Studio trademarks (see TRADEMARK.md), so a
# build that this fork distributes ships under its own name, icon and bundle identifier,
# and says that it is based on Tungsten Edge. The source stays as upstream has it: this
# script only rewrites the working tree that the release workflow builds from, and that
# tree is never committed. Run it from the repository root on a clean checkout.
#
#   FORK_VERSION_SUFFIX   appended to MARKETING_VERSION (default: -trieu04.1)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BRANDING="$ROOT/Scripts/fork/branding"
export FORK_VERSION_SUFFIX="${FORK_VERSION_SUFFIX:--trieu04.1}"

cd "$ROOT"
python3 - "$ROOT" "$BRANDING" <<'PY'
import json, os, pathlib, plistlib, re, shutil, sys

root = pathlib.Path(sys.argv[1])
branding = pathlib.Path(sys.argv[2])
suffix = os.environ["FORK_VERSION_SUFFIX"]

NAME = "T04 Dock"
OLD_ID = "com.caye.macosdockcc.v2"
NEW_ID = "io.github.trieu04.t04dock"
OLD_REPO = "https://github.com/moonbai-studio/tungsten-edge"
NEW_REPO = "https://github.com/trieu04/tungsten-edge"
COPYRIGHT = ("Copyright © 2026 Moonbai Studio. Licensed under GPL-3.0-or-later. "
             "T04 Dock is based on Tungsten Edge and is not an official Moonbai Studio build.")

def brand(text: str) -> str:
    # Longest form first, so "Tungsten Edge 钨极" becomes one name, not two.
    for old in ("Tungsten Edge 钨极", "Tungsten Edge", "钨极"):
        text = text.replace(old, NAME)
    return text

def die(msg):
    sys.exit(f"rebrand: {msg}")

if not re.fullmatch(r"-[0-9A-Za-z.]+", suffix):
    die(f"FORK_VERSION_SUFFIX must look like -trieu04.1, got {suffix!r}")

# 1. Swift sources: user-facing literals (they are also the String Catalog keys),
#    the bundle identifier literals and the "Star on GitHub" link.
swift_count = 0
for path in root.rglob("*.swift"):
    if any(part in (".git", "build", "DerivedData") for part in path.parts):
        continue
    text = path.read_text(encoding="utf-8")
    new = brand(text).replace(OLD_ID, NEW_ID).replace(OLD_REPO, NEW_REPO)
    if new != text:
        path.write_text(new, encoding="utf-8")
        swift_count += 1

# 2. String Catalogs: rewrite keys and every localized value the same way as the sources.
def walk(node):
    if isinstance(node, dict):
        return {k: walk(v) for k, v in node.items()}
    if isinstance(node, list):
        return [walk(v) for v in node]
    if isinstance(node, str):
        return brand(node)
    return node

for name in ("Localizable.xcstrings", "InfoPlist.xcstrings"):
    path = root / "Resources" / name
    catalog = json.loads(path.read_text(encoding="utf-8"))
    strings = {}
    for key, entry in catalog["strings"].items():
        new_key = brand(key)
        if new_key in strings and strings[new_key] != walk(entry):
            die(f"{name}: two keys collapse into {new_key!r} with different translations")
        strings[new_key] = walk(entry)
    catalog["strings"] = strings
    out = json.dumps(catalog, ensure_ascii=False, indent=2, separators=(",", ": "))
    path.write_text(out + "\n", encoding="utf-8")

# 3. Info.plist: name and the "based on Tungsten Edge" line.
plist_path = root / "Resources" / "Info.plist"
with plist_path.open("rb") as fh:
    info = plistlib.load(fh)
for key in ("CFBundleDisplayName", "CFBundleName"):
    info[key] = NAME
for key, value in list(info.items()):
    if isinstance(value, str):
        info[key] = brand(value)
info["NSHumanReadableCopyright"] = COPYRIGHT
with plist_path.open("wb") as fh:
    plistlib.dump(info, fh)

# 4. Xcode project: bundle identifiers and the version.
pbx_path = root / "macos-dock-cc-v2.xcodeproj" / "project.pbxproj"
pbx = pbx_path.read_text(encoding="utf-8")
if OLD_ID not in pbx:
    die("bundle identifier not found in project.pbxproj")
pbx = pbx.replace(OLD_ID, NEW_ID)
pbx, versions = re.subn(r"MARKETING_VERSION = ([0-9.]+);",
                        lambda m: f'MARKETING_VERSION = "{m.group(1)}{suffix}";', pbx)
if versions == 0:
    die("MARKETING_VERSION not found in project.pbxproj")
pbx_path.write_text(pbx, encoding="utf-8")

# 5. Packaging script: app, volume and file names.
pkg_path = root / "Scripts" / "package_release.sh"
pkg = pkg_path.read_text(encoding="utf-8")
pkg = re.sub(r'^APP_NAME=".*"$', f'APP_NAME="{NAME}"', pkg, count=1, flags=re.M)
pkg = re.sub(r'^VOL_NAME=".*"$', f'VOL_NAME="{NAME}"', pkg, count=1, flags=re.M)
pkg = pkg.replace("Tungsten-Edge-$VERSION", "T04-Dock-$VERSION")
pkg_path.write_text(pkg, encoding="utf-8")

# 6. Icons: an original app icon and menu bar icons replace the Tungsten Edge artwork.
icon_dir = root / "Resources" / "AppIcon.icon"
for old in (icon_dir / "Assets").iterdir():
    old.unlink()
shutil.copy(branding / "glyph.svg", icon_dir / "Assets" / "glyph.svg")
icon = json.loads((icon_dir / "icon.json").read_text(encoding="utf-8"))
icon["fill"] = {"solid": "srgb:0.05490,0.43529,0.49412,1.00000"}  # teal #0E6F7E
(icon_dir / "icon.json").write_text(json.dumps(icon, indent=2) + "\n", encoding="utf-8")

assets = root / "Resources" / "Assets.xcassets"
for set_name in ("MenuBarIcon", "MenuBarIconWordmark", "MenuBarIconClassic"):
    folder = assets / f"{set_name}.imageset"
    for old in folder.iterdir():
        if old.name != "Contents.json":
            old.unlink()
    shutil.copy(branding / f"{set_name}.svg", folder / f"{set_name}.svg")
    contents = json.loads((folder / "Contents.json").read_text(encoding="utf-8"))
    contents["images"] = [{"filename": f"{set_name}.svg", "idiom": "mac"}]
    (folder / "Contents.json").write_text(json.dumps(contents, indent=2) + "\n", encoding="utf-8")

# 7. Nothing user-facing may still carry the upstream name.
leftovers = []
for path in [root / "Resources" / "Localizable.xcstrings", root / "Resources" / "InfoPlist.xcstrings"]:
    text = path.read_text(encoding="utf-8")
    if "Tungsten Edge" in text or "钨极" in text:
        leftovers.append(str(path.relative_to(root)))
for key, value in info.items():
    # The copyright line is the one place that names Tungsten Edge, on purpose.
    if key != "NSHumanReadableCopyright" and isinstance(value, str) and ("Tungsten Edge" in value or "钨极" in value):
        leftovers.append(f"Info.plist {key}")
if leftovers:
    die("upstream name still present in " + ", ".join(leftovers))

print(f"rebrand: {NAME}, {NEW_ID}, version suffix {suffix}, {swift_count} Swift files changed")
PY
